/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Main application window.
     *
     * Layout: HeaderBar + video surface with overlaid controls and OSD +
     * optional playlist revealer. The window only talks to PlayerController
     * and the library models; it never sees GStreamer types. All user
     * commands go through Gio.SimpleAction, which also makes the full
     * keyboard shortcut table discoverable in menus and the shortcuts window.
     */
    public class MainWindow : Gtk.ApplicationWindow {
        private const string APP_CSS = """
            .medial-video-area {
                background-color: #000000;
            }

            .medial-osd {
                background-color: alpha(@theme_fg_color, 0.86);
                color: @theme_bg_color;
                padding: 6px 14px;
                border-radius: 999px;
                font-weight: bold;
            }

            .medial-drop-active {
                box-shadow: inset 0 0 0 4px @accent_bg_color;
            }

            .medial-state-overlay {
                background-color: alpha(@theme_bg_color, 0.82);
                border-radius: 12px;
                padding: 18px;
            }

            .medial-playlist-current {
                font-weight: bold;
            }
        """;

        private Settings settings;
        private PlayerController player;
        private PlaylistModel playlist;
        private Recents recents;

        private Gtk.HeaderBar header;
        private Gtk.Label title_label;
        private PlayerView player_view;
        private Controls controls;
        private PlaylistPanel playlist_panel;
        private Gtk.Overlay video_overlay;
        private Gtk.Revealer playlist_revealer;
        private Gtk.Revealer controls_revealer;
        private Gtk.Revealer osd_revealer;
        private Gtk.Label osd_label;
        private Gtk.Revealer capability_revealer;
        private Gtk.Label capability_label;

        private PositionStore positions;
        private int64 pending_resume_us = -1;
        private int64 last_position_save_time = 0;

        private uint hide_timeout_id = 0;
        private uint osd_timeout_id = 0;
        private bool initializing = true;
        private bool restore_tracks_pending = false;
        private Gtk.PopoverMenu? context_popover;
        private GLib.SimpleAction? previous_action;
        private GLib.SimpleAction? next_action;

        public MainWindow (Gtk.Application app,
                           Settings settings,
                           PlayerController player,
                           PlaylistModel playlist,
                           Recents recents) {
            Object (
                application: app,
                title: "MediaL",
                default_width: settings.window_width,
                default_height: settings.window_height
            );

            this.settings = settings;
            this.player = player;
            this.playlist = playlist;
            this.recents = recents;
            this.positions = new PositionStore ();

            install_css ();
            build_ui ();
            connect_player ();
            connect_library ();
            install_actions ();
            install_drop_target ();
            install_window_controllers ();
            apply_initial_state ();

            if (settings.window_maximized) {
                maximize ();
            }

            check_runtime_capabilities ();
            initializing = false;
            update_auto_hide ();
        }

        /**
         * Backend integration point: pass the paintable produced by
         * gtk4paintablesink to the video surface.
         */
        public void set_video_paintable (Gdk.Paintable? paintable) {
            player_view.set_paintable (paintable);
        }

        /**
         * Public entry point used by command-line handling and tests.
         * Opens a URI and starts playback unless the URI is empty.
         */
        public void open_uri (string uri) {
            open_uri_internal (uri, true);
        }

        private void install_css () {
            var display = Gdk.Display.get_default ();
            if (display == null) {
                return;
            }

            var provider = new Gtk.CssProvider ();
            provider.load_from_string (APP_CSS);
            Gtk.StyleContext.add_provider_for_display (
                display,
                provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        }

        private void build_ui () {
            set_size_request (320, 240);

            header = new Gtk.HeaderBar ();

            var open_button = new Gtk.Button.from_icon_name ("document-open-symbolic");
            open_button.set_action_name ("win.open");
            open_button.set_tooltip_text (_("Open File"));
            open_button.update_property (Gtk.AccessibleProperty.LABEL, _("Open File"), -1);
            header.pack_start (open_button);

            title_label = new Gtk.Label ("MediaL");
            title_label.set_ellipsize (Pango.EllipsizeMode.END);
            title_label.set_max_width_chars (56);
            header.set_title_widget (title_label);

            var menu_button = new Gtk.MenuButton ();
            menu_button.set_icon_name ("open-menu-symbolic");
            menu_button.set_tooltip_text (_("Main Menu"));
            menu_button.update_property (
                Gtk.AccessibleProperty.LABEL, _("Main Menu"), -1);
            menu_button.set_menu_model (build_main_menu ());
            header.pack_end (menu_button);

            var playlist_button = new Gtk.Button.from_icon_name ("view-list-symbolic");
            playlist_button.set_action_name ("win.toggle-playlist");
            playlist_button.set_tooltip_text (_("Playlist"));
            playlist_button.update_property (
                Gtk.AccessibleProperty.LABEL, _("Playlist"), -1);
            header.pack_end (playlist_button);

            set_titlebar (header);

            player_view = new PlayerView ();
            controls = new Controls ();
            playlist_panel = new PlaylistPanel (playlist);

            connect_controls ();
            connect_playlist_panel ();
            connect_player_view ();

            video_overlay = new Gtk.Overlay ();
            video_overlay.set_child (player_view);
            video_overlay.set_vexpand (true);
            video_overlay.set_hexpand (true);

            controls_revealer = new Gtk.Revealer ();
            controls_revealer.set_transition_type (Gtk.RevealerTransitionType.SLIDE_UP);
            controls_revealer.set_transition_duration (160);
            controls_revealer.set_valign (Gtk.Align.END);
            controls_revealer.set_halign (Gtk.Align.FILL);
            controls_revealer.set_child (controls);
            controls_revealer.set_reveal_child (true);
            video_overlay.add_overlay (controls_revealer);

            osd_label = new Gtk.Label ("");
            osd_label.add_css_class ("medial-osd");
            osd_label.set_halign (Gtk.Align.CENTER);
            osd_label.set_valign (Gtk.Align.END);
            osd_label.set_margin_bottom (96);
            osd_label.set_wrap (true);
            osd_label.set_justify (Gtk.Justification.CENTER);

            osd_revealer = new Gtk.Revealer ();
            osd_revealer.set_transition_type (Gtk.RevealerTransitionType.CROSSFADE);
            osd_revealer.set_transition_duration (140);
            osd_revealer.set_halign (Gtk.Align.CENTER);
            osd_revealer.set_valign (Gtk.Align.END);
            osd_revealer.set_margin_bottom (96);
            osd_revealer.set_child (osd_label);
            osd_revealer.set_reveal_child (false);
            video_overlay.add_overlay (osd_revealer);

            playlist_revealer = new Gtk.Revealer ();
            playlist_revealer.set_transition_type (Gtk.RevealerTransitionType.SLIDE_LEFT);
            playlist_revealer.set_transition_duration (180);

            var playlist_wrap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            playlist_wrap.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
            playlist_wrap.append (playlist_panel);
            playlist_revealer.set_child (playlist_wrap);
            playlist_revealer.set_reveal_child (settings.playlist_visible);

            var content = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            content.append (video_overlay);
            content.append (playlist_revealer);
            content.set_vexpand (true);
            content.set_hexpand (true);

            capability_label = new Gtk.Label ("");
            capability_label.set_wrap (true);
            capability_label.set_xalign (0.0f);
            capability_label.set_margin_top (6);
            capability_label.set_margin_bottom (6);
            capability_label.set_margin_start (12);
            capability_label.set_margin_end (12);
            capability_label.add_css_class ("caption");

            var capability_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            capability_box.add_css_class ("warning");
            capability_box.append (capability_label);

            capability_revealer = new Gtk.Revealer ();
            capability_revealer.set_child (capability_box);
            capability_revealer.set_reveal_child (false);

            var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            root.append (capability_revealer);
            root.append (content);
            set_child (root);

            controls.set_volume (settings.volume, settings.mute);
            controls.set_rate (settings.rate);
            controls.set_position (0, -1);
            controls.set_state (PlayerState.IDLE, false);
            controls.set_screenshot_available (false);

            close_request.connect (() => {
                save_current_position ();
                save_window_state ();
                dismiss_context_menu ();
                player.stop ();
                return false;
            });

            notify["fullscreened"].connect (on_fullscreen_changed);
            notify["focus-widget"].connect (on_focus_changed);
        }

        private GLib.Menu build_main_menu () {
            var menu = new GLib.Menu ();

            var open_section = new GLib.Menu ();
            open_section.append (_("Open…"), "win.open");
            open_section.append (_("Stop"), "win.stop");
            menu.append_section (null, open_section);

            var playback = new GLib.Menu ();
            playback.append (_("Play/Pause"), "win.toggle-playback");
            playback.append (_("Previous"), "win.previous");
            playback.append (_("Next"), "win.next");
            playback.append (_("Toggle Subtitles"), "win.toggle-subtitles");
            menu.append_section (null, playback);

            var view = new GLib.Menu ();
            view.append (_("Toggle Playlist"), "win.toggle-playlist");
            view.append (_("Fullscreen"), "win.fullscreen");
            view.append (_("Media Information"), "win.media-info");
            menu.append_section (null, view);

            var application = new GLib.Menu ();
            application.append (_("Settings"), "win.settings");
            application.append (_("Keyboard Shortcuts"), "win.shortcuts");
            application.append (_("About MediaL"), "win.about");
            application.append (_("Quit"), "app.quit");
            menu.append_section (null, application);

            return menu;
        }

        private void connect_controls () {
            controls.play_requested.connect (toggle_playback);
            controls.previous_requested.connect (() => step_playlist (-1));
            controls.next_requested.connect (() => step_playlist (1));

            controls.seek_requested.connect ((position_us) => {
                player.seek (position_us);
                show_osd (seek_osd_text (position_us));
                show_controls ();
            });
            controls.seek_previewed.connect ((position_us) => {
                show_osd (seek_osd_text (position_us));
            });

            controls.volume_changed.connect ((volume) => {
                set_volume (volume);
            });
            controls.mute_toggled.connect (toggle_mute);
            controls.playlist_toggled.connect (toggle_playlist);
            controls.fullscreen_requested.connect (toggle_fullscreen);

            controls.rate_requested.connect ((rate) => {
                set_playback_rate (rate);
            });
            controls.audio_track_selected.connect ((id) => {
                select_audio_track (id);
            });
            controls.subtitle_track_selected.connect ((id) => {
                select_subtitle_track (id);
            });
            controls.load_subtitle_requested.connect (() => {
                choose_subtitle_file.begin ();
            });
            controls.clear_subtitle_requested.connect (() => {
                restore_tracks_pending = false;
                player.clear_subtitle ();
                settings.subtitle_track = -1;
                settings.subtitles_visible = false;
                settings.sync ();
                show_osd (_("Subtitles off"));
                show_controls ();
            });
            controls.menu_active_changed.connect (() => {
                if (controls.has_open_popover ()) {
                    reveal_controls ();
                    cancel_hide_timer ();
                } else {
                    update_auto_hide ();
                }
            });
        }

        private void connect_playlist_panel () {
            playlist_panel.play_requested.connect ((position) => {
                play_index ((int) position);
            });
            playlist_panel.remove_requested.connect ((position) => {
                remove_index ((int) position);
            });
            playlist_panel.move_up_requested.connect ((position) => {
                move_index ((int) position, -1);
            });
            playlist_panel.move_down_requested.connect ((position) => {
                move_index ((int) position, 1);
            });
            playlist_panel.show_in_folder_requested.connect ((position) => {
                show_in_folder ((int) position);
            });
            playlist_panel.copy_path_requested.connect ((position) => {
                copy_path ((int) position);
            });
        }

        private void connect_player_view () {
            player_view.retry_requested.connect (retry_current_media);
            player_view.software_decode_requested.connect (use_software_decoding);
            player_view.copy_diagnostics_requested.connect (copy_diagnostics);
            player_view.replay_requested.connect (() => {
                player.seek (0);
                player.play ();
                show_osd (_("Playing"));
            });
            player_view.next_requested.connect (() => {
                if (playlist.has_next) {
                    step_playlist (1);
                }
            });
        }

        private void connect_player () {
            player.state_changed.connect (on_state_changed);
            player.media_info_changed.connect (() => {
                var info = player.media_info;
                if (info != null) {
                    update_header (info);
                    if (player.state != PlayerState.ERROR) {
                        player_view.show_media (info);
                    }
                }
            });
            player.position_changed.connect ((position_us) => {
                controls.set_position (position_us, player.duration_us);
                maybe_save_position (position_us);
            });
            player.duration_changed.connect ((duration_us) => {
                controls.set_position (player.position_us, duration_us);
            });
            player.volume_changed.connect ((volume) => {
                controls.set_volume (volume, player.mute);
            });
            player.rate_changed.connect ((rate) => {
                controls.set_rate (rate);
            });
            player.buffering.connect ((percent) => {
                player_view.set_buffering (percent);
                show_controls ();
                cancel_hide_timer ();
            });
            player.tracks_changed.connect (refresh_tracks);
            player.subtitle_changed.connect (refresh_tracks);
            player.end_of_stream.connect (on_end_of_stream);
            player.error_occurred.connect (on_error);
            player.hardware_decoding_changed.connect ((mode) => {
                if (mode == HardwareDecodingMode.DISABLED
                    && player.state != PlayerState.IDLE
                    && player.state != PlayerState.ERROR) {
                    show_osd (_("Using software decoding"));
                }
            });
        }

        private void connect_library () {
            playlist.items_changed.connect (() => {
                update_navigation ();
                update_auto_hide ();
            });
            playlist.current_changed.connect ((index) => {
                update_navigation ();
                // Removing the current item keeps the same index but swaps
                // the item, so always re-read current_item.
                var info = playlist.current_item;
                if (info != null) {
                    playlist_panel.select ((uint) playlist.current_index);
                    if (player.state == PlayerState.IDLE
                        && (player.media_info == null
                            || player.media_info.uri != info.uri)) {
                        update_header (info);
                    }
                }
            });
            recents.changed.connect (() => {
                // The empty-area context menu is rebuilt each time it opens,
                // so no cached menu needs to be refreshed here.
            });
        }

        private void install_actions () {
            var action = make_action ("open", null);
            action.activate.connect (() => {
                choose_file.begin ();
            });

            action = make_action ("toggle-playback", null);
            action.activate.connect (toggle_playback);

            action = make_action ("stop", null);
            action.activate.connect (() => {
                save_current_position ();
                player.stop ();
            });

            previous_action = make_action ("previous", null);
            previous_action.activate.connect (() => step_playlist (-1));

            next_action = make_action ("next", null);
            next_action.activate.connect (() => step_playlist (1));

            action = make_action ("seek-back-5", null);
            action.activate.connect (() => seek_relative (-5 * 1000000));
            action = make_action ("seek-forward-5", null);
            action.activate.connect (() => seek_relative (5 * 1000000));
            action = make_action ("seek-back-1", null);
            action.activate.connect (() => seek_relative (-1000000));
            action = make_action ("seek-forward-1", null);
            action.activate.connect (() => seek_relative (1000000));
            action = make_action ("seek-start", null);
            action.activate.connect (() => seek_absolute (0));
            action = make_action ("seek-end", null);
            action.activate.connect (() => {
                if (player.duration_us > 0) {
                    seek_absolute (player.duration_us);
                }
            });

            action = make_action ("volume-up", null);
            action.activate.connect (() => set_volume (player.volume + 0.05));
            action = make_action ("volume-down", null);
            action.activate.connect (() => set_volume (player.volume - 0.05));
            action = make_action ("mute", null);
            action.activate.connect (toggle_mute);

            action = make_action ("toggle-playlist", null);
            action.activate.connect (toggle_playlist);

            action = make_action ("fullscreen", null);
            action.activate.connect (toggle_fullscreen);

            action = make_action ("toggle-subtitles", null);
            action.activate.connect (toggle_subtitles);

            action = make_action ("audio-menu", null);
            action.activate.connect (() => {
                reveal_controls ();
                controls.popup_audio_menu ();
            });

            action = make_action ("subtitle-menu", null);
            action.activate.connect (() => {
                reveal_controls ();
                controls.popup_subtitle_menu ();
            });

            action = make_action ("screenshot", null);
            action.activate.connect (() => {
                show_osd (_("Screenshots are not available with this backend."));
            });

            var open_uri_action = new GLib.SimpleAction (
                "open-uri", new GLib.VariantType ("s"));
            open_uri_action.activate.connect ((parameter) => {
                var uri = parameter.get_string ();
                if (uri.length > 0) {
                    open_uri_internal (uri, true);
                }
            });
            add_action (open_uri_action);

            var rate_action = new GLib.SimpleAction (
                "rate", new GLib.VariantType ("d"));
            rate_action.activate.connect ((parameter) => {
                set_playback_rate (parameter.get_double ());
            });
            add_action (rate_action);

            action = make_action ("media-info", null);
            action.activate.connect (open_media_info);

            action = make_action ("settings", null);
            action.activate.connect (open_settings);

            action = make_action ("shortcuts", null);
            action.activate.connect (open_shortcuts);

            action = make_action ("about", null);
            action.activate.connect (open_about);

            action = make_action ("remove-selected", null);
            action.activate.connect (remove_selected);

            action = make_action ("move-up", null);
            action.activate.connect (() => move_selected (-1));

            action = make_action ("move-down", null);
            action.activate.connect (() => move_selected (1));

            var app = get_application () as Gtk.Application;
            if (app == null) {
                return;
            }

            app.set_accels_for_action ("win.open", { "o", "<Primary>o" });
            app.set_accels_for_action ("win.toggle-playback", { "space", "k" });
            app.set_accels_for_action ("win.previous", { "Page_Up" });
            app.set_accels_for_action ("win.next", { "Page_Down" });
            app.set_accels_for_action ("win.seek-back-5", { "Left" });
            app.set_accels_for_action ("win.seek-forward-5", { "Right" });
            app.set_accels_for_action ("win.seek-back-1", { "<Shift>Left" });
            app.set_accels_for_action ("win.seek-forward-1", { "<Shift>Right" });
            app.set_accels_for_action ("win.seek-start", { "Home" });
            app.set_accels_for_action ("win.seek-end", { "End" });
            app.set_accels_for_action ("win.volume-up", { "Up" });
            app.set_accels_for_action ("win.volume-down", { "Down" });
            app.set_accels_for_action ("win.mute", { "m" });
            app.set_accels_for_action ("win.toggle-playlist", { "l" });
            app.set_accels_for_action ("win.fullscreen", { "F11", "f" });
            app.set_accels_for_action ("win.toggle-subtitles", { "v" });
            app.set_accels_for_action ("win.audio-menu", { "a" });
            app.set_accels_for_action ("win.screenshot", { "s" });
            app.set_accels_for_action ("win.media-info", { "<Primary>i" });
            app.set_accels_for_action ("win.settings", { "<Primary>comma" });
            app.set_accels_for_action ("win.shortcuts", { "F1" });
            app.set_accels_for_action ("win.remove-selected", { "Delete" });
            app.set_accels_for_action ("app.quit", { "<Primary>q" });
        }

        private GLib.SimpleAction make_action (string name,
                                               GLib.VariantType? type) {
            var action = new GLib.SimpleAction (name, type);
            add_action (action);
            return action;
        }

        private void install_window_controllers () {
            var motion = new Gtk.EventControllerMotion ();
            motion.enter.connect ((x, y) => show_controls ());
            motion.motion.connect ((x, y) => show_controls ());
            video_overlay.add_controller (motion);

            var double_click = new Gtk.GestureClick ();
            double_click.set_button (1);
            double_click.pressed.connect ((n_press, x, y) => {
                if (n_press == 2
                    && player.media_info != null
                    && player.state != PlayerState.IDLE) {
                    toggle_fullscreen ();
                }
            });
            player_view.add_controller (double_click);

            var escape = new Gtk.EventControllerKey ();
            escape.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval == Gdk.Key.Escape && is_fullscreen ()) {
                    unfullscreen ();
                    return true;
                }
                bool is_menu_key = keyval == Gdk.Key.Menu
                    || (keyval == Gdk.Key.F10
                        && (state & Gdk.ModifierType.SHIFT_MASK) != 0);
                if (is_menu_key) {
                    show_context_menu (
                        player_view.get_width () / 2,
                        player_view.get_height () / 2);
                    return true;
                }
                return false;
            });
            ((Gtk.Widget) this).add_controller (escape);

            var context_click = new Gtk.GestureClick ();
            context_click.set_button (3);
            context_click.pressed.connect ((n_press, x, y) => {
                show_context_menu ((int) x, (int) y);
            });
            player_view.add_controller (context_click);
        }

        internal void show_context_menu (int x, int y) {
            dismiss_context_menu ();

            var menu = player.media_info == null
                ? build_empty_context_menu ()
                : build_video_context_menu ();
            var popover = new Gtk.PopoverMenu.from_model (menu);
            popover.set_has_arrow (false);
            popover.set_parent (player_view);
            Gdk.Rectangle rect = { x, y, 1, 1 };
            popover.set_pointing_to (rect);
            context_popover = popover;
            popover.closed.connect (() => {
                if (context_popover == popover) {
                    context_popover = null;
                }
                popover.unparent ();
            });
            popover.popup ();
            show_controls ();
        }

        internal void dismiss_context_menu () {
            if (context_popover != null) {
                var popover = context_popover;
                context_popover = null;
                popover.popdown ();
            }
        }

        private GLib.Menu build_video_context_menu () {
            var menu = new GLib.Menu ();

            var playback = new GLib.Menu ();
            playback.append (_("Play/Pause"), "win.toggle-playback");
            playback.append (_("Previous"), "win.previous");
            playback.append (_("Next"), "win.next");
            menu.append_section (null, playback);

            var speed = new GLib.Menu ();
            double[] rates = { 0.5, 0.75, 1.0, 1.25, 1.5, 2.0 };
            foreach (var rate in rates) {
                var item = new GLib.MenuItem (UiUtils.format_rate (rate), null);
                item.set_action_and_target_value (
                    "win.rate", new GLib.Variant.double (rate));
                speed.append_item (item);
            }

            var tracks = new GLib.Menu ();
            tracks.append (_("Audio Track…"), "win.audio-menu");
            tracks.append (_("Toggle Subtitles"), "win.toggle-subtitles");
            tracks.append (_("Subtitle Menu…"), "win.subtitle-menu");
            tracks.append_submenu (_("Playback Speed"), speed);
            menu.append_section (null, tracks);

            var view = new GLib.Menu ();
            view.append (_("Media Information"), "win.media-info");
            view.append (_("Fullscreen"), "win.fullscreen");
            menu.append_section (null, view);

            return menu;
        }

        private GLib.Menu build_empty_context_menu () {
            var menu = new GLib.Menu ();

            var open = new GLib.Menu ();
            open.append (_("Open…"), "win.open");
            var recent = new GLib.Menu ();
            if (recents.get_n_items () == 0) {
                recent.append (_("No recent files"), null);
            } else {
                for (uint i = 0; i < recents.get_n_items (); i++) {
                    var info = recents.get_item (i);
                    if (info == null) {
                        continue;
                    }
                    var item = new GLib.MenuItem (info.title, null);
                    item.set_action_and_target_value (
                        "win.open-uri", new GLib.Variant.string (info.uri));
                    recent.append_item (item);
                }
            }
            open.append_submenu (_("Recent Files"), recent);
            menu.append_section (null, open);

            var view = new GLib.Menu ();
            view.append (_("Toggle Playlist"), "win.toggle-playlist");
            view.append (_("Keyboard Shortcuts"), "win.shortcuts");
            view.append (_("About MediaL"), "win.about");
            menu.append_section (null, view);

            return menu;
        }
        private void install_drop_target () {
            var drop_target = new Gtk.DropTarget (
                typeof (Gdk.FileList), Gdk.DragAction.COPY);
            drop_target.enter.connect ((x, y) => {
                video_overlay.add_css_class ("medial-drop-active");
                show_controls ();
                show_osd (_("Drop to play"));
                return Gdk.DragAction.COPY;
            });
            drop_target.leave.connect (() => {
                video_overlay.remove_css_class ("medial-drop-active");
            });
            drop_target.drop.connect ((value, x, y) => {
                video_overlay.remove_css_class ("medial-drop-active");
                var file_list = (Gdk.FileList) value;
                if (file_list == null) {
                    return false;
                }
                return handle_dropped_files (file_list);
            });
            ((Gtk.Widget) this).add_controller (drop_target);
        }

        private bool handle_dropped_files (Gdk.FileList file_list) {
            bool playing = player.state == PlayerState.PLAYING
                || player.state == PlayerState.BUFFERING;
            int accepted = 0;
            int added = 0;
            int rejected = 0;
            var uris = new GLib.SList<string> ();

            foreach (var file in file_list.get_files ()) {
                if (file == null) {
                    continue;
                }
                if (!UiUtils.is_media_file (file)) {
                    rejected++;
                    continue;
                }
                accepted++;
                uris.append (file.get_uri ());
            }

            if (accepted == 0) {
                show_osd (_("Only media files can be played."));
                return false;
            }

            if (accepted == 1) {
                // A single file always opens immediately, even while another
                // item is playing.
                open_uri_internal (uris.nth_data (0), true);
            } else if (playing) {
                // Multiple files dropped during playback are queued.
                foreach (var uri in uris) {
                    if (playlist.append_unique (new MediaInfo (uri))) {
                        added++;
                    }
                }
            } else {
                bool first = true;
                foreach (var uri in uris) {
                    if (first) {
                        open_uri_internal (uri, true);
                        first = false;
                    } else if (playlist.append_unique (new MediaInfo (uri))) {
                        added++;
                    }
                }
            }

            if (added > 0) {
                var message = ngettext (
                    "%d file added to the playlist.",
                    "%d files added to the playlist.",
                    added).printf (added);
                show_osd (message);
            } else if (rejected > 0 && accepted > 0) {
                show_osd (_("Some files were ignored."));
            }

            update_navigation ();
            return true;
        }

        private void apply_initial_state () {
            player.mute = settings.mute;
            player.volume = settings.volume;
            player.rate = settings.rate;
            player.hardware_decoding = settings.hardware_decoding
                ? HardwareDecodingMode.AUTO
                : HardwareDecodingMode.DISABLED;
            player.subtitles_visible = settings.subtitles_visible;

            controls.set_volume (settings.volume, settings.mute);
            controls.set_rate (settings.rate);
            controls.set_state (PlayerState.IDLE, false);
            refresh_tracks ();
            update_navigation ();
            update_header (null);
        }

        private void on_state_changed (PlayerState state) {
            bool has_media = state != PlayerState.IDLE
                && player.media_info != null;
            controls.set_state (state, has_media);
            player_view.set_state (state);

            if (state == PlayerState.IDLE) {
                player_view.show_empty ();
                var info = player.media_info;
                update_header (info);
            } else if (state == PlayerState.ERROR) {
                var error = player.error;
                if (error != null) {
                    player_view.show_error (error);
                } else {
                    player_view.show_error (new PlayerErrorInfo (
                        PlayerErrorCode.INTERNAL, _("Playback failed.")));
                }
            } else {
                var info = player.media_info;
                if (info != null) {
                    player_view.show_media (info);
                    update_header (info);
                }

                if (state == PlayerState.PAUSED
                    || state == PlayerState.PLAYING) {
                    apply_pending_resume ();
                    apply_saved_track_selection ();
                    if (state == PlayerState.PAUSED) {
                        save_current_position ();
                    }
                }

                if (state == PlayerState.ENDED) {
                    show_osd (_("Playback finished"));
                    var info_ended = player.media_info;
                    if (info_ended != null) {
                        positions.remove_position (info_ended.uri);
                    }
                }
            }

            refresh_tracks ();
            update_navigation ();
            update_auto_hide ();
        }

        private void apply_pending_resume () {
            if (pending_resume_us <= 0) {
                return;
            }
            int64 target = pending_resume_us;
            pending_resume_us = -1;
            player.seek (target);
            // TRANSLATORS: %s is a position formatted as MM:SS or H:MM:SS.
            show_osd (_("Resumed at %s").printf (
                MediaInfo.format_duration (target)));
        }

        private void on_error (PlayerErrorInfo error) {
            if (error == null) {
                return;
            }
            if (player.state == PlayerState.ERROR) {
                player_view.show_error (error);
                controls.set_state (PlayerState.ERROR, player.media_info != null);
                reveal_controls ();
                cancel_hide_timer ();
            } else {
                // Recoverable, non-fatal failures (for example an external
                // subtitle that cannot be parsed) must not replace the video.
                show_osd (error.message);
            }
        }

        private void on_end_of_stream () {
            var info = player.media_info;
            if (info != null) {
                positions.remove_position (info.uri);
            }

            if (playlist.has_next) {
                step_playlist (1);
            } else {
                player_view.set_has_next (false);
                show_osd (_("Playback finished"));
                reveal_controls ();
                cancel_hide_timer ();
            }
        }

        private void refresh_tracks () {
            controls.set_tracks (
                player.audio_tracks,
                player.subtitle_tracks,
                player.current_audio_track_id,
                player.current_subtitle_track_id,
                player.subtitles_visible);

            // Saved track preferences can only be applied once the backend
            // has published the streams of the newly opened media.
            if (restore_tracks_pending
                && (player.audio_tracks.get_n_items () > 0
                    || player.subtitle_tracks.get_n_items () > 0)) {
                apply_saved_track_selection ();
            }

            update_navigation ();
        }

        /**
         * Applies the saved track preferences once the backend has discovered
         * the streams of the media that was just opened. Stream ids are the
         * decimal stream indexes used by Settings.audio_track/subtitle_track.
         */
        private void apply_saved_track_selection () {
            if (!restore_tracks_pending) {
                return;
            }
            restore_tracks_pending = false;

            if (settings.audio_track >= 0) {
                player.set_audio_track (settings.audio_track.to_string ());
            }
            if (settings.subtitle_track >= 0) {
                player.set_subtitle_track (settings.subtitle_track.to_string ());
            }
            // Selecting a subtitle track forces it visible, so the visibility
            // preference must be applied last.
            player.subtitles_visible = settings.subtitles_visible;
            controls.set_tracks (
                player.audio_tracks,
                player.subtitle_tracks,
                player.current_audio_track_id,
                player.current_subtitle_track_id,
                player.subtitles_visible);
        }

        private static int track_index_from_id (string? id) {
            if (id == null) {
                return -1;
            }
            int value;
            string unparsed;
            if (int.try_parse (id, out value, out unparsed)
                && unparsed.length == 0) {
                return value;
            }
            return -1;
        }

        private void update_navigation () {
            // The library model owns boundary semantics: no wrapping in the
            // MVP, and both ends disable the corresponding command.
            bool has_previous = playlist.has_previous;
            bool has_next = playlist.has_next;
            controls.set_navigation (has_previous, has_next);
            player_view.set_has_next (has_next);
            if (previous_action != null) {
                previous_action.set_enabled (has_previous);
            }
            if (next_action != null) {
                next_action.set_enabled (has_next);
            }
        }

        private void update_header (MediaInfo? info) {
            if (info == null) {
                title_label.set_text ("MediaL");
                title_label.set_tooltip_text (null);
                title = "MediaL";
                return;
            }

            var title_text = info.title.length > 0 ? info.title : "MediaL";
            title_label.set_text (title_text);
            title_label.set_tooltip_text (UiUtils.display_uri (info.uri));
            title = title_text;
        }

        private bool focus_in_controls () {
            var focus = get_focus ();
            if (focus == null) {
                return false;
            }
            return focus == controls || controls.is_ancestor (focus);
        }

        private void on_focus_changed () {
            if (focus_in_controls ()) {
                reveal_controls ();
                cancel_hide_timer ();
            } else {
                update_auto_hide ();
            }
        }

        private void reveal_controls () {
            if (controls_revealer != null) {
                controls_revealer.set_reveal_child (true);
            }
        }

        private void show_controls () {
            reveal_controls ();
            schedule_auto_hide ();
        }

        private void update_auto_hide () {
            if (initializing || controls == null) {
                return;
            }

            bool keep_visible = player.state != PlayerState.PLAYING
                || controls.has_open_popover ()
                || focus_in_controls ();

            if (keep_visible) {
                reveal_controls ();
                cancel_hide_timer ();
            } else {
                schedule_auto_hide ();
            }
        }

        private void cancel_hide_timer () {
            if (hide_timeout_id != 0) {
                GLib.Source.remove (hide_timeout_id);
                hide_timeout_id = 0;
            }
            if (controls_revealer != null) {
                controls_revealer.set_reveal_child (true);
            }
        }

        private void schedule_auto_hide () {
            if (initializing || player.state != PlayerState.PLAYING) {
                return;
            }
            if (controls.has_open_popover () || focus_in_controls ()) {
                cancel_hide_timer ();
                return;
            }
            if (hide_timeout_id != 0) {
                GLib.Source.remove (hide_timeout_id);
                hide_timeout_id = 0;
            }
            hide_timeout_id = GLib.Timeout.add (2500, () => {
                hide_timeout_id = 0;
                if (player.state != PlayerState.PLAYING
                    || controls.has_open_popover ()
                    || focus_in_controls ()) {
                    return false;
                }
                controls_revealer.set_reveal_child (false);
                return false;
            });
        }

        private void show_osd (string text) {
            if (initializing || osd_label == null || text.length == 0) {
                return;
            }
            osd_label.set_text (text);
            osd_revealer.set_reveal_child (true);

            if (osd_timeout_id != 0) {
                GLib.Source.remove (osd_timeout_id);
                osd_timeout_id = 0;
            }
            osd_timeout_id = GLib.Timeout.add (1600, () => {
                osd_timeout_id = 0;
                osd_revealer.set_reveal_child (false);
                return false;
            });
        }

        private void on_fullscreen_changed () {
            // Do not add/remove the HeaderBar with set_titlebar() here:
            // GTK 4.24 on Wayland warns (and can crash in wl_display_dispatch)
            // when the titlebar changes on an already-realized/fullscreened
            // window. Hiding the titlebar widget itself is safe.
            header.set_visible (!is_fullscreen ());
            controls.set_fullscreen (is_fullscreen ());
            show_controls ();
            update_auto_hide ();
            show_osd (is_fullscreen () ? _("Fullscreen") : _("Exit Fullscreen"));
        }

        private void toggle_fullscreen () {
            if (is_fullscreen ()) {
                unfullscreen ();
            } else {
                fullscreen ();
            }
        }

        private void toggle_playlist () {
            bool visible = !playlist_revealer.get_reveal_child ();
            playlist_revealer.set_reveal_child (visible);
            settings.playlist_visible = visible;
            show_controls ();
        }

        private void toggle_playback () {
            switch (player.state) {
                case PlayerState.PLAYING:
                    player.pause ();
                    show_osd (_("Paused"));
                    break;
                case PlayerState.ENDED:
                    player.seek (0);
                    player.play ();
                    show_osd (_("Playing"));
                    break;
                case PlayerState.IDLE:
                    if (player.media_info != null) {
                        player.play ();
                        show_osd (_("Playing"));
                    } else {
                        choose_file.begin ();
                    }
                    break;
                case PlayerState.ERROR:
                    retry_current_media ();
                    break;
                case PlayerState.PAUSED:
                case PlayerState.BUFFERING:
                case PlayerState.OPENING:
                default:
                    player.play ();
                    show_osd (_("Playing"));
                    break;
            }
            show_controls ();
        }

        private void step_playlist (int delta) {
            // PlaylistModel.next()/previous() do not wrap in the MVP and
            // leave the current item unchanged at a boundary.
            bool moved = delta > 0
                ? playlist.next ()
                : playlist.previous ();
            if (!moved) {
                return;
            }
            int index = playlist.current_index;
            if (index < 0) {
                return;
            }
            var info = playlist.current_item;
            if (info == null) {
                return;
            }
            play_index (index);
        }

        private void play_index (int index) {
            if (index < 0 || index >= (int) playlist.get_n_items ()) {
                return;
            }
            var info = playlist.get_media ((uint) index);
            if (info == null) {
                return;
            }

            playlist.set_current (index);
            playlist_panel.select ((uint) index);
            open_uri_internal (info.uri, true);
        }

        private void open_uri_internal (string uri, bool autoplay) {
            if (uri == null || uri.length == 0) {
                return;
            }

            int existing = playlist.index_of_uri (uri);
            int index;
            if (existing >= 0) {
                index = existing;
                playlist.set_current (existing);
            } else {
                var info = new MediaInfo (uri);
                playlist.append (info);
                index = (int) playlist.get_n_items () - 1;
                playlist.set_current (index);
            }

            var media = playlist.get_media ((uint) index);
            if (media == null) {
                return;
            }

            recents.record (uri);
            pending_resume_us = settings.resume_playback
                ? positions.get_position (uri)
                : -1;

            update_header (media);
            playlist_panel.select ((uint) index);
            player_view.show_media (media);
            restore_tracks_pending = true;
            player.open (uri);
            if (autoplay) {
                player.play ();
            }

            show_controls ();
            update_navigation ();
        }

        private void retry_current_media () {
            var info = player.media_info;
            if (info == null) {
                choose_file.begin ();
                return;
            }
            var uri = info.uri;
            pending_resume_us = player.position_us;
            restore_tracks_pending = true;
            player.open (uri);
            player.play ();
            show_controls ();
        }

        private void use_software_decoding () {
            player.hardware_decoding = HardwareDecodingMode.DISABLED;
            settings.hardware_decoding = false;
            settings.sync ();
            show_osd (_("Retrying with software decoding"));

            var info = player.media_info;
            if (info != null) {
                pending_resume_us = player.position_us;
                restore_tracks_pending = true;
                player.open (info.uri);
                player.play ();
            }
            show_controls ();
        }

        private void seek_relative (int64 delta_us) {
            // In right-to-left layouts the horizontal seek keys follow the
            // visual direction, as required by the UI design.
            if (get_default_direction () == Gtk.TextDirection.RTL) {
                delta_us = -delta_us;
            }
            var target = player.position_us + delta_us;
            if (target < 0) {
                target = 0;
            }
            if (player.duration_us > 0 && target > player.duration_us) {
                target = player.duration_us;
            }
            player.seek (target);
            show_osd (seek_osd_text (target));
            show_controls ();
        }

        private void seek_absolute (int64 target_us) {
            player.seek (target_us);
            show_osd (seek_osd_text (target_us));
            show_controls ();
        }

        private string seek_osd_text (int64 position_us) {
            return _("Seek to %s").printf (
                MediaInfo.format_duration (position_us));
        }

        private void set_volume (double volume) {
            double clamped = volume.clamp (0.0, 1.0);
            player.volume = clamped;
            settings.volume = clamped;
            controls.set_volume (clamped, player.mute);
            show_osd (_("Volume %d%%").printf ((int) (clamped * 100)));
            show_controls ();
        }

        private void toggle_mute () {
            bool muted = !player.mute;
            player.mute = muted;
            settings.mute = muted;
            controls.set_volume (player.volume, muted);
            if (muted) {
                show_osd (_("Muted"));
            } else {
                show_osd (_("Volume %d%%").printf ((int) (player.volume * 100)));
            }
            show_controls ();
        }

        private void set_playback_rate (double rate) {
            if (rate <= 0.0) {
                return;
            }
            player.rate = rate;
            settings.rate = rate;
            controls.set_rate (rate);
            // TRANSLATORS: %s is a playback rate such as "1.5×".
            show_osd (_("Playback speed %s").printf (UiUtils.format_rate (rate)));
            show_controls ();
        }

        private void toggle_subtitles () {
            restore_tracks_pending = false;
            player.subtitles_visible = !player.subtitles_visible;
            settings.subtitles_visible = player.subtitles_visible;
            settings.sync ();
            refresh_tracks ();
            show_osd (player.subtitles_visible
                ? _("Subtitles on")
                : _("Subtitles off"));
            show_controls ();
        }

        private void select_audio_track (string? id) {
            restore_tracks_pending = false;
            player.set_audio_track (id);
            settings.audio_track = track_index_from_id (id);
            settings.sync ();
            refresh_tracks ();
            var label = id == null
                ? _("Automatic")
                : track_label_by_id (player.audio_tracks, id);
            // TRANSLATORS: %s is an audio track name.
            show_osd (_("Audio track: %s").printf (label));
            show_controls ();
        }

        private void select_subtitle_track (string? id) {
            restore_tracks_pending = false;
            player.set_subtitle_track (id);
            if (id != null) {
                settings.subtitle_track = track_index_from_id (id);
            }
            settings.subtitles_visible = player.subtitles_visible;
            settings.sync ();
            refresh_tracks ();
            if (id == null) {
                show_osd (_("Subtitles off"));
            } else {
                // TRANSLATORS: %s is a subtitle track name.
                show_osd (_("Subtitles: %s").printf (
                    track_label_by_id (player.subtitle_tracks, id)));
            }
            show_controls ();
        }

        private string track_label_by_id (GLib.ListModel model, string id) {
            for (uint i = 0; i < model.get_n_items (); i++) {
                var track = model.get_item (i) as TrackInfo;
                if (track != null && track.id == id) {
                    return UiUtils.track_label (track);
                }
            }
            return id;
        }

        private void remove_selected () {
            int position = playlist_panel.selected_position ();
            if (position < 0) {
                position = playlist.current_index;
            }
            if (position >= 0) {
                remove_index (position);
            }
        }

        private void move_selected (int delta) {
            int position = playlist_panel.selected_position ();
            if (position < 0) {
                position = playlist.current_index;
            }
            if (position >= 0) {
                move_index (position, delta);
            }
        }

        private void remove_index (int index) {
            int count = (int) playlist.get_n_items ();
            if (index < 0 || index >= count) {
                return;
            }

            bool was_current = playlist.current_index == index;
            bool was_playing = player.state == PlayerState.PLAYING
                || player.state == PlayerState.BUFFERING;
            bool was_paused = player.state == PlayerState.PAUSED;

            playlist.remove ((uint) index);

            if (playlist.get_n_items () == 0) {
                player.stop ();
                update_header (null);
                show_osd (_("Playlist is empty"));
                update_navigation ();
                return;
            }

            if (was_current) {
                int next = playlist.current_index;
                var info = playlist.get_media ((uint) next);
                if (info != null) {
                    playlist_panel.select ((uint) next);
                    open_uri_internal (info.uri, was_playing);
                    if (was_paused) {
                        // Remain paused after replacing the removed item.
                        player.pause ();
                    }
                }
            }

            update_navigation ();
            show_controls ();
        }

        private void move_index (int index, int delta) {
            int count = (int) playlist.get_n_items ();
            int target = index + delta;
            if (index < 0 || index >= count || target < 0 || target >= count) {
                return;
            }
            if (playlist.move ((uint) index, (uint) target)) {
                playlist_panel.select ((uint) target);
                update_navigation ();
            }
        }

        private void show_in_folder (int index) {
            var info = playlist.get_media ((uint) index);
            if (info == null) {
                return;
            }
            var file = GLib.File.new_for_uri (info.uri);
            var parent = file.get_parent ();
            if (parent == null) {
                show_osd (_("Could not open the containing folder."));
                return;
            }
            try {
                GLib.AppInfo.launch_default_for_uri (parent.get_uri (), null);
            } catch (GLib.Error e) {
                show_osd (_("Could not open the containing folder."));
            }
        }

        private void copy_path (int index) {
            var info = playlist.get_media ((uint) index);
            if (info == null) {
                return;
            }
            get_clipboard ().set_text (UiUtils.display_uri (info.uri));
            show_osd (_("Path copied."));
        }

        private void maybe_save_position (int64 position_us) {
            if (initializing || !settings.resume_playback) {
                return;
            }
            if (player.state != PlayerState.PLAYING || position_us <= 0) {
                return;
            }
            var info = player.media_info;
            if (info == null) {
                return;
            }

            int64 now = GLib.get_monotonic_time () / 1000000;
            if (now - last_position_save_time < 5) {
                return;
            }
            last_position_save_time = now;
            positions.set_position (info.uri, position_us);
        }

        private void save_current_position () {
            if (!settings.resume_playback) {
                return;
            }
            var info = player.media_info;
            if (info == null || player.position_us <= 0) {
                return;
            }
            positions.set_position (info.uri, player.position_us);
        }

        private GLib.File? initial_folder () {
            var last = settings.last_folder;
            if (last.length > 0) {
                var folder = GLib.File.new_for_path (last);
                if (folder.query_exists ()) {
                    return folder;
                }
            }
            var home = GLib.File.new_for_path (GLib.Environment.get_home_dir ());
            if (home.query_exists ()) {
                return home;
            }
            return null;
        }

        private void remember_folder (GLib.File file) {
            var parent = file.get_parent ();
            var path = parent != null ? parent.get_path () : null;
            if (path != null && path.length > 0) {
                settings.last_folder = path;
                settings.sync ();
            }
        }

        private async void choose_file () {
            var dialog = new Gtk.FileDialog ();
            dialog.set_title (_("Open Media"));
            dialog.set_accept_label (_("Open"));

            var filter = new Gtk.FileFilter ();
            filter.set_filter_name (_("Media files"));
            foreach (var suffix in UiUtils.media_suffixes ()) {
                filter.add_suffix (suffix);
            }
            dialog.set_default_filter (filter);

            var folder = initial_folder ();
            if (folder != null) {
                dialog.set_initial_folder (folder);
            }

            try {
                var file = yield dialog.open (this, null);
                if (file != null) {
                    remember_folder (file);
                    open_uri_internal (file.get_uri (), true);
                }
            } catch (GLib.Error e) {
                // Cancelled dialogs and unavailable portals are not user
                // errors; real open failures are reported by the backend.
            }
        }

        private async void choose_subtitle_file () {
            if (player.media_info == null) {
                show_osd (_("Open a media file before loading subtitles."));
                return;
            }

            var dialog = new Gtk.FileDialog ();
            dialog.set_title (_("Load Subtitle"));
            dialog.set_accept_label (_("Open"));

            var filter = new Gtk.FileFilter ();
            filter.set_filter_name (_("Subtitle files"));
            foreach (var suffix in UiUtils.subtitle_suffixes ()) {
                filter.add_suffix (suffix);
            }
            dialog.set_default_filter (filter);

            var folder = initial_folder ();
            if (folder != null) {
                dialog.set_initial_folder (folder);
            }

            try {
                var file = yield dialog.open (this, null);
                if (file != null) {
                    remember_folder (file);
                    player.load_subtitle (file.get_uri ());
                    show_osd (_("Subtitle loaded"));
                }
            } catch (GLib.Error e) {
                // Cancelled by the user.
            }
        }

        private void open_media_info () {
            var window = new MediaInfoWindow (this, player.media_info);
            window.present ();
        }

        private void open_settings () {
            var window = new SettingsWindow (this, settings, player);
            window.shortcuts_requested.connect (open_shortcuts);
            window.present ();
        }

        private void open_shortcuts () {
            var window = new ShortcutsWindow (this);
            window.present ();
        }

        private void open_about () {
            var dialog = new Gtk.AboutDialog ();
            dialog.set_transient_for (this);
            dialog.set_modal (true);
            dialog.set_program_name ("MediaL");
            dialog.set_version (Config.VERSION);
            dialog.set_comments (
                _("A lightweight, efficient multimedia player for GTK4."));
            dialog.set_license_type (Gtk.License.GPL_3_0);
            dialog.set_website ("https://github.com/medial/MediaL");
            dialog.set_website_label (_("Project Website"));
            dialog.set_logo_icon_name (Config.APP_ID);
            dialog.present ();
        }

        private string build_diagnostics () {
            var text = new GLib.StringBuilder ();

            text.append_printf ("MediaL %s\n", Config.VERSION);
            text.append_printf ("GTK %u.%u.%u\n",
                Gtk.get_major_version (),
                Gtk.get_minor_version (),
                Gtk.get_micro_version ());

            var session = GLib.Environment.get_variable ("XDG_SESSION_TYPE");
            // TRANSLATORS: diagnostics label; keep the %s placeholder and newline.
            text.append_printf (_("Session: %s\n"), session ?? _("Unknown"));
            text.append_printf (_("Application state: %s\n"),
                player_state_name (player.state));
            text.append_printf (_("Hardware preference: %s\n"),
                hardware_decoding_mode_name (player.hardware_decoding));

            var probe = player.probe_video_sink ();
            text.append_printf ("GStreamer: %s\n", probe.gstreamer_version);
            text.append_printf ("gtk4paintablesink: %s\n",
                probe.gtk4_paintable_sink ? _("Yes") : _("No"));
            text.append_printf ("playbin3: %s\n",
                probe.playbin3 ? _("Yes") : _("No"));
            text.append_printf ("VA-API: %s\n",
                probe.vaapi_decoder ? _("Yes") : _("No"));
            text.append_printf ("NVDEC: %s\n",
                probe.nvdec_decoder ? _("Yes") : _("No"));
            text.append_printf ("V4L2: %s\n",
                probe.v4l2_decoder ? _("Yes") : _("No"));

            var info = player.media_info;
            if (info != null) {
                text.append_printf ("URI: %s\n", info.uri);
                // TRANSLATORS: diagnostics label; keep the %s placeholder and newline.
                text.append_printf (_("Duration: %s\n"),
                    MediaInfo.format_duration (info.duration_us));
                text.append_printf (_("Container: %s\n"), info.container);
                text.append_printf (_("Video: %s %s\n"),
                    info.video_codec, info.resolution_text ());
                text.append_printf (_("Audio: %s\n"), info.audio_codec);
                text.append_printf (_("Decoder: %s (%s)\n"),
                    info.decoder_name,
                    info.hardware_decoded
                        ? _("hardware decoding")
                        : _("software decoding"));
            }

            var error = player.error;
            if (error != null) {
                text.append_printf (_("Error: %s\n"), error.code_name ());
                text.append_printf (_("Message: %s\n"), error.message);
                if (error.details != null) {
                    text.append_printf (_("Details: %s\n"), error.details);
                }
            }

            return text.str;
        }

        private void copy_diagnostics () {
            get_clipboard ().set_text (build_diagnostics ());
            show_osd (_("Diagnostics copied."));
        }

        private void save_window_state () {
            if (is_fullscreen ()) {
                return;
            }

            settings.window_maximized = is_maximized ();
            if (!is_maximized ()) {
                settings.window_width = get_width ();
                settings.window_height = get_height ();
            }
            settings.sync ();
        }

        private void check_runtime_capabilities () {
            var probe = player.probe_video_sink ();
            if (!probe.video_output_available) {
                var message = _("Video output is unavailable: %s");
                capability_label.set_text (message.printf (probe.message));
                capability_revealer.set_reveal_child (true);
            } else {
                capability_revealer.set_reveal_child (false);
            }
        }
    }
}

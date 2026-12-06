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

            .medial-playlist-overlay {
                background-color: @theme_bg_color;
                border-left: 1px solid alpha(@theme_fg_color, 0.18);
                box-shadow: -8px 0 18px alpha(#000000, 0.35);
            }

            .medial-scrim {
                background-color: alpha(#000000, 0.36);
            }

            .medial-content.medial-paned-overlay > separator {
                opacity: 0;
                min-width: 0;
                min-height: 0;
            }
        """;

        private Settings settings;
        private PlayerController player;
        private PlaylistModel playlist;
        private Recents recents;

        private Gtk.HeaderBar header;
        private Gtk.Label title_label;
        private Gtk.MenuButton header_menu_button;
        private Gtk.ToggleButton header_playlist_button;
        private PlayerView player_view;
        private Controls controls;
        private PlaylistPanel playlist_panel;
        private Gtk.Overlay video_overlay;
        private Gtk.Overlay root_overlay;
        private Gtk.Box layout_root;
        private Gtk.Paned content;
        private Gtk.Box controls_overlay_host;
        private Gtk.Box below_controls_host;
        private Gtk.Box playlist_wrap;
        private Gtk.Box scrim;
        private Gtk.Revealer playlist_revealer;
        private Gtk.Revealer controls_revealer;
        private Gtk.Revealer osd_revealer;
        private Gtk.Label osd_label;
        private Gtk.Revealer capability_revealer;
        private Gtk.Label capability_label;

        private LayoutLevel controls_level = LayoutLevel.EXPANDED;
        private bool playlist_docked = true;
        private bool playlist_mode_initialized = false;
        private bool controls_below = false;
        private bool controls_below_initialized = false;
        private bool syncing_playlist_button = false;
        private bool layout_update_queued = false;
        private bool insets_update_queued = false;
        private int last_alloc_width = -1;
        private int last_alloc_height = -1;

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
        private uint frame_tick_id = 0;
        private int64 video_frame_trace_until = 0;
        private Gdk.Paintable? traced_paintable = null;
        private int64 wheel_seek_base_us = -1;
        private int64 wheel_seek_accum_us = 0;
        private uint wheel_seek_timeout_id = 0;
        private int64 last_motion_show_us = 0;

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
            if (UiUtils.tracing () && paintable != null
                && paintable != traced_paintable) {
                traced_paintable = paintable;
                paintable.invalidate_contents.connect (() => {
                    if (UiUtils.now_us () <= video_frame_trace_until) {
                        UiUtils.trace ("video_frame");
                    }
                });
            }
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

            header_menu_button = new Gtk.MenuButton ();
            header_menu_button.set_icon_name ("open-menu-symbolic");
            header_menu_button.set_tooltip_text (_("Main Menu"));
            header_menu_button.update_property (
                Gtk.AccessibleProperty.LABEL, _("Main Menu"), -1);
            header_menu_button.set_menu_model (build_main_menu ());
            header.pack_end (header_menu_button);

            header_playlist_button = new Gtk.ToggleButton ();
            header_playlist_button.set_child (
                new Gtk.Image.from_icon_name ("view-list-symbolic"));
            header_playlist_button.set_tooltip_text (_("Playlist"));
            header_playlist_button.update_property (
                Gtk.AccessibleProperty.LABEL, _("Playlist"), -1);
            header_playlist_button.toggled.connect (() => {
                if (syncing_playlist_button) {
                    return;
                }
                toggle_playlist ();
            });
            header.pack_end (header_playlist_button);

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

            controls_overlay_host = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            controls_overlay_host.set_valign (Gtk.Align.END);
            controls_overlay_host.set_halign (Gtk.Align.FILL);
            video_overlay.add_overlay (controls_overlay_host);

            controls_revealer = new Gtk.Revealer ();
            controls_revealer.set_transition_type (Gtk.RevealerTransitionType.SLIDE_UP);
            controls_revealer.set_transition_duration (160);
            controls_revealer.set_valign (Gtk.Align.END);
            controls_revealer.set_halign (Gtk.Align.FILL);
            controls_revealer.set_child (controls);
            controls_revealer.set_reveal_child (true);
            controls_overlay_host.append (controls_revealer);

            osd_label = new Gtk.Label ("");
            osd_label.add_css_class ("medial-osd");
            osd_label.set_halign (Gtk.Align.CENTER);
            osd_label.set_valign (Gtk.Align.END);
            osd_label.set_wrap (true);
            osd_label.set_justify (Gtk.Justification.CENTER);

            osd_revealer = new Gtk.Revealer ();
            osd_revealer.set_transition_type (Gtk.RevealerTransitionType.CROSSFADE);
            osd_revealer.set_transition_duration (140);
            osd_revealer.set_halign (Gtk.Align.CENTER);
            osd_revealer.set_valign (Gtk.Align.END);
            osd_revealer.set_margin_bottom (24);
            osd_revealer.set_child (osd_label);
            osd_revealer.set_reveal_child (false);
            video_overlay.add_overlay (osd_revealer);

            scrim = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            scrim.add_css_class ("medial-scrim");
            scrim.set_halign (Gtk.Align.FILL);
            scrim.set_valign (Gtk.Align.FILL);
            scrim.set_hexpand (true);
            scrim.set_vexpand (true);
            scrim.set_visible (false);
            var scrim_click = new Gtk.GestureClick ();
            scrim_click.pressed.connect (() => close_playlist_overlay ());
            scrim.add_controller (scrim_click);

            playlist_revealer = new Gtk.Revealer ();
            playlist_revealer.set_transition_type (Gtk.RevealerTransitionType.SLIDE_LEFT);
            playlist_revealer.set_transition_duration (180);

            playlist_wrap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            playlist_wrap.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
            playlist_wrap.append (playlist_panel);
            playlist_revealer.set_child (playlist_wrap);
            playlist_revealer.set_reveal_child (settings.playlist_visible);

            content = new Gtk.Paned (Gtk.Orientation.HORIZONTAL);
            content.set_start_child (video_overlay);
            content.set_end_child (null);
            content.set_resize_start_child (true);
            content.set_resize_end_child (false);
            content.set_shrink_start_child (false);
            content.set_shrink_end_child (true);
            content.add_css_class ("medial-content");
            content.add_css_class ("medial-paned-overlay");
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

            below_controls_host = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            below_controls_host.set_visible (false);

            layout_root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            layout_root.append (capability_revealer);
            layout_root.append (content);
            layout_root.append (below_controls_host);

            root_overlay = new Gtk.Overlay ();
            root_overlay.set_child (layout_root);
            root_overlay.add_overlay (scrim);
            set_child (root_overlay);

            set_playlist_docked (true);
            update_playlist_button_state ();

            controls_revealer.notify["child-revealed"].connect (queue_insets_update);

            controls.set_volume (settings.volume, settings.mute);
            controls.set_rate (settings.rate);
            controls.set_position (0, -1);
            controls.set_state (PlayerState.IDLE, false);
            controls.set_screenshot_available (false);
            player_view.set_compact (false);
            player_view.set_bottom_inset (24);
            queue_layout_update ();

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
                video_frame_trace_until = UiUtils.now_us () + 3000000;
                UiUtils.trace ("seek_player us=%s".printf (
                    position_us.to_string ()));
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
                clear_subtitle ();
            });
            controls.menu_active_changed.connect (() => {
                if (controls.has_open_popover ()) {
                    reveal_controls ();
                    cancel_hide_timer ();
                } else {
                    update_auto_hide ();
                }
            });

            // The seek slider reports the beginning and end of a pointer
            // interaction so the window can keep the control bar visible and
            // collect frame timings during real-device latency measurements.
            controls.interaction_started.connect (() => {
                cancel_hide_timer ();
                start_frame_trace ();
            });
            controls.interaction_finished.connect (() => {
                stop_frame_trace ();
                show_controls ();
            });
        }

        private void start_frame_trace () {
            if (!UiUtils.tracing () || frame_tick_id != 0 || video_overlay == null) {
                return;
            }
            frame_tick_id = video_overlay.add_tick_callback ((widget, clock) => {
                UiUtils.trace ("frame");
                return true;
            });
        }

        private void stop_frame_trace () {
            if (frame_tick_id == 0 || video_overlay == null) {
                return;
            }
            video_overlay.remove_tick_callback (frame_tick_id);
            frame_tick_id = 0;
        }

        private void connect_playlist_panel () {
            playlist_panel.play_requested.connect ((position) => {
                play_index ((int) position);
                maybe_close_playlist_after_activation ();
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
            playlist_panel.close_requested.connect (close_playlist_overlay);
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

            player_view.play_pause_requested.connect (() => {
                toggle_playback ();
            });
            player_view.fullscreen_requested.connect (() => {
                if (player.media_info != null) {
                    toggle_fullscreen ();
                }
            });
            player_view.mute_requested.connect (toggle_mute);
            player_view.context_menu_requested.connect ((x, y) => {
                show_context_menu ((int) x, (int) y);
            });
            player_view.scroll_requested.connect (on_video_scroll);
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
                    int position = playlist.index_of_uri (info.uri);
                    if (position >= 0) {
                        playlist.update_media ((uint) position, info);
                    }
                    controls.set_screenshot_available (
                        info.video_codec.length > 0);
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
                cancel_wheel_seek ();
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
            action.activate.connect (take_screenshot);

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

            var audio_track_action = new GLib.SimpleAction (
                "audio-track", new GLib.VariantType ("s"));
            audio_track_action.activate.connect ((parameter) => {
                var id = parameter.get_string ();
                select_audio_track (id.length > 0 ? id : null);
            });
            add_action (audio_track_action);

            var subtitle_track_action = new GLib.SimpleAction (
                "subtitle-track", new GLib.VariantType ("s"));
            subtitle_track_action.activate.connect ((parameter) => {
                var id = parameter.get_string ();
                select_subtitle_track (id.length > 0 ? id : null);
            });
            add_action (subtitle_track_action);

            action = make_action ("load-subtitle", null);
            action.activate.connect (() => {
                choose_subtitle_file.begin ();
            });

            action = make_action ("clear-subtitle", null);
            action.activate.connect (clear_subtitle);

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
            motion.enter.connect ((x, y) => {
                last_motion_show_us = UiUtils.now_us ();
                show_controls ();
            });
            motion.motion.connect ((x, y) => {
                // Resetting the auto-hide timer for every pointer event is
                // wasteful (110+ events/s on a high-polling mouse). Showing
                // and resetting at most every 150 ms keeps the bar visible
                // while removing the timer churn from the motion path.
                int64 now = UiUtils.now_us ();
                if (!controls_revealer.get_reveal_child ()
                    || now - last_motion_show_us >= 150000) {
                    last_motion_show_us = now;
                    show_controls ();
                }
            });
            video_overlay.add_controller (motion);

            // Trace-only pointer positions in window coordinates. The
            // benchmark aims the synthetic pointer with these values instead
            // of guessing where the compositor placed the window.
            if (UiUtils.tracing ()) {
                var trace_motion = new Gtk.EventControllerMotion ();
                trace_motion.enter.connect ((x, y) => {
                    UiUtils.trace ("motion x=%d y=%d".printf ((int) x, (int) y));
                });
                trace_motion.motion.connect ((x, y) => {
                    UiUtils.trace ("motion x=%d y=%d".printf ((int) x, (int) y));
                });
                ((Gtk.Widget) this).add_controller (trace_motion);

                var trace_buttons = new Gtk.EventControllerLegacy ();
                trace_buttons.event.connect ((event) => {
                    var type = event.get_event_type ();
                    if (type == Gdk.EventType.BUTTON_PRESS
                        || type == Gdk.EventType.BUTTON_RELEASE) {
                        var button = event as Gdk.ButtonEvent;
                        if (button != null) {
                            double bx, by;
                            button.get_position (out bx, out by);
                            UiUtils.trace ("button type=%d button=%u x=%d y=%d".printf (
                                (int) type, button.get_button (),
                                (int) bx, (int) by));
                        }
                    }
                    return false;
                });
                ((Gtk.Widget) this).add_controller (trace_buttons);
            }

            var escape = new Gtk.EventControllerKey ();
            // Focused header buttons and playlist rows can consume Escape
            // before it reaches a bubble-phase handler. Handle it in the
            // capture phase so Esc always closes the overlay and leaves
            // fullscreen, while letting open popovers close themselves.
            escape.set_propagation_phase (Gtk.PropagationPhase.CAPTURE);
            escape.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval != Gdk.Key.Escape) {
                    return false;
                }
                if (GLib.Environment.get_variable ("MEDIAL_DEBUG_LAYOUT") != null) {
                    stderr.printf ("escape: docked=%s revealed=%s fullscreen=%s\n",
                        playlist_docked ? "yes" : "no",
                        playlist_revealer != null
                            && playlist_revealer.get_reveal_child ()
                            ? "yes" : "no",
                        is_fullscreen () ? "yes" : "no");
                }
                bool popup_open = controls.has_open_popover ()
                    || context_popover != null
                    || (header_menu_button != null
                        && header_menu_button.get_active ());
                if (popup_open) {
                    return false;
                }
                if (!playlist_docked
                    && playlist_revealer != null
                    && playlist_revealer.get_reveal_child ()) {
                    set_playlist_visible (false);
                    return true;
                }
                if (is_fullscreen ()) {
                    unfullscreen ();
                    return true;
                }
                return false;
            });
            ((Gtk.Widget) this).add_controller (escape);

            var menu_key = new Gtk.EventControllerKey ();
            menu_key.key_pressed.connect ((keyval, keycode, state) => {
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
            ((Gtk.Widget) this).add_controller (menu_key);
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

        private void append_track_items (GLib.Menu menu,
                                         GLib.ListModel model,
                                         string action_name) {
            for (uint i = 0; i < model.get_n_items (); i++) {
                var track = model.get_item (i) as TrackInfo;
                if (track == null) {
                    continue;
                }
                var item = new GLib.MenuItem (
                    UiUtils.track_label (track), null);
                item.set_action_and_target_value (
                    action_name, new GLib.Variant.string (track.id));
                menu.append_item (item);
            }
        }

        /**
         * Video context menu. Everything is action-based so the same
         * operations stay reachable from the keyboard, the control bar and
         * the shortcuts window. The Play/Pause label follows the current
         * state and the track submenus are rebuilt for every opening because
         * available streams change with the media.
         */
        private GLib.Menu build_video_context_menu () {
            var menu = new GLib.Menu ();

            var playback = new GLib.Menu ();
            playback.append (
                player.state == PlayerState.PLAYING ? _("Pause") : _("Play"),
                "win.toggle-playback");
            playback.append (_("Previous"), "win.previous");
            playback.append (_("Next"), "win.next");
            playback.append (_("Stop"), "win.stop");
            menu.append_section (null, playback);

            var seek = new GLib.Menu ();
            seek.append (_("Back 5 Seconds"), "win.seek-back-5");
            seek.append (_("Forward 5 Seconds"), "win.seek-forward-5");
            seek.append (_("Go to Start"), "win.seek-start");
            seek.append (_("Go to End"), "win.seek-end");
            menu.append_section (null, seek);

            var tracks = new GLib.Menu ();
            var audio = new GLib.Menu ();
            var automatic = new GLib.MenuItem (_("Automatic"), null);
            automatic.set_action_and_target_value (
                "win.audio-track", new GLib.Variant.string (""));
            audio.append_item (automatic);
            append_track_items (audio, player.audio_tracks, "win.audio-track");
            if (player.audio_tracks.get_n_items () == 0) {
                audio.append (_("No audio tracks were found."), null);
            }
            tracks.append_submenu (_("Audio Track"), audio);

            var subtitles = new GLib.Menu ();
            var off = new GLib.MenuItem (_("Off"), null);
            off.set_action_and_target_value (
                "win.subtitle-track", new GLib.Variant.string (""));
            subtitles.append_item (off);
            append_track_items (
                subtitles, player.subtitle_tracks, "win.subtitle-track");
            if (player.subtitle_tracks.get_n_items () == 0) {
                subtitles.append (_("No subtitle tracks were found."), null);
            }
            subtitles.append (_("Load Subtitle…"), "win.load-subtitle");
            subtitles.append (_("Clear Subtitle"), "win.clear-subtitle");
            subtitles.append (_("Toggle Subtitles"), "win.toggle-subtitles");
            tracks.append_submenu (_("Subtitles"), subtitles);
            menu.append_section (null, tracks);

            var speed = new GLib.Menu ();
            double[] rates = { 0.5, 0.75, 1.0, 1.25, 1.5, 2.0 };
            foreach (var rate in rates) {
                var item = new GLib.MenuItem (UiUtils.format_rate (rate), null);
                item.set_action_and_target_value (
                    "win.rate", new GLib.Variant.double (rate));
                speed.append_item (item);
            }

            var view = new GLib.Menu ();
            view.append (_("Toggle Playlist"), "win.toggle-playlist");
            view.append (_("Fullscreen"), "win.fullscreen");
            if (player.media_info != null
                && player.media_info.video_codec.length > 0) {
                view.append (_("Take Screenshot"), "win.screenshot");
            }
            view.append (_("Media Information"), "win.media-info");
            view.append_submenu (_("Playback Speed"), speed);
            menu.append_section (null, view);

            var application = new GLib.Menu ();
            application.append (_("Settings"), "win.settings");
            application.append (_("Keyboard Shortcuts"), "win.shortcuts");
            menu.append_section (null, application);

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
            var subtitle_uris = new GLib.SList<string> ();

            foreach (var file in file_list.get_files ()) {
                if (file == null) {
                    continue;
                }
                if (UiUtils.is_media_file (file)) {
                    accepted++;
                    uris.append (file.get_uri ());
                } else if (UiUtils.is_subtitle_file (file)) {
                    subtitle_uris.append (file.get_uri ());
                } else {
                    rejected++;
                }
            }

            if (accepted == 0) {
                // Dropping a subtitle onto the video loads it for the
                // current media; this is the mouse equivalent of
                // "Load Subtitle…" and needs no second dialog.
                if (subtitle_uris.length () > 0 && player.media_info != null) {
                    if (subtitle_uris.length () > 1) {
                        show_osd (_("Drop one subtitle file at a time."));
                        return false;
                    }
                    player.load_subtitle (subtitle_uris.nth_data (0));
                    show_osd (_("Subtitle loaded"));
                    return true;
                }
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
            if (state == PlayerState.IDLE || state == PlayerState.ERROR
                || state == PlayerState.ENDED) {
                cancel_wheel_seek ();
            }
            bool has_media = state != PlayerState.IDLE
                && player.media_info != null;
            controls.set_state (state, has_media);
            controls.set_screenshot_available (has_media
                && player.media_info != null
                && player.media_info.video_codec.length > 0);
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
                    // The central EOS card already announces completion; a
                    // second "Playback finished" OSD would duplicate it.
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

        private static void detach_from_parent (Gtk.Widget widget) {
            var parent = widget.get_parent ();
            if (parent == null) {
                return;
            }
            var box = parent as Gtk.Box;
            if (box != null) {
                box.remove (widget);
                return;
            }
            var overlay = parent as Gtk.Overlay;
            if (overlay != null) {
                overlay.remove_overlay (widget);
                return;
            }
            var paned = parent as Gtk.Paned;
            if (paned != null) {
                if (paned.get_start_child () == widget) {
                    paned.set_start_child (null);
                } else if (paned.get_end_child () == widget) {
                    paned.set_end_child (null);
                }
            }
        }

        private void queue_layout_update () {
            if (layout_update_queued || controls == null) {
                return;
            }
            layout_update_queued = true;
            GLib.Idle.add (() => {
                layout_update_queued = false;
                update_responsive_layout ();
                return false;
            });
        }

        private void queue_insets_update () {
            if (insets_update_queued || controls == null) {
                return;
            }
            insets_update_queued = true;
            GLib.Idle.add (() => {
                insets_update_queued = false;
                update_controls_insets ();
                return false;
            });
        }

        private void update_responsive_layout () {
            if (controls == null || video_overlay == null || header == null) {
                return;
            }
            UiUtils.trace ("layout_update");

            double text_scale = UiUtils.text_scale ();

            int window_width = get_width ();
            if (window_width <= 0) {
                window_width = int.max (320, settings.window_width);
            }
            int window_height = get_height ();
            if (window_height <= 0) {
                window_height = int.max (240, settings.window_height);
            }

            int root_effective = UiUtils.effective_width (window_width, text_scale);
            bool docked = !is_fullscreen () && root_effective >= 1000;
            set_playlist_docked (docked);
            update_docked_pane_position ();

            int video_width = window_width
                - (docked && playlist_revealer.get_reveal_child () ? 320 : 0);
            if (video_width <= 0) {
                video_width = window_width;
            }

            var level = UiUtils.layout_level_for_width (video_width, text_scale);
            controls.set_level (level);
            while (level != LayoutLevel.COMPACT
                && controls.minimum_width () > video_width) {
                level = level == LayoutLevel.EXPANDED
                    ? LayoutLevel.MEDIUM
                    : LayoutLevel.COMPACT;
                controls.set_level (level);
            }
            controls_level = level;
            if (GLib.Environment.get_variable ("MEDIAL_DEBUG_LAYOUT") != null) {
                int pmin, pnat, wmin, wnat, cmin, cnat, vmin, vnat, dummy;
                playlist_panel.measure (Gtk.Orientation.HORIZONTAL, -1,
                    out pmin, out pnat, out dummy, out dummy);
                playlist_wrap.measure (Gtk.Orientation.HORIZONTAL, -1,
                    out wmin, out wnat, out dummy, out dummy);
                content.measure (Gtk.Orientation.HORIZONTAL, -1,
                    out cmin, out cnat, out dummy, out dummy);
                video_overlay.measure (Gtk.Orientation.HORIZONTAL, -1,
                    out vmin, out vnat, out dummy, out dummy);
                stderr.printf (
                    "layout: window=%dx%d video=%d scale=%.2f effective=%d level=%d min=%d seek=%d docked=%s playlist=%s overlay_w=%d pmin=%d wmin=%d cmin=%d vmin=%d\n",
                    window_width, window_height, video_width, text_scale,
                    UiUtils.effective_width (video_width, text_scale),
                    (int) level, controls.minimum_width (),
                    controls.seek_width (),
                    docked ? "yes" : "no",
                    playlist_revealer.get_reveal_child () ? "yes" : "no",
                    video_overlay.get_width (),
                    pmin, wmin, cmin, vmin);
            }
            controls.set_available_width (video_width);
            controls.set_available_height (window_height);
            controls.trace_seek_geometry (this);

            if (layout_root != null) {
                layout_root.remove_css_class ("medial-compact");
                layout_root.remove_css_class ("medial-medium");
                layout_root.remove_css_class ("medial-expanded");
                if (level == LayoutLevel.COMPACT) {
                    layout_root.add_css_class ("medial-compact");
                } else if (level == LayoutLevel.MEDIUM) {
                    layout_root.add_css_class ("medial-medium");
                } else {
                    layout_root.add_css_class ("medial-expanded");
                }
            }

            update_playlist_overlay_width ();

            int header_height = header.get_visible () ? header.get_height () : 0;
            if (header_height <= 0) {
                header_height = header.get_visible () ? 46 : 0;
            }
            int capability_height = capability_revealer != null
                && capability_revealer.get_reveal_child ()
                ? capability_revealer.get_height ()
                : 0;
            int content_height = window_height - header_height - capability_height;

            bool below = !is_fullscreen ()
                && level == LayoutLevel.COMPACT
                && content_height < 420;
            set_controls_below (below);

            player_view.set_compact (level == LayoutLevel.COMPACT);
            player_view.set_tight_height (below || content_height < 320);
            player_view.set_very_tight (below && content_height < 260);
            queue_insets_update ();
        }

        private void update_playlist_overlay_width () {
            if (playlist_revealer == null || playlist_docked) {
                return;
            }
            int width = get_width ();
            if (width <= 0) {
                width = settings.window_width;
            }
            if (width <= 0) {
                return;
            }
            int target;
            if (controls_level == LayoutLevel.COMPACT) {
                // A full-width sheet must not request the current window
                // width: doing so feeds the allocation back into the minimum
                // size and prevents the window from shrinking (for example
                // 1280 -> 480 with the playlist open stops at ~511 px).
                playlist_revealer.set_halign (Gtk.Align.FILL);
                playlist_wrap.set_size_request (-1, -1);
                return;
            } else {
                target = int.min (320, int.max (240, width - 48));
            }
            playlist_revealer.set_halign (Gtk.Align.END);
            playlist_wrap.set_size_request (target, -1);
        }

        private void set_playlist_docked (bool docked) {
            if (playlist_revealer == null) {
                return;
            }
            if (playlist_mode_initialized && playlist_docked == docked) {
                return;
            }
            detach_from_parent (playlist_revealer);
            playlist_docked = docked;
            playlist_mode_initialized = true;

            if (docked) {
                playlist_revealer.set_halign (Gtk.Align.FILL);
                playlist_revealer.set_valign (Gtk.Align.FILL);
                playlist_revealer.set_size_request (-1, -1);
                playlist_wrap.set_size_request (320, -1);
                content.remove_css_class ("medial-paned-overlay");
                content.set_end_child (playlist_revealer);
                update_docked_pane_position ();
                playlist_panel.set_overlay_mode (false);
                if (scrim != null) {
                    scrim.set_visible (false);
                }
            } else {
                playlist_revealer.set_halign (Gtk.Align.END);
                playlist_revealer.set_valign (Gtk.Align.FILL);
                playlist_revealer.set_size_request (-1, -1);
                content.set_end_child (null);
                content.add_css_class ("medial-paned-overlay");
                playlist_panel.set_overlay_mode (true);
                root_overlay.add_overlay (playlist_revealer);
                if (scrim != null) {
                    scrim.set_visible (playlist_revealer.get_reveal_child ());
                }
                update_playlist_overlay_width ();
            }
        }

        /**
         * Gtk.Paned with shrink_end_child=true keeps the 320 px playlist from
         * contributing to the window minimum. The position is only reserved
         * while the playlist is actually visible; otherwise the video takes
         * the whole width.
         */
        private void update_docked_pane_position () {
            if (content == null || !playlist_docked) {
                return;
            }
            int width = get_width ();
            if (width <= 0) {
                width = settings.window_width;
            }
            if (width <= 0) {
                return;
            }
            if (playlist_revealer != null
                && playlist_revealer.get_reveal_child ()) {
                content.set_position (int.max (1, width - 320));
            } else {
                content.set_position (width);
            }
        }

        private void set_controls_below (bool below) {
            if (controls_revealer == null) {
                return;
            }
            if (controls_below_initialized && controls_below == below) {
                return;
            }
            detach_from_parent (controls_revealer);
            controls_below = below;
            controls_below_initialized = true;

            if (below) {
                controls_revealer.set_halign (Gtk.Align.FILL);
                controls_revealer.set_valign (Gtk.Align.FILL);
                below_controls_host.append (controls_revealer);
                below_controls_host.set_visible (true);
            } else {
                controls_revealer.set_halign (Gtk.Align.FILL);
                controls_revealer.set_valign (Gtk.Align.END);
                controls_overlay_host.append (controls_revealer);
                below_controls_host.set_visible (false);
            }
            queue_insets_update ();
        }

        private void update_controls_insets () {
            if (controls == null || player_view == null
                || controls_revealer == null || osd_revealer == null) {
                return;
            }

            bool overlay = !controls_below;
            bool visible = controls_revealer.get_reveal_child ();
            int control_height = 0;
            if (overlay && visible) {
                control_height = controls.get_height ();
                if (control_height <= 0) {
                    control_height = controls.preferred_height ();
                }
            }

            if (overlay && visible) {
                player_view.set_bottom_inset (control_height + 12);
            } else if (overlay) {
                player_view.set_bottom_inset (12);
            } else {
                player_view.set_bottom_inset (0);
            }

            int osd_offset = overlay && visible && control_height > 0
                ? control_height + 12
                : 24;
            osd_revealer.set_margin_bottom (osd_offset);
        }

        private void update_playlist_button_state () {
            if (header_playlist_button == null || playlist_revealer == null) {
                return;
            }
            syncing_playlist_button = true;
            header_playlist_button.set_active (
                playlist_revealer.get_reveal_child ());
            syncing_playlist_button = false;
        }

        private bool focus_in_playlist () {
            var focus = get_focus ();
            if (focus == null || playlist_panel == null) {
                return false;
            }
            return focus == playlist_panel || playlist_panel.is_ancestor (focus);
        }

        private void set_playlist_visible (bool visible) {
            if (playlist_revealer == null) {
                return;
            }
            playlist_revealer.set_reveal_child (visible);
            settings.playlist_visible = visible;
            update_playlist_button_state ();

            if (!playlist_docked) {
                update_playlist_overlay_width ();
                if (scrim != null) {
                    scrim.set_visible (visible);
                }
                if (!visible && focus_in_playlist ()) {
                    header_playlist_button.grab_focus ();
                }
            } else {
                update_docked_pane_position ();
            }
            queue_layout_update ();
            show_controls ();
        }

        private void close_playlist_overlay () {
            if (!playlist_docked && playlist_revealer != null
                && playlist_revealer.get_reveal_child ()) {
                set_playlist_visible (false);
            }
        }

        private void maybe_close_playlist_after_activation () {
            if (!playlist_docked && controls_level == LayoutLevel.COMPACT) {
                set_playlist_visible (false);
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
                || context_popover != null
                || wheel_seek_timeout_id != 0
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
            if (controls.has_open_popover () || context_popover != null
                || wheel_seek_timeout_id != 0 || focus_in_controls ()) {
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
                    || context_popover != null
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
            queue_insets_update ();
            osd_label.set_text (text);
            osd_revealer.set_reveal_child (true);
            if (UiUtils.tracing ()) {
                UiUtils.trace ("osd %s".printf (text.replace ("\n", " ")));
            }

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
            queue_layout_update ();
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
            set_playlist_visible (visible);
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

            // Double-clicking the row that is already playing should not
            // reopen the file and lose the position; it is a no-op/resume.
            if (index == playlist.current_index
                && player.media_info != null
                && player.media_info.uri == info.uri
                && (player.state == PlayerState.PLAYING
                    || player.state == PlayerState.PAUSED
                    || player.state == PlayerState.BUFFERING)) {
                playlist_panel.select ((uint) index);
                player.play ();
                show_osd (_("Playing"));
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
            cancel_wheel_seek ();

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

        private void cancel_wheel_seek () {
            if (wheel_seek_timeout_id != 0) {
                GLib.Source.remove (wheel_seek_timeout_id);
                wheel_seek_timeout_id = 0;
            }
            wheel_seek_base_us = -1;
            wheel_seek_accum_us = 0;
        }

        /**
         * Mouse wheel over the video.
         *
         *   wheel              seek ±5 s
         *   Shift + wheel      seek ±1 s (fine)
         *   Ctrl + wheel       volume ±5 %
         *
         * Seek notches are accumulated for 80 ms and committed as one seek.
         * A fast wheel flick therefore produces one accurate pipeline seek
         * instead of a burst of expensive seeks that would make the picture
         * and the slider lag behind each other.
         */
        private void on_video_scroll (double dx, double dy,
                                      Gdk.ModifierType state) {
            if (dy == 0 || player.media_info == null
                || player.state == PlayerState.IDLE
                || player.state == PlayerState.ERROR) {
                return;
            }

            int direction = dy < 0 ? 1 : -1;
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
                set_volume (player.volume + direction * 0.05);
                return;
            }

            int64 step = (state & Gdk.ModifierType.SHIFT_MASK) != 0
                ? 1000000 : 5000000;
            if (wheel_seek_base_us < 0) {
                wheel_seek_base_us = player.position_us;
                wheel_seek_accum_us = 0;
            }
            wheel_seek_accum_us += direction * step;

            int64 target = wheel_seek_base_us + wheel_seek_accum_us;
            if (target < 0) {
                target = 0;
            }
            if (player.duration_us > 0 && target > player.duration_us) {
                target = player.duration_us;
            }

            show_osd (seek_osd_text (target));
            show_controls ();

            if (wheel_seek_timeout_id != 0) {
                GLib.Source.remove (wheel_seek_timeout_id);
            }
            wheel_seek_timeout_id = GLib.Timeout.add (80, () => {
                wheel_seek_timeout_id = 0;
                if (player.media_info != null) {
                    int64 commit = wheel_seek_base_us + wheel_seek_accum_us;
                    if (commit < 0) {
                        commit = 0;
                    }
                    if (player.duration_us > 0
                        && commit > player.duration_us) {
                        commit = player.duration_us;
                    }
                    player.seek (commit);
                    video_frame_trace_until = UiUtils.now_us () + 3000000;
                    UiUtils.trace ("seek_player us=%s".printf (
                        commit.to_string ()));
                }
                wheel_seek_base_us = -1;
                wheel_seek_accum_us = 0;
                return false;
            });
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
            if (GLib.Environment.get_variable ("MEDIAL_DEBUG_LAYOUT") != null) {
                stderr.printf ("rate: %.2f\n", rate);
            }
            // TRANSLATORS: %s is a playback rate such as "1.5×".
            show_osd (_("Playback speed %s").printf (UiUtils.format_rate (rate)));
            show_controls ();
        }

        private void clear_subtitle () {
            restore_tracks_pending = false;
            player.clear_subtitle ();
            settings.subtitle_track = -1;
            settings.subtitles_visible = false;
            settings.sync ();
            refresh_tracks ();
            show_osd (_("Subtitles off"));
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

        private string screenshot_directory () {
            string? pictures = GLib.Environment.get_user_special_dir (
                GLib.UserDirectory.PICTURES);
            if (pictures != null && pictures.length > 0) {
                return pictures;
            }
            return GLib.Environment.get_home_dir ();
        }

        private void take_screenshot () {
            if (player.media_info == null) {
                show_osd (_("Open a media file before taking a screenshot."));
                return;
            }

            var directory = screenshot_directory ();
            GLib.DirUtils.create_with_parents (directory, 0755);

            var name = UiUtils.screenshot_filename (
                new GLib.DateTime.now_local ());
            var path = GLib.Path.build_filename (directory, name);
            var texture = player_view.capture_frame ();
            if (texture != null && texture.save_to_png (path)) {
                // TRANSLATORS: %s is the absolute path of the saved PNG.
                show_osd (_("Screenshot saved to %s").printf (path));
            } else {
                show_osd (_("Could not save the screenshot."));
            }
        }

        private void open_media_info () {
            var window = new MediaInfoWindow (this, player.media_info, player);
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

        protected override void size_allocate (int width,
                                               int height,
                                               int baseline) {
            base.size_allocate (width, height, baseline);
            if (width != last_alloc_width || height != last_alloc_height) {
                last_alloc_width = width;
                last_alloc_height = height;
                queue_layout_update ();
            }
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

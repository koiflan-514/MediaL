/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Main application window.
     *
     * Layout: HeaderBar + video surface with overlaid controls + optional
     * playlist revealer. The window only talks to PlayerController and the
     * library models; it never sees GStreamer types.
     */
    public class MainWindow : Gtk.ApplicationWindow {
        private Settings settings;
        private PlayerController player;
        private PlaylistModel playlist;
        private Recents recents;

        private PlayerView player_view;
        private Controls controls;
        private PlaylistPanel playlist_panel;
        private Gtk.Revealer playlist_revealer;
        private Gtk.Revealer capability_revealer;
        private Gtk.Label capability_label;
        private Gtk.Label title_label;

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

            build_ui ();
            connect_player ();
            install_actions ();

            if (settings.window_maximized) {
                maximize ();
            }

            check_runtime_capabilities ();
        }

        private void build_ui () {
            var header = new Gtk.HeaderBar ();

            var open_button = new Gtk.Button.from_icon_name ("document-open-symbolic");
            open_button.set_tooltip_text (_("Open File"));
            open_button.set_action_name ("win.open");
            header.pack_start (open_button);

            title_label = new Gtk.Label ("MediaL");
            title_label.set_ellipsize (Pango.EllipsizeMode.END);
            title_label.set_max_width_chars (56);
            header.set_title_widget (title_label);

            var menu = new GLib.Menu ();
            menu.append (_("Open…"), "win.open");
            menu.append (_("Toggle Playlist"), "win.toggle-playlist");
            menu.append (_("Fullscreen"), "win.fullscreen");
            menu.append (_("Quit"), "app.quit");

            var menu_button = new Gtk.MenuButton ();
            menu_button.set_icon_name ("open-menu-symbolic");
            menu_button.set_tooltip_text (_("Main Menu"));
            menu_button.set_menu_model (menu);
            header.pack_end (menu_button);

            var playlist_button = new Gtk.Button.from_icon_name ("view-list-symbolic");
            playlist_button.set_tooltip_text (_("Playlist"));
            playlist_button.set_action_name ("win.toggle-playlist");
            header.pack_end (playlist_button);

            set_titlebar (header);

            player_view = new PlayerView ();
            controls = new Controls ();
            playlist_panel = new PlaylistPanel (playlist);

            controls.set_valign (Gtk.Align.END);
            controls.set_halign (Gtk.Align.FILL);
            controls.play_requested.connect (toggle_playback);
            controls.previous_requested.connect (() => step_playlist (-1));
            controls.next_requested.connect (() => step_playlist (1));
            controls.seek_requested.connect ((position_us) => {
                player.seek (position_us);
            });
            controls.volume_changed.connect ((volume) => {
                player.volume = volume;
                settings.volume = volume;
            });
            controls.mute_toggled.connect (() => {
                player.mute = !player.mute;
                controls.set_volume (player.volume, player.mute);
            });
            controls.playlist_toggled.connect (toggle_playlist);
            controls.fullscreen_requested.connect (toggle_fullscreen);

            playlist_panel.play_requested.connect ((position) => {
                play_index ((int) position);
            });

            var video_overlay = new Gtk.Overlay ();
            video_overlay.set_child (player_view);
            video_overlay.add_overlay (controls);
            video_overlay.set_vexpand (true);
            video_overlay.set_hexpand (true);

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
            controls.set_position (0, 0);
            controls.set_state (PlayerState.IDLE, false);

            close_request.connect (() => {
                save_window_state ();
                return false;
            });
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

        private void connect_player () {
            player.state_changed.connect ((state) => {
                bool has_media = player_state_has_media (state);
                controls.set_state (state, has_media);

                if (state == PlayerState.IDLE) {
                    player_view.show_empty ();
                } else if (player.media_info != null) {
                    player_view.show_media (player.media_info);
                }

                if (state == PlayerState.PLAYING) {
                    player_view.set_status_text (
                        _("Placeholder playback: the GStreamer backend arrives in milestone M1."));
                } else if (state == PlayerState.PAUSED) {
                    player_view.set_status_text (
                        _("Ready. Press Play to exercise the placeholder state machine."));
                } else if (state == PlayerState.ERROR) {
                    player_view.set_status_text (_("Playback failed."));
                }
            });

            player.media_info_changed.connect (() => {
                if (player.media_info != null) {
                    title_label.set_text (player.media_info.title);
                    player_view.show_media (player.media_info);
                }
            });

            player.position_changed.connect ((position_us) => {
                controls.set_position (position_us, player.duration_us);
            });

            player.duration_changed.connect ((duration_us) => {
                controls.set_position (player.position_us, duration_us);
            });

            player.volume_changed.connect ((volume) => {
                controls.set_volume (volume, player.mute);
            });

            player.error_occurred.connect ((error) => {
                player_view.set_status_text (error.message);
            });
        }

        private void install_actions () {
            var open_action = new GLib.SimpleAction ("open", null);
            open_action.activate.connect (() => choose_file.begin ());
            add_action (open_action);

            var playlist_action = new GLib.SimpleAction ("toggle-playlist", null);
            playlist_action.activate.connect (toggle_playlist);
            add_action (playlist_action);

            var fullscreen_action = new GLib.SimpleAction ("fullscreen", null);
            fullscreen_action.activate.connect (toggle_fullscreen);
            add_action (fullscreen_action);

            var app = get_application () as Gtk.Application;
            if (app != null) {
                app.set_accels_for_action ("win.open", { "<Primary>o" });
                app.set_accels_for_action ("win.toggle-playlist", { "l" });
                app.set_accels_for_action ("win.fullscreen", { "F11" });
                app.set_accels_for_action ("app.quit", { "<Primary>q" });
            }
        }

        private async void choose_file () {
            var dialog = new Gtk.FileDialog ();
            dialog.set_title (_("Open Media"));
            dialog.set_accept_label (_("Open"));

            var filter = new Gtk.FileFilter ();
            filter.set_filter_name (_("Media files"));
            foreach (var suffix in media_suffixes ()) {
                filter.add_suffix (suffix);
            }
            dialog.set_default_filter (filter);

            try {
                var file = yield dialog.open (this, null);
                if (file != null) {
                    open_uri (file.get_uri ());
                }
            } catch (GLib.Error e) {
                // Cancelled dialogs and unavailable portals are not errors for
                // the user; the backend will report real open failures later.
            }
        }

        private static string[] media_suffixes () {
            return {
                "mp4", "m4v", "mkv", "webm", "avi", "mov", "ts", "m2ts",
                "ogv", "mp3", "m4a", "aac", "flac", "ogg", "opus", "wav"
            };
        }

        private void open_uri (string uri) {
            var info = new MediaInfo (uri);
            playlist.append (info);
            playlist.set_current ((int) playlist.get_n_items () - 1);
            recents.record (uri);
            title_label.set_text (info.title);
            player_view.show_media (info);
            player.open (uri);
            playlist_panel.select (playlist.get_n_items () - 1);
        }

        private void play_index (int index) {
            if (index < 0 || index >= (int) playlist.get_n_items ()) {
                return;
            }

            playlist.set_current (index);
            var info = playlist.get_media ((uint) index);
            if (info == null) {
                return;
            }

            title_label.set_text (info.title);
            player_view.show_media (info);
            player.open (info.uri);
            player.play ();
            playlist_panel.select ((uint) index);
        }

        private void step_playlist (int delta) {
            int count = (int) playlist.get_n_items ();
            if (count == 0) {
                return;
            }

            int current = playlist.current_index;
            int next = current < 0 ? 0 : (current + delta) % count;
            if (next < 0) {
                next += count;
            }
            play_index (next);
        }

        private void toggle_playback () {
            if (player.state == PlayerState.PLAYING) {
                player.pause ();
            } else {
                player.play ();
            }
        }

        private void toggle_playlist () {
            bool visible = !playlist_revealer.get_reveal_child ();
            playlist_revealer.set_reveal_child (visible);
            settings.playlist_visible = visible;
        }

        private void toggle_fullscreen () {
            if (is_fullscreen ()) {
                unfullscreen ();
            } else {
                fullscreen ();
            }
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
    }
}

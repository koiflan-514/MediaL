/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Gtk.Application subclass.
     *
     * Composition root: it creates the settings wrapper, the GStreamer
     * playback backend and the library models, then hands them to MainWindow.
     * The backend is the only module that knows about GStreamer; the UI sees
     * the backend-neutral {@link PlayerController} contract.
     *
     * The application is single-instance (GApplication's D-Bus uniqueness).
     * HANDLES_OPEN routes command-line files and desktop "Open With" requests
     * to {@link open}, including when a second process is launched while the
     * first one is already running.
     */
    public class Application : Gtk.Application {
        private Settings settings;
        private Backend.GstPlayerController player;
        private PlaylistModel playlist;
        private Recents recents;
        private MainWindow? main_window = null;

        public Application () {
            Object (
                application_id: Config.APP_ID,
                flags: ApplicationFlags.HANDLES_OPEN
            );

            settings = new Settings ();
            player = new Backend.GstPlayerController (new GstSinkProbe ());
            playlist = new PlaylistModel ();
            recents = new Recents (settings);

            var quit_action = new GLib.SimpleAction ("quit", null);
            quit_action.activate.connect (() => {
                if (main_window != null) {
                    // Let close_request save the position/window state and
                    // stop playback before the last window destroys the app.
                    main_window.close ();
                } else {
                    quit ();
                }
            });
            add_action (quit_action);

            // Release the pipeline after the window has stopped playback and
            // the main loop is shutting down. shutdown() is idempotent.
            shutdown.connect (() => player.shutdown ());
        }

        protected override void activate () {
            ensure_window ().present ();
        }

        /**
         * Handles command-line files and files opened through the desktop
         * environment. The first file starts playing immediately; any further
         * files are queued behind it in the playlist.
         */
        protected override void open (GLib.File[] files, string hint) {
            var window = ensure_window ();
            window.present ();

            bool opened = false;
            foreach (var file in files) {
                if (file == null) {
                    continue;
                }
                var uri = file.get_uri ();
                if (uri.length == 0) {
                    continue;
                }
                if (!opened) {
                    window.open_uri (uri);
                    opened = true;
                } else {
                    playlist.append_unique (new MediaInfo (uri));
                }
            }
        }

        private MainWindow ensure_window () {
            if (main_window != null) {
                return main_window;
            }

            var window = new MainWindow (
                this, settings, player, playlist, recents);

            // The backend exposes only a Gdk.Paintable; the UI never sees
            // GStreamer. Connect before the first media is opened so the
            // paintable created by gtk4paintablesink reaches Gtk.Picture.
            player.video_surface.video_paintable_changed.connect ((paintable) => {
                window.set_video_paintable (paintable);
            });
            if (player.video_surface.video_paintable != null) {
                window.set_video_paintable (player.video_surface.video_paintable);
            }

            main_window = window;
            return window;
        }
    }
}

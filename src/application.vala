/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Gtk.Application subclass.
     *
     * Composition root: it creates the settings wrapper, capability probe,
     * placeholder player and library models, then hands them to MainWindow.
     * Future backends are swapped here, not in the UI.
     */
    public class Application : Gtk.Application {
        private Settings settings;
        private PlayerController player;
        private PlaylistModel playlist;
        private Recents recents;

        public Application () {
            Object (
                application_id: Config.APP_ID,
                flags: ApplicationFlags.DEFAULT_FLAGS
            );

            settings = new Settings ();
            player = new PlaceholderPlayerController (new GstSinkProbe ());
            playlist = new PlaylistModel ();
            recents = new Recents (settings);

            var quit_action = new GLib.SimpleAction ("quit", null);
            quit_action.activate.connect (() => quit ());
            add_action (quit_action);
        }

        protected override void activate () {
            var window = active_window;
            if (window == null) {
                window = new MainWindow (this, settings, player, playlist, recents);
            }
            window.present ();
        }
    }
}

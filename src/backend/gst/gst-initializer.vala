/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL.Backend {

    /**
     * Single entry point for GStreamer process initialization.
     *
     * GStreamer must be initialized before GTK creates the video surface and
     * before any backend object queries the plugin registry. Keeping this in
     * the backend (instead of scattering Gst.init() calls) makes the startup
     * order testable and lets future preferences seed rank overrides before
     * the registry is fixed.
     */
    public class GstInitializer : GLib.Object {
        public static bool initialize (ref unowned string[]? args) {
            if (!Gst.is_initialized ()) {
                Gst.init (ref args);
            }
            return Gst.is_initialized ();
        }

        public static bool is_initialized () {
            return Gst.is_initialized ();
        }

        /**
         * Releases GStreamer global state. Only tests and shutdown paths that
         * own the process should call this; a GTK application normally lets
         * the process exit do it.
         */
        public static void shutdown () {
            if (Gst.is_initialized ()) {
                Gst.deinit ();
            }
        }
    }
}

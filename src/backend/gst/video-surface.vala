/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL.Backend {

    /**
     * Owns the gtk4paintablesink element and exposes only the GTK-facing
     * Gdk.Paintable.
     *
     * The sink must be created on the GTK main thread after GTK has been
     * initialized. It is intentionally never replaced by autovideosink:
     * autovideosink can create its own XWayland window and cannot be embedded
     * in a Gtk.Picture.
     *
     * The Gst.Element itself stays private to the backend; UI code receives
     * the paintable through `video_paintable_changed`.
     */
    public class VideoSurface : GLib.Object {
        public const string SINK_FACTORY = "gtk4paintablesink";

        private Gst.Element? _sink = null;
        private Gdk.Paintable? _paintable = null;

        /** Backend-only accessor used to set playbin3's video-sink. */
        public Gst.Element? sink {
            get { return _sink; }
        }

        /** Current paintable, or null when the sink is unavailable. */
        public Gdk.Paintable? video_paintable {
            get { return _paintable; }
        }

        public signal void video_paintable_changed (Gdk.Paintable? paintable);

        public static bool is_available () {
            return Gst.ElementFactory.find (SINK_FACTORY) != null;
        }

        /**
         * Creates (or recreates) the sink and publishes its paintable.
         *
         * Returns false when gst-plugin-gtk4 is missing. Callers must map
         * that to MISSING_VIDEO_SINK and must not fall back to
         * autovideosink.
         */
        public bool create () {
            release (false);

            var sink = Gst.ElementFactory.make (SINK_FACTORY, "medial-video-sink");
            if (sink == null) {
                _paintable = null;
                video_paintable_changed (null);
                return false;
            }

            _sink = sink;
            _paintable = read_paintable (sink);
            video_paintable_changed (_paintable);
            return true;
        }

        /**
         * Drops the sink reference. The pipeline must already have been
         * stopped and released by the controller.
         */
        public void release (bool notify = true) {
            _sink = null;
            if (_paintable != null) {
                _paintable = null;
                if (notify) {
                    video_paintable_changed (null);
                }
            }
        }

        private static Gdk.Paintable? read_paintable (Gst.Element sink) {
            // The property's concrete GType lives in the plugin and is not
            // available at compile time, so create the GValue from the
            // property's ParamSpec instead of guessing a type.
            var pspec = sink.get_class ().find_property ("paintable");
            if (pspec == null) {
                return null;
            }

            GLib.Value value = GLib.Value (pspec.value_type);
            sink.get_property ("paintable", ref value);
            GLib.Object? obj = value.dup_object ();
            value.unset ();

            if (obj == null) {
                return null;
            }
            return obj as Gdk.Paintable;
        }
    }
}

/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * GStreamer-backed capability probe.
     *
     * This is the only GStreamer-aware class in the core module. It does not
     * create elements; it only queries the registry that Gst.init() built.
     * The application initializes GStreamer before constructing the player.
     */
    public class GstSinkProbe : GLib.Object, SinkProbe {
        public SinkProbeResult probe () {
            var result = new SinkProbeResult ();

            result.gtk4_paintable_sink =
                Gst.ElementFactory.find ("gtk4paintablesink") != null;
            result.playbin3 =
                Gst.ElementFactory.find ("playbin3") != null;
            result.vaapi_decoder =
                Gst.ElementFactory.find ("vah264dec") != null ||
                Gst.ElementFactory.find ("vah265dec") != null;
            result.nvdec_decoder =
                Gst.ElementFactory.find ("nvh264dec") != null ||
                Gst.ElementFactory.find ("nvh265dec") != null;
            result.v4l2_decoder =
                Gst.ElementFactory.find ("v4l2h264dec") != null ||
                Gst.ElementFactory.find ("v4l2h265dec") != null;
            result.gstreamer_version = Gst.version_string ();

            if (!result.gtk4_paintable_sink) {
                result.message =
                    "gtk4paintablesink is not installed. " +
                    "Install the gst-plugin-gtk4 runtime plugin (see docs/BUILD.md).";
            } else if (!result.playbin3) {
                result.message =
                    "playbin3 is not available. " +
                    "Install the gst-plugins-base runtime plugins.";
            } else {
                result.message = "GStreamer video output is ready.";
            }

            return result;
        }
    }
}

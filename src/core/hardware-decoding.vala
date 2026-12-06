/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * User preference for hardware decoding.
     *
     * AUTO is the default and lets GStreamer's rank/caps negotiation choose
     * the decoder. The explicit modes are diagnostic overrides only and must
     * be hidden when the matching plugin is unavailable.
     */
    public enum HardwareDecodingMode {
        AUTO,
        DISABLED,
        VAAPI,
        NVDEC,
        V4L2
    }

    public string hardware_decoding_mode_name (HardwareDecodingMode mode) {
        switch (mode) {
            case HardwareDecodingMode.AUTO:
                return "auto";
            case HardwareDecodingMode.DISABLED:
                return "disabled";
            case HardwareDecodingMode.VAAPI:
                return "vaapi";
            case HardwareDecodingMode.NVDEC:
                return "nvdec";
            case HardwareDecodingMode.V4L2:
                return "v4l2";
            default:
                return "auto";
        }
    }

    /**
     * Result of probing the local GStreamer installation.
     *
     * The probe is intentionally cheap and side-effect free: it only looks up
     * element factories and never creates a pipeline.
     */
    public class SinkProbeResult : GLib.Object {
        public bool gtk4_paintable_sink { get; set; default = false; }
        public bool playbin3 { get; set; default = false; }
        public bool vaapi_decoder { get; set; default = false; }
        public bool nvdec_decoder { get; set; default = false; }
        public bool v4l2_decoder { get; set; default = false; }
        public string gstreamer_version { get; set; default = "unknown"; }
        public string message { get; set; default = ""; }

        public bool hardware_decoding_available {
            get {
                return vaapi_decoder || nvdec_decoder || v4l2_decoder;
            }
        }

        public bool video_output_available {
            get {
                return gtk4_paintable_sink;
            }
        }
    }

    /**
     * Pluggable sink/capability probe.
     *
     * Keeping this behind an interface lets tests substitute deterministic
     * results and lets the application layer decide when GStreamer is
     * initialized.
     */
    public interface SinkProbe : GLib.Object {
        public abstract SinkProbeResult probe ();
    }

    /**
     * Probe used by unit tests and by code paths that must not initialize
     * GStreamer. It reports that no optional capability is available.
     */
    public class NullSinkProbe : GLib.Object, SinkProbe {
        public SinkProbeResult probe () {
            var result = new SinkProbeResult ();
            result.message = "GStreamer has not been initialized.";
            return result;
        }
    }
}

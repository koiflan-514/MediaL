/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Stable error categories used by the playback abstraction.
     *
     * They are deliberately independent from GStreamer error domains so the
     * UI can present actionable messages even when the backend changes.
     */
    public enum PlayerErrorCode {
        NONE,
        FILE_NOT_FOUND,
        PERMISSION_DENIED,
        UNSUPPORTED_FORMAT,
        MISSING_PLUGIN,
        MISSING_VIDEO_SINK,
        DECODE_FAILED,
        SINK_FAILED,
        NETWORK_ERROR,
        INTERNAL
    }

    /**
     * Immutable, UI-facing error description.
     */
    public class PlayerErrorInfo : GLib.Object {
        public PlayerErrorCode code { get; private set; }
        public string message { get; private set; }
        public string? details { get; private set; }
        public bool recoverable { get; private set; }
        public bool software_fallback_suggested { get; private set; }

        public PlayerErrorInfo (PlayerErrorCode code,
                                string message,
                                string? details = null,
                                bool recoverable = false,
                                bool software_fallback_suggested = false) {
            this.code = code;
            this.message = message;
            this.details = details;
            this.recoverable = recoverable;
            this.software_fallback_suggested = software_fallback_suggested;
        }

        public string code_name () {
            switch (code) {
                case PlayerErrorCode.FILE_NOT_FOUND:
                    return "file-not-found";
                case PlayerErrorCode.PERMISSION_DENIED:
                    return "permission-denied";
                case PlayerErrorCode.UNSUPPORTED_FORMAT:
                    return "unsupported-format";
                case PlayerErrorCode.MISSING_PLUGIN:
                    return "missing-plugin";
                case PlayerErrorCode.MISSING_VIDEO_SINK:
                    return "missing-video-sink";
                case PlayerErrorCode.DECODE_FAILED:
                    return "decode-failed";
                case PlayerErrorCode.SINK_FAILED:
                    return "sink-failed";
                case PlayerErrorCode.NETWORK_ERROR:
                    return "network-error";
                case PlayerErrorCode.INTERNAL:
                    return "internal";
                default:
                    return "none";
            }
        }
    }
}

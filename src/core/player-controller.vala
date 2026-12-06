/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Backend-neutral playback contract.
     *
     * UI code depends only on this interface. The production implementation
     * (M1) wraps GstPlay/playbin3; the current repository ships
     * {@link PlaceholderPlayerController}, which exercises the contract
     * without decoding a single frame.
     *
     * Threading: every method is expected to be called from the GTK main
     * context. Implementations marshal backend callbacks to the main context
     * before emitting signals, so consumers never receive a signal from a
     * GStreamer streaming thread.
     */
    public interface PlayerController : GLib.Object {
        public abstract PlayerState state { get; }
        public abstract MediaInfo? media_info { get; }
        public abstract int64 position_us { get; }
        public abstract int64 duration_us { get; }
        public abstract double volume { get; set; }
        public abstract bool mute { get; set; }
        public abstract double rate { get; set; }
        public abstract HardwareDecodingMode hardware_decoding { get; set; }
        public abstract PlayerErrorInfo? error { get; }

        /** Opens a URI and starts preparing it without starting playback. */
        public abstract void open (string uri);

        public abstract void play ();
        public abstract void pause ();
        public abstract void stop ();
        public abstract void seek (int64 position_us);

        /**
         * Probes the local video-sink and decoder plugins.
         *
         * The result is cached by the implementation; callers must not probe
         * on every frame or every UI redraw.
         */
        public abstract SinkProbeResult probe_video_sink ();

        public signal void state_changed (PlayerState state);
        public signal void position_changed (int64 position_us);
        public signal void duration_changed (int64 duration_us);
        public signal void media_info_changed ();
        public signal void buffering (int percent);
        public signal void volume_changed (double volume);
        public signal void rate_changed (double rate);
        public signal void hardware_decoding_changed (HardwareDecodingMode mode);
        public signal void end_of_stream ();
        public signal void error_occurred (PlayerErrorInfo error);
    }
}

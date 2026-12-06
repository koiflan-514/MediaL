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

        /**
         * Audio tracks discovered in the current media, as {@link TrackInfo}
         * items. The model is owned by the implementation and is stable for
         * the lifetime of the controller; its contents are replaced whenever
         * the media changes. Empty when no media is open or the media has no
         * selectable audio tracks. Always access it from the main context.
         */
        public abstract GLib.ListModel audio_tracks { get; }

        /**
         * Subtitle tracks discovered in the current media plus any external
         * subtitle loaded through {@link load_subtitle}, as {@link TrackInfo}
         * items. Follows the same ownership and threading rules as
         * {@link audio_tracks}.
         */
        public abstract GLib.ListModel subtitle_tracks { get; }

        /**
         * Identifier of the selected audio track, or null when the backend is
         * using its automatic/default selection. Matches a {@link TrackInfo.id}
         * in {@link audio_tracks} when non-null.
         */
        public abstract string? current_audio_track_id { get; }

        /**
         * Identifier of the selected subtitle track, or null when no subtitle
         * is selected. Hiding subtitles through {@link subtitles_visible} or
         * {@link set_subtitle_track} with null does not clear it;
         * {@link clear_subtitle} does.
         */
        public abstract string? current_subtitle_track_id { get; }

        /**
         * Whether subtitle rendering is currently enabled. Setting it to
         * false hides subtitles without discarding the selected track, so
         * they can be restored later; setting it to true re-enables the
         * current selection (or the backend default when none is selected).
         */
        public abstract bool subtitles_visible { get; set; }

        /** Opens a URI and starts preparing it without starting playback. */
        public abstract void open (string uri);

        public abstract void play ();
        public abstract void pause ();
        public abstract void stop ();
        public abstract void seek (int64 position_us);

        /**
         * Selects the audio track whose {@link TrackInfo.id} equals `id`.
         *
         * Passing null restores automatic selection and is not an error.
         * Passing an unknown id must be ignored (or reported through
         * {@link error_occurred} with a recoverable INTERNAL error) and must
         * not change playback state. Successful changes update
         * {@link current_audio_track_id} and emit
         * {@link tracks_changed}.
         */
        public abstract void set_audio_track (string? id);

        /**
         * Selects the subtitle track whose {@link TrackInfo.id} equals `id`
         * and enables subtitle rendering.
         *
         * Passing null disables rendering but keeps the loaded track list
         * (equivalent to setting {@link subtitles_visible} to false); it is
         * not an error. Passing an unknown id must be ignored and must not
         * change playback state. Successful changes update
         * {@link current_subtitle_track_id} and emit
         * {@link subtitle_changed} (and {@link tracks_changed} when the list
         * itself changed).
         */
        public abstract void set_subtitle_track (string? id);

        /**
         * Loads an external subtitle file (`uri` is a URI, normally file://),
         * selects it and enables subtitle rendering.
         *
         * An external subtitle replaces any previously loaded external one;
         * embedded subtitle tracks stay in {@link subtitle_tracks}. Loading
         * failures must be surfaced through {@link error_occurred} without
         * interrupting audio/video playback. On success emit
         * {@link tracks_changed} and {@link subtitle_changed}.
         */
        public abstract void load_subtitle (string uri);

        /**
         * Removes any external subtitle, disables subtitle rendering and
         * clears {@link current_subtitle_track_id} (embedded tracks remain
         * listed). Emits {@link tracks_changed} and {@link subtitle_changed}.
         */
        public abstract void clear_subtitle ();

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
        /**
         * Emitted after either track list, a track's metadata or the current
         * track selection changed. Consumers should re-read both models
         * rather than diffing the signal payload.
         */
        public signal void tracks_changed ();
        /**
         * Emitted when subtitle selection, availability or visibility
         * changed (external subtitle loaded/cleared, track switched,
         * {@link subtitles_visible} toggled).
         */
        public signal void subtitle_changed ();
        public signal void end_of_stream ();
        public signal void error_occurred (PlayerErrorInfo error);
    }
}

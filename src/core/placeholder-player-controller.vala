/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Skeleton player used until the GstPlay backend lands in M1.
     *
     * It owns the same state machine and signals as the real controller so
     * the UI can be developed, wired and tested independently. It never
     * creates a GStreamer pipeline and never decodes media.
     */
    public class PlaceholderPlayerController : GLib.Object, PlayerController {
        private PlayerState _state = PlayerState.IDLE;
        private MediaInfo? _media_info = null;
        private int64 _position_us = 0;
        private int64 _duration_us = 0;
        private double _volume = 0.8;
        private bool _mute = false;
        private double _rate = 1.0;
        private HardwareDecodingMode _hardware_decoding = HardwareDecodingMode.AUTO;
        private PlayerErrorInfo? _error = null;
        private SinkProbe sink_probe;

        // The contract requires stable, always-present models even when there
        // is no media; the placeholder simply keeps them empty.
        private GLib.ListStore _audio_tracks = new GLib.ListStore (typeof (TrackInfo));
        private GLib.ListStore _subtitle_tracks = new GLib.ListStore (typeof (TrackInfo));
        private string? _current_audio_track_id = null;
        private string? _current_subtitle_track_id = null;
        private bool _subtitles_visible = true;

        public PlaceholderPlayerController (SinkProbe? probe = null) {
            this.sink_probe = probe ?? new NullSinkProbe ();
        }

        public PlayerState state {
            get { return _state; }
        }

        public MediaInfo? media_info {
            get { return _media_info; }
        }

        public int64 position_us {
            get { return _position_us; }
        }

        public int64 duration_us {
            get { return _duration_us; }
        }

        public double volume {
            get { return _volume; }
            set {
                _volume = value.clamp (0.0, 1.0);
                volume_changed (_volume);
            }
        }

        public bool mute {
            get { return _mute; }
            set {
                _mute = value;
            }
        }

        public double rate {
            get { return _rate; }
            set {
                _rate = value.clamp (0.25, 4.0);
                rate_changed (_rate);
            }
        }

        public HardwareDecodingMode hardware_decoding {
            get { return _hardware_decoding; }
            set {
                if (_hardware_decoding == value) {
                    return;
                }
                _hardware_decoding = value;
                hardware_decoding_changed (value);
            }
        }

        public PlayerErrorInfo? error {
            get { return _error; }
        }

        public GLib.ListModel audio_tracks {
            get { return _audio_tracks; }
        }

        public GLib.ListModel subtitle_tracks {
            get { return _subtitle_tracks; }
        }

        public string? current_audio_track_id {
            get { return _current_audio_track_id; }
        }

        public string? current_subtitle_track_id {
            get { return _current_subtitle_track_id; }
        }

        public bool subtitles_visible {
            get { return _subtitles_visible; }
            set {
                if (_subtitles_visible == value) {
                    return;
                }
                _subtitles_visible = value;
                subtitle_changed ();
            }
        }

        public void open (string uri) {
            _error = null;
            _media_info = new MediaInfo (uri);
            _position_us = 0;
            _duration_us = _media_info.duration_us;
            // Opening new media invalidates the previous track state.
            bool tracks_had_items =
                _audio_tracks.get_n_items () > 0 || _subtitle_tracks.get_n_items () > 0;
            _audio_tracks.remove_all ();
            _subtitle_tracks.remove_all ();
            bool subtitle_state_changed = _current_subtitle_track_id != null || !_subtitles_visible;
            _current_audio_track_id = null;
            _current_subtitle_track_id = null;
            _subtitles_visible = true;
            set_state (PlayerState.OPENING);
            media_info_changed ();
            duration_changed (_duration_us);
            if (tracks_had_items) {
                tracks_changed ();
            }
            if (subtitle_state_changed) {
                subtitle_changed ();
            }

            // The real backend will move from OPENING to PAUSED when preroll
            // completes. The placeholder does the same on the next main-loop
            // iteration so the UI can be exercised without a pipeline.
            GLib.Idle.add (() => {
                if (_state == PlayerState.OPENING) {
                    set_state (PlayerState.PAUSED);
                }
                return false;
            });
        }

        public void play () {
            if (_media_info == null) {
                set_error (new PlayerErrorInfo (
                    PlayerErrorCode.INTERNAL,
                    "No media has been opened yet.",
                    null,
                    false,
                    false));
                return;
            }
            set_state (PlayerState.PLAYING);
        }

        public void pause () {
            if (_state == PlayerState.PLAYING) {
                set_state (PlayerState.PAUSED);
            }
        }

        public void stop () {
            _position_us = 0;
            position_changed (_position_us);
            set_state (PlayerState.IDLE);
        }

        public void seek (int64 position_us) {
            if (_media_info == null) {
                return;
            }

            int64 target = position_us < 0 ? 0 : position_us;
            if (_duration_us > 0 && target > _duration_us) {
                target = _duration_us;
            }
            _position_us = target;
            position_changed (_position_us);
        }

        public SinkProbeResult probe_video_sink () {
            return sink_probe.probe ();
        }

        public void set_audio_track (string? id) {
            // No real tracks exist in the placeholder; only the automatic
            // (null) selection is meaningful, and it is already the state.
            if (id != null) {
                return;
            }
            if (_current_audio_track_id != null) {
                _current_audio_track_id = null;
                tracks_changed ();
            }
        }

        public void set_subtitle_track (string? id) {
            // Unknown ids are ignored by contract; the placeholder has no
            // tracks at all, so null simply disables rendering.
            if (id != null) {
                return;
            }
            bool changed = false;
            if (_current_subtitle_track_id != null) {
                _current_subtitle_track_id = null;
                changed = true;
            }
            if (_subtitles_visible) {
                _subtitles_visible = false;
                changed = true;
            }
            if (changed) {
                subtitle_changed ();
            }
        }

        public void load_subtitle (string uri) {
            // External subtitles require a real pipeline; the placeholder
            // accepts the command and leaves the empty models untouched.
        }

        public void clear_subtitle () {
            bool changed = _current_subtitle_track_id != null || _subtitles_visible;
            _current_subtitle_track_id = null;
            _subtitles_visible = false;
            if (changed) {
                subtitle_changed ();
            }
        }

        private void set_state (PlayerState state) {
            if (_state == state) {
                return;
            }
            _state = state;
            state_changed (_state);
        }

        private void set_error (PlayerErrorInfo error) {
            _error = error;
            set_state (PlayerState.ERROR);
            error_occurred (error);
        }
    }
}

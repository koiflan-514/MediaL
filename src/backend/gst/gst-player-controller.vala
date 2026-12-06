/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL.Backend {

    /**
     * Production PlayerController backed by GstPlay (playbin3) and
     * gtk4paintablesink.
     *
     * Threading: every public method must be called from the GTK main
     * context. GstPlay.SignalAdapter already marshals bus signals to the main
     * context, so the callbacks below may safely emit PlayerController
     * signals.
     *
     * Hardware decoding is automatic by default. The controller can demote
     * hardware decoder factories at runtime (DISABLED preference or a failed
     * decode), and it never falls back to autovideosink.
     */
    public class GstPlayerController : GLib.Object, PlayerController {
        /**
         * Stable TrackInfo.id used for an external subtitle added through
         * load_subtitle(). Embedded tracks use their decimal GStreamer stream
         * index, so this marker cannot collide with a normal track id and UI
         * settings (which store integer stream indexes) correctly fall back
         * to automatic selection instead of persisting a foreign index.
         */
        public const string EXTERNAL_SUBTITLE_ID = "external";

        private Gst.Play.Play? _play = null;
        private Gst.Play.SignalAdapter? _adapter = null;
        private ulong _id_position = 0;
        private ulong _id_duration = 0;
        private ulong _id_buffering = 0;
        private ulong _id_state = 0;
        private ulong _id_media_info = 0;
        private ulong _id_dimensions = 0;
        private ulong _id_eos = 0;
        private ulong _id_error = 0;

        private VideoSurface _video_surface;
        private HardwareDecoderPolicy _decoder_policy;
        private MediaProbe _media_probe;
        private SinkProbe sink_probe;
        private SinkProbeResult? _sink_probe_result = null;

        private PlayerState _state = PlayerState.IDLE;
        private MediaInfo? _media_info = null;
        private int64 _position_us = 0;
        private int64 _duration_us = 0;
        private double _volume = 0.8;
        private bool _mute = false;
        private double _rate = 1.0;
        private HardwareDecodingMode _hardware_decoding = HardwareDecodingMode.AUTO;
        private PlayerErrorInfo? _error = null;

        private GLib.ListStore _audio_tracks;
        private GLib.ListStore _subtitle_tracks;
        private string? _current_audio_track_id = null;
        private string? _current_subtitle_track_id = null;
        private string? _default_audio_track_id = null;
        private string? _default_subtitle_track_id = null;
        private bool _subtitles_visible = true;

        private bool _buffering_active = false;
        private PlayerState _pre_buffering_state = PlayerState.PLAYING;

        // One application-level software retry per opened media.
        private bool _retry_attempted = false;
        // A pipeline-level seek can leave playbin3 unable to complete a later
        // pause() unless the pipeline is flushed at the current position
        // first. Track whether such a seek happened.
        private bool _pause_flush_needed = false;
        // A pause that follows a seek flushes the pipeline; transient
        // PLAYING/BUFFERING messages must not undo the requested PAUSED state.
        private bool _pause_requested = false;
        // Changing rate while paused must not flush the pipeline and emit
        // transient BUFFERING/PLAYING states; apply it on the next play().
        private bool _pending_rate_apply = false;
        // A seek requested before preroll completes must wait; sending it to
        // a pipeline that is still doing an ASYNC state change can stall
        // playbin3. -1 means no pending seek.
        private int64 _pending_seek_us = -1;

        // Interactive seek coalescing. A flushing seek returns immediately,
        // but each one makes the decoder restart. When several requests land
        // inside one refresh window keep only the latest absolute target.
        private const int64 SEEK_COALESCE_WINDOW_US = 30000;
        // After a seek, ignore position updates that still describe the old
        // playback position. Without this the progress bar jumps back before
        // the pipeline reaches the requested timestamp.
        private const int64 SEEK_POSITION_GUARD_US = 2000000;
        private int64 _last_seek_sent_us = 0;
        private int64 _last_seek_target_us = -1;
        private int64 _seek_guard_until_us = 0;
        private int64 _coalesced_seek_us = -1;
        private uint _coalesce_timeout_id = 0;
        // Seeking a pipeline that has never reached PLAYING can block while
        // it is still prerolling, even if it already reports PAUSED.
        private bool _has_played = false;
        // A retry that restores a paused position briefly starts the new
        // pipeline, seeks at the pending position, then pauses again.
        private bool _restore_pause_pending = false;
        private bool _software_fallback_active = false;
        private bool _restore_pending = false;
        private bool _restore_scheduled = false;
        private int64 _restore_position_us = 0;
        private bool _restore_playing = false;

        private bool _tearing_down = false;
        private bool _disposed = false;
        private bool _decoder_refresh_scheduled = false;

        // External subtitles are detected by diffing the subtitle stream list
        // reported by GstPlay after set_subtitle_uri().
        private string? _external_subtitle_uri = null;
        private bool _external_subtitle_pending = false;
        private string[] _before_external_subtitle_ids = {};
        // Actual GstPlay stream index behind EXTERNAL_SUBTITLE_ID.
        private string? _external_subtitle_stream_id = null;

        public GstPlayerController (SinkProbe? probe = null) {
            this.sink_probe = probe ?? new GstSinkProbe ();

            _video_surface = new VideoSurface ();
            _decoder_policy = new HardwareDecoderPolicy ();
            _media_probe = new MediaProbe ();

            _audio_tracks = new GLib.ListStore (typeof (TrackInfo));
            _subtitle_tracks = new GLib.ListStore (typeof (TrackInfo));
        }

        public override void dispose () {
            shutdown ();
            base.dispose ();
        }

        /** Stable video surface; connect video_paintable_changed from the UI. */
        public VideoSurface video_surface {
            get { return _video_surface; }
        }

        /** True when the last play attempt used a software decoder fallback. */
        public bool software_fallback_active {
            get { return _software_fallback_active; }
        }

        /** Factory name of the decoder currently used, if discovered. */
        public string? active_decoder_name {
            get {
                if (_media_info == null || _media_info.decoder_name.length == 0) {
                    return null;
                }
                return _media_info.decoder_name;
            }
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
                double clamped = value.clamp (0.0, 1.0);
                if (_volume == clamped) {
                    return;
                }
                _volume = clamped;
                if (_play != null) {
                    _play.set_volume (_volume);
                }
                volume_changed (_volume);
            }
        }

        public bool mute {
            get { return _mute; }
            set {
                if (_mute == value) {
                    return;
                }
                _mute = value;
                if (_play != null) {
                    _play.set_mute (_mute);
                }
            }
        }

        public double rate {
            get { return _rate; }
            set {
                double clamped = value.clamp (0.25, 4.0);
                if (_rate == clamped) {
                    return;
                }
                _rate = clamped;
                if (_play != null) {
                    if (_state == PlayerState.PLAYING) {
                        apply_rate (clamped);
                    } else {
                        _pending_rate_apply = true;
                    }
                }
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
                _decoder_policy.apply (value);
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
                if (_play != null) {
                    _play.set_subtitle_track_enabled (value);
                }
                subtitle_changed ();
            }
        }

        public void open (string uri) {
            if (_disposed) {
                return;
            }

            teardown_play ();
            _error = null;
            _retry_attempted = false;
            _software_fallback_active = false;
            _restore_pending = false;
            _restore_scheduled = false;
            _restore_position_us = 0;
            _restore_playing = false;
            _buffering_active = false;
            _pause_flush_needed = false;
            _pause_requested = false;
            _pending_rate_apply = false;
            _pending_seek_us = -1;
            cancel_coalesced_seek ();
            _last_seek_target_us = -1;
            _seek_guard_until_us = 0;
            _last_seek_sent_us = 0;
            _has_played = false;
            _restore_pause_pending = false;
            _external_subtitle_uri = null;
            _external_subtitle_pending = false;
            _before_external_subtitle_ids = {};
            _external_subtitle_stream_id = null;

            _media_info = new MediaInfo (uri);
            _position_us = 0;
            _duration_us = 0;

            reset_track_state ();

            bool file_missing = false;
            if (uri.has_prefix ("file://")) {
                var file = GLib.File.new_for_uri (uri);
                file_missing = !file.query_exists ();
            }

            media_info_changed ();
            duration_changed (0);

            if (!GstInitializer.is_initialized ()) {
                set_error (new PlayerErrorInfo (
                    PlayerErrorCode.INTERNAL,
                    _("GStreamer has not been initialized."),
                    null,
                    false,
                    false));
                return;
            }

            if (!VideoSurface.is_available ()) {
                set_error (new PlayerErrorInfo (
                    PlayerErrorCode.MISSING_VIDEO_SINK,
                    _("Video output is unavailable. Install the gst-plugin-gtk4 package."),
                    "gtk4paintablesink was not found in the GStreamer registry.",
                    true,
                    false));
                return;
            }

            if (Gst.ElementFactory.find ("playbin3") == null) {
                set_error (new PlayerErrorInfo (
                    PlayerErrorCode.MISSING_PLUGIN,
                    _("The playbin3 playback plugin is missing."),
                    "Install the GStreamer base plugins.",
                    true,
                    false));
                return;
            }

            if (file_missing) {
                set_error (new PlayerErrorInfo (
                    PlayerErrorCode.FILE_NOT_FOUND,
                    _("The media file does not exist."),
                    uri,
                    true,
                    false));
                return;
            }

            set_state (PlayerState.OPENING);
            create_pipeline (uri);
        }

        public void play () {
            if (_disposed || _play == null) {
                return;
            }

            _pause_requested = false;
            _restore_pause_pending = false;
            if (_state == PlayerState.ENDED) {
                send_seek_now (0);
                _position_us = 0;
                position_changed (0);
            }

            if (_pending_rate_apply) {
                _pending_rate_apply = false;
                apply_rate (_rate);
            }

            _play.play ();
            set_state (PlayerState.PLAYING);
        }

        public void pause () {
            if (_disposed || _play == null) {
                return;
            }

            // During initial preroll playbin3 is already targeting PAUSED.
            // Issuing pause() a second time while the ASYNC state change is
            // pending leaves the pipeline unable to accept seeks, so only
            // update the application state.
            var pipeline = _play.get_pipeline ();
            if ((_state == PlayerState.OPENING ||
                 _state == PlayerState.BUFFERING) &&
                pipeline != null &&
                pipeline.current_state != Gst.State.PLAYING) {
                _buffering_active = false;
                _pause_requested = false;
                set_state (PlayerState.PAUSED);
                return;
            }

            if (_state == PlayerState.PLAYING || _state == PlayerState.BUFFERING) {
                _pause_requested = true;
                flush_before_pause ();
                _play.pause ();
                set_state (PlayerState.PAUSED);
            }
        }

        public void stop () {
            if (_disposed) {
                return;
            }

            if (_play != null) {
                _play.stop ();
            }
            _position_us = 0;
            _buffering_active = false;
            _pause_requested = false;
            _pause_flush_needed = false;
            _pending_seek_us = -1;
            cancel_coalesced_seek ();
            _last_seek_target_us = -1;
            _seek_guard_until_us = 0;
            _last_seek_sent_us = 0;
            _has_played = false;
            _restore_pause_pending = false;
            _restore_pending = false;
            _restore_scheduled = false;
            position_changed (0);
            set_state (PlayerState.IDLE);
        }

        public void seek (int64 position_us) {
            if (_disposed || _play == null || _media_info == null) {
                return;
            }

            int64 target = position_us < 0 ? 0 : position_us;
            if (_duration_us > 0 && target > _duration_us) {
                target = _duration_us;
            }

            int64 now = GLib.get_monotonic_time ();
            // Repeated requests for the same absolute target (typical for
            // key-repeat) must not restart the decoder again. Do not dedupe
            // while a different target is still coalesced, otherwise the
            // timer would later send the superseded target.
            if (target == _last_seek_target_us &&
                _coalesced_seek_us < 0 &&
                now - _last_seek_sent_us < 250000) {
                _position_us = target;
                position_changed (target);
                return;
            }

            if (!can_seek_now ()) {
                _pending_seek_us = target;
                _position_us = target;
                position_changed (target);
                return;
            }

            _pending_seek_us = -1;
            dispatch_seek (target);
            _position_us = target;
            position_changed (target);
        }

        /**
         * Sends a seek now, or keeps only the latest target when another seek
         * was sent less than SEEK_COALESCE_WINDOW_US ago.
         */
        private void dispatch_seek (int64 target) {
            int64 now = GLib.get_monotonic_time ();
            if (now - _last_seek_sent_us < SEEK_COALESCE_WINDOW_US) {
                _coalesced_seek_us = target;
                if (_coalesce_timeout_id == 0) {
                    uint delay = (uint) ((SEEK_COALESCE_WINDOW_US -
                                          (now - _last_seek_sent_us)) / 1000) + 1;
                    _coalesce_timeout_id = GLib.Timeout.add (delay, () => {
                        _coalesce_timeout_id = 0;
                        if (_disposed || _play == null) {
                            _coalesced_seek_us = -1;
                            return false;
                        }
                        int64 pending = _coalesced_seek_us;
                        _coalesced_seek_us = -1;
                        if (pending >= 0) {
                            send_seek_now (pending);
                        }
                        return false;
                    });
                }
                return;
            }
            send_seek_now (target);
        }

        private void send_seek_now (int64 target) {
            _last_seek_sent_us = GLib.get_monotonic_time ();
            _last_seek_target_us = target;
            _seek_guard_until_us = _last_seek_sent_us + SEEK_POSITION_GUARD_US;
            seek_pipeline (target);
        }

        private void cancel_coalesced_seek () {
            if (_coalesce_timeout_id != 0) {
                GLib.Source.remove (_coalesce_timeout_id);
                _coalesce_timeout_id = 0;
            }
            _coalesced_seek_us = -1;
        }

        /**
         * Sending a seek to a pipeline that is still prerolling (ASYNC state
         * change) can block or stall playbin3. Defer those seeks until a
         * PAUSED/PLAYING state is reached.
         */
        private bool can_seek_now () {
            if (_play == null) {
                return false;
            }
            if (_state == PlayerState.OPENING ||
                _state == PlayerState.BUFFERING ||
                !_has_played) {
                return false;
            }
            var pipeline = _play.get_pipeline ();
            if (pipeline == null) {
                return false;
            }
            Gst.State state;
            Gst.State pending;
            var result = pipeline.get_state (out state, out pending, 0);
            if (result == Gst.StateChangeReturn.ASYNC) {
                return false;
            }
            return state == Gst.State.PAUSED || state == Gst.State.PLAYING;
        }

        private void maybe_apply_pending_seek () {
            if (_pending_seek_us < 0 || _disposed || _play == null) {
                return;
            }
            if (!can_seek_now ()) {
                return;
            }
            int64 target = _pending_seek_us;
            _pending_seek_us = -1;
            send_seek_now (target);
            _position_us = target;
            position_changed (target);

            if (_restore_pause_pending) {
                _restore_pause_pending = false;
                GLib.Idle.add (() => {
                    if (!_disposed && _state == PlayerState.PLAYING) {
                        pause ();
                    }
                    return false;
                });
            }
        }

        /**
         * Direct pipeline position query, in microseconds.
         *
         * Diagnostic/benchmark helper: GstPlay publishes position updates on a
         * timer, so the last emitted value can lag behind the pipeline.
         * Returns -1 when no pipeline or position is available.
         */
        public int64 pipeline_position_us () {
            if (_play == null) {
                return -1;
            }
            var pipeline = _play.get_pipeline ();
            if (pipeline == null) {
                return -1;
            }
            int64 position_ns = 0;
            if (!pipeline.query_position (Gst.Format.TIME, out position_ns) ||
                position_ns < 0) {
                return -1;
            }
            return position_ns / 1000;
        }

        public SinkProbeResult probe_video_sink () {
            if (_sink_probe_result == null) {
                _sink_probe_result = sink_probe.probe ();
            }
            return _sink_probe_result;
        }

        public void set_audio_track (string? id) {
            if (_disposed || _play == null) {
                return;
            }

            if (id == null) {
                int fallback = default_audio_index ();
                if (fallback >= 0) {
                    _play.set_audio_track (fallback);
                }
                if (_current_audio_track_id != null) {
                    _current_audio_track_id = null;
                    mark_default_tracks ();
                    tracks_changed ();
                }
                return;
            }

            int index = find_audio_index (id);
            if (index < 0) {
                // Contract: unknown ids are ignored.
                return;
            }

            _play.set_audio_track (index);
            if (_current_audio_track_id != id) {
                _current_audio_track_id = id;
                mark_default_tracks ();
                tracks_changed ();
            }
        }

        public void set_subtitle_track (string? id) {
            if (_disposed) {
                return;
            }

            if (id == null) {
                // Contract: null only hides; it does not forget the selected
                // track id.
                subtitles_visible = false;
                return;
            }

            if (_play == null) {
                return;
            }

            int index = find_subtitle_index (id);
            if (index < 0) {
                return;
            }

            _play.set_subtitle_track (index);
            _play.set_subtitle_track_enabled (true);
            _subtitles_visible = true;
            _current_subtitle_track_id = id;
            mark_default_tracks ();
            tracks_changed ();
            subtitle_changed ();
        }

        public void load_subtitle (string uri) {
            if (_disposed) {
                return;
            }

            if (_play == null || _media_info == null) {
                error_occurred (new PlayerErrorInfo (
                    PlayerErrorCode.INTERNAL,
                    _("Open a media file before loading a subtitle."),
                    null,
                    true,
                    false));
                return;
            }

            var file = GLib.File.new_for_uri (uri);
            if (!file.query_exists ()) {
                error_occurred (new PlayerErrorInfo (
                    PlayerErrorCode.FILE_NOT_FOUND,
                    _("The subtitle file does not exist."),
                    uri,
                    true,
                    false));
                return;
            }

            _before_external_subtitle_ids = collect_subtitle_ids ();
            _external_subtitle_stream_id = null;
            _external_subtitle_uri = uri;
            _external_subtitle_pending = true;
            _subtitles_visible = true;

            _play.set_subtitle_uri (uri);
            _play.set_subtitle_track_enabled (true);

            subtitle_changed ();
        }

        public void clear_subtitle () {
            if (_disposed) {
                return;
            }

            if (_play != null) {
                _play.set_subtitle_uri (null);
                _play.set_subtitle_track_enabled (false);
            }

            bool changed = _current_subtitle_track_id != null ||
                           _subtitles_visible ||
                           _external_subtitle_uri != null;
            _external_subtitle_uri = null;
            _external_subtitle_pending = false;
            _before_external_subtitle_ids = {};
            _external_subtitle_stream_id = null;
            _current_subtitle_track_id = null;
            _subtitles_visible = false;

            if (changed) {
                mark_default_tracks ();
                tracks_changed ();
                subtitle_changed ();
            }
        }

        /**
         * Stops the pipeline, disconnects the adapter and releases the sink
         * in the documented shutdown order:
         * stop -> disconnect -> release sink/player.
         */
        public void shutdown () {
            if (_disposed) {
                return;
            }
            _disposed = true;
            _restore_pending = false;
            _restore_scheduled = false;
            cancel_coalesced_seek ();

            teardown_play ();
            _video_surface.release (false);
            _adapter = null;
        }

        /**
         * Seeks the pipeline with a flushing accurate seek.
         *
         * Flushing discards queued buffers immediately instead of draining
         * them first: on a long-GOP 1080p sample a non-flushing accurate seek
         * needed ~0.75-0.85 s to reach the target frame, while a flushing
         * seek lands in ~0.2 s worst case and ~1-2 ms when the target is a
         * keyframe. Flushing also returns without blocking the GTK main loop
         * for the whole decode, unlike the old non-flushing path.
         *
         * The seek itself is accurate for a committed position. Interactive
         * scrubbing can use faster keyframe seeks later without changing this
         * contract.
         */
        private bool seek_pipeline (int64 position_us) {
            if (_play == null) {
                return false;
            }
            var pipeline = _play.get_pipeline ();
            if (pipeline == null) {
                return false;
            }
            int64 target = position_us < 0 ? 0 : position_us;
            Gst.State pipeline_state;
            Gst.State pipeline_pending;
            pipeline.get_state (out pipeline_state, out pipeline_pending, 0);
            bool paused = pipeline_state == Gst.State.PAUSED;
            // A non-flushing seek on a paused playbin3 can block the caller
            // indefinitely. Flushing is safe while paused, but playbin3 may
            // then report BUFFERING/PLAYING even though the user paused, so
            // PAUSED is re-asserted directly afterwards.
            bool ok = pipeline.seek (
                _rate,
                Gst.Format.TIME,
                Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE,
                Gst.SeekType.SET, target * 1000,
                Gst.SeekType.NONE, 0);
            if (ok) {
                if (paused) {
                    _pause_requested = true;
                    if (_play != null) {
                        _play.pause ();
                    }
                } else {
                    _pause_flush_needed = false;
                }
            }
            return ok;
        }

        /**
         * Changes the playback rate through a flushing pipeline seek.
         *
         * GstPlay.set_rate() performs its own flushing seek, but it cannot
         * recover once the pipeline has been seeked at the element level: the
         * next rate change leaves playbin3 in PLAYING with a frozen clock.
         * Seeking the pipeline directly works before and after other seeks.
         */
        private void apply_rate (double rate) {
            if (_play == null) {
                return;
            }
            var pipeline = _play.get_pipeline ();
            if (pipeline == null) {
                _play.set_rate (rate);
                return;
            }

            int64 position_ns = 0;
            if (!pipeline.query_position (Gst.Format.TIME, out position_ns) ||
                position_ns < 0) {
                _play.set_rate (rate);
                return;
            }

            bool ok = pipeline.seek (
                rate,
                Gst.Format.TIME,
                Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE,
                Gst.SeekType.SET, position_ns,
                Gst.SeekType.NONE, 0);
            if (!ok) {
                _play.set_rate (rate);
            } else {
                _pause_flush_needed = true;
            }
        }

        /**
         * Flushes the pipeline at its current position before pausing.
         *
         * Without this, GStreamer 1.28 playbin3 can remain in PLAYING with a
         * frozen clock after "seek, wait, pause", so the next play() never
         * advances. A flushing seek keeps the playback rate and makes the
         * following pause transition complete normally.
         */
        private void flush_before_pause () {
            if (!_pause_flush_needed || _play == null) {
                return;
            }
            _pause_flush_needed = false;

            var pipeline = _play.get_pipeline ();
            if (pipeline == null) {
                return;
            }

            int64 position_ns = 0;
            if (!pipeline.query_position (Gst.Format.TIME, out position_ns) ||
                position_ns < 0) {
                return;
            }

            pipeline.seek (
                _rate,
                Gst.Format.TIME,
                Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE,
                Gst.SeekType.SET, position_ns,
                Gst.SeekType.NONE, 0);
        }

        private bool create_pipeline (string uri) {
            if (!_video_surface.create ()) {
                set_error (new PlayerErrorInfo (
                    PlayerErrorCode.MISSING_VIDEO_SINK,
                    _("Video output is unavailable. Install the gst-plugin-gtk4 package."),
                    "gtk4paintablesink was not found in the GStreamer registry.",
                    true,
                    false));
                return false;
            }

            var play = new Gst.Play.Play (null);
            _play = play;

            var pipeline = play.get_pipeline ();
            if (pipeline == null) {
                set_error (new PlayerErrorInfo (
                    PlayerErrorCode.INTERNAL,
                    _("Could not create the playback pipeline."),
                    null,
                    false,
                    false));
                return false;
            }

            // gtk4paintablesink has rank NONE: it must be assigned explicitly.
            // autovideosink is never used because it can create a separate
            // XWayland window and cannot be embedded in Gtk.Picture.
            pipeline.set ("video-sink", _video_surface.sink);

            play.set_volume (_volume);
            play.set_mute (_mute);
            play.set_rate (_rate);
            _pending_rate_apply = false;

            _adapter = new Gst.Play.SignalAdapter (play);
            connect_adapter ();

            play.set_uri (uri);
            if (_external_subtitle_uri != null) {
                play.set_subtitle_uri (_external_subtitle_uri);
                play.set_subtitle_track_enabled (_subtitles_visible);
            }

            // Prepare (preroll) without starting playback. play() starts it.
            play.pause ();
            return true;
        }

        private void connect_adapter () {
            if (_adapter == null) {
                return;
            }
            var adapter = _adapter;

            _id_position = adapter.position_updated.connect (on_position_updated);
            _id_duration = adapter.duration_changed.connect (on_duration_changed);
            _id_buffering = adapter.buffering.connect (on_buffering);
            _id_state = adapter.state_changed.connect (on_play_state_changed);
            _id_media_info = adapter.media_info_updated.connect (on_media_info_updated);
            _id_dimensions = adapter.video_dimensions_changed.connect (
                on_video_dimensions_changed);
            _id_eos = adapter.end_of_stream.connect (on_end_of_stream);
            _id_error = adapter.error.connect (on_adapter_error);
        }

        private void disconnect_adapter () {
            if (_adapter == null) {
                return;
            }
            if (_id_position != 0) _adapter.disconnect (_id_position);
            if (_id_duration != 0) _adapter.disconnect (_id_duration);
            if (_id_buffering != 0) _adapter.disconnect (_id_buffering);
            if (_id_state != 0) _adapter.disconnect (_id_state);
            if (_id_media_info != 0) _adapter.disconnect (_id_media_info);
            if (_id_dimensions != 0) _adapter.disconnect (_id_dimensions);
            if (_id_eos != 0) _adapter.disconnect (_id_eos);
            if (_id_error != 0) _adapter.disconnect (_id_error);

            _id_position = 0;
            _id_duration = 0;
            _id_buffering = 0;
            _id_state = 0;
            _id_media_info = 0;
            _id_dimensions = 0;
            _id_eos = 0;
            _id_error = 0;
        }

        private void teardown_play () {
            _tearing_down = true;

            var play = _play;
            if (play != null) {
                play.stop ();
            }

            disconnect_adapter ();
            _adapter = null;
            _play = null;

            _tearing_down = false;
        }

        private void on_position_updated (uint64 position) {
            if (_disposed || _tearing_down || _pending_seek_us >= 0) {
                return;
            }
            int64 value = MediaProbe.clock_to_us ((Gst.ClockTime) position);
            if (value < 0) {
                return;
            }
            if (_state == PlayerState.IDLE || _state == PlayerState.ERROR) {
                return;
            }

            int64 now = GLib.get_monotonic_time ();
            if (_last_seek_target_us >= 0) {
                if (now > _seek_guard_until_us) {
                    _last_seek_target_us = -1;
                } else {
                    // Ignore updates that still describe the old position on
                    // either side of the requested target.
                    int64 low = _last_seek_target_us - 400000;
                    int64 high = _last_seek_target_us + 1500000;
                    if (value < low || value > high) {
                        return;
                    }
                    _last_seek_target_us = -1;
                }
            }

            if (value == _position_us) {
                return;
            }
            _position_us = value;
            position_changed (value);
        }

        private void on_duration_changed (uint64 duration) {
            if (_disposed || _tearing_down) {
                return;
            }
            int64 value = MediaProbe.clock_to_us ((Gst.ClockTime) duration);
            if (value <= 0) {
                return;
            }
            bool changed = value != _duration_us;
            _duration_us = value;
            if (_media_info != null) {
                _media_info.duration_us = value;
            }
            if (changed) {
                duration_changed (value);
                media_info_changed ();
            }
        }

        private void on_buffering (int percent) {
            if (_disposed || _tearing_down || _pause_requested) {
                return;
            }

            buffering (percent);
            if (percent < 100) {
                if (!_buffering_active) {
                    _pre_buffering_state = _state;
                }
                _buffering_active = true;
                if (_state == PlayerState.PLAYING || _state == PlayerState.PAUSED) {
                    set_state (PlayerState.BUFFERING);
                }
            } else {
                _buffering_active = false;
                if (_state == PlayerState.BUFFERING) {
                    set_state (_pre_buffering_state);
                }
                maybe_apply_pending_seek ();
            }
        }

        private void on_play_state_changed (Gst.Play.State state) {
            if (_disposed || _tearing_down) {
                return;
            }

            if (_pause_requested) {
                if (state == Gst.Play.State.PAUSED) {
                    _pause_requested = false;
                    _buffering_active = false;
                } else if (state != Gst.Play.State.STOPPED) {
                    // The pause flush briefly re-enters PLAYING/BUFFERING.
                    return;
                } else {
                    _pause_requested = false;
                }
            }

            switch (state) {
                case Gst.Play.State.STOPPED:
                    // OPENING/ENDED/ERROR are meaningful application states
                    // that must not be overwritten by playbin's idle state.
                    if (_state != PlayerState.OPENING &&
                        _state != PlayerState.ENDED &&
                        _state != PlayerState.ERROR) {
                        set_state (PlayerState.IDLE);
                    }
                    break;

                case Gst.Play.State.BUFFERING:
                    _buffering_active = true;
                    set_state (PlayerState.BUFFERING);
                    break;

                case Gst.Play.State.PAUSED:
                    if (_buffering_active) {
                        set_state (PlayerState.BUFFERING);
                    } else {
                        set_state (PlayerState.PAUSED);
                    }
                    maybe_restore_after_retry ();
                    maybe_apply_pending_seek ();
                    break;

                case Gst.Play.State.PLAYING:
                    _buffering_active = false;
                    _has_played = true;
                    set_state (PlayerState.PLAYING);
                    maybe_apply_pending_seek ();
                    break;
            }
        }

        private void on_media_info_updated (Gst.Play.MediaInfo info) {
            if (_disposed || _tearing_down || _media_info == null) {
                return;
            }

            Gst.Element? pipeline = _play != null ? _play.get_pipeline () : null;
            _media_probe.update_media_info (_media_info, info, pipeline);
            _duration_us = _media_info.duration_us;

            update_tracks (info);
            mark_default_tracks ();
            tracks_changed ();
            subtitle_changed ();

            media_info_changed ();
            duration_changed (_duration_us);
            schedule_decoder_refresh ();
        }

        private void on_video_dimensions_changed (uint width, uint height) {
            if (_disposed || _tearing_down || _media_info == null) {
                return;
            }
            if (width > 0 && height > 0 &&
                (_media_info.video_width != (int) width ||
                 _media_info.video_height != (int) height)) {
                _media_info.video_width = (int) width;
                _media_info.video_height = (int) height;
                media_info_changed ();
            }
        }

        private void on_end_of_stream () {
            if (_disposed || _tearing_down) {
                return;
            }
            _last_seek_target_us = -1;
            if (_duration_us > 0) {
                _position_us = _duration_us;
                position_changed (_position_us);
            }
            set_state (PlayerState.ENDED);
            end_of_stream ();
        }

        private void on_adapter_error (GLib.Error err, Gst.Structure details) {
            if (_disposed || _tearing_down) {
                return;
            }

            var info = map_error (err, details);

            // A bad external subtitle must not tear down working A/V.
            if (_external_subtitle_uri != null &&
                looks_like_subtitle_error (err, details)) {
                if (_play != null) {
                    _play.set_subtitle_uri (null);
                    _play.set_subtitle_track_enabled (false);
                }
                _external_subtitle_uri = null;
                _external_subtitle_pending = false;
                _before_external_subtitle_ids = {};
                _external_subtitle_stream_id = null;
                _current_subtitle_track_id = null;
                _subtitles_visible = false;
                _error = info;
                error_occurred (info);
                mark_default_tracks ();
                tracks_changed ();
                subtitle_changed ();
                return;
            }

            if (!_retry_attempted && should_retry_with_software (info)) {
                _retry_attempted = true;
                retry_in_software_mode (err, details, info);
                return;
            }

            set_error (info);
        }

        private void retry_in_software_mode (GLib.Error err, Gst.Structure details,
                                             PlayerErrorInfo info) {
            if (_media_info == null) {
                return;
            }

            int64 resume_at = _position_us;
            if (_play != null) {
                int64 current = MediaProbe.clock_to_us (_play.get_position ());
                if (current > 0) {
                    resume_at = current;
                }
            }
            bool was_playing = _state == PlayerState.PLAYING ||
                               _state == PlayerState.BUFFERING;

            // Demote only the decoder that actually failed. If the pipeline
            // no longer exposes it, fall back to the active video decoder.
            Gst.Element? error_pipeline = _play != null ? _play.get_pipeline () : null;
            string? failing_instance = failing_element_name (details);
            if (failing_instance == null) {
                failing_instance = failing_element_from_message (err.message);
            }

            string? failing_factory = null;
            if (failing_instance != null) {
                failing_factory = _media_probe.factory_name_for_element (
                    error_pipeline, failing_instance);
                if (failing_factory == null) {
                    failing_factory = guess_factory_name (failing_instance);
                }
            }

            if (failing_factory != null) {
                // Only decoder rank changes can turn a hardware failure into
                // a software retry. Demoting a demuxer/parser would just make
                // the file unplayable.
                if (HardwareDecoderPolicy.is_hardware_decoder_factory (
                        failing_factory)) {
                    _decoder_policy.demote_factory (failing_factory);
                }
            } else if (info.code == PlayerErrorCode.DECODE_FAILED) {
                // Unknown failing element after a decode error: demote the
                // actual video decoder, never the whole hardware family.
                var decoder = _media_probe.detect_video_decoder (error_pipeline);
                if (decoder != null && decoder.hardware) {
                    _decoder_policy.demote_factory (decoder.name);
                }
            }

            if (_external_subtitle_uri != null) {
                // The recreated pipeline assigns a new stream index to the
                // external subtitle; diff again against embedded tracks only.
                _before_external_subtitle_ids = collect_subtitle_ids ();
                _external_subtitle_stream_id = null;
                _external_subtitle_pending = true;
            }

            _pending_seek_us = -1;
            _has_played = false;
            _software_fallback_active = true;
            _restore_pending = true;
            _restore_scheduled = false;
            _restore_position_us = resume_at < 0 ? 0 : resume_at;
            _restore_playing = was_playing;

            string uri = _media_info.uri;
            set_state (PlayerState.OPENING);
            teardown_play ();

            if (!create_pipeline (uri)) {
                _restore_pending = false;
                _restore_scheduled = false;
            }
        }

        private void maybe_restore_after_retry () {
            if (!_restore_pending || _restore_scheduled || _play == null) {
                return;
            }

            _restore_scheduled = true;
            GLib.Idle.add (() => {
                _restore_scheduled = false;
                if (_disposed || _play == null || !_restore_pending) {
                    return false;
                }

                int64 target = _restore_position_us;
                bool should_play = _restore_playing;
                _restore_pending = false;
                _restore_position_us = 0;
                _restore_playing = false;

                if (target > 0) {
                    _pending_seek_us = target;
                    _position_us = target;
                    position_changed (target);
                }
                if (should_play) {
                    _play.play ();
                    set_state (PlayerState.PLAYING);
                } else if (target > 0) {
                    _restore_pause_pending = true;
                    _play.play ();
                    set_state (PlayerState.PLAYING);
                } else {
                    set_state (PlayerState.PAUSED);
                }
                return false;
            });
        }

        private void schedule_decoder_refresh () {
            if (_decoder_refresh_scheduled || _disposed || _play == null) {
                return;
            }
            _decoder_refresh_scheduled = true;
            GLib.Idle.add (() => {
                _decoder_refresh_scheduled = false;
                refresh_decoder_info ();
                return false;
            });
        }

        private void refresh_decoder_info () {
            if (_disposed || _play == null || _media_info == null) {
                return;
            }
            var decoder = _media_probe.detect_video_decoder (_play.get_pipeline ());
            if (decoder == null) {
                return;
            }

            bool changed = _media_info.decoder_name != decoder.name ||
                           _media_info.hardware_decoded != decoder.hardware;
            _media_info.decoder_name = decoder.name;
            _media_info.hardware_decoded = decoder.hardware;
            if (changed) {
                media_info_changed ();
            }
        }

        private void update_tracks (Gst.Play.MediaInfo info) {
            _audio_tracks.remove_all ();
            _subtitle_tracks.remove_all ();

            unowned GLib.List<Gst.Play.AudioInfo> audio_streams =
                info.get_audio_streams ();
            if (audio_streams != null) {
                for (unowned GLib.List<Gst.Play.AudioInfo> l = audio_streams;
                     l != null; l = l.next) {
                    var stream = l.data;
                    string id = stream.get_index ().to_string ();
                    string language = stream.get_language () ?? "";
                    if (language.length == 0) {
                        language = MediaProbe.track_language (stream.get_tags ());
                    }
                    string codec = stream.get_codec () ?? "";
                    var track = new TrackInfo (
                        id,
                        MediaProbe.track_title (stream.get_tags ()),
                        language,
                        codec,
                        false);
                    _audio_tracks.append (track);
                }
            }

            unowned GLib.List<Gst.Play.SubtitleInfo> subtitle_streams =
                info.get_subtitle_streams ();
            bool external_found = false;
            if (subtitle_streams != null) {
                for (unowned GLib.List<Gst.Play.SubtitleInfo> l = subtitle_streams;
                     l != null; l = l.next) {
                    var stream = l.data;
                    string stream_id = stream.get_index ().to_string ();
                    bool is_external = false;
                    if (!external_found &&
                        _external_subtitle_pending &&
                        !contains_id (_before_external_subtitle_ids, stream_id)) {
                        is_external = true;
                    } else if (!external_found &&
                               _external_subtitle_stream_id == stream_id) {
                        is_external = true;
                    }
                    if (is_external) {
                        external_found = true;
                        _external_subtitle_stream_id = stream_id;
                    }
                    string id = is_external
                        ? EXTERNAL_SUBTITLE_ID : stream_id;
                    string language = stream.get_language () ?? "";
                    if (language.length == 0) {
                        language = MediaProbe.track_language (stream.get_tags ());
                    }
                    string codec = stream.get_codec () ?? "";
                    var track = new TrackInfo (
                        id,
                        MediaProbe.track_title (stream.get_tags ()),
                        language,
                        codec,
                        false);
                    _subtitle_tracks.append (track);
                }
            }

            if (_play != null && _current_audio_track_id == null) {
                var current_audio = _play.get_current_audio_track ();
                if (current_audio != null) {
                    _default_audio_track_id =
                        current_audio.get_index ().to_string ();
                }
            }

            if (_external_subtitle_pending) {
                if (_external_subtitle_stream_id != null) {
                    _current_subtitle_track_id = EXTERNAL_SUBTITLE_ID;
                    _subtitles_visible = true;
                    if (_play != null) {
                        _play.set_subtitle_track (
                            int.parse (_external_subtitle_stream_id));
                    }
                }
                _external_subtitle_pending = false;
            } else if (_play != null) {
                var current = _play.get_current_subtitle_track ();
                if (current != null) {
                    string actual = current.get_index ().to_string ();
                    _current_subtitle_track_id =
                        (external_subtitle_stream_id () == actual)
                        ? EXTERNAL_SUBTITLE_ID : actual;
                    if (_default_subtitle_track_id == null) {
                        _default_subtitle_track_id =
                            _current_subtitle_track_id;
                    }
                } else if (_current_subtitle_track_id != null &&
                           find_subtitle_index (_current_subtitle_track_id) < 0) {
                    _current_subtitle_track_id = null;
                }
            }

            // Drop stale selections after a media/stream replacement.
            if (_current_audio_track_id != null &&
                find_audio_index (_current_audio_track_id) < 0) {
                _current_audio_track_id = null;
            }
            if (_current_subtitle_track_id != null &&
                find_subtitle_index (_current_subtitle_track_id) < 0) {
                _current_subtitle_track_id = null;
            }
            if (_default_audio_track_id != null &&
                find_audio_index (_default_audio_track_id) < 0) {
                _default_audio_track_id = null;
            }
            if (_default_subtitle_track_id != null &&
                find_subtitle_index (_default_subtitle_track_id) < 0) {
                _default_subtitle_track_id = null;
            }
        }

        private void reset_track_state () {
            bool tracks_had_items = _audio_tracks.get_n_items () > 0 ||
                                    _subtitle_tracks.get_n_items () > 0;
            bool subtitle_state_changed = _current_subtitle_track_id != null ||
                                         !_subtitles_visible;

            _audio_tracks.remove_all ();
            _subtitle_tracks.remove_all ();
            _current_audio_track_id = null;
            _current_subtitle_track_id = null;
            _default_audio_track_id = null;
            _default_subtitle_track_id = null;
            _external_subtitle_stream_id = null;
            _subtitles_visible = true;

            if (tracks_had_items) {
                tracks_changed ();
            }
            if (subtitle_state_changed) {
                subtitle_changed ();
            }
        }

        private void mark_default_tracks () {
            for (uint i = 0; i < _audio_tracks.get_n_items (); i++) {
                var track = (TrackInfo) _audio_tracks.get_item (i);
                if (_default_audio_track_id != null) {
                    track.is_default = track.id == _default_audio_track_id;
                } else {
                    track.is_default = i == 0;
                }
            }
            for (uint i = 0; i < _subtitle_tracks.get_n_items (); i++) {
                var track = (TrackInfo) _subtitle_tracks.get_item (i);
                if (_default_subtitle_track_id != null) {
                    track.is_default = track.id == _default_subtitle_track_id;
                } else {
                    track.is_default = track.id == _current_subtitle_track_id;
                }
            }
        }

        private int default_audio_index () {
            if (_audio_tracks.get_n_items () == 0) {
                return -1;
            }
            if (_default_audio_track_id != null) {
                return int.parse (_default_audio_track_id);
            }
            var first = (TrackInfo) _audio_tracks.get_item (0);
            return int.parse (first.id);
        }

        private int find_audio_index (string id) {
            for (uint i = 0; i < _audio_tracks.get_n_items (); i++) {
                var track = (TrackInfo) _audio_tracks.get_item (i);
                if (track.id == id) {
                    return int.parse (track.id);
                }
            }
            return -1;
        }

        private int find_subtitle_index (string id) {
            if (id == EXTERNAL_SUBTITLE_ID) {
                return _external_subtitle_stream_id != null
                    ? int.parse (_external_subtitle_stream_id) : -1;
            }
            for (uint i = 0; i < _subtitle_tracks.get_n_items (); i++) {
                var track = (TrackInfo) _subtitle_tracks.get_item (i);
                if (track.id == id) {
                    return int.parse (track.id);
                }
            }
            return -1;
        }

        private string? external_subtitle_stream_id () {
            return _external_subtitle_stream_id;
        }

        private string[] collect_subtitle_ids () {
            string[] ids = {};
            for (uint i = 0; i < _subtitle_tracks.get_n_items (); i++) {
                var track = (TrackInfo) _subtitle_tracks.get_item (i);
                ids += track.id;
            }
            return ids;
        }

        private static bool contains_id (string[] ids, string id) {
            foreach (var candidate in ids) {
                if (candidate == id) {
                    return true;
                }
            }
            return false;
        }

        private void set_state (PlayerState state) {
            if (_disposed || _state == state) {
                return;
            }
            _state = state;
            state_changed (state);
        }

        private void set_error (PlayerErrorInfo info) {
            _error = info;
            set_state (PlayerState.ERROR);
            error_occurred (info);
        }

        private bool should_retry_with_software (PlayerErrorInfo info) {
            switch (info.code) {
                case PlayerErrorCode.DECODE_FAILED:
                case PlayerErrorCode.SINK_FAILED:
                case PlayerErrorCode.UNSUPPORTED_FORMAT:
                    return true;
                default:
                    return false;
            }
        }

        private static bool looks_like_subtitle_error (GLib.Error err,
                                                       Gst.Structure details) {
            var message = err.message ?? "";
            if (message.down ().contains ("subtitle") ||
                message.down ().contains ("subparse")) {
                return true;
            }
            var text = details.to_string ();
            if (text != null &&
                (text.down ().contains ("subtitle") ||
                 text.down ().contains ("subparse") ||
                 text.down ().contains ("ssaparse"))) {
                return true;
            }
            return false;
        }

        private static string? failing_element_name (Gst.Structure details) {
            string[] keys = { "element", "element-name", "failed-element", "source-element" };
            foreach (var key in keys) {
                if (details.has_field (key)) {
                    var value = details.get_string (key);
                    if (value != null && value.length > 0) {
                        return leaf_element_name (value);
                    }
                }
            }
            return null;
        }

        private static string? failing_element_from_message (string? message) {
            if (message == null) {
                return null;
            }
            const string marker = "from element ";
            int start = message.index_of (marker);
            if (start < 0) {
                return null;
            }
            start += marker.length;
            // Element paths contain internal ':' separators, so terminate at
            // the ": " that precedes the human-readable error text.
            int end = message.index_of (": ", start);
            if (end <= start) {
                return null;
            }
            return leaf_element_name (message.substring (start, end - start));
        }

        private static string? leaf_element_name (string element_path) {
            int slash = element_path.last_index_of ("/");
            var leaf = slash >= 0 ? element_path.substring (slash + 1) : element_path;
            int colon = leaf.index_of (":");
            if (colon >= 0) {
                leaf = leaf.substring (colon + 1);
            }
            leaf = leaf.strip ();
            return leaf.length > 0 ? leaf : null;
        }

        private static string? guess_factory_name (string instance_name) {
            if (Gst.ElementFactory.find (instance_name) != null) {
                return instance_name;
            }

            string candidate = instance_name;
            while (candidate.length > 0 &&
                   candidate[candidate.length - 1].isdigit ()) {
                candidate = candidate.substring (0, candidate.length - 1);
            }
            if (Gst.ElementFactory.find (candidate) != null) {
                return candidate;
            }

            int dash = candidate.last_index_of ("-");
            if (dash > 0) {
                candidate = candidate.substring (0, dash);
                if (Gst.ElementFactory.find (candidate) != null) {
                    return candidate;
                }
            }
            return null;
        }

        private static PlayerErrorCode classify_error (GLib.Error err,
                                                      Gst.Structure details) {
            var message = (err.message ?? "").down ();
            if (message.contains ("gtk4paintablesink") ||
                message.contains ("paintable sink")) {
                return PlayerErrorCode.MISSING_VIDEO_SINK;
            }
            if (err.matches (Gst.CoreError.quark (), Gst.CoreError.MISSING_PLUGIN)) {
                return PlayerErrorCode.MISSING_PLUGIN;
            }
            if (err.matches (Gst.ResourceError.quark (),
                             Gst.ResourceError.NOT_FOUND)) {
                return PlayerErrorCode.FILE_NOT_FOUND;
            }
            if (err.matches (Gst.ResourceError.quark (),
                             Gst.ResourceError.NOT_AUTHORIZED) ||
                err.matches (Gst.ResourceError.quark (),
                             Gst.ResourceError.OPEN_READ) ||
                err.matches (Gst.ResourceError.quark (),
                             Gst.ResourceError.OPEN_READ_WRITE)) {
                return PlayerErrorCode.PERMISSION_DENIED;
            }
            if (err.matches (Gst.StreamError.quark (),
                             Gst.StreamError.CODEC_NOT_FOUND) ||
                err.matches (Gst.StreamError.quark (),
                             Gst.StreamError.TYPE_NOT_FOUND) ||
                err.matches (Gst.StreamError.quark (),
                             Gst.StreamError.FORMAT)) {
                return PlayerErrorCode.UNSUPPORTED_FORMAT;
            }
            if (err.matches (Gst.StreamError.quark (),
                             Gst.StreamError.DECODE)) {
                return PlayerErrorCode.DECODE_FAILED;
            }
            if (err.matches (Gst.CoreError.quark (),
                             Gst.CoreError.NEGOTIATION) ||
                err.matches (Gst.CoreError.quark (),
                             Gst.CoreError.STATE_CHANGE)) {
                if (message.contains ("sink") ||
                    message.contains ("dmabuf") ||
                    message.contains ("egl") ||
                    message.contains ("gl")) {
                    return PlayerErrorCode.SINK_FAILED;
                }
                return PlayerErrorCode.DECODE_FAILED;
            }
            var details_text = (details.to_string () ?? "").down ();
            var play_quark = GLib.Quark.from_string ("gst-play-error-quark");
            if (err.domain == play_quark) {
                // GstPlay wraps the original pipeline error in its own
                // domain, so recover the useful category from the details
                // structure (which still names the failing element).
                if (message.contains ("missing") ||
                    details_text.contains ("missing-plugin")) {
                    return PlayerErrorCode.MISSING_PLUGIN;
                }
                if (message.contains ("subtitle") ||
                    message.contains ("subparse") ||
                    details_text.contains ("subtitle") ||
                    details_text.contains ("subparse")) {
                    return PlayerErrorCode.DECODE_FAILED;
                }
                if (message.contains ("demux") ||
                    message.contains ("stream error") ||
                    details_text.contains ("demux") ||
                    details_text.contains ("stream error")) {
                    return PlayerErrorCode.UNSUPPORTED_FORMAT;
                }
                if (message.contains ("decode") ||
                    details_text.contains ("decode")) {
                    return PlayerErrorCode.DECODE_FAILED;
                }
                if (message.contains ("sink") || details_text.contains ("sink")) {
                    return PlayerErrorCode.SINK_FAILED;
                }
                return PlayerErrorCode.INTERNAL;
            }
            if (message.contains ("plugin")) {
                return PlayerErrorCode.MISSING_PLUGIN;
            }
            return PlayerErrorCode.INTERNAL;
        }

        private static string error_user_message (PlayerErrorCode code) {
            switch (code) {
                case PlayerErrorCode.FILE_NOT_FOUND:
                    return _("The media file does not exist or was removed.");
                case PlayerErrorCode.PERMISSION_DENIED:
                    return _("MediaL does not have permission to read this file.");
                case PlayerErrorCode.UNSUPPORTED_FORMAT:
                    return _("The media format is not supported by the installed GStreamer plugins.");
                case PlayerErrorCode.MISSING_PLUGIN:
                    return _("A required GStreamer plugin is missing.");
                case PlayerErrorCode.MISSING_VIDEO_SINK:
                    return _("Video output is unavailable. Install the gst-plugin-gtk4 package.");
                case PlayerErrorCode.DECODE_FAILED:
                    return _("Decoding failed. MediaL will try software decoding.");
                case PlayerErrorCode.SINK_FAILED:
                    return _("Video output failed. The GPU or DMABuf path may be unavailable.");
                case PlayerErrorCode.NETWORK_ERROR:
                    return _("A network error interrupted playback.");
                default:
                    return _("Playback failed.");
            }
        }

        private PlayerErrorInfo map_error (GLib.Error err, Gst.Structure details) {
            var mapped = classify_error (err, details);

            bool recoverable = mapped != PlayerErrorCode.INTERNAL &&
                               mapped != PlayerErrorCode.NONE;
            bool suggest_software = mapped == PlayerErrorCode.DECODE_FAILED ||
                                    mapped == PlayerErrorCode.UNSUPPORTED_FORMAT;

            string? technical = err.message;
            var detail_text = details.to_string ();
            if (detail_text != null && detail_text.length > 0) {
                if (technical != null && technical.length > 0) {
                    technical = "%s\n%s".printf (technical, detail_text);
                } else {
                    technical = detail_text;
                }
            }

            return new PlayerErrorInfo (
                mapped,
                error_user_message (mapped),
                technical,
                recoverable,
                suggest_software);
        }
    }
}

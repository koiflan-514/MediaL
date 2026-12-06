/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Seek/playback benchmark harness.
 *
 * Drives the real GstPlayerController with the real gtk4paintablesink inside a
 * mapped GTK window, then measures:
 *   - seek request -> first decoded buffer reaching the target PTS (pad probe)
 *   - seek request -> next paintable invalidation (frame handed to GTK)
 *   - seek request -> PlayerController.position_us reaching the target
 *   - stale position_changed emissions after a seek (slider jump-back)
 *   - seek storm: many requests in quick succession
 *   - steady playback CPU/RSS and sink rendered/dropped counters
 *
 * It is not part of the app and is only built for manual performance runs.
 */

using MediaL.Backend;

namespace MediaL.Bench {

    public class SeekBench : Gtk.Application {
        private string uri;
        private int64[] targets;
        private int trials = 3;
        private bool burst = false;
        private bool verbose = false;
        private int settle_ms = 1200;
        private bool steady_only = false;

        private GstPlayerController player;
        private Gtk.ApplicationWindow window;
        private Gtk.Picture picture;

        // Current trial.
        private int64 t_req = 0;
        private int64 t_sent = 0;
        private int64 target_us = 0;
        private int64 target_ns = 0;
        private int64 t_first_buf = -1;
        private int64 t_target_buf = -1;
        private int64 first_pts = -1;
        private int buffers_seen = 0;
        private bool segment_seen = false;
        private int64 t_invalidate = -1;
        private int64 t_pos_reach = -1;
        private int stale_updates = 0;
        private int pos_updates = 0;
        private bool trial_done = false;
        private uint trial_timeout_id = 0;

        // Scheduling.
        private int64 start_time = 0;
        private int64 first_frame_us = -1;
        private int next_trial = 0;
        private int next_target = 0;
        private bool started = false;
        private bool measuring = false;
        private bool finished = false;

        // Burst.
        private bool burst_active = false;
        private int burst_remaining = 0;
        private int64 burst_sent_sum_us = 0;
        private int64 burst_sent_max_us = 0;
        private int burst_stale_total = 0;
        private int64 burst_final_target = 0;
        private int64[] burst_targets = {};
        private int burst_index = 0;

        // Steady state.
        private int64 steady_start_time = 0;
        private int64 steady_cpu_start_us = 0;
        private int64 steady_rss_start_kb = 0;
        private uint64 steady_rendered_start = 0;
        private uint64 steady_dropped_start = 0;

        public SeekBench () {
            Object (
                application_id: "io.github.medial.MediaL.Bench",
                flags: ApplicationFlags.NON_UNIQUE
            );
        }

        protected override void activate () {
            window = new Gtk.ApplicationWindow (this);
            window.set_default_size (1280, 720);
            window.set_title ("MediaL seek bench");
            picture = new Gtk.Picture ();
            picture.set_content_fit (Gtk.ContentFit.CONTAIN);
            window.set_child (picture);
            window.present ();

            player = new GstPlayerController ();
            player.video_surface.video_paintable_changed.connect ((paintable) => {
                picture.set_paintable (paintable);
            });
            if (player.video_surface.video_paintable != null) {
                picture.set_paintable (player.video_surface.video_paintable);
            }

            player.state_changed.connect (on_state_changed);
            player.position_changed.connect (on_position_changed);

            start_time = GLib.get_monotonic_time ();
            player.open (uri);

            // The sink only exists after open() created the pipeline.
            attach_probe ();

            GLib.Timeout.add (50, () => {
                if (!started) {
                    player.play ();
                    started = true;
                    GLib.Timeout.add ((uint) settle_ms, () => {
                        on_ready_to_measure ();
                        return false;
                    });
                }
                return false;
            });
        }

        private void attach_probe () {
            var sink = player.video_surface.sink;
            if (sink == null) {
                print ("NO_SINK\n");
                return;
            }
            var pad = sink.get_static_pad ("sink");
            if (pad != null) {
                pad.add_probe (Gst.PadProbeType.BUFFER |
                               Gst.PadProbeType.EVENT_DOWNSTREAM,
                               on_sink_probe);
            }
            var paintable = player.video_surface.video_paintable;
            if (paintable != null) {
                paintable.invalidate_contents.connect (on_paintable_invalidate);
            }
        }

        private Gst.PadProbeReturn on_sink_probe (Gst.Pad pad, Gst.PadProbeInfo info) {
            if ((info.type & Gst.PadProbeType.EVENT_DOWNSTREAM) != 0) {
                var ev = info.get_event ();
                if (ev != null && ev.type == Gst.EventType.SEGMENT) {
                    unowned Gst.Segment segment;
                    ev.parse_segment (out segment);
                    if (t_req != 0 && !measuring) {
                        // A new segment marks the start of post-seek data;
                        // buffers before it still belong to the old position.
                        segment_seen = true;
                    }
                    return Gst.PadProbeReturn.OK;
                }
                return Gst.PadProbeReturn.OK;
            }
            if (t_req == 0 || !segment_seen) {
                return Gst.PadProbeReturn.OK;
            }
            var buf = info.get_buffer ();
            if (buf == null) {
                return Gst.PadProbeReturn.OK;
            }
            int64 now = GLib.get_monotonic_time ();
            if (first_frame_us < 0) {
                first_frame_us = now - start_time;
            }
            if (t_first_buf < 0) {
                t_first_buf = now - t_req;
                if (buf.pts != Gst.CLOCK_TIME_NONE) {
                    first_pts = (int64) buf.pts / 1000;
                }
            }
            buffers_seen++;
            if (buf.pts != Gst.CLOCK_TIME_NONE && t_target_buf < 0 &&
                (int64) buf.pts >= target_ns) {
                t_target_buf = now - t_req;
            }
            return Gst.PadProbeReturn.OK;
        }

        private void on_paintable_invalidate () {
            int64 now = GLib.get_monotonic_time ();
            if (first_frame_us < 0) {
                first_frame_us = now - start_time;
            }
            if (t_req == 0 || measuring || t_invalidate >= 0) {
                return;
            }
            t_invalidate = now - t_req;
        }

        private void on_position_changed (int64 position_us) {
            if (t_req == 0 || measuring) {
                return;
            }
            int64 now = GLib.get_monotonic_time ();
            int64 elapsed = now - t_req;
            pos_updates++;
            // The controller republishes the requested position synchronously
            // inside seek(); ignore that synthetic update.
            if (elapsed < 2000 && position_us == target_us) {
                return;
            }
            if (position_us < target_us - 300000) {
                stale_updates++;
                if (verbose) {
                    print ("STALE pos=%lld target=%lld elapsed=%lld\n",
                           position_us, target_us, elapsed);
                }
                return;
            }
            if (t_pos_reach < 0 && position_us >= target_us - 1000) {
                t_pos_reach = elapsed;
            }
        }

        private void on_state_changed (PlayerState state) {
            if (verbose) {
                print ("STATE %d\n", (int) state);
            }
            if (state == PlayerState.ERROR) {
                print ("ERROR_STATE\n");
                quit_bench ();
            }
        }

        private void on_ready_to_measure () {
            if (steady_only) {
                start_steady ();
                return;
            }
            if (burst) {
                start_burst ();
                return;
            }
            begin_next_trial ();
        }

        private void begin_next_trial () {
            if (next_trial >= trials) {
                start_steady ();
                return;
            }
            target_us = targets[next_target] * 1000000;
            start_trial (target_us);
        }

        private void start_trial (int64 target) {
            target_us = target;
            target_ns = target * 1000;
            t_req = GLib.get_monotonic_time ();
            t_sent = -1;
            t_first_buf = -1;
            t_target_buf = -1;
            first_pts = -1;
            buffers_seen = 0;
            segment_seen = false;
            t_invalidate = -1;
            t_pos_reach = -1;
            stale_updates = 0;
            pos_updates = 0;
            trial_done = false;
            measuring = false;
            player.seek (target);
            t_sent = GLib.get_monotonic_time () - t_req;

            if (trial_timeout_id != 0) {
                GLib.Source.remove (trial_timeout_id);
            }
            trial_timeout_id = GLib.Timeout.add (4000, () => {
                trial_timeout_id = 0;
                finish_trial (true);
                return false;
            });
            GLib.Timeout.add (30, () => {
                check_trial_complete ();
                return false;
            });
        }

        private void check_trial_complete () {
            if (trial_done) {
                return;
            }
            bool frame_ok = t_invalidate >= 0 ||
                (t_target_buf >= 0 && t_invalidate < 0);
            // Allow the position update to arrive after the frame; wait up to
            // 400 ms once both buffer and frame are known.
            if (t_target_buf >= 0 && frame_ok) {
                GLib.Timeout.add (120, () => {
                    finish_trial (false);
                    return false;
                });
                return;
            }
            GLib.Timeout.add (20, () => {
                check_trial_complete ();
                return false;
            });
        }

        private void finish_trial (bool timed_out) {
            if (trial_done) {
                return;
            }
            trial_done = true;
            if (trial_timeout_id != 0) {
                GLib.Source.remove (trial_timeout_id);
                trial_timeout_id = 0;
            }
            print ("TRIAL %s target_ms=%lld sent_us=%lld first_buf_us=%lld " +
                   "first_pts_us=%lld bufs=%d target_buf_us=%lld frame_us=%lld " +
                   "pos_us=%lld actual_pos_ms=%lld stale=%d pos_updates=%d timeout=%d\n",
                   burst_active ? "burst" : "seek",
                   target_us / 1000, t_sent, t_first_buf, first_pts,
                   buffers_seen, t_target_buf, t_invalidate, t_pos_reach,
                   player.position_us / 1000, stale_updates, pos_updates,
                   timed_out ? 1 : 0);
            print ("POST target_ms=%lld pipeline_pos_ms=%lld controller_pos_ms=%lld " +
                   "sink_pos_ms=%lld\n",
                   target_us / 1000, player.pipeline_position_us () / 1000,
                   player.position_us / 1000, sink_position_us () / 1000);
            int64 saved_target = target_us;
            GLib.Timeout.add (700, () => {
                print ("LATE target_ms=%lld pipeline_pos_ms=%lld controller_pos_ms=%lld " +
                       "sink_pos_ms=%lld\n",
                       saved_target / 1000, player.pipeline_position_us () / 1000,
                       player.position_us / 1000, sink_position_us () / 1000);
                return false;
            });

            if (burst_active) {
                burst_sent_sum_us += t_sent;
                if (t_sent > burst_sent_max_us) {
                    burst_sent_max_us = t_sent;
                }
                burst_stale_total += stale_updates;
                burst_remaining--;
                if (burst_remaining > 0) {
                    burst_index++;
                    GLib.Timeout.add (25, () => {
                        fire_burst_seek ();
                        return false;
                    });
                    return;
                }
                // The burst already fired every request; report the aggregate
                // cost instead of pretending a late single landing is a
                // meaningful per-seek latency.
                int64 final_target = burst_targets[burst_targets.length - 1];
                GLib.Timeout.add (2500, () => {
                    int64 final_pos = player.pipeline_position_us ();
                    burst_active = false;
                    print ("BURST requests=%d sent_sum_us=%lld sent_max_us=%lld " +
                           "stale=%d final_target_ms=%lld final_pos_ms=%lld\n",
                           burst_targets.length, burst_sent_sum_us,
                           burst_sent_max_us, burst_stale_total,
                           final_target * 1000, final_pos / 1000);
                    start_steady ();
                    return false;
                });
                return;
            }

            next_target++;
            if (next_target >= targets.length) {
                next_target = 0;
                next_trial++;
            }
            if (next_trial >= trials) {
                start_steady ();
                return;
            }
            GLib.Timeout.add (500, () => {
                begin_next_trial ();
                return false;
            });
        }

        private void start_burst () {
            burst_active = true;
            burst_sent_sum_us = 0;
            burst_sent_max_us = 0;
            burst_stale_total = 0;
            burst_targets = {};
            for (int i = 0; i < 12; i++) {
                burst_targets += targets[i % targets.length];
            }
            burst_index = 0;
            burst_remaining = burst_targets.length;
            fire_burst_seek ();
        }

        private void fire_burst_seek () {
            // Fire the next seek 25 ms after the previous request without
            // waiting for it to land; then let the last one settle.
            int64 target = burst_targets[burst_index] * 1000000;
            target_us = target;
            target_ns = target * 1000;
            t_req = GLib.get_monotonic_time ();
            t_first_buf = -1;
            t_target_buf = -1;
            first_pts = -1;
            buffers_seen = 0;
            segment_seen = false;
            t_invalidate = -1;
            t_pos_reach = -1;
            stale_updates = 0;
            pos_updates = 0;
            player.seek (target);
            t_sent = GLib.get_monotonic_time () - t_req;
            trial_done = false;
            GLib.Timeout.add (25, () => {
                finish_trial (false);
                return false;
            });
        }

        private void start_steady () {
            print ("STEADY_BEGIN\n");
            steady_start_time = GLib.get_monotonic_time ();
            steady_cpu_start_us = read_cpu_us ();
            steady_rss_start_kb = read_rss_kb ();
            read_sink_stats (out steady_rendered_start, out steady_dropped_start);
            GLib.Timeout.add (5000, () => {
                finish_steady ();
                return false;
            });
        }

        private void finish_steady () {
            int64 now = GLib.get_monotonic_time ();
            double seconds = (now - steady_start_time) / 1000000.0;
            int64 cpu_now = read_cpu_us ();
            int64 rss_now = read_rss_kb ();
            uint64 rendered = 0;
            uint64 dropped = 0;
            read_sink_stats (out rendered, out dropped);
            double cpu_pct = seconds > 0
                ? ((cpu_now - steady_cpu_start_us) / 1000000.0) / seconds * 100.0 : 0.0;
            string decoder = "";
            bool hw = false;
            int vw = 0;
            int vh = 0;
            if (player.media_info != null) {
                decoder = player.media_info.decoder_name;
                hw = player.media_info.hardware_decoded;
                vw = player.media_info.video_width;
                vh = player.media_info.video_height;
            }
            print ("SINKSTATS %s\n", sink_stats_string ());
            print ("SUMMARY startup_first_frame_us=%lld steady_cpu_pct=%.1f " +
                   "rss_start_kb=%lld rss_end_kb=%lld rendered_delta=%llu " +
                   "dropped_delta=%llu decoder=%s hw=%d size=%dx%d caps=%s\n",
                   first_frame_us, cpu_pct, steady_rss_start_kb, rss_now,
                   rendered - steady_rendered_start,
                   dropped - steady_dropped_start,
                   decoder, hw ? 1 : 0, vw, vh, sink_caps ());
            finished = true;
            GLib.Timeout.add (200, () => {
                quit_bench ();
                return false;
            });
        }

        private void quit_bench () {
            if (player != null) {
                player.shutdown ();
            }
            if (window != null) {
                window.destroy ();
            }
            quit ();
        }

        private void read_sink_stats (out uint64 rendered, out uint64 dropped) {
            rendered = 0;
            dropped = 0;
            var sink = player.video_surface.sink;
            if (sink == null) {
                return;
            }
            GLib.Value value = GLib.Value (typeof (Gst.Structure));
            sink.get_property ("stats", ref value);
            unowned Gst.Structure? stats = (Gst.Structure) value.get_boxed ();
            uint64 r = 0;
            uint64 d = 0;
            if (stats != null) {
                stats.get_uint64 ("rendered", out r);
                stats.get_uint64 ("dropped", out d);
            }
            value.unset ();
            rendered = r;
            dropped = d;
        }

        private string sink_stats_string () {
            var sink = player.video_surface.sink;
            if (sink == null) {
                return "no-sink";
            }
            GLib.Value value = GLib.Value (typeof (Gst.Structure));
            sink.get_property ("stats", ref value);
            unowned Gst.Structure? stats = (Gst.Structure) value.get_boxed ();
            string text = stats != null ? stats.to_string () : "null";
            value.unset ();
            return text;
        }

        private string sink_caps () {
            var sink = player.video_surface.sink;
            if (sink == null) {
                return "no-sink";
            }
            var pad = sink.get_static_pad ("sink");
            if (pad == null) {
                return "no-pad";
            }
            var caps = pad.get_current_caps ();
            if (caps == null) {
                return "none";
            }
            return caps.to_string ();
        }

        private int64 sink_position_us () {
            var sink = player.video_surface.sink;
            if (sink == null) {
                return -1;
            }
            int64 position_ns = 0;
            if (!sink.query_position (Gst.Format.TIME, out position_ns) ||
                position_ns < 0) {
                return -1;
            }
            return position_ns / 1000;
        }

        private int64 read_cpu_us () {
            // /proc/self/stat fields 14/15 are utime/stime in clock ticks.
            string contents;
            try {
                GLib.FileUtils.get_contents ("/proc/self/stat", out contents);
            } catch (GLib.Error e) {
                return 0;
            }
            var rparen = contents.last_index_of (")");
            if (rparen < 0) {
                return 0;
            }
            var rest = contents.substring (rparen + 2);
            var fields = rest.split (" ");
            if (fields.length < 15) {
                return 0;
            }
            int64 utime = int64.parse (fields[11]);
            int64 stime = int64.parse (fields[12]);
            return (utime + stime) * 10000; // USER_HZ is 100
        }

        private int64 read_rss_kb () {
            string contents;
            try {
                GLib.FileUtils.get_contents ("/proc/self/status", out contents);
            } catch (GLib.Error e) {
                return 0;
            }
            foreach (var line in contents.split ("\n")) {
                if (line.has_prefix ("VmRSS:")) {
                    var rest = line.substring (6).strip ();
                    var fields = rest.split (" ");
                    if (fields.length >= 1) {
                        return int64.parse (fields[0]);
                    }
                }
            }
            return 0;
        }

        public static int main (string[] args) {
            if (args.length < 2) {
                print ("usage: %s FILE [--targets 45,10,50] [--trials 3] [--burst] [--verbose]\n",
                       args[0]);
                return 2;
            }
            string path = args[1];
            if (!path.has_prefix ("file://") && !path.contains ("://")) {
                path = GLib.Filename.to_uri (path, null);
            }

            int64[] targets = { 45, 10, 50, 20, 35, 5 };
            int trials = 3;
            bool do_burst = false;
            bool verbose = false;
            int settle_ms = 1200;
            bool steady_only = false;
            for (int i = 2; i < args.length; i++) {
                if (args[i] == "--targets" && i + 1 < args.length) {
                    targets = {};
                    foreach (var part in args[++i].split (",")) {
                        targets += int64.parse (part);
                    }
                } else if (args[i] == "--trials" && i + 1 < args.length) {
                    trials = int.parse (args[++i]);
                } else if (args[i] == "--burst") {
                    do_burst = true;
                } else if (args[i] == "--verbose") {
                    verbose = true;
                } else if (args[i] == "--settle" && i + 1 < args.length) {
                    settle_ms = int.parse (args[++i]);
                } else if (args[i] == "--steady-only") {
                    steady_only = true;
                }
            }

            GstInitializer.initialize (ref args);

            var bench = new SeekBench ();
            bench.uri = path;
            bench.targets = targets;
            bench.trials = trials;
            bench.burst = do_burst;
            bench.verbose = verbose;
            bench.settle_ms = settle_ms;
            bench.steady_only = steady_only;
            // GApplication parses argv itself and rejects our benchmark flags;
            // only pass the program name through.
            return bench.run ({ args[0] });
        }
    }
}

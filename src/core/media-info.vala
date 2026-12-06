/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Backend-neutral description of the currently opened media.
     *
     * Durations and positions are expressed in microseconds so that UI code
     * never has to deal with GStreamer clock types.
     */
    public class MediaInfo : GLib.Object {
        public string uri { get; private set; }
        public string title { get; set; }
        public int64 duration_us { get; set; default = 0; }
        public string container { get; set; default = ""; }
        public string video_codec { get; set; default = ""; }
        public string audio_codec { get; set; default = ""; }
        public int video_width { get; set; default = 0; }
        public int video_height { get; set; default = 0; }
        public double frame_rate { get; set; default = 0.0; }
        /** Audio channel count (1 = mono, 2 = stereo, ...); 0 means unknown. */
        public int audio_channels { get; set; default = 0; }
        /** Audio sample rate in Hz; 0 means unknown. */
        public int audio_sample_rate { get; set; default = 0; }
        /** Overall container bit rate in bits per second; 0 means unknown. */
        public int64 bit_rate { get; set; default = 0; }
        public string decoder_name { get; set; default = ""; }
        public bool hardware_decoded { get; set; default = false; }

        public MediaInfo (string uri) {
            this.uri = uri;

            string basename = uri;
            var file = GLib.File.new_for_uri (uri);
            var name = file.get_basename ();
            if (name != null && name.length > 0) {
                basename = name;
            }
            this.title = basename;
        }

        /**
         * Formats a duration as H:MM:SS or MM:SS.
         *
         * Negative values mean "unknown" and render as --:--.
         */
        public static string format_duration (int64 duration_us) {
            if (duration_us < 0) {
                return "--:--";
            }

            int total_seconds = (int) (duration_us / 1000000);
            int hours = total_seconds / 3600;
            int minutes = (total_seconds % 3600) / 60;
            int seconds = total_seconds % 60;

            if (hours > 0) {
                return "%d:%02d:%02d".printf (hours, minutes, seconds);
            }
            return "%02d:%02d".printf (minutes, seconds);
        }

        /**
         * Copies every probed field from `source` into this instance.
         *
         * The URI is immutable and therefore not copied. This keeps existing
         * references (for example a playlist row) valid while letting the
         * player publish richer metadata after probing.
         */
        public void copy_from (MediaInfo source) {
            if (source == null || source == this) {
                return;
            }
            title = source.title;
            duration_us = source.duration_us;
            container = source.container;
            video_codec = source.video_codec;
            audio_codec = source.audio_codec;
            video_width = source.video_width;
            video_height = source.video_height;
            frame_rate = source.frame_rate;
            audio_channels = source.audio_channels;
            audio_sample_rate = source.audio_sample_rate;
            bit_rate = source.bit_rate;
            decoder_name = source.decoder_name;
            hardware_decoded = source.hardware_decoded;
        }

        /**
         * Human-readable resolution, or an empty string when unknown.
         */
        public string resolution_text () {
            if (video_width <= 0 || video_height <= 0) {
                return "";
            }
            return "%d × %d".printf (video_width, video_height);
        }
    }
}

/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL.Backend {

    /**
     * Translates GstPlay media information and the live pipeline into the
     * backend-neutral MediaInfo value object.
     *
     * The decoder name is discovered by walking the actual playbin3 tree.
     * That is the only reliable way to report whether a frame really went
     * through VA-API/NVDEC/V4L2 after decodebin3's caps and rank negotiation.
     */
    public class MediaProbe : GLib.Object {
        public class DecoderInfo : GLib.Object {
            public string name { get; private set; }
            public string klass { get; private set; }
            public bool hardware { get; private set; }

            public DecoderInfo (string name, string klass, bool hardware) {
                this.name = name;
                this.klass = klass;
                this.hardware = hardware;
            }
        }

        public static int64 clock_to_us (Gst.ClockTime value) {
            if (value == Gst.CLOCK_TIME_NONE) {
                return -1;
            }
            return (int64) (value / 1000);
        }

        public static Gst.ClockTime us_to_clock (int64 value_us) {
            int64 clamped = value_us < 0 ? 0 : value_us;
            return (Gst.ClockTime) ((uint64) clamped * 1000);
        }

        public DecoderInfo? detect_video_decoder (Gst.Element? pipeline) {
            var bin = pipeline as Gst.Bin;
            if (bin == null) {
                return null;
            }
            return scan_bin (bin);
        }

        /**
         * Maps a GStreamer element instance name (for example
         * "vah264dec0") to its factory name ("vah264dec"). GstPlay error
         * messages identify the failing element by instance name, but rank
         * overrides must be applied to the factory feature.
         */
        public string? factory_name_for_element (Gst.Element? pipeline,
                                                 string instance_name) {
            var bin = pipeline as Gst.Bin;
            if (bin == null) {
                return null;
            }
            return find_factory_in_bin (bin, instance_name);
        }

        public void update_media_info (MediaInfo target,
                                       Gst.Play.MediaInfo play_info,
                                       Gst.Element? pipeline) {
            var title = play_info.get_title ();
            if (title != null && title.length > 0) {
                target.title = title;
            }

            var container = play_info.get_container_format ();
            target.container = container ?? "";

            var duration = clock_to_us (play_info.get_duration ());
            target.duration_us = duration > 0 ? duration : 0;

            unowned GLib.List<Gst.Play.VideoInfo> video_streams =
                play_info.get_video_streams ();
            if (video_streams != null && video_streams.length () > 0) {
                var video = video_streams.data;
                target.video_width = video.get_width ();
                target.video_height = video.get_height ();

                int fps_num = 0;
                int fps_den = 0;
                video.get_framerate (out fps_num, out fps_den);
                if (fps_den > 0) {
                    target.frame_rate = (double) fps_num / (double) fps_den;
                } else {
                    target.frame_rate = 0.0;
                }

                var codec = video.get_codec ();
                target.video_codec = codec ?? "";
                if (target.bit_rate <= 0 && video.get_bitrate () > 0) {
                    target.bit_rate = video.get_bitrate ();
                }
            } else {
                target.video_width = 0;
                target.video_height = 0;
                target.frame_rate = 0.0;
                target.video_codec = "";
            }

            unowned GLib.List<Gst.Play.AudioInfo> audio_streams =
                play_info.get_audio_streams ();
            if (audio_streams != null && audio_streams.length () > 0) {
                var audio = audio_streams.data;
                var codec = audio.get_codec ();
                target.audio_codec = codec ?? "";
                target.audio_channels = audio.get_channels ();
                target.audio_sample_rate = audio.get_sample_rate ();
                if (target.bit_rate <= 0 && audio.get_bitrate () > 0) {
                    target.bit_rate = audio.get_bitrate ();
                }
            } else {
                target.audio_codec = "";
                target.audio_channels = 0;
                target.audio_sample_rate = 0;
            }

            var tags = play_info.get_tags ();
            if (tags != null) {
                uint64 tagged_bitrate = 0;
                if (tags.get_uint64 (Gst.Tags.BITRATE, out tagged_bitrate)) {
                    target.bit_rate = (int64) tagged_bitrate;
                }
            }

            var decoder = detect_video_decoder (pipeline);
            if (decoder != null) {
                target.decoder_name = decoder.name;
                target.hardware_decoded = decoder.hardware;
            } else {
                // Audio-only media has no video decoder. Do not leave a stale
                // decoder from the previous file.
                target.decoder_name = "";
                target.hardware_decoded = false;
            }
        }

        public static string track_title (Gst.TagList? tags) {
            if (tags == null) {
                return "";
            }
            string value = "";
            if (tags.get_string (Gst.Tags.TITLE, out value)) {
                return value;
            }
            return "";
        }

        public static string track_language (Gst.TagList? tags) {
            if (tags == null) {
                return "";
            }
            string value = "";
            if (tags.get_string (Gst.Tags.LANGUAGE_CODE, out value)) {
                return value;
            }
            return "";
        }

        private string? find_factory_in_bin (Gst.Bin bin, string instance_name) {
            foreach (var child in bin.children) {
                var name = child.get_name ();
                if (name == instance_name) {
                    var factory = child.get_factory ();
                    if (factory != null) {
                        return factory.get_name ();
                    }
                }
                if (child is Gst.Bin) {
                    var nested = find_factory_in_bin ((Gst.Bin) child, instance_name);
                    if (nested != null) {
                        return nested;
                    }
                }
            }
            return null;
        }

        private DecoderInfo? scan_bin (Gst.Bin bin) {
            foreach (var child in bin.children) {
                if (child is Gst.Bin) {
                    var nested = scan_bin ((Gst.Bin) child);
                    if (nested != null) {
                        return nested;
                    }
                    continue;
                }

                var factory = child.get_factory ();
                if (factory == null) {
                    continue;
                }
                var name = factory.get_name ();
                var klass = factory.get_metadata (Gst.ELEMENT_METADATA_KLASS);
                if (name == null || klass == null) {
                    continue;
                }
                if (klass.contains ("Decoder") && klass.contains ("Video")) {
                    bool hardware = HardwareDecoderPolicy.is_hardware_video_decoder (
                        name, klass);
                    return new DecoderInfo (name, klass, hardware);
                }
            }
            return null;
        }
    }
}

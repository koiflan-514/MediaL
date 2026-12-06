/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Layout density used by the responsive main window. The thresholds are
     * expressed in effective pixels (device pixels divided by the text scale)
     * so that 200% text scaling collapses the layout instead of squeezing the
     * seek bar to an unusable width.
     */
    public enum LayoutLevel {
        COMPACT,
        MEDIUM,
        EXPANDED
    }

    /**
     * Small, presentation-only helpers shared by the GTK widgets.
     *
     * Everything here is deliberately backend-neutral: file suffixes, track
     * labels, error titles and rate formatting. Keeping the helpers in one
     * place avoids duplicating string policy between the main window, the
     * controls and the playlist.
     */
    public class UiUtils : GLib.Object {
        /**
         * Media extensions accepted by the file chooser and drag-and-drop.
         * Extensions are lowercase and do not include the leading dot.
         */
        public static string[] media_suffixes () {
            return {
                "3gp", "aac", "ac3", "aif", "aiff", "alac", "ape", "asf",
                "avi", "divx", "dts", "eac3", "flac", "flv", "m2ts", "m4a",
                "m4b", "m4v", "mka", "mkv", "mov", "mp2", "mp3", "mp4",
                "mpeg", "mpg", "mts", "oga", "ogg", "ogm", "ogv", "opus",
                "rm", "rmvb", "ts", "vob", "wav", "webm", "wma", "wmv"
            };
        }

        public static string[] subtitle_suffixes () {
            return { "srt", "ass", "ssa", "vtt", "sub" };
        }

        /**
         * Returns the lowercase extension of a URI or path without the dot,
         * or an empty string when there is none.
         */
        public static string suffix (string uri_or_name) {
            string name = uri_or_name;
            if (name.contains ("://")) {
                var file = GLib.File.new_for_uri (name);
                var basename = file.get_basename ();
                if (basename != null) {
                    name = basename;
                }
            }

            int slash = name.last_index_of ("/");
            if (slash >= 0) {
                name = name.substring (slash + 1);
            }

            int dot = name.last_index_of (".");
            if (dot < 0 || dot + 1 >= name.length) {
                return "";
            }
            return name.substring (dot + 1).down ();
        }

        public static bool has_media_suffix (string uri_or_name) {
            var candidate = suffix (uri_or_name);
            if (candidate.length == 0) {
                return false;
            }
            foreach (var allowed in media_suffixes ()) {
                if (candidate == allowed) {
                    return true;
                }
            }
            return false;
        }

        public static bool has_subtitle_suffix (string uri_or_name) {
            var candidate = suffix (uri_or_name);
            if (candidate.length == 0) {
                return false;
            }
            foreach (var allowed in subtitle_suffixes ()) {
                if (candidate == allowed) {
                    return true;
                }
            }
            return false;
        }

        /**
         * True when `file` is a regular file with a known media suffix.
         * Directories and special files are always rejected.
         */
        public static bool is_media_file (GLib.File file) {
            if (file == null
                || file.query_file_type (GLib.FileQueryInfoFlags.NONE, null)
                    != GLib.FileType.REGULAR) {
                return false;
            }
            var name = file.get_basename ();
            return name != null && has_media_suffix (name);
        }

        public static bool is_subtitle_file (GLib.File file) {
            if (file == null
                || file.query_file_type (GLib.FileQueryInfoFlags.NONE, null)
                    != GLib.FileType.REGULAR) {
                return false;
            }
            var name = file.get_basename ();
            return name != null && has_subtitle_suffix (name);
        }

        /**
         * Human-readable track label. The container metadata is untranslated,
         * so titles are shown verbatim while ISO 639 codes are mapped to
         * translated language names when known.
         */
        public static string track_label (TrackInfo track) {
            if (track == null) {
                return "";
            }

            var title = track.title.strip ();
            var language = language_name (track.language);
            string label;

            if (title.length > 0 && language.length > 0) {
                // TRANSLATORS: first %s is a track title, second a language.
                label = _("%s (%s)").printf (title, language);
            } else if (title.length > 0) {
                label = title;
            } else if (language.length > 0) {
                label = language;
            } else {
                // TRANSLATORS: %s is an opaque track identifier.
                label = _("Track %s").printf (track.id);
            }

            if (track.codec.length > 0) {
                label = "%s · %s".printf (label, track.codec);
            }
            if (track.is_default) {
                // TRANSLATORS: %s is the track label.
                label = _("%s (default)").printf (label);
            }
            return label;
        }

        /**
         * Maps common ISO 639-1/639-2 language codes to translated names.
         * Unknown codes are returned unchanged so no metadata is lost.
         */
        public static string language_name (string code) {
            var normalized = code.down ().strip ();
            if (normalized.length == 0) {
                return "";
            }

            switch (normalized) {
                case "en":
                case "eng":
                    return _("English");
                case "zh":
                case "zho":
                case "chi":
                    return _("Chinese");
                case "ja":
                case "jpn":
                    return _("Japanese");
                case "ko":
                case "kor":
                    return _("Korean");
                case "fr":
                case "fra":
                case "fre":
                    return _("French");
                case "de":
                case "deu":
                case "ger":
                    return _("German");
                case "es":
                case "spa":
                    return _("Spanish");
                case "ru":
                case "rus":
                    return _("Russian");
                case "it":
                case "ita":
                    return _("Italian");
                case "pt":
                case "por":
                    return _("Portuguese");
                case "ar":
                case "ara":
                    return _("Arabic");
                case "hi":
                case "hin":
                    return _("Hindi");
                case "nl":
                case "nld":
                case "dut":
                    return _("Dutch");
                case "pl":
                case "pol":
                    return _("Polish");
                case "tr":
                case "tur":
                    return _("Turkish");
                case "uk":
                case "ukr":
                    return _("Ukrainian");
                case "sv":
                case "swe":
                    return _("Swedish");
                default:
                    return code;
            }
        }

        public static string error_title (PlayerErrorCode code) {
            switch (code) {
                case PlayerErrorCode.FILE_NOT_FOUND:
                    return _("File not found");
                case PlayerErrorCode.PERMISSION_DENIED:
                    return _("Permission denied");
                case PlayerErrorCode.UNSUPPORTED_FORMAT:
                    return _("Unsupported format");
                case PlayerErrorCode.MISSING_PLUGIN:
                    return _("Missing plugin");
                case PlayerErrorCode.MISSING_VIDEO_SINK:
                    return _("Video output unavailable");
                case PlayerErrorCode.DECODE_FAILED:
                    return _("Could not decode this media");
                case PlayerErrorCode.SINK_FAILED:
                    return _("Video output failed");
                case PlayerErrorCode.NETWORK_ERROR:
                    return _("Network error");
                case PlayerErrorCode.INTERNAL:
                default:
                    return _("Playback failed");
            }
        }

        /**
         * Formats a playback rate with a multiplication sign and no
         * trailing zeros, for example "1×", "0.75×" or "1.5×".
         */
        public static string format_rate (double rate) {
            var text = "%.2f".printf (rate);
            while (text.has_suffix ("0")) {
                text = text.substring (0, text.length - 1);
            }
            if (text.has_suffix (".")) {
                text = text.substring (0, text.length - 1);
            }
            return "%s×".printf (text);
        }

        /**
         * Path shown to the user for a URI. Local files use their native path
         * and remote URIs are returned unchanged.
         */
        public static string display_uri (string uri) {
            if (!uri.contains ("://")) {
                return uri;
            }
            var file = GLib.File.new_for_uri (uri);
            var path = file.get_path ();
            return path != null ? path : uri;
        }

        /**
         * Current text scaling factor from the desktop interface schema.
         * Falls back to 1.0 when the schema or the key is unavailable, so the
         * application also works in minimal test sessions.
         */
        public static double text_scale () {
            var source = GLib.SettingsSchemaSource.get_default ();
            if (source == null) {
                return 1.0;
            }
            var schema = source.lookup ("org.gnome.desktop.interface", true);
            if (schema == null) {
                return 1.0;
            }
            var settings = new GLib.Settings.full (schema, null, null);
            double scale = settings.get_double ("text-scaling-factor");
            if (scale < 0.5 || scale > 4.0) {
                return 1.0;
            }
            return scale;
        }

        /**
         * Device pixels divided by the text scale. GTK has no CSS media
         * queries, so the responsive containers use this value instead of the
         * raw allocation width.
         */
        public static int effective_width (int width, double scale) {
            if (width <= 0) {
                return 0;
            }
            double factor = scale > 0.1 ? scale : 1.0;
            return (int) (width / factor);
        }

        public static LayoutLevel layout_level_for_width (int width,
                                                          double scale) {
            int effective = effective_width (width, scale);
            if (effective < 720) {
                return LayoutLevel.COMPACT;
            }
            if (effective < 1000) {
                return LayoutLevel.MEDIUM;
            }
            return LayoutLevel.EXPANDED;
        }
    }
}

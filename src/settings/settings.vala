/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Typed wrapper around the MediaL GSettings schema.
     *
     * The wrapper degrades gracefully when the schema is not installed (for
     * example when running the build-tree binary before installation) or when
     * an older schema lacks one of the newer keys: reads return documented
     * defaults and writes become no-ops. This keeps the build-tree binary
     * runnable and makes unit tests independent from the session settings
     * daemon.
     *
     * Track indices use GStreamer conventions:
     *  - audio-track >= 0 selects an audio stream, -1 means automatic.
     *  - subtitle-track >= 0 selects a subtitle stream, -1 means automatic.
     *    `subtitles-visible` remembers whether subtitle rendering is enabled
     *    independently of the selected stream.
     */
    public class Settings : GLib.Object {
        public const string SCHEMA_ID = "io.github.medial.MediaL";

        public const double MIN_RATE = 0.25;
        public const double MAX_RATE = 4.0;
        public const double DEFAULT_RATE = 1.0;
        public const int MIN_WINDOW_WIDTH = 320;
        public const int MAX_WINDOW_WIDTH = 7680;
        public const int MIN_WINDOW_HEIGHT = 240;
        public const int MAX_WINDOW_HEIGHT = 4320;
        public const int DEFAULT_WINDOW_WIDTH = 960;
        public const int DEFAULT_WINDOW_HEIGHT = 600;

        private GLib.Settings? backend;
        private GLib.SettingsSchema? schema;

        /**
         * Forwarded `GSettings::changed`. Useful for settings UI and for the
         * backend when another process (or another window) changes a key.
         */
        public signal void changed (string key);

        public bool available {
            get { return backend != null && schema != null; }
        }

        public Settings () {
            var source = GLib.SettingsSchemaSource.get_default ();
            if (source == null) {
                return;
            }

            schema = source.lookup (SCHEMA_ID, true);
            if (schema == null) {
                return;
            }

            backend = new GLib.Settings.full (schema, null, null);
            backend.changed.connect ((key) => {
                changed (key);
            });
        }

        /**
         * True when the installed schema contains `key`. Callers that bind
         * additional keys can use this to detect older schema versions.
         */
        public bool has_key (string key) {
            var current_schema = schema;
            return current_schema != null && current_schema.has_key (key);
        }

        public int window_width {
            get { return clamp_int (get_int ("window-width", DEFAULT_WINDOW_WIDTH),
                                   MIN_WINDOW_WIDTH, MAX_WINDOW_WIDTH); }
            set { set_int ("window-width", clamp_int (value, MIN_WINDOW_WIDTH, MAX_WINDOW_WIDTH)); }
        }

        public int window_height {
            get { return clamp_int (get_int ("window-height", DEFAULT_WINDOW_HEIGHT),
                                   MIN_WINDOW_HEIGHT, MAX_WINDOW_HEIGHT); }
            set { set_int ("window-height", clamp_int (value, MIN_WINDOW_HEIGHT, MAX_WINDOW_HEIGHT)); }
        }

        public bool window_maximized {
            get { return get_bool ("window-maximized", false); }
            set { set_bool ("window-maximized", value); }
        }

        public bool playlist_visible {
            get { return get_bool ("playlist-visible", false); }
            set { set_bool ("playlist-visible", value); }
        }

        public bool hardware_decoding {
            get { return get_bool ("hardware-decoding", true); }
            set { set_bool ("hardware-decoding", value); }
        }

        public bool resume_playback {
            get { return get_bool ("resume-playback", true); }
            set { set_bool ("resume-playback", value); }
        }

        public bool mute {
            get { return get_bool ("mute", false); }
            set { set_bool ("mute", value); }
        }

        public bool subtitles_visible {
            get { return get_bool ("subtitles-visible", true); }
            set { set_bool ("subtitles-visible", value); }
        }

        public double volume {
            get { return clamp_double (get_double ("volume", 0.8), 0.0, 1.0); }
            set { set_double ("volume", clamp_double (value, 0.0, 1.0)); }
        }

        public double rate {
            get { return clamp_double (get_double ("rate", DEFAULT_RATE), MIN_RATE, MAX_RATE); }
            set { set_double ("rate", clamp_double (value, MIN_RATE, MAX_RATE)); }
        }

        /**
         * Selected audio track, or -1 for automatic selection.
         */
        public int audio_track {
            get { return normalize_track (get_int ("audio-track", -1)); }
            set { set_int ("audio-track", normalize_track (value)); }
        }

        /**
         * Selected subtitle track, or -1 for automatic selection.
         */
        public int subtitle_track {
            get { return normalize_track (get_int ("subtitle-track", -1)); }
            set { set_int ("subtitle-track", normalize_track (value)); }
        }

        /**
         * Subtitle font description (Pango syntax), or an empty string for
         * the system default.
         */
        public string subtitle_font {
            owned get { return get_string ("subtitle-font", ""); }
            set { set_string ("subtitle-font", value); }
        }

        /**
         * Subtitle font size in points, or 0 for the system default.
         */
        public int subtitle_font_size {
            get { return clamp_int (get_int ("subtitle-font-size", 0), 0, 96); }
            set { set_int ("subtitle-font-size", clamp_int (value, 0, 96)); }
        }

        public string last_folder {
            owned get { return get_string ("last-folder", ""); }
            set { set_string ("last-folder", value); }
        }

        public string ui_language {
            owned get { return get_string ("ui-language", "system"); }
            set { set_string ("ui-language", value); }
        }

        public string[] recent_files {
            owned get { return get_string_list ("recent-files"); }
            set { set_string_list ("recent-files", value); }
        }

        /**
         * Applies pending changes and flushes the GSettings backend.
         *
         * Safe to call when the schema is unavailable.
         */
        public void sync () {
            var current = backend;
            if (current == null) {
                return;
            }
            current.apply ();
            GLib.Settings.sync ();
        }

        private int get_int (string key, int fallback) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return fallback;
            }
            return current.get_int (key);
        }

        private bool get_bool (string key, bool fallback) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return fallback;
            }
            return current.get_boolean (key);
        }

        private double get_double (string key, double fallback) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return fallback;
            }
            return current.get_double (key);
        }

        private string get_string (string key, string fallback) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return fallback;
            }
            var value = current.get_string (key);
            return value != null && value.length > 0 ? value : fallback;
        }

        private string[] get_string_list (string key) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return {};
            }
            var values = current.get_strv (key);
            if (values == null) {
                return new string[0];
            }
            return values;
        }

        private void set_int (string key, int value) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return;
            }
            current.set_int (key, value);
        }

        private void set_bool (string key, bool value) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return;
            }
            current.set_boolean (key, value);
        }

        private void set_double (string key, double value) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return;
            }
            current.set_double (key, value);
        }

        private void set_string (string key, string value) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return;
            }
            current.set_string (key, value);
        }

        private void set_string_list (string key, string[] value) {
            var current = backend;
            if (current == null || !has_key (key)) {
                return;
            }
            current.set_strv (key, value);
        }

        private static int clamp_int (int value, int minimum, int maximum) {
            if (value < minimum) {
                return minimum;
            }
            if (value > maximum) {
                return maximum;
            }
            return value;
        }

        private static double clamp_double (double value, double minimum, double maximum) {
            if (value < minimum) {
                return minimum;
            }
            if (value > maximum) {
                return maximum;
            }
            return value;
        }

        private static int normalize_track (int value) {
            return value < -1 ? -1 : value;
        }
    }
}

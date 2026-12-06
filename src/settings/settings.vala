/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Typed wrapper around the MediaL GSettings schema.
     *
     * The wrapper degrades gracefully when the schema is not installed (for
     * example when running the build-tree binary before installation): reads
     * return documented defaults and writes become no-ops. This keeps the
     * skeleton runnable and makes unit tests independent from the session
     * settings daemon.
     */
    public class Settings : GLib.Object {
        public const string SCHEMA_ID = "io.github.medial.MediaL";

        private GLib.Settings? backend;

        public bool available {
            get { return backend != null; }
        }

        public Settings () {
            var source = GLib.SettingsSchemaSource.get_default ();
            if (source == null) {
                return;
            }

            var schema = source.lookup (SCHEMA_ID, true);
            if (schema != null) {
                backend = new GLib.Settings.full (schema, null, null);
            }
        }

        public int window_width {
            get { return get_int ("window-width", 960); }
            set { set_int ("window-width", value); }
        }

        public int window_height {
            get { return get_int ("window-height", 600); }
            set { set_int ("window-height", value); }
        }

        public bool window_maximized {
            get { return get_bool ("window-maximized", false); }
            set { set_bool ("window-maximized", value); }
        }

        public bool hardware_decoding {
            get { return get_bool ("hardware-decoding", true); }
            set { set_bool ("hardware-decoding", value); }
        }

        public bool playlist_visible {
            get { return get_bool ("playlist-visible", false); }
            set { set_bool ("playlist-visible", value); }
        }

        public bool resume_playback {
            get { return get_bool ("resume-playback", true); }
            set { set_bool ("resume-playback", value); }
        }

        public bool mute {
            get { return get_bool ("mute", false); }
            set { set_bool ("mute", value); }
        }

        public double volume {
            get { return get_double ("volume", 0.8).clamp (0.0, 1.0); }
            set { set_double ("volume", value.clamp (0.0, 1.0)); }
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

        public void sync () {
            if (backend != null) {
                backend.apply ();
            }
        }

        private int get_int (string key, int fallback) {
            if (backend == null) {
                return fallback;
            }
            return backend.get_int (key);
        }

        private bool get_bool (string key, bool fallback) {
            if (backend == null) {
                return fallback;
            }
            return backend.get_boolean (key);
        }

        private double get_double (string key, double fallback) {
            if (backend == null) {
                return fallback;
            }
            return backend.get_double (key);
        }

        private string get_string (string key, string fallback) {
            if (backend == null) {
                return fallback;
            }
            var value = backend.get_string (key);
            return value != null ? value : fallback;
        }

        private string[] get_string_list (string key) {
            if (backend == null) {
                return {};
            }
            return backend.get_strv (key);
        }

        private void set_int (string key, int value) {
            if (backend != null) {
                backend.set_int (key, value);
            }
        }

        private void set_bool (string key, bool value) {
            if (backend != null) {
                backend.set_boolean (key, value);
            }
        }

        private void set_double (string key, double value) {
            if (backend != null) {
                backend.set_double (key, value);
            }
        }

        private void set_string (string key, string value) {
            if (backend != null) {
                backend.set_string (key, value);
            }
        }

        private void set_string_list (string key, string[] value) {
            if (backend != null) {
                backend.set_strv (key, value);
            }
        }
    }
}

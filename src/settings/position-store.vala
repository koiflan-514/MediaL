/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Persistent playback positions keyed by media URI.
     *
     * Positions are stored in a GLib.KeyFile at
     * `$XDG_DATA_HOME/medial/positions` (normally
     * `~/.local/share/medial/positions`) instead of GSettings, as required by
     * the UI design. URIs are hashed with SHA-256 so that arbitrary URI
     * characters never have to be escaped as KeyFile keys.
     *
     * All operations degrade gracefully: a missing, unreadable or malformed
     * file yields -1 ("no saved position") and a failed write leaves the
     * in-memory cache usable without crashing or throwing. This class is not
     * thread-safe and is intended for the GTK main context.
     */
    public class PositionStore : GLib.Object {
        private const string GROUP = "positions";

        private string _path;
        private GLib.HashTable<string, int64?> cache;
        private bool _degraded = false;

        /**
         * Location of the KeyFile. Useful for diagnostics and tests.
         */
        public string path {
            get { return _path; }
        }

        /**
         * True when the last load or save operation failed. Lookups still
         * work from the in-memory cache in this state.
         */
        public bool degraded {
            get { return _degraded; }
        }

        /**
         * Creates a store at the default location, or at `path` when given.
         * An empty path also means the default location.
         */
        public PositionStore (string? path = null) {
            _path = path != null && path.length > 0
                ? path
                : default_path ();
            cache = new GLib.HashTable<string, int64?> (str_hash, str_equal);
            load ();
        }

        public static string default_path () {
            return GLib.Path.build_filename (
                GLib.Environment.get_user_data_dir (), "medial", "positions");
        }

        /**
         * Returns the stored position in microseconds, or -1 when unknown.
         */
        public int64 get_position (string uri) {
            if (uri.length == 0) {
                return -1;
            }

            var key = hash_uri (uri);
            if (!cache.contains (key)) {
                return -1;
            }
            return cache.lookup (key);
        }

        /**
         * Stores a position in microseconds and writes the KeyFile.
         *
         * A position of 0 or less removes the entry instead: resuming at the
         * very beginning is not useful. Returns true when the file was
         * written successfully (the in-memory value is kept either way).
         */
        public bool set_position (string uri, int64 position_us) {
            if (uri.length == 0) {
                return false;
            }
            if (position_us <= 0) {
                return remove_position (uri);
            }

            cache.insert (hash_uri (uri), position_us);
            return save ();
        }

        /**
         * Removes the saved position for `uri`.
         *
         * Returns true when the file was written successfully. Removing an
         * absent URI is a successful no-op.
         */
        public bool remove_position (string uri) {
            if (uri.length == 0) {
                return false;
            }

            var key = hash_uri (uri);
            if (!cache.contains (key)) {
                return true;
            }
            cache.remove (key);
            return save ();
        }

        /**
         * Removes every saved position and writes an empty file.
         */
        public bool clear () {
            cache.remove_all ();
            return save ();
        }

        /**
         * Reloads the KeyFile, discarding unsaved in-memory changes.
         *
         * Returns false when the file exists but cannot be read or parsed.
         * A missing file is not an error.
         */
        public bool load () {
            cache.remove_all ();

            if (!GLib.FileUtils.test (_path, GLib.FileTest.EXISTS)) {
                return true;
            }

            var keyfile = new GLib.KeyFile ();
            try {
                keyfile.load_from_file (_path, GLib.KeyFileFlags.NONE);
            } catch (GLib.Error e) {
                _degraded = true;
                return false;
            }

            try {
                foreach (var key in keyfile.get_keys (GROUP)) {
                    try {
                        int64 position = keyfile.get_int64 (GROUP, key);
                        if (position > 0 && key.length > 0) {
                            cache.insert (key, position);
                        }
                    } catch (GLib.KeyFileError e) {
                        // Ignore a single malformed value, keep the rest.
                    }
                }
            } catch (GLib.KeyFileError e) {
                // Missing group is equivalent to an empty store.
            }

            _degraded = false;
            return true;
        }

        /**
         * Writes the current in-memory positions to disk.
         *
         * The parent directory is created with mode 0700. GLib writes the
         * KeyFile atomically, so a crash during save cannot truncate the
         * previous file.
         */
        public bool save () {
            var directory = GLib.Path.get_dirname (_path);
            if (directory.length > 0 &&
                GLib.DirUtils.create_with_parents (directory, 0700) != 0) {
                _degraded = true;
                return false;
            }

            var keyfile = new GLib.KeyFile ();
            cache.foreach ((key, value) => {
                keyfile.set_int64 (GROUP, key, value);
            });

            try {
                keyfile.save_to_file (_path);
            } catch (GLib.FileError e) {
                _degraded = true;
                return false;
            }

            _degraded = false;
            return true;
        }

        private static string hash_uri (string uri) {
            return GLib.Checksum.compute_for_string (
                GLib.ChecksumType.SHA256, uri, -1);
        }
    }
}

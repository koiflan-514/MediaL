/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Recently opened media, persisted through GSettings.
     *
     * This is a small convenience list, not a media library: it never scans
     * directories, reads tags or downloads artwork. Entries are unique by
     * URI, newest first, and capped at MAX_ITEMS.
     *
     * `model` is a GListModel of MediaInfo objects and can be bound directly
     * to a Gtk.ListView. Only the URI is persisted; titles are derived from
     * the URI when the list is reloaded.
     */
    public class Recents : GLib.Object {
        public const int MAX_ITEMS = 10;

        private Settings settings;
        private GLib.ListStore store;

        /**
         * Emitted whenever the visible list changes (record, remove, clear or
         * reload). Model changes are also reported through `items_changed`.
         */
        public signal void changed ();

        public Recents (Settings settings) {
            this.settings = settings;
            this.store = new GLib.ListStore (typeof (MediaInfo));
            load_from_settings ();
        }

        public GLib.ListModel model {
            get { return store; }
        }

        public uint get_n_items () {
            return store.get_n_items ();
        }

        public MediaInfo? get_item (uint position) {
            if (position >= store.get_n_items ()) {
                return null;
            }
            return store.get_item (position) as MediaInfo;
        }

        /**
         * Returns the index of the entry with `uri`, or -1 when absent.
         */
        public int index_of (string uri) {
            if (uri.length == 0) {
                return -1;
            }

            for (uint i = 0; i < store.get_n_items (); i++) {
                var info = get_item (i);
                if (info != null && info.uri == uri) {
                    return (int) i;
                }
            }
            return -1;
        }

        public bool contains (string uri) {
            return index_of (uri) >= 0;
        }

        /**
         * Records a URI as the most recent entry.
         *
         * Duplicates are removed before the new entry is inserted at index 0;
         * the list is then trimmed to MAX_ITEMS and persisted immediately.
         */
        public void record (string uri) {
            if (uri.length == 0) {
                return;
            }

            int existing = index_of (uri);
            if (existing >= 0) {
                store.remove ((uint) existing);
            }

            store.insert (0, new MediaInfo (uri));
            trim ();
            save ();
            changed ();
        }

        /**
         * Removes an entry by URI.
         *
         * Returns true when an entry was removed.
         */
        public bool remove (string uri) {
            int index = index_of (uri);
            if (index < 0) {
                return false;
            }

            store.remove ((uint) index);
            save ();
            changed ();
            return true;
        }

        /**
         * Removes every recent entry and persists the empty list.
         */
        public void clear () {
            store.remove_all ();
            settings.recent_files = {};
            settings.sync ();
            changed ();
        }

        /**
         * Re-reads the persisted list, for example after another process
         * changed the GSettings key. Invalid and duplicate URIs are dropped.
         */
        public void reload () {
            load_from_settings ();
            changed ();
        }

        private void load_from_settings () {
            store.remove_all ();

            foreach (var uri in settings.recent_files) {
                if (uri.length == 0 || index_of (uri) >= 0) {
                    continue;
                }
                store.append (new MediaInfo (uri));
                if (store.get_n_items () >= MAX_ITEMS) {
                    break;
                }
            }
        }

        private void trim () {
            while (store.get_n_items () > MAX_ITEMS) {
                store.remove (MAX_ITEMS);
            }
        }

        private void save () {
            uint count = store.get_n_items ();
            string[] uris = new string[(int) count];
            for (uint i = 0; i < count; i++) {
                var info = get_item (i);
                uris[i] = info != null ? info.uri : "";
            }
            settings.recent_files = uris;
            settings.sync ();
        }
    }
}

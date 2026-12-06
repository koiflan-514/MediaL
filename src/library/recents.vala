/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Recently opened media, persisted through GSettings.
     *
     * This is a small convenience list, not a media library: it never scans
     * directories, reads tags or downloads artwork.
     */
    public class Recents : GLib.Object {
        public const int MAX_ITEMS = 10;

        private Settings settings;
        private GLib.ListStore store;

        public signal void changed ();

        public Recents (Settings settings) {
            this.settings = settings;
            this.store = new GLib.ListStore (typeof (MediaInfo));

            foreach (var uri in settings.recent_files) {
                if (uri.length > 0) {
                    store.append (new MediaInfo (uri));
                }
            }
        }

        public GLib.ListModel model {
            get { return store; }
        }

        public void record (string uri) {
            if (uri.length == 0) {
                return;
            }

            for (uint i = 0; i < store.get_n_items (); i++) {
                var item = store.get_item (i) as MediaInfo;
                if (item != null && item.uri == uri) {
                    store.remove (i);
                    break;
                }
            }

            store.insert (0, new MediaInfo (uri));
            while (store.get_n_items () > MAX_ITEMS) {
                store.remove (MAX_ITEMS);
            }

            save ();
            changed ();
        }

        public void clear () {
            store.remove_all ();
            settings.recent_files = {};
            changed ();
        }

        private void save () {
            uint count = store.get_n_items ();
            string[] uris = new string[(int) count];
            for (uint i = 0; i < count; i++) {
                var item = store.get_item (i) as MediaInfo;
                uris[i] = item != null ? item.uri : "";
            }
            settings.recent_files = uris;
            settings.sync ();
        }
    }
}

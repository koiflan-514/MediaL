/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Playlist model exposed to GTK as a standard GListModel.
     *
     * Gtk.ListView and Gtk.DropDown can bind to this object directly. The
     * model owns MediaInfo objects; the backing GListStore is an
     * implementation detail and must not be mutated from outside.
     */
    public class PlaylistModel : GLib.Object, GLib.ListModel {
        private GLib.ListStore store;
        private int _current_index = -1;

        public signal void current_changed (int index);

        public PlaylistModel () {
            store = new GLib.ListStore (typeof (MediaInfo));
            store.items_changed.connect ((position, removed, added) => {
                items_changed (position, removed, added);
            });
        }

        public uint get_n_items () {
            return store.get_n_items ();
        }

        public GLib.Object? get_item (uint position) {
            return store.get_item (position);
        }

        public GLib.Type get_item_type () {
            return typeof (MediaInfo);
        }

        public int current_index {
            get { return _current_index; }
        }

        public MediaInfo? current_item {
            owned get {
                if (_current_index < 0) {
                    return null;
                }
                return get_media ((uint) _current_index);
            }
        }

        public MediaInfo? get_media (uint position) {
            return store.get_item (position) as MediaInfo;
        }

        public void append (MediaInfo item) {
            store.append (item);
            if (_current_index < 0) {
                set_current (0);
            }
        }

        public void insert (uint position, MediaInfo item) {
            store.insert (position, item);
            if (_current_index < 0) {
                set_current (0);
            }
        }

        public void remove (uint position) {
            if (position >= store.get_n_items ()) {
                return;
            }

            store.remove (position);
            if (_current_index == (int) position) {
                set_current (store.get_n_items () == 0 ? -1 : (int) position);
            } else if (_current_index > (int) position) {
                set_current (_current_index - 1);
            }
        }

        /**
         * Moves an item to a new final position.
         *
         * `to` is the index the item should occupy after the move, matching
         * "move up/down" actions: [a, b], move(0, 1) -> [b, a].
         */
        public void move (uint from, uint to) {
            uint n_items = store.get_n_items ();
            if (from >= n_items || to >= n_items || from == to) {
                return;
            }

            var item = store.get_item (from);
            if (item == null) {
                return;
            }

            store.remove (from);
            store.insert (to, item);

            if (_current_index == (int) from) {
                set_current ((int) to);
            } else if (_current_index > (int) from && _current_index <= (int) to) {
                set_current (_current_index - 1);
            } else if (_current_index < (int) from && _current_index >= (int) to) {
                set_current (_current_index + 1);
            }
        }

        public void clear () {
            store.remove_all ();
            set_current (-1);
        }

        public void set_current (int index) {
            if (index < -1 || index >= (int) store.get_n_items ()) {
                return;
            }
            if (_current_index == index) {
                return;
            }
            _current_index = index;
            current_changed (_current_index);
        }
    }
}

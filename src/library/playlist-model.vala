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
     *
     * The current item is deliberately tracked by index so the model can keep
     * it stable when neighbours are inserted, removed or reordered. All
     * mutating methods run on the GTK main context; `items_changed` is
     * forwarded from the backing store unchanged, and `current_changed` is
     * emitted whenever the current index or the item at that index changes.
     */
    public class PlaylistModel : GLib.Object, GLib.ListModel {
        private GLib.ListStore store;
        private int _current_index = -1;

        /**
         * Emitted when the current index changes, including when the item at
         * the same index is replaced because the previous current item was
         * removed.
         */
        public signal void current_changed (int index);

        /**
         * Emitted after `update_media` copied probed metadata into an item.
         * The item object itself stays the same so selections and bindings
         * remain valid; views should re-render the row at `position`.
         */
        public signal void item_updated (uint position);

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
            if (position >= store.get_n_items ()) {
                return null;
            }
            return store.get_item (position);
        }

        public GLib.Type get_item_type () {
            return typeof (MediaInfo);
        }

        public int current_index {
            get { return _current_index; }
        }

        public bool has_current {
            get { return _current_index >= 0 && _current_index < (int) store.get_n_items (); }
        }

        public MediaInfo? current_item {
            owned get {
                if (!has_current) {
                    return null;
                }
                return get_media ((uint) _current_index);
            }
        }

        /**
         * True when a call to next() would move to another item.
         */
        public bool has_next {
            get {
                uint n_items = store.get_n_items ();
                return n_items > 0
                    && (_current_index < 0 || _current_index + 1 < (int) n_items);
            }
        }

        /**
         * True when a call to previous() would move to another item.
         */
        public bool has_previous {
            get {
                return store.get_n_items () > 0 && _current_index != 0;
            }
        }

        public MediaInfo? get_media (uint position) {
            if (position >= store.get_n_items ()) {
                return null;
            }
            return store.get_item (position) as MediaInfo;
        }

        /**
         * Copies probed metadata into the stored item at `position`.
         *
         * Playlist rows are created from a bare URI before playback starts,
         * so duration, resolution and tags are unknown at that point. The
         * player later publishes a probe result for the same URI; copying it
         * in place keeps the model order, selection and bindings stable.
         * Returns false when the position is invalid or the URI differs.
         */
        public bool update_media (uint position, MediaInfo source) {
            var target = get_media (position);
            if (target == null || source == null || target.uri != source.uri) {
                return false;
            }
            target.copy_from (source);
            item_updated (position);
            return true;
        }

        /**
         * Returns the index of the first item with `uri`, or -1.
         */
        public int index_of_uri (string uri) {
            if (uri.length == 0) {
                return -1;
            }

            for (uint i = 0; i < store.get_n_items (); i++) {
                var info = get_media (i);
                if (info != null && info.uri == uri) {
                    return (int) i;
                }
            }
            return -1;
        }

        public bool contains_uri (string uri) {
            return index_of_uri (uri) >= 0;
        }

        /**
         * Appends an item without checking for duplicates.
         */
        public void append (MediaInfo item) {
            if (item == null) {
                return;
            }

            store.append (item);
            if (_current_index < 0) {
                set_current (0);
            }
        }

        /**
         * Appends an item unless an item with the same URI is already present.
         *
         * Returns true when the item was added.
         */
        public bool append_unique (MediaInfo item) {
            if (item == null || item.uri.length == 0 || contains_uri (item.uri)) {
                return false;
            }
            append (item);
            return true;
        }

        /**
         * Inserts an item without checking for duplicates.
         *
         * Inserting before the current item keeps the same item current and
         * advances the current index by one.
         */
        public void insert (uint position, MediaInfo item) {
            uint n_items = store.get_n_items ();
            if (item == null || position > n_items) {
                return;
            }

            store.insert (position, item);

            if (_current_index < 0) {
                set_current (0);
            } else if ((int) position <= _current_index) {
                _current_index++;
                current_changed (_current_index);
            }
        }

        /**
         * Inserts an item at `position` unless the URI already exists.
         *
         * Returns true when the item was added.
         */
        public bool insert_unique (uint position, MediaInfo item) {
            if (item == null || item.uri.length == 0 || position > store.get_n_items ()) {
                return false;
            }
            if (contains_uri (item.uri)) {
                return false;
            }
            insert (position, item);
            return true;
        }

        /**
         * Removes the item at `position`.
         *
         * When the current item is removed, the item that takes its place is
         * selected, or the previous item when the last item was removed. When
         * an item before the current one is removed the index is shifted so
         * the same item stays current. `current_changed` is emitted in both
         * cases.
         *
         * Returns true when an item was removed.
         */
        public bool remove (uint position) {
            uint n_items = store.get_n_items ();
            if (position >= n_items) {
                return false;
            }

            bool removed_current = _current_index == (int) position;
            bool current_was_before = _current_index > (int) position;
            int previous_index = _current_index;

            store.remove (position);

            uint remaining = store.get_n_items ();
            if (remaining == 0) {
                _current_index = -1;
                if (previous_index != -1) {
                    current_changed (-1);
                }
                return true;
            }

            if (removed_current) {
                int replacement = (int) position < (int) remaining
                    ? (int) position
                    : (int) remaining - 1;
                _current_index = replacement;
                // Even when the index is unchanged the item at this index is
                // different, so listeners must re-read it.
                current_changed (_current_index);
            } else if (current_was_before) {
                _current_index--;
                current_changed (_current_index);
            }

            return true;
        }

        /**
         * Removes the current item, selecting an adjacent item when possible.
         *
         * Returns true when an item was removed.
         */
        public bool remove_current () {
            if (!has_current) {
                return false;
            }
            return remove ((uint) _current_index);
        }

        /**
         * Removes the first item with `uri`, if present.
         */
        public bool remove_uri (string uri) {
            int index = index_of_uri (uri);
            if (index < 0) {
                return false;
            }
            return remove ((uint) index);
        }

        /**
         * Moves an item to a new final position.
         *
         * `to` is the index the item should occupy after the move, matching
         * "move up/down" actions: [a, b], move(0, 1) -> [b, a]. The current
         * item follows the move when it is the moved item or when it lies
         * between the old and new positions.
         *
         * Returns true when the item was moved.
         */
        public bool move (uint from, uint to) {
            uint n_items = store.get_n_items ();
            if (from >= n_items || to >= n_items || from == to) {
                return false;
            }

            var item = store.get_item (from);
            if (item == null) {
                return false;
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

            return true;
        }

        public void clear () {
            if (store.get_n_items () == 0) {
                set_current (-1);
                return;
            }

            store.remove_all ();
            if (_current_index != -1) {
                _current_index = -1;
                current_changed (-1);
            }
        }

        /**
         * Sets the current index, or -1 to clear the selection.
         *
         * Out-of-range values are ignored; this mirrors GTK selection models
         * that keep the last valid state.
         */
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

        /**
         * Advances to the next item.
         *
         * With `wrap` false (the MVP default) the last item is a boundary and
         * the current item is left unchanged. With `wrap` true the model
         * wraps to the first item.
         *
         * Returns true when the current index changed.
         */
        public bool next (bool wrap = false) {
            uint n_items = store.get_n_items ();
            if (n_items == 0) {
                return false;
            }

            int target;
            if (_current_index < 0) {
                target = 0;
            } else if (_current_index + 1 < (int) n_items) {
                target = _current_index + 1;
            } else if (wrap) {
                target = 0;
            } else {
                return false;
            }

            if (target == _current_index) {
                return false;
            }
            set_current (target);
            return true;
        }

        /**
         * Moves to the previous item.
         *
         * With `wrap` false (the MVP default) the first item is a boundary and
         * the current item is left unchanged. With `wrap` true the model
         * wraps to the last item. When nothing is selected, the first item is
         * selected.
         *
         * Returns true when the current index changed.
         */
        public bool previous (bool wrap = false) {
            uint n_items = store.get_n_items ();
            if (n_items == 0) {
                return false;
            }

            int target;
            if (_current_index < 0) {
                target = 0;
            } else if (_current_index > 0) {
                target = _current_index - 1;
            } else if (wrap) {
                target = (int) n_items - 1;
            } else {
                return false;
            }

            if (target == _current_index) {
                return false;
            }
            set_current (target);
            return true;
        }
    }
}

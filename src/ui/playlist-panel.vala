/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Playlist side panel backed by Gtk.ListView and PlaylistModel.
     *
     * This is a queue view, not a media library: it only shows the items the
     * user explicitly added and the recent files kept by Recents.
     */
    public class PlaylistPanel : Gtk.Box {
        public signal void play_requested (uint position);

        private PlaylistModel playlist;
        private Gtk.ListView list_view;
        private Gtk.Label empty_label;
        private Gtk.Stack stack;

        public PlaylistPanel (PlaylistModel playlist) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
            this.playlist = playlist;
            set_size_request (300, -1);
            add_css_class ("medial-playlist");

            var header = new Gtk.Label (_("Playlist"));
            header.add_css_class ("title-4");
            header.set_xalign (0.0f);
            header.set_margin_top (12);
            header.set_margin_bottom (8);
            header.set_margin_start (12);
            header.set_margin_end (12);

            var factory = new Gtk.SignalListItemFactory ();
            factory.setup.connect ((object) => {
                var list_item = object as Gtk.ListItem;
                if (list_item == null) {
                    return;
                }
                var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
                box.set_margin_top (6);
                box.set_margin_bottom (6);
                box.set_margin_start (12);
                box.set_margin_end (12);
                var title = new Gtk.Label ("");
                title.set_xalign (0.0f);
                title.set_ellipsize (Pango.EllipsizeMode.END);
                var subtitle = new Gtk.Label ("");
                subtitle.set_xalign (0.0f);
                subtitle.add_css_class ("dim-label");
                subtitle.add_css_class ("caption");
                box.append (title);
                box.append (subtitle);
                list_item.set_child (box);
            });
            factory.bind.connect ((object) => {
                var list_item = object as Gtk.ListItem;
                if (list_item == null) {
                    return;
                }
                var info = list_item.get_item () as MediaInfo;
                var box = list_item.get_child () as Gtk.Box;
                if (info == null || box == null) {
                    return;
                }
                var title = box.get_first_child () as Gtk.Label;
                var subtitle = title != null ? title.get_next_sibling () as Gtk.Label : null;
                if (title != null) {
                    title.set_text (info.title);
                }
                if (subtitle != null) {
                    string details = MediaInfo.format_duration (info.duration_us);
                    var resolution = info.resolution_text ();
                    if (resolution.length > 0) {
                        details = "%s · %s".printf (resolution, details);
                    }
                    subtitle.set_text (details);
                }
                box.set_tooltip_text (info.uri);
            });

            var selection = new Gtk.SingleSelection (playlist);
            selection.set_autoselect (false);
            selection.set_can_unselect (true);

            list_view = new Gtk.ListView (selection, factory);
            list_view.set_show_separators (true);
            list_view.activate.connect ((position) => {
                play_requested (position);
            });

            var scrolled = new Gtk.ScrolledWindow ();
            scrolled.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scrolled.set_child (list_view);
            scrolled.set_vexpand (true);

            empty_label = new Gtk.Label (_("The playlist is empty."));
            empty_label.add_css_class ("dim-label");
            empty_label.set_halign (Gtk.Align.CENTER);
            empty_label.set_valign (Gtk.Align.CENTER);

            stack = new Gtk.Stack ();
            stack.add_named (empty_label, "empty");
            stack.add_named (scrolled, "list");
            stack.set_visible_child_name ("empty");
            stack.set_vexpand (true);

            playlist.items_changed.connect (() => {
                stack.set_visible_child_name (
                    playlist.get_n_items () == 0 ? "empty" : "list");
            });

            append (header);
            append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            append (stack);
        }

        public void select (uint position) {
            var model = list_view.get_model () as Gtk.SingleSelection;
            if (model != null) {
                model.set_selected (position);
            }
            list_view.scroll_to (position, Gtk.ListScrollFlags.NONE, null);
        }
    }
}

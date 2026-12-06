/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Playlist side panel backed by Gtk.ListView and PlaylistModel.
     *
     * This is a queue view, not a media library: it only shows the items the
     * user explicitly added. The panel owns no playback state; every command
     * is emitted with the row position and handled by MainWindow. The current
     * playing item is marked with an icon (not only a colour) and the list
     * selection follows the current item.
     */
    public class PlaylistPanel : Gtk.Box {
        public signal void play_requested (uint position);
        public signal void remove_requested (uint position);
        public signal void move_up_requested (uint position);
        public signal void move_down_requested (uint position);
        public signal void show_in_folder_requested (uint position);
        public signal void copy_path_requested (uint position);
        public signal void close_requested ();

        private PlaylistModel playlist;
        private Gtk.ListView list_view;
        private Gtk.SingleSelection selection;
        private Gtk.Stack stack;
        private Gtk.Button add_button;
        private Gtk.Button remove_button;
        private Gtk.Button up_button;
        private Gtk.Button down_button;
        private Gtk.MenuButton header_actions_button;
        private Gtk.Button header_close_button;
        private GLib.List<Gtk.ListItem> bound_items;
        private bool overlay_mode = false;

        private delegate void MenuCallback ();

        public PlaylistPanel (PlaylistModel playlist) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
            this.playlist = playlist;
            set_hexpand (true);
            set_vexpand (true);
            add_css_class ("medial-playlist");
            bound_items = new GLib.List<Gtk.ListItem> ();

            var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
            header.set_margin_top (8);
            header.set_margin_bottom (6);
            header.set_margin_start (12);
            header.set_margin_end (6);

            var title = new Gtk.Label (_("Playlist"));
            title.add_css_class ("title-4");
            title.set_xalign (0.0f);
            title.set_hexpand (true);
            title.set_ellipsize (Pango.EllipsizeMode.END);
            title.set_tooltip_text (
                _("Single-click selects; double-click or Enter plays."));

            add_button = new Gtk.Button.from_icon_name ("list-add-symbolic");
            add_button.set_action_name ("win.open");
            add_button.set_tooltip_text (_("Add Media…"));
            add_button.add_css_class ("flat");
            add_button.update_property (Gtk.AccessibleProperty.LABEL, _("Add Media…"), -1);

            remove_button = new Gtk.Button.from_icon_name ("list-remove-symbolic");
            remove_button.set_tooltip_text (_("Remove Selected Item"));
            remove_button.add_css_class ("flat");
            remove_button.update_property (
                Gtk.AccessibleProperty.LABEL, _("Remove Selected Item"), -1);
            remove_button.clicked.connect (() => {
                int position = selected_position ();
                if (position >= 0) {
                    remove_requested ((uint) position);
                }
            });

            up_button = new Gtk.Button.from_icon_name ("go-up-symbolic");
            up_button.set_tooltip_text (_("Move Up"));
            up_button.add_css_class ("flat");
            up_button.update_property (Gtk.AccessibleProperty.LABEL, _("Move Up"), -1);
            up_button.clicked.connect (() => {
                int position = selected_position ();
                if (position >= 0) {
                    move_up_requested ((uint) position);
                }
            });

            down_button = new Gtk.Button.from_icon_name ("go-down-symbolic");
            down_button.set_tooltip_text (_("Move Down"));
            down_button.add_css_class ("flat");
            down_button.update_property (Gtk.AccessibleProperty.LABEL, _("Move Down"), -1);
            down_button.clicked.connect (() => {
                int position = selected_position ();
                if (position >= 0) {
                    move_down_requested ((uint) position);
                }
            });

            var actions_menu = new GLib.Menu ();
            actions_menu.append (_("Add Media…"), "win.open");
            actions_menu.append (_("Remove Selected Item"), "win.remove-selected");
            actions_menu.append (_("Move Up"), "win.move-up");
            actions_menu.append (_("Move Down"), "win.move-down");

            header_actions_button = new Gtk.MenuButton ();
            header_actions_button.set_icon_name ("view-more-symbolic");
            header_actions_button.set_menu_model (actions_menu);
            header_actions_button.set_tooltip_text (_("More"));
            header_actions_button.add_css_class ("flat");
            header_actions_button.update_property (
                Gtk.AccessibleProperty.LABEL, _("More"), -1);

            header_close_button = new Gtk.Button.from_icon_name (
                "window-close-symbolic");
            header_close_button.set_tooltip_text (_("Close"));
            header_close_button.add_css_class ("flat");
            header_close_button.update_property (
                Gtk.AccessibleProperty.LABEL, _("Close"), -1);
            header_close_button.clicked.connect (() => close_requested ());

            header.append (title);
            header.append (add_button);
            header.append (remove_button);
            header.append (up_button);
            header.append (down_button);
            header.append (header_actions_button);
            header.append (header_close_button);
            set_overlay_mode (false);

            var factory = new Gtk.SignalListItemFactory ();
            factory.setup.connect ((object) => {
                var list_item = object as Gtk.ListItem;
                if (list_item == null) {
                    return;
                }

                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                row.set_margin_top (6);
                row.set_margin_bottom (6);
                row.set_margin_start (8);
                row.set_margin_end (12);

                var marker = new Gtk.Image.from_icon_name (
                    "media-playback-start-symbolic");
                marker.set_pixel_size (14);
                marker.set_valign (Gtk.Align.CENTER);
                marker.set_visible (false);
                marker.set_tooltip_text (_("Now Playing"));

                var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
                text.set_hexpand (true);

                var title_label = new Gtk.Label ("");
                title_label.set_xalign (0.0f);
                title_label.set_ellipsize (Pango.EllipsizeMode.END);
                title_label.set_max_width_chars (32);

                var subtitle = new Gtk.Label ("");
                subtitle.set_xalign (0.0f);
                subtitle.add_css_class ("dim-label");
                subtitle.add_css_class ("caption");
                subtitle.set_ellipsize (Pango.EllipsizeMode.END);

                text.append (title_label);
                text.append (subtitle);
                row.append (marker);
                row.append (text);
                list_item.set_child (row);

                var menu_gesture = new Gtk.GestureClick ();
                menu_gesture.set_button (3);
                menu_gesture.pressed.connect ((n_press, x, y) => {
                    uint position = list_item.get_position ();
                    if (position == Gtk.INVALID_LIST_POSITION) {
                        return;
                    }
                    selection.set_selected (position);
                    show_context_menu (row, position);
                });
                row.add_controller (menu_gesture);

                row.add_css_class ("medial-playlist-row");
                row.update_property (Gtk.AccessibleProperty.DESCRIPTION,
                    _("Double-click or press Enter to play"), -1);
            });

            factory.bind.connect ((object) => {
                var list_item = object as Gtk.ListItem;
                if (list_item == null) {
                    return;
                }
                if (!list_contains (list_item)) {
                    bound_items.append (list_item);
                }

                update_row_content (list_item);
                update_row_marker (list_item);
            });

            factory.unbind.connect ((object) => {
                var list_item = object as Gtk.ListItem;
                if (list_item != null) {
                    bound_items.remove (list_item);
                }
            });

            selection = new Gtk.SingleSelection (playlist);
            selection.set_autoselect (false);
            selection.set_can_unselect (true);
            selection.notify["selected"].connect (() => {
                update_header_buttons ();
            });

            list_view = new Gtk.ListView (selection, factory);
            list_view.set_show_separators (true);
            list_view.set_single_click_activate (false);
            list_view.activate.connect ((position) => {
                play_requested (position);
            });

            var list_key = new Gtk.EventControllerKey ();
            list_key.key_pressed.connect ((keyval, keycode, state) => {
                bool is_menu_key = keyval == Gdk.Key.Menu;
                bool is_shift_f10 = keyval == Gdk.Key.F10
                    && (state & Gdk.ModifierType.SHIFT_MASK) != 0;
                if (!is_menu_key && !is_shift_f10) {
                    return false;
                }

                int position = selected_position ();
                if (position >= 0) {
                    show_context_menu (list_view, (uint) position);
                    return true;
                }
                return false;
            });
            list_view.add_controller (list_key);

            var scrolled = new Gtk.ScrolledWindow ();
            scrolled.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scrolled.set_child (list_view);
            scrolled.set_vexpand (true);

            var empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
            empty_box.set_halign (Gtk.Align.CENTER);
            empty_box.set_valign (Gtk.Align.CENTER);
            empty_box.set_margin_top (18);
            empty_box.set_margin_bottom (18);
            empty_box.set_margin_start (18);
            empty_box.set_margin_end (18);

            var empty_label = new Gtk.Label (_("The playlist is empty."));
            empty_label.add_css_class ("dim-label");
            empty_label.set_wrap (true);
            empty_label.set_justify (Gtk.Justification.CENTER);

            var empty_open = new Gtk.Button.with_label (_("Open Media…"));
            empty_open.set_action_name ("win.open");
            empty_open.add_css_class ("suggested-action");
            empty_open.set_halign (Gtk.Align.CENTER);

            empty_box.append (empty_label);
            empty_box.append (empty_open);

            stack = new Gtk.Stack ();
            stack.add_named (empty_box, "empty");
            stack.add_named (scrolled, "list");
            stack.set_visible_child_name (
                playlist.get_n_items () == 0 ? "empty" : "list");
            stack.set_vexpand (true);

            playlist.items_changed.connect (() => {
                stack.set_visible_child_name (
                    playlist.get_n_items () == 0 ? "empty" : "list");
                refresh_current_marker ();
                update_header_buttons ();
            });

            playlist.item_updated.connect ((position) => {
                foreach (var list_item in bound_items) {
                    if (list_item.get_position () == position) {
                        update_row_content (list_item);
                        break;
                    }
                }
            });

            playlist.current_changed.connect ((index) => {
                if (index >= 0) {
                    select ((uint) index);
                }
                refresh_current_marker ();
            });

            append (header);
            append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            append (stack);

            update_header_buttons ();
        }

        /**
         * Switches between the docked sidebar and the overlay sheet. In an
         * overlay the per-item header buttons collapse into one menu button
         * so the panel does not impose a wide minimum on narrow windows.
         */
        public void set_overlay_mode (bool overlay) {
            overlay_mode = overlay;
            if (overlay) {
                add_css_class ("medial-playlist-overlay");
            } else {
                remove_css_class ("medial-playlist-overlay");
            }
            if (add_button == null) {
                return;
            }
            add_button.set_visible (!overlay);
            remove_button.set_visible (!overlay);
            up_button.set_visible (!overlay);
            down_button.set_visible (!overlay);
            header_actions_button.set_visible (overlay);
            header_close_button.set_visible (overlay);
        }

        public bool is_overlay_mode () {
            return overlay_mode;
        }

        private bool list_contains (Gtk.ListItem item) {
            foreach (var bound in bound_items) {
                if (bound == item) {
                    return true;
                }
            }
            return false;
        }

        private void update_header_buttons () {
            bool has_selection = selected_position () >= 0;
            bool has_multiple = playlist.get_n_items () > 1;
            remove_button.set_sensitive (has_selection);
            up_button.set_sensitive (has_selection && has_multiple);
            down_button.set_sensitive (has_selection && has_multiple);
        }

        public int selected_position () {
            uint selected = selection.get_selected ();
            if (selected == Gtk.INVALID_LIST_POSITION) {
                return -1;
            }
            return (int) selected;
        }

        private void update_row_content (Gtk.ListItem list_item) {
            var info = list_item.get_item () as MediaInfo;
            var row = list_item.get_child () as Gtk.Box;
            if (info == null || row == null) {
                return;
            }

            var marker = row.get_first_child () as Gtk.Image;
            var text = marker != null
                ? marker.get_next_sibling () as Gtk.Box
                : null;
            var title_widget = text != null
                ? text.get_first_child () as Gtk.Label
                : null;
            var subtitle = title_widget != null
                ? title_widget.get_next_sibling () as Gtk.Label
                : null;

            if (title_widget != null) {
                title_widget.set_text (info.title);
                title_widget.set_tooltip_text (UiUtils.display_uri (info.uri));
            }
            if (subtitle != null) {
                var details = MediaInfo.format_duration (info.duration_us);
                var resolution = info.resolution_text ();
                if (resolution.length > 0) {
                    details = "%s · %s".printf (resolution, details);
                }
                subtitle.set_text (details);
            }
            row.set_tooltip_text (UiUtils.display_uri (info.uri));
            row.update_property (Gtk.AccessibleProperty.LABEL, info.title, -1);
        }

        private void update_row_marker (Gtk.ListItem list_item) {
            var row = list_item.get_child () as Gtk.Box;
            if (row == null) {
                return;
            }
            var marker = row.get_first_child () as Gtk.Image;
            if (marker == null) {
                return;
            }

            uint position = list_item.get_position ();
            bool current = position != Gtk.INVALID_LIST_POSITION
                && playlist.current_index == (int) position;
            marker.set_visible (current);
            if (current) {
                row.add_css_class ("medial-playlist-current");
            } else {
                row.remove_css_class ("medial-playlist-current");
            }
        }

        private void refresh_current_marker () {
            foreach (var list_item in bound_items) {
                update_row_marker (list_item);
            }
        }

        private void show_context_menu (Gtk.Widget anchor, uint position) {
            var popover = new Gtk.Popover ();
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            box.set_margin_top (6);
            box.set_margin_bottom (6);
            box.set_margin_start (6);
            box.set_margin_end (6);
            box.set_size_request (210, -1);

            box.append (context_row (_("Play"), () => {
                play_requested (position);
            }));
            box.append (context_row (_("Remove"), () => {
                remove_requested (position);
            }));
            box.append (context_row (_("Move Up"), () => {
                move_up_requested (position);
            }, position > 0));
            box.append (context_row (_("Move Down"), () => {
                move_down_requested (position);
            }, position + 1 < playlist.get_n_items ()));
            box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            box.append (context_row (_("Show in Files"), () => {
                show_in_folder_requested (position);
            }));
            box.append (context_row (_("Copy Path"), () => {
                copy_path_requested (position);
            }));

            popover.set_child (box);
            popover.set_parent (anchor);
            popover.closed.connect (() => {
                popover.unparent ();
            });
            popover.popup ();
        }

        private Gtk.Button context_row (string label,
                                        MenuCallback callback,
                                        bool sensitive = true) {
            var text = new Gtk.Label (label);
            text.set_xalign (0.0f);
            text.set_hexpand (true);
            var button = new Gtk.Button ();
            button.set_child (text);
            button.set_halign (Gtk.Align.FILL);
            button.set_sensitive (sensitive);
            button.add_css_class ("flat");
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            button.clicked.connect (() => {
                callback ();
                var popover = button.get_ancestor (typeof (Gtk.Popover)) as Gtk.Popover;
                if (popover != null) {
                    popover.popdown ();
                }
            });
            return button;
        }

        public void select (uint position) {
            if (position == Gtk.INVALID_LIST_POSITION
                || position >= playlist.get_n_items ()) {
                return;
            }
            selection.set_selected (position);
            list_view.scroll_to (position, Gtk.ListScrollFlags.NONE, null);
        }
    }
}

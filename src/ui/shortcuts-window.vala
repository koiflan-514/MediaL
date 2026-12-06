/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Keyboard shortcut browser.
     *
     * The stock Gtk.ShortcutsWindow cannot shrink below its fixed 700x760
     * minimum, which makes it unusable on small screens and at 200% text
     * scale. This window keeps the same sections and translated strings but
     * uses a Gtk.Stack of scrollable pages, so it can be resized down to
     * 360x320. A section dropdown selects the page on every width; unlike
     * Gtk.StackSwitcher it has a small minimum width, so it can never stop
     * the window from shrinking.
     */
    public class ShortcutsWindow : GLib.Object {
        public Gtk.Window? window { get; private set; }

        private const int DEFAULT_WIDTH = 680;
        private const int DEFAULT_HEIGHT = 720;
        private const int MIN_WIDTH = 360;
        private const int MIN_HEIGHT = 320;

        private Gtk.Stack stack;
        private Gtk.DropDown dropdown;
        private string[] section_names = {};
        private bool syncing_selection = false;

        public ShortcutsWindow (Gtk.Window? parent) {
            var win = new Gtk.Window ();
            window = win;
            win.set_title (_("Keyboard Shortcuts"));
            win.set_transient_for (parent);
            win.set_modal (false);
            win.set_destroy_with_parent (true);

            double scale = UiUtils.text_scale ();
            int preferred_width = scale >= 1.75 ? 760 : DEFAULT_WIDTH;
            int preferred_height = scale >= 1.75 ? 840 : DEFAULT_HEIGHT;
            UiUtils.configure_dialog (win, parent,
                                      preferred_width, preferred_height,
                                      MIN_WIDTH, MIN_HEIGHT);

            stack = new Gtk.Stack ();
            stack.set_hhomogeneous (false);
            stack.set_vhomogeneous (false);
            stack.set_transition_type (Gtk.StackTransitionType.NONE);
            stack.set_vexpand (true);

            build_sections ();

            dropdown = new Gtk.DropDown.from_strings ({
                _("Playback"),
                _("Volume and Speed"),
                _("Tracks and Subtitles"),
                _("View"),
                _("Playlist"),
                _("Mouse"),
                _("Application")
            });
            dropdown.set_valign (Gtk.Align.CENTER);
            dropdown.set_halign (Gtk.Align.CENTER);
            dropdown.update_property (
                Gtk.AccessibleProperty.LABEL, _("Keyboard Shortcuts"), -1);
            dropdown.notify["selected"].connect (() => {
                if (syncing_selection) {
                    return;
                }
                uint index = dropdown.get_selected ();
                if (index < section_names.length) {
                    stack.set_visible_child_name (section_names[index]);
                }
            });
            stack.notify["visible-child-name"].connect (() => {
                sync_dropdown ();
            });

            var header = new Gtk.HeaderBar ();
            header.set_title_widget (dropdown);
            win.set_titlebar (header);

            var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            content.set_vexpand (true);
            content.append (stack);
            win.set_child (content);

            stack.set_visible_child_name ("playback");
            dropdown.set_selected (0);

            var escape = new Gtk.EventControllerKey ();
            escape.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval == Gdk.Key.Escape) {
                    win.close ();
                    return true;
                }
                return false;
            });
            ((Gtk.Widget) win).add_controller (escape);

            win.map.connect (() => {
                GLib.Idle.add (() => {
                    dropdown.grab_focus ();
                    return false;
                });
            });
        }

        public void present () {
            if (window != null) {
                window.present ();
            }
        }

        private void sync_dropdown () {
            if (syncing_selection) {
                return;
            }
            string? name = stack.get_visible_child_name ();
            if (name == null) {
                return;
            }
            syncing_selection = true;
            for (uint i = 0; i < section_names.length; i++) {
                if (section_names[i] == name) {
                    dropdown.set_selected (i);
                    break;
                }
            }
            syncing_selection = false;
        }

        private void build_sections () {
            var playback = make_page ();
            var grid = append_group (playback, _("Playback"));
            int row = 0;
            add_shortcut (grid, row++, _("Play / Pause"), "space");
            add_shortcut (grid, row++, _("Play / Pause"), "k");
            add_shortcut (grid, row++, _("Previous Item"), "Page_Up");
            add_shortcut (grid, row++, _("Next Item"), "Page_Down");
            add_shortcut (grid, row++, _("Seek Backward 5 Seconds"), "Left");
            add_shortcut (grid, row++, _("Seek Forward 5 Seconds"), "Right");
            add_shortcut (grid, row++, _("Seek Backward 1 Second"), "<Shift>Left");
            add_shortcut (grid, row++, _("Seek Forward 1 Second"), "<Shift>Right");
            add_shortcut (grid, row++, _("Go to Start"), "Home");
            add_shortcut (grid, row++, _("Go to End"), "End");
            add_page (playback, "playback", _("Playback"));

            var volume = make_page ();
            grid = append_group (volume, _("Volume and Speed"));
            row = 0;
            add_shortcut (grid, row++, _("Volume Up"), "Up");
            add_shortcut (grid, row++, _("Volume Down"), "Down");
            add_shortcut (grid, row++, _("Mute"), "m");
            add_page (volume, "volume", _("Volume and Speed"));

            var tracks = make_page ();
            grid = append_group (tracks, _("Tracks and Subtitles"));
            row = 0;
            add_shortcut (grid, row++, _("Toggle Subtitles"), "v");
            add_shortcut (grid, row++, _("Audio Track Menu"), "a");
            add_shortcut (grid, row++, _("Media Information"), "<Primary>i");
            add_page (tracks, "tracks", _("Tracks and Subtitles"));

            var view = make_page ();
            grid = append_group (view, _("View"));
            row = 0;
            add_shortcut (grid, row++, _("Fullscreen"), "f");
            add_shortcut (grid, row++, _("Fullscreen"), "F11");
            add_shortcut (grid, row++, _("Exit Fullscreen"), "Escape");
            add_shortcut (grid, row++, _("Toggle Playlist"), "l");
            add_shortcut (grid, row++, _("Take Screenshot"), "s");
            add_page (view, "view", _("View"));

            var playlist = make_page ();
            grid = append_group (playlist, _("Playlist"));
            row = 0;
            add_shortcut (grid, row++, _("Remove Selected Item"), "Delete");
            add_page (playlist, "playlist", _("Playlist"));

            var mouse = make_page ();
            grid = append_group (mouse, _("Mouse"));
            row = 0;
            add_mouse_shortcut (grid, row++, _("Left Click"),
                                _("Play / Pause"));
            add_mouse_shortcut (grid, row++, _("Double Click"),
                                _("Fullscreen"));
            add_mouse_shortcut (grid, row++, _("Right Click"),
                                _("Context Menu"));
            add_mouse_shortcut (grid, row++, _("Middle Click"), _("Mute"));
            add_mouse_shortcut (grid, row++, _("Wheel Up / Down"),
                                _("Seek Forward / Backward 5 Seconds"));
            add_mouse_shortcut (grid, row++, _("Shift + Wheel"),
                                _("Seek Forward / Backward 1 Second"));
            add_mouse_shortcut (grid, row++, _("Ctrl + Wheel"),
                                _("Volume Up / Down 5%"));
            add_mouse_shortcut (grid, row++, _("Drag and Drop"),
                                _("Open Media"));
            add_mouse_shortcut (grid, row++, _("Drop a Subtitle File"),
                                _("Load Subtitle"));
            add_mouse_shortcut (grid, row++, _("Playlist Single Click"),
                                _("Select Only"));
            add_mouse_shortcut (grid, row++, _("Playlist Double Click"),
                                _("Play"));
            add_page (mouse, "mouse", _("Mouse"));

            var application = make_page ();
            grid = append_group (application, _("Application"));
            row = 0;
            add_shortcut (grid, row++, _("Open File"), "o");
            add_shortcut (grid, row++, _("Open File"), "<Primary>o");
            add_shortcut (grid, row++, _("Settings"), "<Primary>comma");
            add_shortcut (grid, row++, _("Keyboard Shortcuts"), "F1");
            add_shortcut (grid, row++, _("Quit"), "<Primary>q");
            add_page (application, "application", _("Application"));
        }

        private Gtk.Box make_page () {
            var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
            page.set_margin_top (18);
            page.set_margin_bottom (18);
            page.set_margin_start (18);
            page.set_margin_end (18);
            page.set_vexpand (true);
            return page;
        }

        private void add_page (Gtk.Box page, string name, string title) {
            var scroll = new Gtk.ScrolledWindow ();
            scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scroll.set_min_content_height (200);
            scroll.set_vexpand (true);
            scroll.set_child (page);
            scroll.update_property (Gtk.AccessibleProperty.LABEL, title, -1);

            stack.add_titled (scroll, name, title);
            section_names += name;
        }

        private Gtk.Grid append_group (Gtk.Box page, string title) {
            var heading = new Gtk.Label (title);
            heading.set_xalign (0.0f);
            heading.set_wrap (true);
            heading.add_css_class ("title-4");
            page.append (heading);

            var grid = new Gtk.Grid ();
            grid.set_row_spacing (8);
            grid.set_column_spacing (24);
            grid.set_hexpand (true);
            grid.set_valign (Gtk.Align.START);
            page.append (grid);

            page.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            return grid;
        }

        private void add_mouse_shortcut (Gtk.Grid grid,
                                         int row,
                                         string gesture,
                                         string action) {
            var label = new Gtk.Label (action);
            label.set_xalign (0.0f);
            label.set_wrap (true);
            label.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
            label.set_hexpand (true);
            label.set_valign (Gtk.Align.CENTER);

            var keys = new Gtk.Label (gesture);
            keys.set_xalign (1.0f);
            keys.set_wrap (true);
            keys.set_halign (Gtk.Align.END);
            keys.set_valign (Gtk.Align.CENTER);
            keys.add_css_class ("dim-label");
            keys.update_property (Gtk.AccessibleProperty.LABEL, action, -1);

            grid.attach (label, 0, row, 1, 1);
            grid.attach (keys, 1, row, 1, 1);
        }

        private void add_shortcut (Gtk.Grid grid,
                                   int row,
                                   string title,
                                   string accelerator) {
            var label = new Gtk.Label (title);
            label.set_xalign (0.0f);
            label.set_wrap (true);
            label.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
            label.set_hexpand (true);
            label.set_valign (Gtk.Align.CENTER);

            var keys = new Gtk.ShortcutLabel (accelerator);
            keys.set_valign (Gtk.Align.CENTER);
            keys.set_halign (Gtk.Align.END);
            keys.update_property (Gtk.AccessibleProperty.LABEL, title, -1);

            grid.attach (label, 0, row, 1, 1);
            grid.attach (keys, 1, row, 1, 1);
        }
    }
}

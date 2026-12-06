/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Keyboard shortcut browser built on Gtk.ShortcutsWindow.
     *
     * Gtk.ShortcutsWindow is documented to be constructed through GtkBuilder:
     * creating it with g_object_new leaves its internal stack uninitialized.
     * The UI definition is generated at runtime so every visible string still
     * goes through gettext, while the result remains a real Gtk.ShortcutsWindow
     * (no libadwaita dependency).
     */
    public class ShortcutsWindow : GLib.Object {
        public Gtk.ShortcutsWindow? window { get; private set; }

        public ShortcutsWindow (Gtk.Window? parent) {
            var builder = new Gtk.Builder ();
            try {
                builder.add_from_string (build_ui_definition (), -1);
            } catch (GLib.Error e) {
                GLib.warning ("Could not build the shortcuts window: %s", e.message);
            }

            window = builder.get_object ("shortcuts_window")
                as Gtk.ShortcutsWindow;
            if (window == null) {
                GLib.warning ("GtkShortcutsWindow is unavailable in this GTK build.");
                return;
            }

            window.set_title (_("Keyboard Shortcuts"));
            window.set_transient_for (parent);
            window.set_default_size (700, 760);
            window.set_destroy_with_parent (true);
        }

        public void present () {
            if (window != null) {
                window.present ();
            }
        }

        private string build_ui_definition () {
            var ui = new GLib.StringBuilder ();
            ui.append ("<interface><object class=\"GtkShortcutsWindow\" id=\"shortcuts_window\">");
            ui.append ("<property name=\"modal\">0</property>");

            append_section_begin (ui, "playback", _("Playback"));
            append_group_begin (ui, _("Playback"));
            append_shortcut (ui, _("Play / Pause"), "space");
            append_shortcut (ui, _("Play / Pause"), "k");
            append_shortcut (ui, _("Previous Item"), "Page_Up");
            append_shortcut (ui, _("Next Item"), "Page_Down");
            append_shortcut (ui, _("Seek Backward 5 Seconds"), "Left");
            append_shortcut (ui, _("Seek Forward 5 Seconds"), "Right");
            append_shortcut (ui, _("Seek Backward 1 Second"), "<Shift>Left");
            append_shortcut (ui, _("Seek Forward 1 Second"), "<Shift>Right");
            append_shortcut (ui, _("Go to Start"), "Home");
            append_shortcut (ui, _("Go to End"), "End");
            append_group_end (ui);
            append_section_end (ui);

            append_section_begin (ui, "volume", _("Volume and Speed"));
            append_group_begin (ui, _("Volume and Speed"));
            append_shortcut (ui, _("Volume Up"), "Up");
            append_shortcut (ui, _("Volume Down"), "Down");
            append_shortcut (ui, _("Mute"), "m");
            append_group_end (ui);
            append_section_end (ui);

            append_section_begin (ui, "tracks", _("Tracks and Subtitles"));
            append_group_begin (ui, _("Tracks and Subtitles"));
            append_shortcut (ui, _("Toggle Subtitles"), "v");
            append_shortcut (ui, _("Audio Track Menu"), "a");
            append_shortcut (ui, _("Media Information"), "<Primary>i");
            append_group_end (ui);
            append_section_end (ui);

            append_section_begin (ui, "view", _("View"));
            append_group_begin (ui, _("View"));
            append_shortcut (ui, _("Fullscreen"), "f");
            append_shortcut (ui, _("Fullscreen"), "F11");
            append_shortcut (ui, _("Exit Fullscreen"), "Escape");
            append_shortcut (ui, _("Toggle Playlist"), "l");
            append_shortcut (ui, _("Take Screenshot"), "s");
            append_group_end (ui);
            append_section_end (ui);

            append_section_begin (ui, "playlist", _("Playlist"));
            append_group_begin (ui, _("Playlist"));
            append_shortcut (ui, _("Remove Selected Item"), "Delete");
            append_group_end (ui);
            append_section_end (ui);

            append_section_begin (ui, "application", _("Application"));
            append_group_begin (ui, _("Application"));
            append_shortcut (ui, _("Open File"), "o");
            append_shortcut (ui, _("Open File"), "<Primary>o");
            append_shortcut (ui, _("Settings"), "<Primary>comma");
            append_shortcut (ui, _("Keyboard Shortcuts"), "F1");
            append_shortcut (ui, _("Quit"), "<Primary>q");
            append_group_end (ui);
            append_section_end (ui);

            ui.append ("</object></interface>");
            return ui.str;
        }

        private static void append_section_begin (GLib.StringBuilder ui,
                                                  string name,
                                                  string title) {
            ui.append ("<child><object class=\"GtkShortcutsSection\">");
            ui.append ("<property name=\"section-name\">");
            ui.append (xml_escape (name));
            ui.append ("</property><property name=\"title\">");
            ui.append (xml_escape (title));
            ui.append ("</property>");
        }

        private static void append_section_end (GLib.StringBuilder ui) {
            ui.append ("</object></child>");
        }

        private static void append_group_begin (GLib.StringBuilder ui,
                                                string title) {
            ui.append ("<child><object class=\"GtkShortcutsGroup\">");
            ui.append ("<property name=\"title\">");
            ui.append (xml_escape (title));
            ui.append ("</property>");
        }

        private static void append_group_end (GLib.StringBuilder ui) {
            ui.append ("</object></child>");
        }

        private static void append_shortcut (GLib.StringBuilder ui,
                                             string title,
                                             string accelerator) {
            ui.append ("<child><object class=\"GtkShortcutsShortcut\">");
            ui.append ("<property name=\"title\">");
            ui.append (xml_escape (title));
            ui.append ("</property><property name=\"accelerator\">");
            ui.append (xml_escape (accelerator));
            ui.append ("</property></object></child>");
        }

        private static string xml_escape (string text) {
            return GLib.Markup.escape_text (text);
        }
    }
}

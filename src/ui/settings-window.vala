/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Small settings window built with plain GTK4 widgets.
     *
     * Only the options required for the MVP are shown: hardware-decoding
     * preference, resume playback, the language explanation and a shortcut to
     * the keyboard-shortcuts window. Values are written through the Settings
     * wrapper so the build-tree binary keeps working without an installed
     * schema.
     */
    public class SettingsWindow : Gtk.Window {
        public signal void shortcuts_requested ();

        private Settings settings;
        private PlayerController player;
        private Gtk.DropDown hardware_dropdown;
        private Gtk.Switch resume_switch;
        private Gtk.Label decoder_label;
        private bool loading = true;

        public SettingsWindow (Gtk.Window parent,
                               Settings settings,
                               PlayerController player) {
            Object (
                title: _("Settings"),
                transient_for: parent,
                default_width: 540,
                modal: false
            );
            set_destroy_with_parent (true);

            this.settings = settings;
            this.player = player;

            var header = new Gtk.HeaderBar ();
            var title = new Gtk.Label (_("Settings"));
            title.add_css_class ("title-4");
            header.set_title_widget (title);

            var close_button = new Gtk.Button.from_icon_name ("window-close-symbolic");
            close_button.set_tooltip_text (_("Close"));
            close_button.add_css_class ("flat");
            close_button.update_property (Gtk.AccessibleProperty.LABEL, _("Close"), -1);
            close_button.clicked.connect (() => close ());
            header.pack_end (close_button);
            set_titlebar (header);

            var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            content.set_margin_top (12);
            content.set_margin_bottom (18);
            content.set_margin_start (18);
            content.set_margin_end (18);

            content.append (build_hardware_section ());
            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            content.append (build_resume_section ());
            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            content.append (build_language_section ());
            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            content.append (build_shortcuts_section ());

            var scroll = new Gtk.ScrolledWindow ();
            scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scroll.set_child (content);
            scroll.set_vexpand (true);
            set_child (scroll);

            loading = false;
            update_decoder_label ();
        }

        private Gtk.Widget build_hardware_section () {
            var section = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            section.set_margin_top (6);
            section.set_margin_bottom (12);

            hardware_dropdown = new Gtk.DropDown.from_strings ({
                _("Automatic"), _("Disabled")
            });
            hardware_dropdown.set_valign (Gtk.Align.CENTER);
            hardware_dropdown.set_selected (
                settings.hardware_decoding ? 0 : 1);
            hardware_dropdown.update_property (
                Gtk.AccessibleProperty.LABEL, _("Hardware decoding"), -1);
            hardware_dropdown.notify["selected"].connect (() => {
                if (loading) {
                    return;
                }
                bool enabled = hardware_dropdown.get_selected () == 0;
                settings.hardware_decoding = enabled;
                player.hardware_decoding = enabled
                    ? HardwareDecodingMode.AUTO
                    : HardwareDecodingMode.DISABLED;
                settings.sync ();
                update_decoder_label ();
            });

            section.append (make_row (
                _("Hardware decoding"),
                _("Use VA-API, NVDEC or V4L2 when available. Changes apply to the next opened media."),
                hardware_dropdown));

            var probe = player.probe_video_sink ();
            decoder_label = new Gtk.Label ("");
            decoder_label.set_xalign (0.0f);
            decoder_label.set_wrap (true);
            decoder_label.add_css_class ("dim-label");
            decoder_label.add_css_class ("caption");
            section.append (decoder_label);

            if (!probe.hardware_decoding_available) {
                var note = new Gtk.Label (
                    _("No hardware decoder was detected. Software decoding will be used."));
                note.set_xalign (0.0f);
                note.set_wrap (true);
                note.add_css_class ("dim-label");
                note.add_css_class ("caption");
                section.append (note);
            }

            return section;
        }

        private Gtk.Widget build_resume_section () {
            var section = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            section.set_margin_top (12);
            section.set_margin_bottom (12);

            resume_switch = new Gtk.Switch ();
            resume_switch.set_active (settings.resume_playback);
            resume_switch.set_valign (Gtk.Align.CENTER);
            resume_switch.update_property (
                Gtk.AccessibleProperty.LABEL, _("Resume playback"), -1);
            resume_switch.notify["active"].connect (() => {
                if (loading) {
                    return;
                }
                settings.resume_playback = resume_switch.get_active ();
                settings.sync ();
            });

            section.append (make_row (
                _("Resume playback"),
                _("Remember the last position of each media item and continue from there."),
                resume_switch));
            return section;
        }

        private Gtk.Widget build_language_section () {
            var section = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            section.set_margin_top (12);
            section.set_margin_bottom (12);

            var language = new Gtk.Label (
                settings.ui_language == "system" ? _("System language") : settings.ui_language);
            language.set_valign (Gtk.Align.CENTER);
            language.add_css_class ("dim-label");

            section.append (make_row (
                _("Language"),
                _("MediaL follows the system locale (English or Simplified Chinese). Restart the application after changing the system language."),
                language));
            return section;
        }

        private Gtk.Widget build_shortcuts_section () {
            var section = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            section.set_margin_top (12);

            var button = new Gtk.Button.with_label (_("Show Shortcuts"));
            button.set_valign (Gtk.Align.CENTER);
            button.clicked.connect (() => shortcuts_requested ());

            section.append (make_row (
                _("Keyboard shortcuts"),
                _("Browse every playback, navigation and window shortcut."),
                button));
            return section;
        }

        private Gtk.Widget make_row (string title,
                                     string subtitle,
                                     Gtk.Widget control) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
            row.set_margin_top (6);
            row.set_margin_bottom (6);

            var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            text.set_hexpand (true);

            var title_label = new Gtk.Label (title);
            title_label.set_xalign (0.0f);
            title_label.set_wrap (true);

            var subtitle_label = new Gtk.Label (subtitle);
            subtitle_label.set_xalign (0.0f);
            subtitle_label.set_wrap (true);
            subtitle_label.add_css_class ("dim-label");
            subtitle_label.add_css_class ("caption");

            text.append (title_label);
            text.append (subtitle_label);

            row.append (text);
            row.append (control);
            return row;
        }

        private void update_decoder_label () {
            if (decoder_label == null) {
                return;
            }

            var info = player.media_info;
            if (info == null) {
                decoder_label.set_text (_("No media is currently open."));
                return;
            }
            if (info.decoder_name.length == 0) {
                decoder_label.set_text (_("Current decoder: unknown"));
                return;
            }

            // TRANSLATORS: first %s is the decoder element name, second is
            // either "hardware decoding" or "software decoding".
            decoder_label.set_text (_("Current decoder: %s (%s)").printf (
                info.decoder_name,
                info.hardware_decoded
                    ? _("hardware decoding")
                    : _("software decoding")));
        }
    }
}

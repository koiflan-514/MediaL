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
     *
     * Layout follows docs/UI_RESPONSIVE.md: the window opens at a usable
     * height, scrolls vertically, and switches rows from side-by-side to
     * stacked when the effective content width (pixels divided by the text
     * scale) drops below 480 px. GTK's own decoration provides the only
     * close button.
     */
    public class SettingsWindow : Gtk.Window {
        public signal void shortcuts_requested ();

        private const int ROW_STACK_WIDTH = 480;
        private const int DEFAULT_WIDTH = 540;
        private const int DEFAULT_HEIGHT = 600;
        private const int MIN_WIDTH = 360;
        private const int MIN_HEIGHT = 420;

        private Settings settings;
        private PlayerController player;
        private Gtk.DropDown hardware_dropdown;
        private Gtk.Switch resume_switch;
        private Gtk.Label decoder_label;
        private Gtk.ScrolledWindow scroll;
        private Gtk.Box[] rows = {};
        private bool rows_vertical = false;
        private bool layout_initialised = false;
        private bool loading = true;

        public SettingsWindow (Gtk.Window parent,
                               Settings settings,
                               PlayerController player) {
            Object (
                title: _("Settings"),
                transient_for: parent,
                modal: false
            );
            set_destroy_with_parent (true);

            this.settings = settings;
            this.player = player;

            double scale = UiUtils.text_scale ();
            int preferred_width = scale >= 1.75 ? 600 : DEFAULT_WIDTH;
            double preferred_scale = scale < 1.5 ? scale : 1.5;
            int preferred_height = scale >= 1.75
                ? 1000
                : (int) (DEFAULT_HEIGHT * preferred_scale + 0.5);
            UiUtils.configure_dialog (this, parent,
                                      preferred_width, preferred_height,
                                      MIN_WIDTH, MIN_HEIGHT);

            var header = new Gtk.HeaderBar ();
            var title = new Gtk.Label (_("Settings"));
            title.add_css_class ("title-4");
            header.set_title_widget (title);
            set_titlebar (header);

            var content = new ResponsiveBox (Gtk.Orientation.VERTICAL, 0);
            content.set_margin_top (12);
            content.set_margin_bottom (18);
            content.set_margin_start (18);
            content.set_margin_end (18);
            content.set_vexpand (true);

            content.append (build_hardware_section ());
            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            content.append (build_resume_section ());
            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            content.append (build_language_section ());
            content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            content.append (build_shortcuts_section ());

            scroll = new Gtk.ScrolledWindow ();
            scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scroll.set_min_content_height (320);
            scroll.set_child (content);
            scroll.set_vexpand (true);
            scroll.set_focusable (true);
            scroll.update_property (
                Gtk.AccessibleProperty.LABEL, _("Settings"), -1);
            set_child (scroll);

            content.content_width_changed.connect ((width) => {
                update_row_layout (width);
            });

            var escape = new Gtk.EventControllerKey ();
            escape.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval == Gdk.Key.Escape) {
                    close ();
                    return true;
                }
                return false;
            });
            ((Gtk.Widget) this).add_controller (escape);

            map.connect (() => {
                GLib.Idle.add (() => {
                    hardware_dropdown.grab_focus ();
                    return false;
                });
            });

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
            decoder_label.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
            decoder_label.add_css_class ("dim-label");
            decoder_label.add_css_class ("caption");
            section.append (decoder_label);

            if (!probe.hardware_decoding_available) {
                var note = new Gtk.Label (
                    _("No hardware decoder was detected. Software decoding will be used."));
                note.set_xalign (0.0f);
                note.set_wrap (true);
                note.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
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
            subtitle_label.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
            subtitle_label.add_css_class ("dim-label");
            subtitle_label.add_css_class ("caption");

            text.append (title_label);
            text.append (subtitle_label);

            row.append (text);
            row.append (control);
            rows += row;
            return row;
        }

        /**
         * Stacks the text and its control when there is not enough effective
         * width for two columns. Runs only when the bucket changes so a
         * resize storm cannot flip the layout every frame.
         */
        private void update_row_layout (int width) {
            if (width <= 0) {
                return;
            }
            double scale = UiUtils.text_scale ();
            bool vertical = width / scale < ROW_STACK_WIDTH;
            if (layout_initialised && vertical == rows_vertical) {
                return;
            }
            layout_initialised = true;
            rows_vertical = vertical;

            foreach (var row in rows) {
                row.set_orientation (
                    vertical ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL);
                row.set_spacing (vertical ? 6 : 16);

                var control = row.get_last_child ();
                if (control != null) {
                    control.set_halign (vertical
                        ? Gtk.Align.START
                        : Gtk.Align.CENTER);
                    control.set_margin_top (vertical ? 4 : 0);
                }
            }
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

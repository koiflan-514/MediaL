/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Read-only media information window.
     *
     * It renders only the backend-neutral MediaInfo fields; it never asks
     * GStreamer for anything. Values are selectable so users can copy them
     * into a bug report.
     */
    public class MediaInfoWindow : Gtk.Window {
        public MediaInfoWindow (Gtk.Window parent, MediaInfo? info) {
            Object (
                title: _("Media Information"),
                transient_for: parent,
                default_width: 540,
                default_height: 520,
                modal: false
            );
            set_destroy_with_parent (true);

            var header = new Gtk.HeaderBar ();
            header.set_title_widget (make_header_title (_("Media Information")));

            var close_button = new Gtk.Button.from_icon_name ("window-close-symbolic");
            close_button.set_tooltip_text (_("Close"));
            close_button.add_css_class ("flat");
            close_button.update_property (Gtk.AccessibleProperty.LABEL, _("Close"), -1);
            close_button.clicked.connect (() => close ());
            header.pack_end (close_button);
            set_titlebar (header);

            var scroll = new Gtk.ScrolledWindow ();
            scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scroll.set_vexpand (true);

            var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            content.set_margin_top (18);
            content.set_margin_bottom (18);
            content.set_margin_start (18);
            content.set_margin_end (18);

            if (info == null) {
                var empty = new Gtk.Label (_("No media is currently open."));
                empty.add_css_class ("dim-label");
                empty.set_halign (Gtk.Align.CENTER);
                empty.set_valign (Gtk.Align.CENTER);
                empty.set_vexpand (true);
                content.append (empty);
            } else {
                content.append (build_grid (info));
            }

            scroll.set_child (content);
            set_child (scroll);
        }

        private static Gtk.Widget make_header_title (string text) {
            var label = new Gtk.Label (text);
            label.add_css_class ("title-4");
            return label;
        }

        private Gtk.Widget build_grid (MediaInfo info) {
            var grid = new Gtk.Grid ();
            grid.set_column_spacing (18);
            grid.set_row_spacing (10);
            grid.set_hexpand (true);

            int row = 0;
            add_row (grid, row++, _("Title"), info.title);
            add_row (grid, row++, _("Location"), UiUtils.display_uri (info.uri));

            if (info.container.length > 0) {
                add_row (grid, row++, _("Container"), info.container);
            }
            if (info.duration_us > 0) {
                add_row (grid, row++, _("Duration"),
                         MediaInfo.format_duration (info.duration_us));
            }

            var resolution = info.resolution_text ();
            if (resolution.length > 0) {
                add_row (grid, row++, _("Resolution"), resolution);
            }
            if (info.frame_rate > 0.0) {
                add_row (grid, row++, _("Frame rate"),
                         _("%.2f fps").printf (info.frame_rate));
            }

            if (info.video_codec.length > 0) {
                add_row (grid, row++, _("Video codec"), info.video_codec);
            }
            if (info.audio_codec.length > 0) {
                add_row (grid, row++, _("Audio codec"), info.audio_codec);
            }

            if (info.audio_channels > 0) {
                add_row (grid, row++, _("Audio channels"),
                         _("%d channels").printf (info.audio_channels));
            }
            if (info.audio_sample_rate > 0) {
                add_row (grid, row++, _("Sample rate"),
                         _("%d Hz").printf (info.audio_sample_rate));
            }
            if (info.bit_rate > 0) {
                add_row (grid, row++, _("Bit rate"),
                         _("%.0f kbps").printf (info.bit_rate / 1000.0));
            }

            if (info.decoder_name.length > 0) {
                add_row (grid, row++, _("Decoder"), info.decoder_name);
            }

            add_row (grid, row++, _("Decoding mode"),
                     info.hardware_decoded
                         ? _("Hardware decoding")
                         : _("Software decoding"));

            return grid;
        }

        private void add_row (Gtk.Grid grid, int row, string name, string value) {
            var name_label = new Gtk.Label (name);
            name_label.set_xalign (0.0f);
            name_label.set_valign (Gtk.Align.START);
            name_label.add_css_class ("dim-label");

            var value_label = new Gtk.Label (value.length > 0 ? value : _("Unknown"));
            value_label.set_xalign (0.0f);
            value_label.set_hexpand (true);
            value_label.set_wrap (true);
            value_label.set_selectable (true);
            value_label.set_max_width_chars (56);

            grid.attach (name_label, 0, row, 1, 1);
            grid.attach (value_label, 1, row, 1, 1);
        }
    }
}

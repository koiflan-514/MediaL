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
     *
     * docs/UI_RESPONSIVE.md rules are applied here: the window opens at a
     * usable height clamped to the work area, always scrolls vertically,
     * switches from a two-column grid to stacked rows when the effective
     * content width drops below 520 px, and rebuilds its content whenever a
     * new media item is reported by the player. GTK's decoration is the only
     * close button.
     */
    public class MediaInfoWindow : Gtk.Window {
        private const int GRID_STACK_WIDTH = 520;
        private const int DEFAULT_WIDTH = 540;
        private const int DEFAULT_HEIGHT = 640;
        private const int MIN_WIDTH = 360;
        private const int MIN_HEIGHT = 320;

        private Gtk.ScrolledWindow scroll;
        private Gtk.Box body;
        private ResponsiveBox content;
        private Gtk.Stack? layout_stack = null;
        private MediaInfo? info;
        private PlayerController? player = null;
        private int content_width = 0;

        /**
         * @param info snapshot to show initially
         * @param player optional controller; when supplied, the window
         *               follows ``media_info_changed`` and rebuilds itself for
         *               each newly opened item (no stale values).
         */
        public MediaInfoWindow (Gtk.Window parent,
                                MediaInfo? info,
                                PlayerController? player = null) {
            Object (
                title: _("Media Information"),
                transient_for: parent,
                modal: false
            );
            set_destroy_with_parent (true);

            double scale = UiUtils.text_scale ();
            int preferred_width = scale >= 1.75 ? 600 : DEFAULT_WIDTH;
            int preferred_height = scale >= 1.75 ? 720 : DEFAULT_HEIGHT;
            UiUtils.configure_dialog (this, parent,
                                      preferred_width, preferred_height,
                                      MIN_WIDTH, MIN_HEIGHT);

            var header = new Gtk.HeaderBar ();
            header.set_title_widget (make_header_title (_("Media Information")));
            set_titlebar (header);

            content = new ResponsiveBox (Gtk.Orientation.VERTICAL, 0);
            content.set_vexpand (true);

            body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            body.set_margin_top (18);
            body.set_margin_bottom (18);
            body.set_margin_start (18);
            body.set_margin_end (18);
            body.set_vexpand (true);
            content.append (body);

            scroll = new Gtk.ScrolledWindow ();
            scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scroll.set_min_content_height (240);
            scroll.set_child (content);
            scroll.set_vexpand (true);
            scroll.set_focusable (true);
            scroll.update_property (
                Gtk.AccessibleProperty.LABEL, _("Media Information"), -1);
            set_child (scroll);

            content.content_width_changed.connect ((width) => {
                content_width = width;
                apply_layout ();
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
                    scroll.grab_focus ();
                    return false;
                });
            });

            this.info = info;
            if (player != null) {
                this.player = player;
                player.media_info_changed.connect (on_media_info_changed);
            }
            rebuild ();
        }

        public override void dispose () {
            if (player != null) {
                player.media_info_changed.disconnect (on_media_info_changed);
                player = null;
            }
            base.dispose ();
        }

        /**
         * Follows a player so the visible window never keeps information
         * from a previously opened item. Safe to call once per window.
         */
        public void watch_player (PlayerController player) {
            if (this.player == player) {
                return;
            }
            if (this.player != null) {
                this.player.media_info_changed.disconnect (on_media_info_changed);
            }
            this.player = player;
            player.media_info_changed.connect (on_media_info_changed);
            set_info (player.media_info);
        }

        /** Replaces the displayed snapshot and rebuilds every label. */
        public void set_info (MediaInfo? info) {
            this.info = info;
            rebuild ();
        }

        private void on_media_info_changed () {
            if (player != null) {
                set_info (player.media_info);
            }
        }

        private static Gtk.Widget make_header_title (string text) {
            var label = new Gtk.Label (text);
            label.add_css_class ("title-4");
            return label;
        }

        private static void clear_box (Gtk.Box box) {
            Gtk.Widget? child = box.get_first_child ();
            while (child != null) {
                var next = child.get_next_sibling ();
                box.remove (child);
                child = next;
            }
        }

        private void rebuild () {
            layout_stack = null;
            clear_box (body);

            if (info == null) {
                var empty = new Gtk.Label (_("No media is currently open."));
                empty.add_css_class ("dim-label");
                empty.set_halign (Gtk.Align.CENTER);
                empty.set_valign (Gtk.Align.CENTER);
                empty.set_wrap (true);
                empty.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
                empty.set_max_width_chars (40);
                empty.set_vexpand (true);
                body.append (empty);
                return;
            }

            var wide = new Gtk.Grid ();
            wide.set_column_spacing (18);
            wide.set_row_spacing (10);
            wide.set_hexpand (true);
            wide.set_valign (Gtk.Align.START);

            var narrow = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            narrow.set_hexpand (true);
            narrow.set_valign (Gtk.Align.START);

            int row = 0;
            add_row (wide, narrow, row++, _("Title"), info.title);
            add_row (wide, narrow, row++, _("Location"),
                     UiUtils.display_uri (info.uri));

            if (info.container.length > 0) {
                add_row (wide, narrow, row++, _("Container"), info.container);
            }
            if (info.duration_us > 0) {
                add_row (wide, narrow, row++, _("Duration"),
                         MediaInfo.format_duration (info.duration_us));
            }

            var resolution = info.resolution_text ();
            if (resolution.length > 0) {
                add_row (wide, narrow, row++, _("Resolution"), resolution);
            }
            if (info.frame_rate > 0.0) {
                add_row (wide, narrow, row++, _("Frame rate"),
                         _("%.2f fps").printf (info.frame_rate));
            }

            if (info.video_codec.length > 0) {
                add_row (wide, narrow, row++, _("Video codec"), info.video_codec);
            }
            if (info.audio_codec.length > 0) {
                add_row (wide, narrow, row++, _("Audio codec"), info.audio_codec);
            }

            if (info.audio_channels > 0) {
                add_row (wide, narrow, row++, _("Audio channels"),
                         _("%d channels").printf (info.audio_channels));
            }
            if (info.audio_sample_rate > 0) {
                add_row (wide, narrow, row++, _("Sample rate"),
                         _("%d Hz").printf (info.audio_sample_rate));
            }
            if (info.bit_rate > 0) {
                add_row (wide, narrow, row++, _("Bit rate"),
                         _("%.0f kbps").printf (info.bit_rate / 1000.0));
            }

            if (info.decoder_name.length > 0) {
                add_row (wide, narrow, row++, _("Decoder"), info.decoder_name);
            }

            add_row (wide, narrow, row++, _("Decoding mode"),
                     info.hardware_decoded
                         ? _("Hardware decoding")
                         : _("Software decoding"));

            var layout = new Gtk.Stack ();
            layout.set_hhomogeneous (false);
            layout.set_vhomogeneous (false);
            layout.set_transition_type (Gtk.StackTransitionType.NONE);
            layout.set_vexpand (true);
            layout.add_named (wide, "wide");
            layout.add_named (narrow, "narrow");
            body.append (layout);
            layout_stack = layout;
            apply_layout ();
        }

        private void apply_layout () {
            if (layout_stack == null) {
                return;
            }
            bool narrow = content_width > 0
                && content_width / UiUtils.text_scale () < GRID_STACK_WIDTH;
            layout_stack.set_visible_child_name (narrow ? "narrow" : "wide");
        }

        private void add_row (Gtk.Grid wide,
                              Gtk.Box narrow,
                              int row,
                              string name,
                              string value) {
            string text = value.length > 0 ? value : _("Unknown");

            var name_label = new Gtk.Label (name);
            name_label.set_xalign (0.0f);
            name_label.set_valign (Gtk.Align.START);
            name_label.set_wrap (true);
            name_label.add_css_class ("dim-label");

            var value_label = new Gtk.Label (text);
            value_label.set_xalign (0.0f);
            value_label.set_hexpand (true);
            value_label.set_wrap (true);
            value_label.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
            value_label.set_selectable (true);
            value_label.update_property (
                Gtk.AccessibleProperty.LABEL, "%s: %s".printf (name, text), -1);

            wide.attach (name_label, 0, row, 1, 1);
            wide.attach (value_label, 1, row, 1, 1);

            var stacked = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            stacked.set_hexpand (true);

            var stacked_name = new Gtk.Label (name);
            stacked_name.set_xalign (0.0f);
            stacked_name.add_css_class ("dim-label");
            stacked_name.add_css_class ("caption");

            var stacked_value = new Gtk.Label (text);
            stacked_value.set_xalign (0.0f);
            stacked_value.set_wrap (true);
            stacked_value.set_wrap_mode (Pango.WrapMode.WORD_CHAR);
            stacked_value.set_selectable (true);
            stacked_value.set_hexpand (true);
            stacked_value.update_property (
                Gtk.AccessibleProperty.LABEL, "%s: %s".printf (name, text), -1);

            stacked.append (stacked_name);
            stacked.append (stacked_value);
            narrow.append (stacked);
        }
    }
}

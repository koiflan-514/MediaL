/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Placeholder video surface.
     *
     * The real implementation (M1) will put the GdkPaintable produced by
     * gtk4paintablesink into the Gtk.Picture below. The stack and the picture
     * already exist so the rest of the UI can be wired without touching the
     * GStreamer code later.
     */
    public class PlayerView : Gtk.Box {
        private Gtk.Stack stack;
        private Gtk.Picture picture;
        private Gtk.Label media_title;
        private Gtk.Label media_subtitle;
        private Gtk.Label status_label;

        public PlayerView () {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);

            stack = new Gtk.Stack ();
            stack.set_transition_type (Gtk.StackTransitionType.CROSSFADE);
            stack.set_transition_duration (160);
            stack.set_vexpand (true);
            stack.set_hexpand (true);

            var empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            empty_box.set_halign (Gtk.Align.CENTER);
            empty_box.set_valign (Gtk.Align.CENTER);
            empty_box.set_margin_top (24);
            empty_box.set_margin_bottom (24);
            empty_box.set_margin_start (24);
            empty_box.set_margin_end (24);

            var icon = new Gtk.Image.from_icon_name ("folder-open-symbolic");
            icon.set_pixel_size (72);
            icon.add_css_class ("dim-label");

            var empty_title = new Gtk.Label (_("Open a media file to start"));
            empty_title.add_css_class ("title-2");

            var empty_hint = new Gtk.Label (
                _("Drag and drop files here, or press Ctrl+O to open them."));
            empty_hint.add_css_class ("dim-label");
            empty_hint.set_wrap (true);
            empty_hint.set_justify (Gtk.Justification.CENTER);

            empty_box.append (icon);
            empty_box.append (empty_title);
            empty_box.append (empty_hint);

            picture = new Gtk.Picture ();
            picture.set_content_fit (Gtk.ContentFit.CONTAIN);
            picture.set_hexpand (true);
            picture.set_vexpand (true);
            picture.add_css_class ("medial-video-area");

            media_title = new Gtk.Label ("");
            media_title.add_css_class ("title-3");
            media_title.set_ellipsize (Pango.EllipsizeMode.END);
            media_title.set_max_width_chars (48);

            media_subtitle = new Gtk.Label ("");
            media_subtitle.add_css_class ("dim-label");
            media_subtitle.set_ellipsize (Pango.EllipsizeMode.END);

            status_label = new Gtk.Label (_("Playback engine not implemented in this skeleton"));
            status_label.add_css_class ("dim-label");
            status_label.set_wrap (true);
            status_label.set_justify (Gtk.Justification.CENTER);

            var info_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            info_box.set_halign (Gtk.Align.CENTER);
            info_box.set_valign (Gtk.Align.CENTER);
            info_box.set_margin_top (24);
            info_box.set_margin_bottom (24);
            info_box.set_margin_start (24);
            info_box.set_margin_end (24);
            info_box.append (media_title);
            info_box.append (media_subtitle);
            info_box.append (status_label);

            var media_overlay = new Gtk.Overlay ();
            media_overlay.set_child (picture);
            media_overlay.add_overlay (info_box);

            stack.add_named (empty_box, "empty");
            stack.add_named (media_overlay, "media");
            stack.set_visible_child_name ("empty");
            append (stack);
        }

        public void show_empty () {
            stack.set_visible_child_name ("empty");
        }

        public void show_media (MediaInfo info) {
            media_title.set_text (info.title);

            string details = "";
            var resolution = info.resolution_text ();
            if (resolution.length > 0) {
                details = resolution;
            }
            if (info.duration_us > 0) {
                var duration = MediaInfo.format_duration (info.duration_us);
                details = details.length > 0
                    ? "%s · %s".printf (details, duration)
                    : duration;
            }
            if (info.video_codec.length > 0) {
                details = details.length > 0
                    ? "%s · %s".printf (details, info.video_codec)
                    : info.video_codec;
            }
            media_subtitle.set_text (details);
            stack.set_visible_child_name ("media");
        }

        /**
         * Entry point for the future GstPlay/gtk4paintablesink backend.
         */
        public void set_paintable (Gdk.Paintable? paintable) {
            picture.set_paintable (paintable);
        }

        public void set_status_text (string text) {
            status_label.set_text (text);
        }
    }
}

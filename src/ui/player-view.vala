/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Video surface and per-media state overlay.
     *
     * The widget owns the Gdk.Paintable handed over by the backend (through
     * MainWindow.set_video_paintable), but never touches GStreamer. It renders
     * every presentation state required by the UI design: empty, opening,
     * buffering, ended and error. Playback commands are emitted as signals so
     * MainWindow remains the only object that talks to the controller.
     */
    public class PlayerView : Gtk.Box {
        public signal void retry_requested ();
        public signal void software_decode_requested ();
        public signal void copy_diagnostics_requested ();
        public signal void replay_requested ();
        public signal void next_requested ();

        private Gtk.Stack pages;
        private Gtk.Overlay media_overlay;
        private Gtk.Picture picture;
        private Gtk.Box placeholder_info;
        private Gtk.Label media_title;
        private Gtk.Label media_subtitle;
        private Gtk.Label status_label;

        private Gtk.Stack state_stack;
        private Gtk.Label opening_label;
        private Gtk.Label buffering_label;
        private Gtk.Button ended_next_button;

        private Gtk.Label error_heading;
        private Gtk.Label error_message;
        private Gtk.Expander error_details_expander;
        private Gtk.Label error_details_label;
        private Gtk.Button software_decode_button;

        private bool has_paintable = false;

        public PlayerView () {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
            set_vexpand (true);
            set_hexpand (true);

            pages = new Gtk.Stack ();
            pages.set_transition_type (Gtk.StackTransitionType.CROSSFADE);
            pages.set_transition_duration (160);
            pages.set_vexpand (true);
            pages.set_hexpand (true);

            pages.add_named (build_empty_page (), "empty");
            pages.add_named (build_media_page (), "media");
            pages.add_named (build_error_page (), "error");
            pages.set_visible_child_name ("empty");

            append (pages);
            set_state (PlayerState.IDLE);
        }

        private Gtk.Widget build_empty_page () {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.set_halign (Gtk.Align.CENTER);
            box.set_valign (Gtk.Align.CENTER);
            box.set_margin_top (24);
            box.set_margin_bottom (24);
            box.set_margin_start (24);
            box.set_margin_end (24);

            var icon = new Gtk.Image.from_icon_name ("folder-open-symbolic");
            icon.set_pixel_size (72);
            icon.add_css_class ("dim-label");

            var title = new Gtk.Label (_("Open a media file to start"));
            title.add_css_class ("title-2");
            title.set_wrap (true);
            title.set_justify (Gtk.Justification.CENTER);

            var hint = new Gtk.Label (
                _("Drag and drop files here, or press Ctrl+O to open them."));
            hint.add_css_class ("dim-label");
            hint.set_wrap (true);
            hint.set_justify (Gtk.Justification.CENTER);
            hint.set_max_width_chars (48);

            var open_button = new Gtk.Button.with_label (_("Open Media…"));
            open_button.set_action_name ("win.open");
            open_button.add_css_class ("suggested-action");
            open_button.set_halign (Gtk.Align.CENTER);
            open_button.set_margin_top (6);

            var shortcuts_button = new Gtk.Button.with_label (_("Keyboard Shortcuts"));
            shortcuts_button.set_action_name ("win.shortcuts");
            shortcuts_button.add_css_class ("flat");
            shortcuts_button.set_halign (Gtk.Align.CENTER);

            box.append (icon);
            box.append (title);
            box.append (hint);
            box.append (open_button);
            box.append (shortcuts_button);
            return box;
        }

        private Gtk.Widget build_media_page () {
            picture = new Gtk.Picture ();
            picture.set_content_fit (Gtk.ContentFit.CONTAIN);
            picture.set_hexpand (true);
            picture.set_vexpand (true);
            picture.set_can_shrink (true);
            picture.add_css_class ("medial-video-area");
            picture.set_alternative_text (_("Video output"));

            media_title = new Gtk.Label ("");
            media_title.add_css_class ("title-2");
            media_title.set_ellipsize (Pango.EllipsizeMode.END);
            media_title.set_max_width_chars (48);
            media_title.set_justify (Gtk.Justification.CENTER);

            media_subtitle = new Gtk.Label ("");
            media_subtitle.add_css_class ("dim-label");
            media_subtitle.set_ellipsize (Pango.EllipsizeMode.END);
            media_subtitle.set_justify (Gtk.Justification.CENTER);

            status_label = new Gtk.Label ("");
            status_label.add_css_class ("dim-label");
            status_label.set_wrap (true);
            status_label.set_justify (Gtk.Justification.CENTER);
            status_label.set_max_width_chars (52);

            placeholder_info = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            placeholder_info.set_halign (Gtk.Align.CENTER);
            placeholder_info.set_valign (Gtk.Align.CENTER);
            placeholder_info.set_margin_top (24);
            placeholder_info.set_margin_bottom (24);
            placeholder_info.set_margin_start (24);
            placeholder_info.set_margin_end (24);
            placeholder_info.append (media_title);
            placeholder_info.append (media_subtitle);
            placeholder_info.append (status_label);

            state_stack = new Gtk.Stack ();
            state_stack.set_transition_type (Gtk.StackTransitionType.CROSSFADE);
            state_stack.set_transition_duration (120);
            state_stack.set_halign (Gtk.Align.CENTER);
            state_stack.set_valign (Gtk.Align.CENTER);

            var none = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            state_stack.add_named (none, "none");
            state_stack.add_named (build_opening_overlay (), "opening");
            state_stack.add_named (build_buffering_overlay (), "buffering");
            state_stack.add_named (build_ended_overlay (), "ended");
            state_stack.set_visible_child_name ("none");

            media_overlay = new Gtk.Overlay ();
            media_overlay.set_child (picture);
            media_overlay.add_overlay (placeholder_info);
            media_overlay.add_overlay (state_stack);
            media_overlay.set_vexpand (true);
            media_overlay.set_hexpand (true);
            return media_overlay;
        }

        private Gtk.Widget build_opening_overlay () {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            box.set_halign (Gtk.Align.CENTER);
            box.set_valign (Gtk.Align.CENTER);

            var spinner = new Gtk.Spinner ();
            spinner.set_size_request (32, 32);
            spinner.start ();

            opening_label = new Gtk.Label (_("Opening…"));
            opening_label.add_css_class ("title-3");

            box.append (spinner);
            box.append (opening_label);
            return box;
        }

        private Gtk.Widget build_buffering_overlay () {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            box.set_halign (Gtk.Align.CENTER);
            box.set_valign (Gtk.Align.CENTER);

            var spinner = new Gtk.Spinner ();
            spinner.set_size_request (32, 32);
            spinner.start ();

            buffering_label = new Gtk.Label (_("Buffering…"));
            buffering_label.add_css_class ("title-3");

            box.append (spinner);
            box.append (buffering_label);
            return box;
        }

        private Gtk.Widget build_ended_overlay () {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
            box.set_halign (Gtk.Align.CENTER);
            box.set_valign (Gtk.Align.CENTER);
            box.set_margin_top (18);
            box.set_margin_bottom (18);
            box.set_margin_start (18);
            box.set_margin_end (18);
            box.add_css_class ("medial-state-overlay");

            var icon = new Gtk.Image.from_icon_name ("media-playback-stop-symbolic");
            icon.set_pixel_size (40);
            icon.add_css_class ("dim-label");

            var label = new Gtk.Label (_("Playback finished"));
            label.add_css_class ("title-2");

            var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            buttons.set_halign (Gtk.Align.CENTER);

            var replay_button = new Gtk.Button.with_label (_("Replay"));
            replay_button.add_css_class ("suggested-action");
            replay_button.clicked.connect (() => replay_requested ());

            ended_next_button = new Gtk.Button.with_label (_("Next"));
            ended_next_button.clicked.connect (() => next_requested ());

            buttons.append (replay_button);
            buttons.append (ended_next_button);

            box.append (icon);
            box.append (label);
            box.append (buttons);
            return box;
        }

        private Gtk.Widget build_error_page () {
            var outer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            outer.set_halign (Gtk.Align.FILL);
            outer.set_valign (Gtk.Align.FILL);
            outer.set_vexpand (true);
            outer.set_hexpand (true);

            var scroll = new Gtk.ScrolledWindow ();
            scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scroll.set_vexpand (true);

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.set_halign (Gtk.Align.CENTER);
            box.set_valign (Gtk.Align.CENTER);
            box.set_margin_top (28);
            box.set_margin_bottom (28);
            box.set_margin_start (28);
            box.set_margin_end (28);

            var icon = new Gtk.Image.from_icon_name ("dialog-error-symbolic");
            icon.set_pixel_size (56);
            icon.add_css_class ("dim-label");

            error_heading = new Gtk.Label (_("Playback failed"));
            error_heading.add_css_class ("title-2");
            error_heading.set_wrap (true);
            error_heading.set_justify (Gtk.Justification.CENTER);

            error_message = new Gtk.Label ("");
            error_message.set_wrap (true);
            error_message.set_justify (Gtk.Justification.CENTER);
            error_message.set_max_width_chars (60);

            error_details_label = new Gtk.Label ("");
            error_details_label.set_wrap (true);
            error_details_label.set_xalign (0.0f);
            error_details_label.set_selectable (true);
            error_details_label.add_css_class ("monospace");
            error_details_label.add_css_class ("caption");

            error_details_expander = new Gtk.Expander (_("Technical details"));
            error_details_expander.set_child (error_details_label);
            error_details_expander.set_visible (false);

            var retry_button = new Gtk.Button.with_label (_("Retry"));
            retry_button.add_css_class ("suggested-action");
            retry_button.clicked.connect (() => retry_requested ());

            software_decode_button = new Gtk.Button.with_label (
                _("Use Software Decoding"));
            software_decode_button.clicked.connect (
                () => software_decode_requested ());
            software_decode_button.set_visible (false);

            var open_other_button = new Gtk.Button.with_label (_("Open Another File…"));
            open_other_button.set_action_name ("win.open");

            var diagnostics_button = new Gtk.Button.with_label (
                _("Copy Diagnostics"));
            diagnostics_button.clicked.connect (
                () => copy_diagnostics_requested ());

            var buttons = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            buttons.set_halign (Gtk.Align.CENTER);
            buttons.append (retry_button);
            buttons.append (software_decode_button);
            buttons.append (open_other_button);
            buttons.append (diagnostics_button);

            box.append (icon);
            box.append (error_heading);
            box.append (error_message);
            box.append (error_details_expander);
            box.append (buttons);

            scroll.set_child (box);
            outer.append (scroll);
            return outer;
        }

        /**
         * Shows the empty state. The last paintable is intentionally kept:
         * the backend normally creates one sink for the whole session and
         * updates its contents for every media file.
         */
        public void show_empty () {
            placeholder_info.set_visible (false);
            state_stack.set_visible_child_name ("none");
            pages.set_visible_child_name ("empty");
        }

        /**
         * Switches to the media page and updates the metadata shown when the
         * backend has not provided a paintable yet (placeholder mode).
         */
        public void show_media (MediaInfo info) {
            if (info == null) {
                return;
            }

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
            picture.set_alternative_text (info.title);
            placeholder_info.set_visible (!has_paintable);
            pages.set_visible_child_name ("media");
        }

        /**
         * Entry point for the GstPlay/gtk4paintablesink backend. A null
         * paintable means the backend has no video surface yet; the metadata
         * placeholder remains visible in that case.
         */
        public void set_paintable (Gdk.Paintable? paintable) {
            has_paintable = paintable != null;
            picture.set_paintable (paintable);
            placeholder_info.set_visible (!has_paintable);
        }

        public void set_state (PlayerState state) {
            switch (state) {
                case PlayerState.OPENING:
                    state_stack.set_visible_child_name ("opening");
                    break;
                case PlayerState.BUFFERING:
                    state_stack.set_visible_child_name ("buffering");
                    break;
                case PlayerState.ENDED:
                    state_stack.set_visible_child_name ("ended");
                    break;
                case PlayerState.IDLE:
                    state_stack.set_visible_child_name ("none");
                    break;
                case PlayerState.PLAYING:
                case PlayerState.PAUSED:
                case PlayerState.ERROR:
                default:
                    state_stack.set_visible_child_name ("none");
                    break;
            }
        }

        public void set_buffering (int percent) {
            if (percent < 0) {
                buffering_label.set_text (_("Buffering…"));
            } else {
                // TRANSLATORS: %d is a buffering percentage from 0 to 100.
                buffering_label.set_text (_("Buffering… %d%%").printf (percent));
            }
            if (state_stack.get_visible_child_name () != "buffering") {
                state_stack.set_visible_child_name ("buffering");
            }
        }

        public void set_has_next (bool has_next) {
            ended_next_button.set_visible (has_next);
        }

        public void show_error (PlayerErrorInfo error) {
            if (error == null) {
                return;
            }

            error_heading.set_text (UiUtils.error_title (error.code));
            error_message.set_text (error.message);

            if (error.details != null && error.details.length > 0) {
                error_details_label.set_text (error.details);
                error_details_expander.set_visible (true);
            } else {
                error_details_label.set_text ("");
                error_details_expander.set_visible (false);
            }
            software_decode_button.set_visible (error.software_fallback_suggested);

            state_stack.set_visible_child_name ("none");
            pages.set_visible_child_name ("error");
        }

        /**
         * Compatibility entry point for simple status text in the metadata
         * placeholder; the main window uses it to describe placeholder mode.
         */
        public void set_status_text (string text) {
            status_label.set_text (text);
        }
    }
}

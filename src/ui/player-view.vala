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
        public signal void play_pause_requested ();
        public signal void fullscreen_requested ();
        public signal void mute_requested ();
        public signal void context_menu_requested (double x, double y);
        public signal void scroll_requested (double dx, double dy,
                                            Gdk.ModifierType state);

        private Gtk.Stack pages;
        private Gtk.Overlay media_overlay;
        private Gtk.Picture picture;
        private Gtk.Box video_input;
        private Gtk.Box placeholder_info;
        private Gtk.Label media_title;
        private Gtk.Label media_subtitle;
        private Gtk.Label status_label;

        private Gtk.Stack state_stack;
        private Gtk.Label opening_label;
        private Gtk.Label buffering_label;
        private Gtk.Box ended_buttons;
        private Gtk.Button ended_next_button;
        private Gtk.Button ended_replay_button;
        private Gtk.ScrolledWindow ended_scroll;
        private Gtk.Box ended_box;
        private Gtk.Image ended_icon;
        private Gtk.Label ended_label;

        private Gtk.ScrolledWindow empty_scroll;
        private Gtk.Box empty_box;
        private Gtk.Image empty_icon;
        private Gtk.Label empty_title;
        private Gtk.Label empty_hint;
        private Gtk.Box empty_buttons;
        private Gtk.ScrolledWindow error_scroll;
        private Gtk.Box error_box;
        private Gtk.Image error_icon;
        private Gtk.Label error_heading;
        private Gtk.Label error_message;
        private Gtk.Expander error_details_expander;
        private Gtk.Label error_details_label;
        private Gtk.Box error_actions;
        private Gtk.Button software_decode_button;
        private Gtk.Button retry_button;

        private bool has_paintable = false;
        private bool compact = false;
        private bool tight_height = false;
        private bool very_tight = false;
        private int bottom_inset = 0;
        private uint single_click_timeout_id = 0;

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
            destroy.connect (() => cancel_single_click ());
        }

        private Gtk.Widget build_empty_page () {
            empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            empty_box.set_halign (Gtk.Align.CENTER);
            empty_box.set_valign (Gtk.Align.CENTER);
            empty_box.set_margin_top (24);
            empty_box.set_margin_bottom (24);
            empty_box.set_margin_start (24);
            empty_box.set_margin_end (24);

            empty_icon = new Gtk.Image.from_icon_name ("folder-open-symbolic");
            empty_icon.set_pixel_size (72);
            empty_icon.add_css_class ("dim-label");

            var title = new Gtk.Label (_("Open a media file to start"));
            title.add_css_class ("title-2");
            title.set_wrap (true);
            title.set_justify (Gtk.Justification.CENTER);
            empty_title = title;

            var hint = new Gtk.Label (
                _("Drag and drop files here, or press Ctrl+O to open them."));
            hint.add_css_class ("dim-label");
            hint.set_wrap (true);
            hint.set_justify (Gtk.Justification.CENTER);
            hint.set_max_width_chars (48);
            empty_hint = hint;

            var open_button = new Gtk.Button.with_label (_("Open Media…"));
            open_button.set_action_name ("win.open");
            open_button.add_css_class ("suggested-action");
            open_button.set_halign (Gtk.Align.CENTER);
            open_button.set_margin_top (6);

            var shortcuts_button = new Gtk.Button.with_label (_("Keyboard Shortcuts"));
            shortcuts_button.set_action_name ("win.shortcuts");
            shortcuts_button.add_css_class ("flat");
            shortcuts_button.set_halign (Gtk.Align.CENTER);

            empty_buttons = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            empty_buttons.set_halign (Gtk.Align.CENTER);
            empty_buttons.append (open_button);
            empty_buttons.append (shortcuts_button);

            empty_box.append (empty_icon);
            empty_box.append (title);
            empty_box.append (hint);
            empty_box.append (empty_buttons);

            // The empty state must stay reachable at 320x240 and at 200% text
            // scale. A scrolled window keeps the buttons reachable instead of
            // letting the controls bar cover them.
            empty_scroll = new Gtk.ScrolledWindow ();
            empty_scroll.set_policy (
                Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            empty_scroll.set_vexpand (true);
            empty_scroll.set_hexpand (true);
            empty_scroll.set_child (empty_box);

            var empty_menu = new Gtk.GestureClick ();
            empty_menu.set_button (Gdk.BUTTON_SECONDARY);
            empty_menu.pressed.connect ((n_press, x, y) => {
                var point = Graphene.Point ();
                point.x = (float) x;
                point.y = (float) y;
                Graphene.Point out_point;
                if (empty_scroll.compute_point (this, point, out out_point)) {
                    context_menu_requested (out_point.x, out_point.y);
                }
            });
            empty_scroll.add_controller (empty_menu);
            return empty_scroll;
        }

        private Gtk.Widget build_media_page () {
            picture = new Gtk.Picture ();
            picture.set_content_fit (Gtk.ContentFit.CONTAIN);
            picture.set_hexpand (true);
            picture.set_vexpand (true);
            picture.set_can_shrink (true);
            picture.add_css_class ("medial-video-area");
            picture.set_alternative_text (_("Video output"));

            // Transparent, targetable surface above the picture. GTK picks
            // the topmost targetable widget; a Box keeps the gestures
            // working for the whole CONTAIN area (including the black bars)
            // without stealing clicks from real buttons on the state pages.
            video_input = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            video_input.set_hexpand (true);
            video_input.set_vexpand (true);
            video_input.set_can_target (true);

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
            placeholder_info.set_can_target (false);
            placeholder_info.append (media_title);
            placeholder_info.append (media_subtitle);
            placeholder_info.append (status_label);

            state_stack = new Gtk.Stack ();
            state_stack.set_transition_type (Gtk.StackTransitionType.CROSSFADE);
            state_stack.set_transition_duration (120);
            state_stack.set_halign (Gtk.Align.FILL);
            state_stack.set_valign (Gtk.Align.FILL);

            var none = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            none.set_can_target (false);
            state_stack.add_named (none, "none");
            state_stack.add_named (build_opening_overlay (), "opening");
            state_stack.add_named (build_buffering_overlay (), "buffering");
            state_stack.add_named (build_ended_overlay (), "ended");
            state_stack.set_visible_child_name ("none");

            media_overlay = new Gtk.Overlay ();
            media_overlay.set_child (picture);
            media_overlay.add_overlay (video_input);
            media_overlay.add_overlay (placeholder_info);
            media_overlay.add_overlay (state_stack);
            media_overlay.set_vexpand (true);
            media_overlay.set_hexpand (true);
            // Gestures live on the overlay: the transparent video_input box
            // makes the whole CONTAIN area a pointer target while real
            // buttons on the ended page still claim their own clicks.
            install_video_gestures ();
            return media_overlay;
        }

        /**
         * Mouse gestures for the video surface.
         *
         * Gestures are attached to the media Gtk.Overlay (the closest common
         * ancestor of the picture and its transparent input box), not to
         * PlayerView: the empty/ended/error pages contain real buttons whose
         * own gestures claim the click first. The non-interactive overlays
         * are input-transparent (can-target=false) in build_media_page() so
         * clicks on the video, the metadata placeholder and the spinner reach
         * the overlay.
         *
         * A single click is delayed by the system double-click timeout so a
         * double click does not also toggle playback. The delay is reported
         * honestly in the interaction measurements; it is the standard
         * GTK/desktop trade-off between single- and double-click actions.
         */
        private void install_video_gestures () {
            var click = new Gtk.GestureClick ();
            click.set_button (Gdk.BUTTON_PRIMARY);
            click.pressed.connect ((n_press, x, y) => {
                // Buttons on the ended/error/opening pages own their
                // clicks. An ancestor gesture still sees the sequence, so
                // ignoring events whose pick lands on a button keeps the
                // Replay/Retry/Open buttons from also toggling playback.
                if (point_on_button (x, y)) {
                    cancel_single_click ();
                    return;
                }
                if (n_press == 2) {
                    cancel_single_click ();
                    fullscreen_requested ();
                    return;
                }
                if (n_press != 1) {
                    return;
                }
                cancel_single_click ();
                int delay = 220;
                var settings = Gtk.Settings.get_default ();
                if (settings != null && settings.gtk_double_click_time > 0) {
                    delay = (int) settings.gtk_double_click_time + 20;
                }
                if (delay < 120) {
                    delay = 120;
                } else if (delay > 400) {
                    delay = 400;
                }
                single_click_timeout_id = GLib.Timeout.add ((uint) delay, () => {
                    single_click_timeout_id = 0;
                    play_pause_requested ();
                    return false;
                });
            });
            media_overlay.add_controller (click);

            var middle = new Gtk.GestureClick ();
            middle.set_button (Gdk.BUTTON_MIDDLE);
            middle.pressed.connect ((n_press, x, y) => {
                mute_requested ();
            });
            media_overlay.add_controller (middle);

            var right = new Gtk.GestureClick ();
            right.set_button (Gdk.BUTTON_SECONDARY);
            right.pressed.connect ((n_press, x, y) => {
                var point = Graphene.Point ();
                point.x = (float) x;
                point.y = (float) y;
                Graphene.Point out_point;
                if (media_overlay.compute_point (this, point, out out_point)) {
                    context_menu_requested (out_point.x, out_point.y);
                }
            });
            media_overlay.add_controller (right);

            var scroll = new Gtk.EventControllerScroll (
                Gtk.EventControllerScrollFlags.VERTICAL);
            scroll.scroll.connect ((dx, dy) => {
                Gdk.ModifierType state = scroll.get_current_event_state ();
                scroll_requested (dx, dy, state);
                return true;
            });
            media_overlay.add_controller (scroll);
        }

        /**
         * True when the point lands on a real button inside the state
         * overlays (Replay/Next, Retry/Open, Open other). GTK still delivers
         * the press to an ancestor gesture, so this hit-test is what keeps a
         * button click from also triggering the video single-click action.
         */
        private bool point_on_button (double x, double y) {
            Gtk.Widget? widget = media_overlay.pick (x, y,
                                                     Gtk.PickFlags.DEFAULT);
            while (widget != null && widget != media_overlay) {
                if (widget is Gtk.Button) {
                    return true;
                }
                widget = widget.get_parent ();
            }
            return false;
        }

        private void cancel_single_click () {
            if (single_click_timeout_id != 0) {
                GLib.Source.remove (single_click_timeout_id);
                single_click_timeout_id = 0;
            }
        }

        private Gtk.Widget build_opening_overlay () {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            box.set_halign (Gtk.Align.CENTER);
            box.set_valign (Gtk.Align.CENTER);
            box.set_can_target (false);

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
            box.set_can_target (false);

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
            ended_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
            ended_box.set_halign (Gtk.Align.CENTER);
            ended_box.set_valign (Gtk.Align.CENTER);
            ended_box.set_margin_top (18);
            ended_box.set_margin_bottom (18);
            ended_box.set_margin_start (18);
            ended_box.set_margin_end (18);
            ended_box.add_css_class ("medial-state-overlay");

            ended_icon = new Gtk.Image.from_icon_name ("media-playback-stop-symbolic");
            ended_icon.set_pixel_size (40);
            ended_icon.add_css_class ("dim-label");

            var label = new Gtk.Label (_("Playback finished"));
            label.add_css_class ("title-2");
            label.set_wrap (true);
            label.set_justify (Gtk.Justification.CENTER);
            ended_label = label;

            ended_buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            ended_buttons.set_halign (Gtk.Align.CENTER);

            var replay_button = new Gtk.Button.with_label (_("Replay"));
            replay_button.add_css_class ("suggested-action");
            replay_button.clicked.connect (() => replay_requested ());
            ended_replay_button = replay_button;

            ended_next_button = new Gtk.Button.with_label (_("Next"));
            ended_next_button.clicked.connect (() => next_requested ());

            ended_buttons.append (replay_button);
            ended_buttons.append (ended_next_button);

            ended_box.append (ended_icon);
            ended_box.append (label);
            ended_box.append (ended_buttons);

            // Very short windows (320x240 with the controls below the video)
            // cannot fit the EOS card. Scroll it so Replay stays reachable.
            ended_scroll = new Gtk.ScrolledWindow ();
            ended_scroll.set_policy (
                Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            ended_scroll.set_vexpand (true);
            ended_scroll.set_hexpand (true);
            ended_scroll.set_child (ended_box);
            return ended_scroll;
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
            error_scroll = scroll;

            error_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            error_box.set_halign (Gtk.Align.CENTER);
            error_box.set_valign (Gtk.Align.CENTER);
            error_box.set_margin_top (28);
            error_box.set_margin_bottom (28);
            error_box.set_margin_start (28);
            error_box.set_margin_end (28);

            var icon = new Gtk.Image.from_icon_name ("dialog-error-symbolic");
            icon.set_pixel_size (56);
            icon.add_css_class ("dim-label");
            error_icon = icon;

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

            retry_button = new Gtk.Button.with_label (_("Retry"));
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
            error_actions = buttons;

            error_box.append (icon);
            error_box.append (error_heading);
            error_box.append (error_message);
            error_box.append (error_details_expander);
            error_box.append (buttons);

            scroll.set_child (error_box);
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

        /**
         * Renders the current video frame (the paintable owned by the sink)
         * into a texture at its intrinsic size. Returns null when no video
         * surface is available or the renderer cannot produce a texture.
         *
         * This deliberately snapshots the paintable instead of the whole
         * widget, so subtitles rendered by the sink are included but controls,
         * OSD and state overlays are not.
         */
        public Gdk.Texture? capture_frame () {
            var paintable = picture.get_paintable ();
            if (paintable == null || !has_paintable) {
                return null;
            }

            int width = paintable.get_intrinsic_width ();
            int height = paintable.get_intrinsic_height ();
            if (width <= 0 || height <= 0) {
                return null;
            }

            var snapshot = new Gtk.Snapshot ();
            paintable.snapshot (snapshot, width, height);
            var node = snapshot.to_node ();
            if (node == null) {
                return null;
            }

            var native = picture.get_native ();
            var renderer = native != null ? native.get_renderer () : null;
            if (renderer == null) {
                return null;
            }
            return renderer.render_texture (node, null);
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
                    if (ended_scroll != null) {
                        ended_scroll.get_vadjustment ().set_value (0);
                    }
                    if (ended_replay_button != null) {
                        GLib.Timeout.add (60, () => {
                            if (ended_replay_button.get_visible ()) {
                                ended_replay_button.grab_focus ();
                            }
                            return false;
                        });
                    }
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

        /**
         * Compact mode shrinks decoration around the state pages and stacks
         * the EOS actions so they remain usable in narrow windows.
         */
        public void set_compact (bool compact) {
            if (this.compact == compact) {
                return;
            }
            this.compact = compact;
            if (empty_icon != null) {
                empty_icon.set_pixel_size (compact ? 48 : 72);
            }
            if (empty_box != null) {
                empty_box.set_spacing (compact ? 8 : 12);
            }
            if (ended_box != null) {
                ended_box.set_spacing (compact ? 8 : 10);
            }
            if (ended_icon != null) {
                ended_icon.set_pixel_size (compact ? 32 : 40);
            }
            update_ended_heading_style ();
            update_empty_heading_style ();
            if (error_box != null) {
                error_box.set_spacing (compact ? 8 : 12);
            }
            update_error_heading_style ();
            update_error_action_order ();
            if (ended_buttons != null) {
                ended_buttons.set_orientation (compact
                    ? Gtk.Orientation.VERTICAL
                    : Gtk.Orientation.HORIZONTAL);
            }
            apply_page_insets ();
        }

        /**
         * Hides decoration that does not fit in a very short viewport. The
         * actionable controls stay in the scrolled content and remain
         * reachable; the icons and hint are purely supplementary.
         */
        public void set_tight_height (bool tight) {
            if (tight_height == tight) {
                return;
            }
            tight_height = tight;
            if (empty_icon != null) {
                empty_icon.set_visible (!tight);
            }
            if (empty_hint != null) {
                empty_hint.set_visible (!tight);
            }
            if (ended_icon != null) {
                ended_icon.set_visible (!tight);
            }
            if (error_icon != null) {
                error_icon.set_visible (!tight);
            }
            if (error_box != null) {
                error_box.set_spacing (tight ? 6 : (compact ? 8 : 12));
            }
            if (ended_box != null) {
                ended_box.set_spacing (tight ? 6 : (compact ? 8 : 10));
            }
            update_heading_layout (empty_title);
            update_heading_layout (error_heading);
            update_ended_heading_style ();
            update_empty_heading_style ();
            update_error_heading_style ();
            update_error_action_order ();
            apply_page_insets ();
        }

        /**
         * In a very short window the retry action must be visible before the
         * explanatory message, so it is moved directly under the heading.
         */
        private void update_error_action_order () {
            if (error_actions == null || error_box == null) {
                return;
            }
            if (tight_height) {
                error_box.reorder_child_after (error_actions, error_heading);
            } else if (compact) {
                error_box.reorder_child_after (error_actions, error_message);
            } else {
                error_box.reorder_child_after (
                    error_actions, error_details_expander);
            }
        }

        private void update_heading_layout (Gtk.Label label) {
            if (label == null) {
                return;
            }
            if (tight_height) {
                label.set_wrap (false);
                label.set_ellipsize (Pango.EllipsizeMode.END);
                label.set_max_width_chars (24);
            } else {
                label.set_wrap (true);
                label.set_ellipsize (Pango.EllipsizeMode.NONE);
                label.set_max_width_chars (-1);
            }
        }

        /**
         * 320x240 at 200% leaves roughly one control-bar height for the
         * state page. Drop the decorative heading and put the empty-state
         * actions side by side so the primary button is visible without
         * scrolling; secondary content remains reachable.
         */
        public void set_very_tight (bool very_tight) {
            if (this.very_tight == very_tight) {
                return;
            }
            this.very_tight = very_tight;
            if (empty_title != null) {
                empty_title.set_visible (!very_tight);
            }
            if (error_heading != null) {
                error_heading.set_visible (!very_tight);
            }
            if (empty_buttons != null) {
                empty_buttons.set_orientation (Gtk.Orientation.VERTICAL);
            }
            if (empty_box != null) {
                empty_box.set_spacing (very_tight ? 4 : (compact ? 8 : 12));
            }
            if (error_box != null) {
                error_box.set_spacing (very_tight
                    ? 2
                    : (tight_height ? 6 : (compact ? 8 : 12)));
            }
            apply_page_insets ();
        }

        private void update_ended_heading_style () {
            if (ended_label == null) {
                return;
            }
            ended_label.remove_css_class ("title-2");
            ended_label.remove_css_class ("title-3");
            ended_label.remove_css_class ("title-4");
            if (tight_height) {
                ended_label.add_css_class ("title-4");
            } else if (compact) {
                ended_label.add_css_class ("title-3");
            } else {
                ended_label.add_css_class ("title-2");
            }
        }

        private void update_empty_heading_style () {
            if (empty_title != null) {
                update_heading_class (empty_title);
            }
        }

        private void update_error_heading_style () {
            if (error_heading != null) {
                update_heading_class (error_heading);
            }
        }

        private void update_heading_class (Gtk.Label label) {
            label.remove_css_class ("title-2");
            label.remove_css_class ("title-3");
            label.remove_css_class ("title-4");
            if (tight_height) {
                label.add_css_class ("title-4");
            } else if (compact) {
                label.add_css_class ("title-3");
            } else {
                label.add_css_class ("title-2");
            }
        }

        /**
         * Reserves room for the overlaid controls bar so state pages and
         * their buttons are not covered. The value is recalculated whenever
         * the controls height changes.
         */
        public void set_bottom_inset (int inset) {
            if (bottom_inset == inset) {
                return;
            }
            bottom_inset = inset;
            apply_page_insets ();
        }

        private void apply_page_insets () {
            int page_margin = very_tight ? 2
                : (tight_height ? 8 : (compact ? 12 : 24));
            int error_margin = very_tight ? 2
                : (tight_height ? 8 : (compact ? 16 : 28));
            int ended_margin = very_tight ? 4
                : (tight_height ? 8 : (compact ? 12 : 18));
            int reserve = bottom_inset;

            if (ended_box != null) {
                ended_box.set_margin_top (ended_margin);
                ended_box.set_margin_start (ended_margin);
                ended_box.set_margin_end (ended_margin);
                ended_box.set_margin_bottom (ended_margin + reserve);
            }
            if (empty_box != null) {
                empty_box.set_margin_top (page_margin);
                empty_box.set_margin_start (page_margin);
                empty_box.set_margin_end (page_margin);
                empty_box.set_margin_bottom (page_margin + reserve);
            }
            if (error_box != null) {
                error_box.set_margin_top (error_margin);
                error_box.set_margin_start (error_margin);
                error_box.set_margin_end (error_margin);
                error_box.set_margin_bottom (error_margin + reserve);
            }
        }

        public void focus_error () {
            if (retry_button != null && retry_button.get_visible ()) {
                retry_button.grab_focus ();
            }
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
            if (error_scroll != null) {
                error_scroll.get_vadjustment ().set_value (0);
            }
            if (retry_button != null) {
                GLib.Timeout.add (60, () => {
                    if (retry_button.get_visible ()) {
                        retry_button.grab_focus ();
                    }
                    return false;
                });
            }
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

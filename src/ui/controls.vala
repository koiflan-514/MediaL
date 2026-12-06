/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace MediaL {

    /**
     * Playback control bar.
     *
     * The widget is deliberately backend-neutral: it emits requests and lets
     * MainWindow decide what to do. It also owns the small amount of state
     * needed to avoid feeding a position update back into a seek, to keep the
     * seek preview separate from the committed seek, and to build the
     * rate/audio/subtitle menus from the backend-neutral track models.
     *
     * The bar has two layout rows. Expanded/Medium use a single row with all
     * controls; Compact moves the seek slider to its own row and hides the
     * secondary controls. Everything that is hidden stays reachable through
     * the "More" popover, so no action becomes mouse-only.
     */
    public class Controls : Gtk.Box {
        public signal void play_requested ();
        public signal void previous_requested ();
        public signal void next_requested ();
        public signal void seek_requested (int64 position_us);
        public signal void seek_previewed (int64 position_us);
        public signal void volume_changed (double volume);
        public signal void mute_toggled ();
        public signal void playlist_toggled ();
        public signal void fullscreen_requested ();
        public signal void rate_requested (double rate);
        public signal void audio_track_selected (string? id);
        public signal void subtitle_track_selected (string? id);
        public signal void load_subtitle_requested ();
        public signal void clear_subtitle_requested ();
        public signal void menu_active_changed ();
        public signal void interaction_started ();
        public signal void interaction_finished ();

        private Gtk.Box primary_row;
        private Gtk.Box seek_row;
        private Gtk.Label compact_time_label;
        private Gtk.Button play_button;
        private Gtk.Button previous_button;
        private Gtk.Button next_button;
        private Gtk.Scale seek_scale;
        private Gtk.Label position_label;
        private Gtk.Label duration_label;
        private Gtk.Scale volume_scale;
        private Gtk.Scale compact_volume_scale;
        private Gtk.Button mute_button;
        private Gtk.Button playlist_button;
        private Gtk.Button fullscreen_button;
        private Gtk.Separator tools_separator;

        private Gtk.MenuButton rate_button;
        private Gtk.MenuButton audio_button;
        private Gtk.MenuButton subtitle_button;
        private Gtk.MenuButton more_button;
        private Gtk.MenuButton more_rate_button;
        private Gtk.MenuButton more_audio_button;
        private Gtk.MenuButton more_subtitle_button;
        private Gtk.Popover rate_popover;
        private Gtk.Popover audio_popover;
        private Gtk.Popover subtitle_popover;
        private Gtk.Popover more_popover;
        private Gtk.Box rate_box;
        private Gtk.Box audio_box;
        private Gtk.Box subtitle_box;
        private Gtk.Box more_box;
        private Gtk.ScrolledWindow rate_scroll;
        private Gtk.ScrolledWindow audio_scroll;
        private Gtk.ScrolledWindow subtitle_scroll;
        private Gtk.ScrolledWindow more_scroll;
        private Gtk.Button screenshot_button;

        private GLib.ListModel? audio_model;
        private GLib.ListModel? subtitle_model;
        private string? current_audio_id;
        private string? current_subtitle_id;
        private bool subtitles_visible = true;
        private bool has_media = false;
        private bool navigation_previous = false;
        private bool navigation_next = false;
        private bool has_open_menu = false;
        private LayoutLevel level = LayoutLevel.EXPANDED;
        private int available_height = 600;

        private bool updating = false;
        private bool syncing_compact_volume = false;
        private bool interacting = false;
        private bool seek_pending = false;
        private int64 pending_seek_us = 0;
        private int64 duration_us = 0;
        private uint seek_timeout_id = 0;
        private double current_rate = 1.0;
        private PlayerState state = PlayerState.IDLE;

        // After a committed seek the UI shows the requested position until
        // the backend reports a position close to it (or the hold expires).
        // This prevents a late tick from the pre-seek pipeline from snapping
        // the slider back while the pipeline is still flushing/decoding.
        private const int64 SEEK_HOLD_US = 1200000;
        private const int64 SEEK_SETTLE_TOLERANCE_US = 750000;
        private int64 seek_hold_target_us = -1;
        private int64 seek_hold_until_us = 0;
        private int64 seek_hold_started_us = 0;
        private string last_preview_text = "";

        // Cached label strings avoid re-laying out Pango text on every
        // position tick (the labels only change once per second).
        private string last_position_text = "";
        private string last_duration_text = "";
        private string last_compact_text = "";
        private bool seek_sensitivity_valid = false;
        private bool seek_sensitivity = false;

        public Controls () {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 4);
            set_margin_top (10);
            set_margin_bottom (10);
            set_margin_start (12);
            set_margin_end (12);
            add_css_class ("toolbar");
            add_css_class ("medial-controls");

            primary_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            primary_row.add_css_class ("medial-controls-row");
            seek_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            seek_row.add_css_class ("medial-seek-row");
            seek_row.set_visible (false);

            previous_button = make_icon_button (
                "media-skip-backward-symbolic", _("Previous"));
            previous_button.clicked.connect (() => previous_requested ());

            play_button = make_icon_button (
                "media-playback-start-symbolic", _("Play"));
            play_button.add_css_class ("suggested-action");
            play_button.clicked.connect (() => play_requested ());

            next_button = make_icon_button (
                "media-skip-forward-symbolic", _("Next"));
            next_button.clicked.connect (() => next_requested ());

            position_label = new Gtk.Label ("00:00");
            position_label.add_css_class ("numeric");
            position_label.set_max_width_chars (12);
            position_label.set_ellipsize (Pango.EllipsizeMode.END);
            position_label.set_xalign (1.0f);
            position_label.set_tooltip_text (_("Position"));

            seek_scale = new Gtk.Scale.with_range (
                Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 0.1);
            seek_scale.set_draw_value (false);
            seek_scale.set_hexpand (true);
            seek_scale.set_size_request (160, -1);
            seek_scale.set_sensitive (false);
            seek_scale.set_tooltip_text (_("Seek"));
            seek_scale.update_property (Gtk.AccessibleProperty.LABEL, _("Seek"), -1);
            // A whole-second arrow step avoids accidental 100 ms micro-seeks
            // when the focused slider receives key events.
            seek_scale.set_increments (1.0, 5.0);
            seek_scale.value_changed.connect (on_seek_value_changed);

            // A legacy event controller observes button press/release without
            // claiming the pointer, so Gtk.Scale keeps its normal drag
            // behaviour while we commit the seek only when the drag ends.
            // CAPTURE runs before the scale's own gesture, so the preview that
            // the press produces is already treated as part of the drag.
            var seek_events = new Gtk.EventControllerLegacy ();
            seek_events.set_propagation_phase (Gtk.PropagationPhase.CAPTURE);
            seek_events.event.connect ((event) => {
                if (updating) {
                    return false;
                }
                var button_event = event as Gdk.ButtonEvent;
                if (button_event == null || button_event.get_button () != 1) {
                    return false;
                }
                if (event.get_event_type () == Gdk.EventType.BUTTON_PRESS) {
                    interacting = true;
                    seek_hold_target_us = -1;
                    cancel_seek_timer ();
                    UiUtils.trace ("seek_press");
                    interaction_started ();
                } else if (event.get_event_type () == Gdk.EventType.BUTTON_RELEASE) {
                    interacting = false;
                    UiUtils.trace ("seek_release");
                    interaction_finished ();
                    commit_pending_seek ();
                }
                return false;
            });
            seek_scale.add_controller (seek_events);

            if (UiUtils.tracing ()) {
                // Motion while the scale owns the pointer grab is not
                // delivered to the window motion controller, so log it here
                // for the drag benchmark (scale-local -> window coords).
                var scale_motion = new Gtk.EventControllerMotion ();
                scale_motion.motion.connect ((x, y) => {
                    var root = get_root ();
                    if (root == null) {
                        return;
                    }
                    var point = Graphene.Point ();
                    point.x = (float) x;
                    point.y = (float) y;
                    Graphene.Point out_point;
                    if (seek_scale.compute_point (root, point,
                                                  out out_point)) {
                        UiUtils.trace ("smotion x=%d y=%d".printf (
                            (int) out_point.x, (int) out_point.y));
                    }
                });
                seek_scale.add_controller (scale_motion);
            }

            duration_label = new Gtk.Label ("--:--");
            duration_label.add_css_class ("numeric");
            duration_label.set_max_width_chars (12);
            duration_label.set_ellipsize (Pango.EllipsizeMode.END);
            duration_label.set_xalign (0.0f);
            duration_label.set_tooltip_text (_("Duration"));

            compact_time_label = new Gtk.Label ("00:00 / --:--");
            compact_time_label.add_css_class ("numeric");
            compact_time_label.add_css_class ("caption");
            compact_time_label.set_max_width_chars (18);
            compact_time_label.set_ellipsize (Pango.EllipsizeMode.END);
            compact_time_label.set_xalign (0.0f);
            compact_time_label.set_tooltip_text (_("Position"));

            mute_button = make_icon_button (
                "audio-volume-high-symbolic", _("Mute"));
            mute_button.clicked.connect (() => mute_toggled ());

            volume_scale = new Gtk.Scale.with_range (
                Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 0.05);
            volume_scale.set_draw_value (false);
            volume_scale.set_size_request (100, -1);
            volume_scale.set_value (0.8);
            volume_scale.set_tooltip_text (_("Volume"));
            volume_scale.update_property (Gtk.AccessibleProperty.LABEL, _("Volume"), -1);
            volume_scale.value_changed.connect (() => {
                if (updating) {
                    return;
                }
                volume_changed (volume_scale.get_value ());
            });

            rate_button = make_menu_button (_("Playback Speed"));
            rate_button.add_css_class ("numeric");
            rate_button.set_label (UiUtils.format_rate (1.0));
            rate_popover = new Gtk.Popover ();
            rate_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            rate_box.set_margin_top (6);
            rate_box.set_margin_bottom (6);
            rate_box.set_margin_start (6);
            rate_box.set_margin_end (6);
            rate_scroll = wrap_popover_content (rate_box);
            rate_popover.set_child (rate_scroll);
            rate_button.set_popover (rate_popover);
            rebuild_rate_menu ();

            audio_button = make_menu_button (_("Audio Track"));
            audio_button.set_icon_name ("audio-x-generic-symbolic");
            audio_popover = new Gtk.Popover ();
            audio_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            audio_box.set_margin_top (6);
            audio_box.set_margin_bottom (6);
            audio_box.set_margin_start (6);
            audio_box.set_margin_end (6);
            audio_scroll = wrap_popover_content (audio_box);
            audio_popover.set_child (audio_scroll);
            audio_button.set_popover (audio_popover);
            rebuild_audio_menu ();

            subtitle_button = make_menu_button (_("Subtitles"));
            subtitle_button.set_icon_name ("media-view-subtitles-symbolic");
            subtitle_popover = new Gtk.Popover ();
            subtitle_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            subtitle_box.set_margin_top (6);
            subtitle_box.set_margin_bottom (6);
            subtitle_box.set_margin_start (6);
            subtitle_box.set_margin_end (6);
            subtitle_scroll = wrap_popover_content (subtitle_box);
            subtitle_popover.set_child (subtitle_scroll);
            subtitle_button.set_popover (subtitle_popover);
            rebuild_subtitle_menu ();

            playlist_button = make_icon_button (
                "view-list-symbolic", _("Playlist"));
            playlist_button.clicked.connect (() => playlist_toggled ());

            fullscreen_button = make_icon_button (
                "view-fullscreen-symbolic", _("Fullscreen"));
            fullscreen_button.clicked.connect (() => fullscreen_requested ());

            tools_separator = new Gtk.Separator (Gtk.Orientation.VERTICAL);

            more_button = make_menu_button (_("More"));
            more_button.set_icon_name ("view-more-symbolic");
            more_popover = new Gtk.Popover ();
            more_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            more_box.set_margin_top (6);
            more_box.set_margin_bottom (6);
            more_box.set_margin_start (6);
            more_box.set_margin_end (6);
            more_scroll = wrap_popover_content (more_box);
            more_popover.set_child (more_scroll);
            more_button.set_popover (more_popover);
            build_more_menu ();
            rebuild_more_menus ();

            watch_menu (rate_button);
            watch_menu (audio_button);
            watch_menu (subtitle_button);
            watch_menu (more_button);

            primary_row.append (previous_button);
            primary_row.append (play_button);
            primary_row.append (next_button);
            primary_row.append (position_label);
            primary_row.append (seek_scale);
            primary_row.append (duration_label);
            primary_row.append (mute_button);
            primary_row.append (volume_scale);
            primary_row.append (rate_button);
            primary_row.append (audio_button);
            primary_row.append (subtitle_button);
            primary_row.append (tools_separator);
            primary_row.append (playlist_button);
            primary_row.append (fullscreen_button);
            primary_row.append (more_button);

            seek_row.append (compact_time_label);

            append (primary_row);
            append (seek_row);

            set_navigation (false, false);
            set_state (PlayerState.IDLE, false);
            set_level (LayoutLevel.EXPANDED);
        }

        private static Gtk.ScrolledWindow wrap_popover_content (Gtk.Widget child) {
            var scrolled = new Gtk.ScrolledWindow ();
            scrolled.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
            scrolled.set_max_content_height (480);
            scrolled.set_propagate_natural_height (true);
            scrolled.set_child (child);
            return scrolled;
        }

        private static Gtk.Button make_icon_button (string icon_name, string label) {
            var button = new Gtk.Button.from_icon_name (icon_name);
            button.set_tooltip_text (label);
            button.add_css_class ("flat");
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            return button;
        }

        private static Gtk.MenuButton make_menu_button (string label) {
            var button = new Gtk.MenuButton ();
            button.set_tooltip_text (label);
            button.add_css_class ("flat");
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            return button;
        }

        private static Gtk.MenuButton make_submenu_button (string label,
                                                           GLib.Menu menu) {
            var button = new Gtk.MenuButton ();
            button.set_label (label);
            button.set_menu_model (menu);
            button.set_halign (Gtk.Align.FILL);
            button.add_css_class ("flat");
            button.set_tooltip_text (label);
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            return button;
        }

        private static Gtk.Button make_menu_row (string label,
                                                 bool selected,
                                                 bool sensitive = true) {
            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);

            var check = new Gtk.Image.from_icon_name ("object-select-symbolic");
            check.set_visible (selected);
            check.set_pixel_size (14);

            var text = new Gtk.Label (label);
            text.set_xalign (0.0f);
            text.set_hexpand (true);
            text.set_ellipsize (Pango.EllipsizeMode.END);

            box.append (check);
            box.append (text);

            var button = new Gtk.Button ();
            button.set_child (box);
            button.set_halign (Gtk.Align.FILL);
            button.set_sensitive (sensitive);
            button.add_css_class ("flat");
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            return button;
        }

        private static Gtk.Label section_label (string text) {
            var label = new Gtk.Label (text);
            label.set_xalign (0.0f);
            label.add_css_class ("caption");
            label.add_css_class ("dim-label");
            label.set_margin_top (6);
            return label;
        }

        private static void clear_box (Gtk.Box box) {
            var child = box.get_first_child ();
            while (child != null) {
                var next = child.get_next_sibling ();
                box.remove (child);
                child = next;
            }
        }

        private void watch_menu (Gtk.MenuButton button) {
            button.notify["active"].connect (() => {
                bool active = rate_button.get_active ()
                    || audio_button.get_active ()
                    || subtitle_button.get_active ()
                    || more_button.get_active ();
                if (active != has_open_menu) {
                    has_open_menu = active;
                    menu_active_changed ();
                }
            });
        }

        public bool has_open_popover () {
            return has_open_menu;
        }

        public void popup_audio_menu () {
            if (audio_button.get_sensitive ()) {
                audio_button.popup ();
            }
        }

        public void popup_subtitle_menu () {
            if (subtitle_button.get_sensitive ()) {
                subtitle_button.popup ();
            }
        }

        /**
         * Applies a layout level without rebuilding any child. Moving the
         * seek slider between the primary row and the dedicated compact row
         * preserves its value and pending seek state.
         */
        public void set_level (LayoutLevel new_level) {
            level = new_level;
            bool compact = level == LayoutLevel.COMPACT;
            bool expanded = level == LayoutLevel.EXPANDED;

            if (compact) {
                var parent = seek_scale.get_parent ();
                if (parent != seek_row) {
                    var box = parent as Gtk.Box;
                    if (box != null) {
                        box.remove (seek_scale);
                    }
                    seek_row.append (seek_scale);
                }
            } else {
                var parent = seek_scale.get_parent ();
                if (parent != primary_row) {
                    var box = parent as Gtk.Box;
                    if (box != null) {
                        box.remove (seek_scale);
                    }
                    primary_row.insert_child_after (seek_scale, position_label);
                }
            }

            seek_row.set_visible (compact);
            position_label.set_visible (!compact);
            duration_label.set_visible (!compact);
            compact_time_label.set_visible (compact);
            volume_scale.set_visible (!compact);
            compact_volume_scale.set_visible (compact);
            rate_button.set_visible (expanded);
            audio_button.set_visible (expanded);
            subtitle_button.set_visible (expanded);
            tools_separator.set_visible (expanded);
            playlist_button.set_visible (!compact);
            fullscreen_button.set_visible (!compact);
            more_button.set_visible (true);
            mute_button.set_visible (true);

            if (compact) {
                set_margin_top (6);
                set_margin_bottom (6);
                set_margin_start (8);
                set_margin_end (8);
                set_spacing (4);
                seek_scale.set_size_request (120, -1);
            } else if (level == LayoutLevel.MEDIUM) {
                set_margin_top (8);
                set_margin_bottom (8);
                set_margin_start (10);
                set_margin_end (10);
                set_spacing (4);
                seek_scale.set_size_request (120, -1);
                volume_scale.set_size_request (80, -1);
            } else {
                set_margin_top (10);
                set_margin_bottom (10);
                set_margin_start (12);
                set_margin_end (12);
                set_spacing (4);
                seek_scale.set_size_request (160, -1);
                volume_scale.set_size_request (100, -1);
            }
            queue_resize ();
        }

        public LayoutLevel get_level () {
            return level;
        }

        /**
         * Keeps popovers inside the available video area. Their previous
         * fixed widths (190/240/220) clipped translated labels at 200% text
         * scale; the scroll wrappers additionally cap their height.
         */
        public void set_available_width (int width) {
            int content_width = int.min (360, int.max (180, width - 32));
            if (content_width <= 0) {
                return;
            }
            if (rate_scroll != null) {
                rate_scroll.set_size_request (content_width, -1);
            }
            if (audio_scroll != null) {
                audio_scroll.set_size_request (content_width, -1);
            }
            if (subtitle_scroll != null) {
                subtitle_scroll.set_size_request (content_width, -1);
            }
            if (more_scroll != null) {
                more_scroll.set_size_request (content_width, -1);
            }
        }

        /**
         * Caps popover height to the window so a long overflow menu stays on
         * screen in compact layouts and at 200% text scaling.
         */
        public void set_available_height (int height) {
            if (height <= 0) {
                return;
            }
            available_height = height;
            int max_height = int.min (480, int.max (120, height - 96));
            if (rate_scroll != null) {
                rate_scroll.set_max_content_height (max_height);
            }
            if (audio_scroll != null) {
                audio_scroll.set_max_content_height (max_height);
            }
            if (subtitle_scroll != null) {
                subtitle_scroll.set_max_content_height (max_height);
            }
            if (more_scroll != null) {
                more_scroll.set_max_content_height (max_height);
            }
        }

        /**
         * Natural minimum width of the current row layout. MainWindow uses it
         * as a fallback when theme padding or longer translations make the
         * declared breakpoint too optimistic.
         */
        public int minimum_width () {
            int minimum, natural, minimum_baseline, natural_baseline;
            measure (Gtk.Orientation.HORIZONTAL, -1,
                out minimum, out natural,
                out minimum_baseline, out natural_baseline);
            return minimum;
        }

        public int preferred_height () {
            int minimum, natural, minimum_baseline, natural_baseline;
            measure (Gtk.Orientation.VERTICAL, -1,
                out minimum, out natural,
                out minimum_baseline, out natural_baseline);
            return minimum;
        }

        public int seek_width () {
            return seek_scale.get_width ();
        }

        /**
         * Prints the seek slider geometry relative to `root` (the toplevel
         * window) when interaction tracing is enabled. The real-device
         * benchmark uses it to aim synthetic pointer events without hard
         * coding theme-dependent pixel offsets.
         */
        public void trace_seek_geometry (Gtk.Widget root) {
            if (!UiUtils.tracing ()) {
                return;
            }
            var point = Graphene.Point ();
            point.x = 0.0f;
            point.y = 0.0f;
            Graphene.Point out_point;
            if (!seek_scale.compute_point (root, point, out out_point)) {
                return;
            }
            UiUtils.trace ("seek_geom x=%d y=%d w=%d h=%d".printf (
                (int) out_point.x, (int) out_point.y,
                seek_scale.get_width (), seek_scale.get_height ()));
        }

        private void rebuild_rate_menu () {
            clear_box (rate_box);
            double[] rates = { 0.5, 0.75, 1.0, 1.25, 1.5, 2.0 };
            foreach (var rate in rates) {
                bool selected = rate > current_rate - 0.001
                    && rate < current_rate + 0.001;
                var row = make_menu_row (UiUtils.format_rate (rate), selected);
                row.clicked.connect (() => {
                    rate_button.set_label (UiUtils.format_rate (rate));
                    rate_button.popdown ();
                    rate_requested (rate);
                });
                rate_box.append (row);
            }
            rebuild_more_rate_menu ();
        }

        private void rebuild_audio_menu () {
            clear_box (audio_box);

            var automatic = make_menu_row (_("Automatic"), current_audio_id == null);
            automatic.clicked.connect (() => {
                audio_button.popdown ();
                audio_track_selected (null);
            });
            audio_box.append (automatic);

            uint count = audio_model != null ? audio_model.get_n_items () : 0;
            for (uint i = 0; i < count; i++) {
                var track = audio_model.get_item (i) as TrackInfo;
                if (track == null) {
                    continue;
                }
                var label = UiUtils.track_label (track);
                var row = make_menu_row (label, current_audio_id == track.id);
                row.set_tooltip_text (label);
                row.clicked.connect (() => {
                    audio_button.popdown ();
                    audio_track_selected (track.id);
                });
                audio_box.append (row);
            }

            if (count == 0) {
                var empty = new Gtk.Label (_("No audio tracks were found."));
                empty.add_css_class ("dim-label");
                empty.set_xalign (0.0f);
                empty.set_margin_top (6);
                empty.set_margin_bottom (6);
                empty.set_margin_start (10);
                empty.set_margin_end (10);
                empty.set_wrap (true);
                audio_box.append (empty);
            }

            audio_button.set_sensitive (count > 0 && track_menu_usable ());
            rebuild_more_audio_menu ();
        }

        private void rebuild_subtitle_menu () {
            clear_box (subtitle_box);

            var off = make_menu_row (
                _("Off"),
                !subtitles_visible || current_subtitle_id == null);
            off.clicked.connect (() => {
                subtitle_button.popdown ();
                subtitle_track_selected (null);
            });
            subtitle_box.append (off);

            uint count = subtitle_model != null ? subtitle_model.get_n_items () : 0;
            for (uint i = 0; i < count; i++) {
                var track = subtitle_model.get_item (i) as TrackInfo;
                if (track == null) {
                    continue;
                }
                var label = UiUtils.track_label (track);
                bool selected = subtitles_visible
                    && current_subtitle_id != null
                    && current_subtitle_id == track.id;
                var row = make_menu_row (label, selected);
                row.set_tooltip_text (label);
                row.clicked.connect (() => {
                    subtitle_button.popdown ();
                    subtitle_track_selected (track.id);
                });
                subtitle_box.append (row);
            }

            if (count == 0) {
                var empty = new Gtk.Label (_("No subtitle tracks were found."));
                empty.add_css_class ("dim-label");
                empty.set_xalign (0.0f);
                empty.set_margin_top (6);
                empty.set_margin_bottom (6);
                empty.set_margin_start (10);
                empty.set_margin_end (10);
                empty.set_wrap (true);
                subtitle_box.append (empty);
            }

            subtitle_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            var load = make_menu_row (_("Load Subtitle…"), false);
            load.clicked.connect (() => {
                subtitle_button.popdown ();
                load_subtitle_requested ();
            });
            subtitle_box.append (load);

            var clear = make_menu_row (_("Clear Subtitle"), false);
            clear.clicked.connect (() => {
                subtitle_button.popdown ();
                clear_subtitle_requested ();
            });
            subtitle_box.append (clear);

            // The menu stays reachable even without embedded subtitles: the
            // user may load an external SRT file for the current media.
            subtitle_button.set_sensitive (track_menu_usable ());
            rebuild_more_subtitle_menu ();
        }

        private void build_more_menu () {
            clear_box (more_box);

            more_box.append (section_label (_("Playback")));
            more_box.append (action_row (_("Play/Pause"), "win.toggle-playback"));
            more_box.append (action_row (_("Previous"), "win.previous"));
            more_box.append (action_row (_("Next"), "win.next"));
            more_box.append (action_row (_("Stop"), "win.stop"));

            more_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            more_box.append (section_label (_("Volume")));
            compact_volume_scale = new Gtk.Scale.with_range (
                Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 0.05);
            compact_volume_scale.set_draw_value (false);
            compact_volume_scale.set_hexpand (true);
            compact_volume_scale.set_tooltip_text (_("Volume"));
            compact_volume_scale.update_property (
                Gtk.AccessibleProperty.LABEL, _("Volume"), -1);
            compact_volume_scale.value_changed.connect (() => {
                if (updating || syncing_compact_volume) {
                    return;
                }
                volume_changed (compact_volume_scale.get_value ());
            });
            more_box.append (compact_volume_scale);

            more_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            more_box.append (section_label (_("Tracks")));
            more_rate_button = make_submenu_button (
                _("Playback Speed"), new GLib.Menu ());
            more_audio_button = make_submenu_button (
                _("Audio Track"), new GLib.Menu ());
            more_subtitle_button = make_submenu_button (
                _("Subtitles"), new GLib.Menu ());
            more_box.append (more_rate_button);
            more_box.append (more_audio_button);
            more_box.append (more_subtitle_button);

            more_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            more_box.append (section_label (_("View")));
            more_box.append (action_row (_("Playlist"), "win.toggle-playlist"));
            more_box.append (action_row (_("Fullscreen"), "win.fullscreen"));

            more_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            more_box.append (action_row (_("Media Information"), "win.media-info"));

            screenshot_button = action_row (_("Take Screenshot"), "win.screenshot");
            screenshot_button.set_visible (false);
            more_box.append (screenshot_button);

            more_box.append (action_row (_("Settings"), "win.settings"));
            more_box.append (action_row (_("Keyboard Shortcuts"), "win.shortcuts"));
            more_box.append (action_row (_("About MediaL"), "win.about"));
        }

        private void rebuild_more_menus () {
            rebuild_more_rate_menu ();
            rebuild_more_audio_menu ();
            rebuild_more_subtitle_menu ();
        }

        private void rebuild_more_rate_menu () {
            if (more_rate_button == null) {
                return;
            }
            var menu = new GLib.Menu ();
            double[] rates = { 0.5, 0.75, 1.0, 1.25, 1.5, 2.0 };
            foreach (var rate in rates) {
                var item = new GLib.MenuItem (UiUtils.format_rate (rate), null);
                item.set_action_and_target_value (
                    "win.rate", new GLib.Variant.double (rate));
                menu.append_item (item);
            }
            more_rate_button.set_menu_model (menu);
        }

        private void rebuild_more_audio_menu () {
            if (more_audio_button == null) {
                return;
            }
            var menu = new GLib.Menu ();
            uint count = audio_model != null ? audio_model.get_n_items () : 0;

            var automatic = new GLib.MenuItem (_("Automatic"), null);
            automatic.set_action_and_target_value (
                "win.audio-track", new GLib.Variant.string (""));
            menu.append_item (automatic);

            for (uint i = 0; i < count; i++) {
                var track = audio_model.get_item (i) as TrackInfo;
                if (track == null) {
                    continue;
                }
                var item = new GLib.MenuItem (UiUtils.track_label (track), null);
                item.set_action_and_target_value (
                    "win.audio-track", new GLib.Variant.string (track.id));
                menu.append_item (item);
            }
            if (count == 0) {
                menu.append (_("No audio tracks were found."), null);
            }
            more_audio_button.set_menu_model (menu);
            more_audio_button.set_sensitive (count > 0 && track_menu_usable ());
        }

        private void rebuild_more_subtitle_menu () {
            if (more_subtitle_button == null) {
                return;
            }
            var menu = new GLib.Menu ();
            uint count = subtitle_model != null ? subtitle_model.get_n_items () : 0;

            var off = new GLib.MenuItem (_("Off"), null);
            off.set_action_and_target_value (
                "win.subtitle-track", new GLib.Variant.string (""));
            menu.append_item (off);

            for (uint i = 0; i < count; i++) {
                var track = subtitle_model.get_item (i) as TrackInfo;
                if (track == null) {
                    continue;
                }
                var item = new GLib.MenuItem (UiUtils.track_label (track), null);
                item.set_action_and_target_value (
                    "win.subtitle-track", new GLib.Variant.string (track.id));
                menu.append_item (item);
            }
            if (count == 0) {
                menu.append (_("No subtitle tracks were found."), null);
            }
            menu.append (_("Load Subtitle…"), "win.load-subtitle");
            menu.append (_("Clear Subtitle"), "win.clear-subtitle");
            menu.append (_("Toggle Subtitles"), "win.toggle-subtitles");

            more_subtitle_button.set_menu_model (menu);
            more_subtitle_button.set_sensitive (track_menu_usable ());
        }

        private static Gtk.Button action_row (string label, string action_name) {
            var row = make_menu_row (label, false);
            row.set_action_name (action_name);
            return row;
        }

        public void set_screenshot_available (bool available) {
            if (screenshot_button != null) {
                screenshot_button.set_visible (available);
            }
        }

        public void set_navigation (bool has_previous, bool has_next) {
            navigation_previous = has_previous;
            navigation_next = has_next;
            update_sensitivity ();
        }

        public void set_state (PlayerState state, bool has_media) {
            this.state = state;
            this.has_media = has_media;

            // A pending or settling seek belongs to the previous playback
            // session; never carry it across open/stop/error/end transitions.
            if (state == PlayerState.IDLE || state == PlayerState.ERROR
                || state == PlayerState.OPENING
                || state == PlayerState.ENDED) {
                cancel_seek_timer ();
                seek_pending = false;
                seek_hold_target_us = -1;
                last_preview_text = "";
            }

            if (state == PlayerState.PLAYING) {
                set_play_icon ("media-playback-pause-symbolic", _("Pause"));
            } else if (state == PlayerState.ENDED) {
                set_play_icon ("view-refresh-symbolic", _("Replay"));
            } else {
                set_play_icon ("media-playback-start-symbolic", _("Play"));
            }

            update_sensitivity ();
        }

        private void set_play_icon (string icon_name, string label) {
            play_button.set_icon_name (icon_name);
            play_button.set_tooltip_text (label);
            play_button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        }

        private void update_sensitivity () {
            bool usable = has_media
                && state != PlayerState.ERROR
                && state != PlayerState.IDLE;
            bool can_play = usable && state != PlayerState.OPENING;

            previous_button.set_sensitive (usable && navigation_previous);
            next_button.set_sensitive (usable && navigation_next);
            play_button.set_sensitive (can_play);

            bool can_seek = usable
                && state != PlayerState.OPENING
                && duration_us > 0;
            seek_scale.set_sensitive (can_seek);
            seek_sensitivity = can_seek;
            seek_sensitivity_valid = true;

            bool menu_usable = track_menu_usable ();
            uint audio_count = audio_model != null ? audio_model.get_n_items () : 0;
            audio_button.set_sensitive (menu_usable && audio_count > 0);
            subtitle_button.set_sensitive (menu_usable);

            if (more_audio_button != null) {
                more_audio_button.set_sensitive (menu_usable && audio_count > 0);
            }
            if (more_subtitle_button != null) {
                more_subtitle_button.set_sensitive (menu_usable);
            }

            // Volume and mute also set the default for the next media, so
            // they remain available in the empty state.
            volume_scale.set_sensitive (true);
            mute_button.set_sensitive (true);
            if (compact_volume_scale != null) {
                compact_volume_scale.set_sensitive (true);
            }
        }

        private bool track_menu_usable () {
            return has_media
                && state != PlayerState.ERROR
                && state != PlayerState.IDLE;
        }

        public void set_position (int64 position_us, int64 duration_us) {
            this.duration_us = duration_us;
            bool live = !interacting && !seek_pending;

            // A committed seek is shown optimistically. Ignore positions that
            // still come from the pre-seek pipeline (they can be seconds or
            // minutes behind) until the backend reports a position close to
            // the requested one, or the hold expires.
            if (seek_hold_target_us >= 0) {
                int64 diff = position_us - seek_hold_target_us;
                if (diff < 0) {
                    diff = -diff;
                }
                bool settled = diff <= SEEK_SETTLE_TOLERANCE_US
                    && UiUtils.now_us () - seek_hold_started_us >= 120000;
                if (settled || UiUtils.now_us () > seek_hold_until_us) {
                    seek_hold_target_us = -1;
                } else {
                    live = false;
                }
            }

            updating = true;
            if (duration_us > 0) {
                seek_scale.get_adjustment ().set_upper (duration_us / 1000000.0);
            } else {
                seek_scale.get_adjustment ().set_upper (1.0);
                if (live) {
                    seek_scale.set_value (0.0);
                }
            }

            if (live && duration_us > 0) {
                seek_scale.set_value (position_us / 1000000.0);
                set_position_text (position_us);
                update_compact_time (position_us, duration_us);
            }
            update_duration_text (duration_us);
            updating = false;

            bool can_seek = has_media
                && state != PlayerState.ERROR
                && state != PlayerState.IDLE
                && state != PlayerState.OPENING
                && duration_us > 0;
            if (!seek_sensitivity_valid || can_seek != seek_sensitivity) {
                update_sensitivity ();
            }

            UiUtils.trace ("pos us=%s dur=%s shown=%d interact=%d pending=%d".printf (
                position_us.to_string (), duration_us.to_string (),
                live ? 1 : 0, interacting ? 1 : 0, seek_pending ? 1 : 0));
        }

        private void set_position_text (int64 position_us) {
            var text = MediaInfo.format_duration (position_us);
            if (text == last_position_text) {
                return;
            }
            last_position_text = text;
            position_label.set_text (text);
        }

        private void update_duration_text (int64 duration_us) {
            var text = duration_us > 0
                ? MediaInfo.format_duration (duration_us)
                : "--:--";
            if (text == last_duration_text) {
                return;
            }
            last_duration_text = text;
            duration_label.set_text (text);
        }

        /**
         * Compact time uses a shorter form (no leading zero on minutes) so
         * "current / duration" and a 120 px seek slider both fit at 320 px
         * and 200% text scaling. The full-width layout keeps the padded form.
         */
        private static string format_compact_duration (int64 duration_us) {
            if (duration_us < 0) {
                return "--:--";
            }
            int total_seconds = (int) (duration_us / 1000000);
            int hours = total_seconds / 3600;
            int minutes = (total_seconds % 3600) / 60;
            int seconds = total_seconds % 60;
            if (hours > 0) {
                return "%d:%02d:%02d".printf (hours, minutes, seconds);
            }
            return "%d:%02d".printf (minutes, seconds);
        }

        private void update_compact_time (int64 position_us, int64 duration_us) {
            var position_text = format_compact_duration (position_us);
            var duration_text = duration_us > 0
                ? format_compact_duration (duration_us)
                : "--:--";
            var text = "%s / %s".printf (position_text, duration_text);
            if (text == last_compact_text) {
                return;
            }
            last_compact_text = text;
            compact_time_label.set_text (text);
            compact_time_label.set_tooltip_text (text);
        }

        private void cancel_seek_timer () {
            if (seek_timeout_id != 0) {
                GLib.Source.remove (seek_timeout_id);
                seek_timeout_id = 0;
            }
        }

        /**
         * Keyboard and wheel changes have no pointer release to commit them,
         * so they are committed shortly after the last change. A pointer drag
         * deliberately never reaches this path: its single commit happens on
         * BUTTON_RELEASE.
         */
        private void schedule_seek_commit (uint delay_ms) {
            cancel_seek_timer ();
            seek_timeout_id = GLib.Timeout.add (delay_ms, () => {
                seek_timeout_id = 0;
                commit_pending_seek ();
                return false;
            });
        }

        private void on_seek_value_changed () {
            if (updating) {
                return;
            }
            if (duration_us <= 0) {
                return;
            }

            int64 target = (int64) (seek_scale.get_value () * 1000000.0);
            // A new user gesture always wins over a seek that is still
            // settling in the backend.
            seek_hold_target_us = -1;
            pending_seek_us = target;
            seek_pending = true;

            set_position_text (target);
            update_compact_time (target, duration_us);
            if (UiUtils.tracing ()) {
                // One line per pointer-driven value change; the benchmark
                // pairs this with the preceding motion event to report
                // drag-to-preview latency.
                UiUtils.trace ("seek_slide us=%s".printf (target.to_string ()));
            }

            // The OSD is only useful once per displayed second; emitting it
            // for every pixel of a drag would relayout the label dozens of
            // times per second.
            var preview_text = MediaInfo.format_duration (target);
            if (preview_text != last_preview_text) {
                last_preview_text = preview_text;
                seek_previewed (target);
                UiUtils.trace ("seek_preview us=%s".printf (target.to_string ()));
            }

            if (interacting) {
                return;
            }
            schedule_seek_commit (120);
        }

        private void commit_pending_seek () {
            cancel_seek_timer ();
            if (!seek_pending) {
                return;
            }
            seek_pending = false;
            seek_hold_target_us = pending_seek_us;
            seek_hold_started_us = UiUtils.now_us ();
            seek_hold_until_us = seek_hold_started_us + SEEK_HOLD_US;
            // Let the next drag report its first OSD even when it returns to
            // the second that was just committed.
            last_preview_text = "";
            UiUtils.trace ("seek_emit us=%s".printf (pending_seek_us.to_string ()));
            seek_requested (pending_seek_us);
        }

        public void set_volume (double volume, bool mute) {
            updating = true;
            volume_scale.set_value (volume.clamp (0.0, 1.0));
            updating = false;

            if (compact_volume_scale != null) {
                syncing_compact_volume = true;
                compact_volume_scale.set_value (volume.clamp (0.0, 1.0));
                syncing_compact_volume = false;
            }

            string icon;
            string label;
            if (mute || volume <= 0.001) {
                icon = "audio-volume-muted-symbolic";
                label = _("Unmute");
            } else if (volume < 0.34) {
                icon = "audio-volume-low-symbolic";
                label = _("Mute");
            } else if (volume < 0.67) {
                icon = "audio-volume-medium-symbolic";
                label = _("Mute");
            } else {
                icon = "audio-volume-high-symbolic";
                label = _("Mute");
            }
            mute_button.set_icon_name (icon);
            mute_button.set_tooltip_text (label);
            mute_button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        }

        public void set_rate (double rate) {
            current_rate = rate;
            rate_button.set_label (UiUtils.format_rate (rate));
            rebuild_rate_menu ();
        }

        public void set_tracks (GLib.ListModel audio,
                                GLib.ListModel subtitles,
                                string? current_audio,
                                string? current_subtitle,
                                bool subtitles_visible) {
            audio_model = audio;
            subtitle_model = subtitles;
            current_audio_id = current_audio;
            current_subtitle_id = current_subtitle;
            this.subtitles_visible = subtitles_visible;

            rebuild_audio_menu ();
            rebuild_subtitle_menu ();
        }

        public void set_fullscreen (bool fullscreen) {
            fullscreen_button.set_icon_name (
                fullscreen ? "view-restore-symbolic" : "view-fullscreen-symbolic");
            var label = fullscreen ? _("Exit Fullscreen") : _("Fullscreen");
            fullscreen_button.set_tooltip_text (label);
            fullscreen_button.update_property (
                Gtk.AccessibleProperty.LABEL, label, -1);
        }
    }
}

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

        private Gtk.Button play_button;
        private Gtk.Button previous_button;
        private Gtk.Button next_button;
        private Gtk.Scale seek_scale;
        private Gtk.Label position_label;
        private Gtk.Label duration_label;
        private Gtk.Scale volume_scale;
        private Gtk.Button mute_button;
        private Gtk.Button playlist_button;
        private Gtk.Button fullscreen_button;

        private Gtk.MenuButton rate_button;
        private Gtk.MenuButton audio_button;
        private Gtk.MenuButton subtitle_button;
        private Gtk.MenuButton more_button;
        private Gtk.Popover rate_popover;
        private Gtk.Popover audio_popover;
        private Gtk.Popover subtitle_popover;
        private Gtk.Popover more_popover;
        private Gtk.Box rate_box;
        private Gtk.Box audio_box;
        private Gtk.Box subtitle_box;
        private Gtk.Box more_box;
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

        private bool updating = false;
        private bool interacting = false;
        private bool seek_pending = false;
        private int64 pending_seek_us = 0;
        private int64 duration_us = 0;
        private uint seek_timeout_id = 0;
        private double current_rate = 1.0;
        private PlayerState state = PlayerState.IDLE;

        public Controls () {
            Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 8);
            set_margin_top (10);
            set_margin_bottom (10);
            set_margin_start (12);
            set_margin_end (12);
            add_css_class ("toolbar");
            add_css_class ("medial-controls");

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
            position_label.set_width_chars (7);
            position_label.set_xalign (1.0f);
            position_label.set_tooltip_text (_("Position"));

            seek_scale = new Gtk.Scale.with_range (
                Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 0.1);
            seek_scale.set_draw_value (false);
            seek_scale.set_hexpand (true);
            seek_scale.set_sensitive (false);
            seek_scale.set_tooltip_text (_("Seek"));
            seek_scale.update_property (Gtk.AccessibleProperty.LABEL, _("Seek"), -1);
            seek_scale.value_changed.connect (on_seek_value_changed);

            // A legacy event controller observes button press/release without
            // claiming the pointer, so Gtk.Scale keeps its normal drag
            // behaviour while we commit the seek only when the drag ends.
            var seek_events = new Gtk.EventControllerLegacy ();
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
                } else if (event.get_event_type () == Gdk.EventType.BUTTON_RELEASE) {
                    interacting = false;
                    commit_pending_seek ();
                }
                return false;
            });
            seek_scale.add_controller (seek_events);

            duration_label = new Gtk.Label ("--:--");
            duration_label.add_css_class ("numeric");
            duration_label.set_width_chars (7);
            duration_label.set_xalign (0.0f);
            duration_label.set_tooltip_text (_("Duration"));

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
            rate_box.set_size_request (190, -1);
            rate_popover.set_child (rate_box);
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
            audio_box.set_size_request (240, -1);
            audio_popover.set_child (audio_box);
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
            subtitle_box.set_size_request (240, -1);
            subtitle_popover.set_child (subtitle_box);
            subtitle_button.set_popover (subtitle_popover);
            rebuild_subtitle_menu ();

            playlist_button = make_icon_button (
                "view-list-symbolic", _("Playlist"));
            playlist_button.clicked.connect (() => playlist_toggled ());

            fullscreen_button = make_icon_button (
                "view-fullscreen-symbolic", _("Fullscreen"));
            fullscreen_button.clicked.connect (() => fullscreen_requested ());

            more_button = make_menu_button (_("More"));
            more_button.set_icon_name ("view-more-symbolic");
            more_popover = new Gtk.Popover ();
            more_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            more_box.set_margin_top (6);
            more_box.set_margin_bottom (6);
            more_box.set_margin_start (6);
            more_box.set_margin_end (6);
            more_box.set_size_request (220, -1);
            more_popover.set_child (more_box);
            more_button.set_popover (more_popover);
            build_more_menu ();

            watch_menu (rate_button);
            watch_menu (audio_button);
            watch_menu (subtitle_button);
            watch_menu (more_button);

            append (previous_button);
            append (play_button);
            append (next_button);
            append (position_label);
            append (seek_scale);
            append (duration_label);
            append (mute_button);
            append (volume_scale);
            append (rate_button);
            append (audio_button);
            append (subtitle_button);
            append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
            append (playlist_button);
            append (fullscreen_button);
            append (more_button);

            set_navigation (false, false);
            set_state (PlayerState.IDLE, false);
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
        }

        private void build_more_menu () {
            clear_box (more_box);

            more_box.append (action_row (_("Stop"), "win.stop"));
            more_box.append (action_row (_("Media Information"), "win.media-info"));
            more_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            more_box.append (action_row (_("Fullscreen"), "win.fullscreen"));

            screenshot_button = action_row (_("Take Screenshot"), "win.screenshot");
            screenshot_button.set_visible (false);
            more_box.append (screenshot_button);

            more_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            more_box.append (action_row (_("Settings"), "win.settings"));
            more_box.append (action_row (_("Keyboard Shortcuts"), "win.shortcuts"));
            more_box.append (action_row (_("About MediaL"), "win.about"));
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

            bool menu_usable = track_menu_usable ();
            uint audio_count = audio_model != null ? audio_model.get_n_items () : 0;
            audio_button.set_sensitive (menu_usable && audio_count > 0);
            subtitle_button.set_sensitive (menu_usable);

            // Volume and mute also set the default for the next media, so
            // they remain available in the empty state.
            volume_scale.set_sensitive (true);
            mute_button.set_sensitive (true);
        }

        private bool track_menu_usable () {
            return has_media
                && state != PlayerState.ERROR
                && state != PlayerState.IDLE;
        }

        public void set_position (int64 position_us, int64 duration_us) {
            this.duration_us = duration_us;

            updating = true;
            if (duration_us > 0) {
                seek_scale.get_adjustment ().set_upper (duration_us / 1000000.0);
            } else {
                seek_scale.get_adjustment ().set_upper (1.0);
                seek_scale.set_value (0.0);
            }

            if (!interacting && !seek_pending) {
                if (duration_us > 0) {
                    seek_scale.set_value (position_us / 1000000.0);
                }
                position_label.set_text (MediaInfo.format_duration (position_us));
            }

            duration_label.set_text (
                duration_us > 0 ? MediaInfo.format_duration (duration_us) : "--:--");
            updating = false;

            update_sensitivity ();
        }

        private void on_seek_value_changed () {
            if (updating) {
                return;
            }
            if (duration_us <= 0) {
                return;
            }

            int64 target = (int64) (seek_scale.get_value () * 1000000.0);
            position_label.set_text (MediaInfo.format_duration (target));
            pending_seek_us = target;
            seek_pending = true;
            seek_previewed (target);

            if (seek_timeout_id != 0) {
                GLib.Source.remove (seek_timeout_id);
                seek_timeout_id = 0;
            }
            seek_timeout_id = GLib.Timeout.add (250, () => {
                seek_timeout_id = 0;
                interacting = false;
                commit_pending_seek ();
                return false;
            });
        }

        private void commit_pending_seek () {
            if (seek_timeout_id != 0) {
                GLib.Source.remove (seek_timeout_id);
                seek_timeout_id = 0;
            }
            if (!seek_pending) {
                return;
            }
            seek_pending = false;
            seek_requested (pending_seek_us);
        }

        public void set_volume (double volume, bool mute) {
            updating = true;
            volume_scale.set_value (volume.clamp (0.0, 1.0));
            updating = false;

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

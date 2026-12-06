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
     * needed to avoid feeding a position update back into a seek.
     */
    public class Controls : Gtk.Box {
        public signal void play_requested ();
        public signal void previous_requested ();
        public signal void next_requested ();
        public signal void seek_requested (int64 position_us);
        public signal void volume_changed (double volume);
        public signal void mute_toggled ();
        public signal void playlist_toggled ();
        public signal void fullscreen_requested ();

        private Gtk.Button play_button;
        private Gtk.Button previous_button;
        private Gtk.Button next_button;
        private Gtk.Scale seek_scale;
        private Gtk.Label position_label;
        private Gtk.Label duration_label;
        private Gtk.Scale volume_scale;
        private Gtk.Button mute_button;
        private bool updating;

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

            seek_scale = new Gtk.Scale.with_range (
                Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 1.0);
            seek_scale.set_draw_value (false);
            seek_scale.set_hexpand (true);
            seek_scale.set_sensitive (false);
            seek_scale.value_changed.connect (() => {
                if (updating) {
                    return;
                }
                double duration = seek_scale.get_adjustment ().get_upper ();
                if (duration <= 0.0) {
                    return;
                }
                seek_requested ((int64) (seek_scale.get_value () * 1000000.0));
            });

            duration_label = new Gtk.Label ("--:--");
            duration_label.add_css_class ("numeric");
            duration_label.set_width_chars (7);
            duration_label.set_xalign (0.0f);

            mute_button = make_icon_button (
                "audio-volume-high-symbolic", _("Mute"));
            mute_button.clicked.connect (() => mute_toggled ());

            volume_scale = new Gtk.Scale.with_range (
                Gtk.Orientation.HORIZONTAL, 0.0, 1.0, 0.05);
            volume_scale.set_draw_value (false);
            volume_scale.set_size_request (100, -1);
            volume_scale.set_value (0.8);
            volume_scale.value_changed.connect (() => {
                if (updating) {
                    return;
                }
                volume_changed (volume_scale.get_value ());
            });

            var playlist_button = make_icon_button (
                "view-list-symbolic", _("Playlist"));
            playlist_button.clicked.connect (() => playlist_toggled ());

            var fullscreen_button = make_icon_button (
                "view-fullscreen-symbolic", _("Fullscreen"));
            fullscreen_button.clicked.connect (() => fullscreen_requested ());

            append (previous_button);
            append (play_button);
            append (next_button);
            append (position_label);
            append (seek_scale);
            append (duration_label);
            append (mute_button);
            append (volume_scale);
            append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
            append (playlist_button);
            append (fullscreen_button);

            set_state (PlayerState.IDLE, false);
        }

        private static Gtk.Button make_icon_button (string icon_name, string tooltip) {
            var button = new Gtk.Button.from_icon_name (icon_name);
            button.set_tooltip_text (tooltip);
            button.add_css_class ("flat");
            return button;
        }

        public void set_state (PlayerState state, bool has_media) {
            bool usable = has_media && state != PlayerState.ERROR;
            previous_button.set_sensitive (usable);
            next_button.set_sensitive (usable);
            play_button.set_sensitive (usable);
            seek_scale.set_sensitive (usable);
            volume_scale.set_sensitive (usable);
            mute_button.set_sensitive (usable);

            if (state == PlayerState.PLAYING) {
                play_button.set_icon_name ("media-playback-pause-symbolic");
                play_button.set_tooltip_text (_("Pause"));
            } else {
                play_button.set_icon_name ("media-playback-start-symbolic");
                play_button.set_tooltip_text (_("Play"));
            }
        }

        public void set_position (int64 position_us, int64 duration_us) {
            updating = true;
            seek_scale.get_adjustment ().set_upper (
                duration_us > 0 ? duration_us / 1000000.0 : 1.0);
            if (duration_us > 0) {
                seek_scale.set_value (position_us / 1000000.0);
            }
            position_label.set_text (MediaInfo.format_duration (position_us));
            duration_label.set_text (MediaInfo.format_duration (duration_us));
            updating = false;
        }

        public void set_volume (double volume, bool mute) {
            updating = true;
            volume_scale.set_value (volume.clamp (0.0, 1.0));
            updating = false;
            mute_button.set_icon_name (
                mute ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic");
        }
    }
}

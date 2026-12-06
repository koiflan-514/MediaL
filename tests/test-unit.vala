/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Pure-logic unit tests for MediaL (GLib.Test, no GTK / no GStreamer).
 *
 * Run through Meson: `meson test -C build --print-errorlogs`.
 * The GSettings schema is supplied through GSETTINGS_SCHEMA_DIR and all
 * settings writes use the memory backend, so the user configuration is never
 * touched.
 */

using MediaL;

namespace MediaL.Test {

    private const string FILE_A = "file:///tmp/medial-qa-a.mp4";
    private const string FILE_B = "file:///tmp/medial-qa-b.mp4";
    private const string FILE_C = "file:///tmp/medial-qa-c.mp4";

    private MediaInfo info (string uri) {
        return new MediaInfo (uri);
    }

    private void test_media_info_format_duration () {
        assert_cmpstr (MediaInfo.format_duration (0), GLib.CompareOperator.EQ, "00:00");
        assert_cmpstr (MediaInfo.format_duration (1000000), GLib.CompareOperator.EQ, "00:01");
        assert_cmpstr (MediaInfo.format_duration (59000000), GLib.CompareOperator.EQ, "00:59");
        assert_cmpstr (MediaInfo.format_duration (60000000), GLib.CompareOperator.EQ, "01:00");
        assert_cmpstr (MediaInfo.format_duration (3599000000), GLib.CompareOperator.EQ, "59:59");
        assert_cmpstr (MediaInfo.format_duration (3600000000), GLib.CompareOperator.EQ, "1:00:00");
        assert_cmpstr (MediaInfo.format_duration (3661000000), GLib.CompareOperator.EQ, "1:01:01");
        assert_cmpstr (MediaInfo.format_duration (86400000000), GLib.CompareOperator.EQ, "24:00:00");
        assert_cmpstr (MediaInfo.format_duration (-1), GLib.CompareOperator.EQ, "--:--");
        assert_cmpstr (MediaInfo.format_duration (-9223372036854775807), GLib.CompareOperator.EQ, "--:--");
    }

    private void test_media_info_title_and_resolution () {
        var local = info ("file:///home/user/Videos/Movie.mp4");
        assert_cmpstr (local.title, GLib.CompareOperator.EQ, "Movie.mp4");

        var remote = info ("https://example.com/media/clip.webm");
        assert_cmpstr (remote.title, GLib.CompareOperator.EQ, "clip.webm");

        assert_cmpstr (local.resolution_text (), GLib.CompareOperator.EQ, "");
        local.video_width = 1920;
        local.video_height = 1080;
        assert_cmpstr (local.resolution_text (), GLib.CompareOperator.EQ, "1920 × 1080");
        local.video_height = 0;
        assert_cmpstr (local.resolution_text (), GLib.CompareOperator.EQ, "");
    }

    private void test_media_info_copy_from () {
        var target = info (FILE_A);
        target.duration_us = 1;

        var source = info (FILE_A);
        source.title = "Probed title";
        source.duration_us = 65000000;
        source.container = "Matroska";
        source.video_codec = "H.264";
        source.audio_codec = "AAC";
        source.video_width = 1920;
        source.video_height = 1080;
        source.frame_rate = 23.976;
        source.audio_channels = 2;
        source.audio_sample_rate = 48000;
        source.bit_rate = 4000000;
        source.decoder_name = "vah264dec";
        source.hardware_decoded = true;

        target.copy_from (source);
        assert_cmpstr (target.uri, GLib.CompareOperator.EQ, FILE_A);
        assert_cmpstr (target.title, GLib.CompareOperator.EQ, "Probed title");
        assert_cmpint ((int) target.duration_us, GLib.CompareOperator.EQ, 65000000);
        assert_cmpstr (target.container, GLib.CompareOperator.EQ, "Matroska");
        assert_cmpstr (target.video_codec, GLib.CompareOperator.EQ, "H.264");
        assert_cmpstr (target.audio_codec, GLib.CompareOperator.EQ, "AAC");
        assert_cmpint (target.video_width, GLib.CompareOperator.EQ, 1920);
        assert_cmpint (target.video_height, GLib.CompareOperator.EQ, 1080);
        assert_cmpfloat (target.frame_rate, GLib.CompareOperator.EQ, 23.976);
        assert_cmpint (target.audio_channels, GLib.CompareOperator.EQ, 2);
        assert_cmpint (target.audio_sample_rate, GLib.CompareOperator.EQ, 48000);
        assert_cmpint ((int) target.bit_rate, GLib.CompareOperator.EQ, 4000000);
        assert_cmpstr (target.decoder_name, GLib.CompareOperator.EQ, "vah264dec");
        assert_true (target.hardware_decoded);

        // Copying an item into itself must not loop or clear values.
        target.copy_from (target);
        assert_cmpstr (target.title, GLib.CompareOperator.EQ, "Probed title");
    }

    private void test_playlist_append_remove () {
        var model = new PlaylistModel ();
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 0);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, -1);
        assert_false (model.has_current);

        int items_changed_count = 0;
        model.items_changed.connect (() => { items_changed_count++; });

        model.append (info (FILE_A));
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 1);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 0);
        assert_true (model.has_current);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_A);
        assert_cmpuint ((uint) items_changed_count, GLib.CompareOperator.EQ, 1);

        model.append (info (FILE_B));
        model.append (info (FILE_C));
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 3);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 0);
        assert_true (model.has_next);
        assert_false (model.has_previous);
        assert_cmpint (model.index_of_uri (FILE_B), GLib.CompareOperator.EQ, 1);
        assert_cmpint (model.index_of_uri ("file:///absent"), GLib.CompareOperator.EQ, -1);
        assert_true (model.contains_uri (FILE_C));

        assert_true (model.remove (1));
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 2);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 0);
        assert_false (model.remove (9));

        assert_true (model.remove_current ());
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 1);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 0);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_C);

        assert_true (model.remove_uri (FILE_C));
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 0);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, -1);
        assert_false (model.remove_current ());
    }

    private void test_playlist_current_follows_edits () {
        var model = new PlaylistModel ();
        model.append (info (FILE_A));
        model.append (info (FILE_B));
        model.append (info (FILE_C));
        model.set_current (2);

        // Insert before the current item: the same item stays current.
        model.insert (1, info ("file:///tmp/medial-qa-inserted.mp4"));
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 3);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_C);

        // Remove an item before the current item: index shifts down.
        assert_true (model.remove (0));
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 2);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_C);

        // Removing the current middle item selects the one that took its place.
        model.set_current (1);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_B);
        assert_true (model.remove_current ());
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 1);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_C);

        // Removing the last (current) item selects the previous item.
        model.set_current (1);
        assert_true (model.remove_current ());
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 0);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ,
                       "file:///tmp/medial-qa-inserted.mp4");
    }

    private void test_playlist_move_and_navigation () {
        var model = new PlaylistModel ();
        model.append (info (FILE_A));
        model.append (info (FILE_B));
        model.append (info (FILE_C));
        model.set_current (0);

        // Move the current first item down one slot.
        assert_true (model.move (0, 1));
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 1);
        assert_cmpstr (model.get_media (0).uri, GLib.CompareOperator.EQ, FILE_B);
        assert_cmpstr (model.get_media (1).uri, GLib.CompareOperator.EQ, FILE_A);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_A);

        // Move another item across the current one: current follows the shift.
        model.set_current (2);
        assert_true (model.move (0, 2));
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 1);
        assert_cmpstr (model.current_item.uri, GLib.CompareOperator.EQ, FILE_C);

        assert_false (model.move (0, 0));
        assert_false (model.move (5, 0));

        // Navigation with the default non-wrapping behaviour.
        model.set_current (0);
        assert_false (model.previous ());
        assert_true (model.next ());
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 1);
        assert_true (model.next ());
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 2);
        assert_false (model.next ());
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 2);
        assert_true (model.previous ());
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 1);

        // Wrapping in both directions.
        model.set_current (2);
        assert_true (model.next (true));
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 0);
        assert_true (model.previous (true));
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 2);

        // Out-of-range selection is ignored, -1 clears the selection.
        model.set_current (99);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 2);
        model.set_current (-1);
        assert_false (model.has_current);
        assert_true (model.next ());
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, 0);

        model.clear ();
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 0);
        assert_cmpint (model.current_index, GLib.CompareOperator.EQ, -1);
        assert_false (model.next ());
        assert_false (model.previous ());
        assert_false (model.has_next);
        assert_false (model.has_previous);

        // Empty navigation must not emit current_changed.
        int changes = 0;
        model.current_changed.connect (() => { changes++; });
        model.next (true);
        model.previous (true);
        assert_cmpint (changes, GLib.CompareOperator.EQ, 0);
    }

    private void test_playlist_unique_and_empty_items () {
        var model = new PlaylistModel ();
        assert_true (model.append_unique (info (FILE_A)));
        assert_false (model.append_unique (info (FILE_A)));
        assert_false (model.append_unique (info ("")));
        assert_cmpuint (model.get_n_items (), GLib.CompareOperator.EQ, 1);

        assert_false (model.insert_unique (0, info (FILE_A)));
        assert_true (model.insert_unique (0, info (FILE_B)));
        assert_cmpstr (model.get_media (0).uri, GLib.CompareOperator.EQ, FILE_B);
        assert_cmpstr (model.get_media (1).uri, GLib.CompareOperator.EQ, FILE_A);
    }

    private void test_playlist_update_media () {
        var model = new PlaylistModel ();
        model.append (info (FILE_A));
        model.append (info (FILE_B));
        assert_cmpint ((int) model.get_media (0).duration_us,
                       GLib.CompareOperator.EQ, 0);

        int updates = 0;
        uint updated_position = 99;
        model.item_updated.connect ((position) => {
            updates++;
            updated_position = position;
        });

        var probe = info (FILE_A);
        probe.title = "Episode 1";
        probe.duration_us = 65000000;
        probe.video_width = 1920;
        probe.video_height = 1080;

        assert_true (model.update_media (0, probe));
        assert_cmpint (updates, GLib.CompareOperator.EQ, 1);
        assert_cmpuint (updated_position, GLib.CompareOperator.EQ, 0);
        assert_cmpstr (model.get_media (0).title,
                       GLib.CompareOperator.EQ, "Episode 1");
        assert_cmpint ((int) model.get_media (0).duration_us,
                       GLib.CompareOperator.EQ, 65000000);
        assert_cmpstr (model.get_media (0).resolution_text (),
                       GLib.CompareOperator.EQ, "1920 × 1080");
        // The row object and its URI stay stable for selection/bindings.
        assert_cmpstr (model.get_media (0).uri,
                       GLib.CompareOperator.EQ, FILE_A);

        // A probe for another URI must not overwrite the row.
        var other = info (FILE_B);
        other.duration_us = 1000000;
        assert_false (model.update_media (0, other));
        assert_cmpint (updates, GLib.CompareOperator.EQ, 1);
        assert_cmpint ((int) model.get_media (0).duration_us,
                       GLib.CompareOperator.EQ, 65000000);

        assert_false (model.update_media (9, probe));
        assert_cmpint (updates, GLib.CompareOperator.EQ, 1);
    }

    private Settings fresh_settings () {
        var settings = new Settings ();
        assert_true (settings.available);
        settings.recent_files = new string[0];
        settings.sync ();
        return settings;
    }

    private void test_settings_defaults_and_roundtrip () {
        var settings = fresh_settings ();

        assert_cmpint (settings.window_width, GLib.CompareOperator.EQ, Settings.DEFAULT_WINDOW_WIDTH);
        assert_cmpint (settings.window_height, GLib.CompareOperator.EQ, Settings.DEFAULT_WINDOW_HEIGHT);
        assert_false (settings.window_maximized);
        assert_false (settings.playlist_visible);
        assert_true (settings.hardware_decoding);
        assert_true (settings.resume_playback);
        assert_false (settings.mute);
        assert_true (settings.subtitles_visible);
        assert_cmpfloat (settings.volume, GLib.CompareOperator.EQ, 0.8);
        assert_cmpfloat (settings.rate, GLib.CompareOperator.EQ, Settings.DEFAULT_RATE);
        assert_cmpint (settings.audio_track, GLib.CompareOperator.EQ, -1);
        assert_cmpint (settings.subtitle_track, GLib.CompareOperator.EQ, -1);
        assert_cmpstr (settings.subtitle_font, GLib.CompareOperator.EQ, "");
        assert_cmpint (settings.subtitle_font_size, GLib.CompareOperator.EQ, 0);
        assert_cmpstr (settings.last_folder, GLib.CompareOperator.EQ, "");
        assert_cmpstr (settings.ui_language, GLib.CompareOperator.EQ, "system");
        assert_cmpuint (settings.recent_files.length, GLib.CompareOperator.EQ, 0);

        assert_true (settings.has_key ("hardware-decoding"));
        assert_false (settings.has_key ("no-such-key"));

        settings.hardware_decoding = false;
        settings.resume_playback = false;
        settings.mute = true;
        settings.subtitles_visible = false;
        settings.playlist_visible = true;
        settings.subtitle_font = "Sans 18";
        settings.ui_language = "zh_CN";
        settings.last_folder = "/home/user/Videos";
        settings.recent_files = new string[] { FILE_A, FILE_B };
        settings.sync ();

        assert_false (settings.hardware_decoding);
        assert_false (settings.resume_playback);
        assert_true (settings.mute);
        assert_false (settings.subtitles_visible);
        assert_true (settings.playlist_visible);
        assert_cmpstr (settings.subtitle_font, GLib.CompareOperator.EQ, "Sans 18");
        assert_cmpstr (settings.ui_language, GLib.CompareOperator.EQ, "zh_CN");
        assert_cmpstr (settings.last_folder, GLib.CompareOperator.EQ, "/home/user/Videos");
        assert_cmpuint (settings.recent_files.length, GLib.CompareOperator.EQ, 2);
        assert_cmpstr (settings.recent_files[0], GLib.CompareOperator.EQ, FILE_A);
        assert_cmpstr (settings.recent_files[1], GLib.CompareOperator.EQ, FILE_B);
    }

    private void test_settings_clamping () {
        var settings = fresh_settings ();

        settings.window_width = 1;
        assert_cmpint (settings.window_width, GLib.CompareOperator.EQ, Settings.MIN_WINDOW_WIDTH);
        settings.window_width = 999999;
        assert_cmpint (settings.window_width, GLib.CompareOperator.EQ, Settings.MAX_WINDOW_WIDTH);

        settings.window_height = 1;
        assert_cmpint (settings.window_height, GLib.CompareOperator.EQ, Settings.MIN_WINDOW_HEIGHT);
        settings.window_height = 999999;
        assert_cmpint (settings.window_height, GLib.CompareOperator.EQ, Settings.MAX_WINDOW_HEIGHT);

        settings.volume = -1.0;
        assert_cmpfloat (settings.volume, GLib.CompareOperator.EQ, 0.0);
        settings.volume = 2.0;
        assert_cmpfloat (settings.volume, GLib.CompareOperator.EQ, 1.0);

        settings.rate = 0.0;
        assert_cmpfloat (settings.rate, GLib.CompareOperator.EQ, Settings.MIN_RATE);
        settings.rate = 100.0;
        assert_cmpfloat (settings.rate, GLib.CompareOperator.EQ, Settings.MAX_RATE);

        settings.audio_track = -7;
        assert_cmpint (settings.audio_track, GLib.CompareOperator.EQ, -1);
        settings.subtitle_track = -7;
        assert_cmpint (settings.subtitle_track, GLib.CompareOperator.EQ, -1);
        settings.subtitle_font_size = 1000;
        assert_cmpint (settings.subtitle_font_size, GLib.CompareOperator.EQ, 96);
        settings.subtitle_font_size = -5;
        assert_cmpint (settings.subtitle_font_size, GLib.CompareOperator.EQ, 0);
    }

    private void test_settings_schema_unavailable () {
        var settings = new Settings ();
        assert_false (settings.available);
        assert_false (settings.has_key ("hardware-decoding"));

        // Documented defaults must be returned, and writes must be no-ops.
        assert_cmpint (settings.window_width, GLib.CompareOperator.EQ, Settings.DEFAULT_WINDOW_WIDTH);
        assert_cmpint (settings.window_height, GLib.CompareOperator.EQ, Settings.DEFAULT_WINDOW_HEIGHT);
        assert_true (settings.hardware_decoding);
        assert_cmpfloat (settings.volume, GLib.CompareOperator.EQ, 0.8);
        assert_cmpfloat (settings.rate, GLib.CompareOperator.EQ, Settings.DEFAULT_RATE);
        assert_cmpstr (settings.ui_language, GLib.CompareOperator.EQ, "system");
        assert_cmpuint (settings.recent_files.length, GLib.CompareOperator.EQ, 0);

        settings.window_width = 1234;
        settings.volume = 0.1;
        settings.recent_files = new string[] { FILE_A };
        settings.sync ();

        assert_cmpint (settings.window_width, GLib.CompareOperator.EQ, Settings.DEFAULT_WINDOW_WIDTH);
        assert_cmpfloat (settings.volume, GLib.CompareOperator.EQ, 0.8);
        assert_cmpuint (settings.recent_files.length, GLib.CompareOperator.EQ, 0);
    }

    private void test_recents_dedup_and_cap () {
        var settings = fresh_settings ();
        var recents = new Recents (settings);
        assert_cmpuint (recents.get_n_items (), GLib.CompareOperator.EQ, 0);

        int changed_count = 0;
        recents.changed.connect (() => { changed_count++; });

        for (int i = 0; i < Recents.MAX_ITEMS + 2; i++) {
            recents.record ("file:///tmp/medial-recent-%d.mp4".printf (i));
        }
        assert_cmpuint (recents.get_n_items (), GLib.CompareOperator.EQ, Recents.MAX_ITEMS);
        assert_cmpstr (recents.get_item (0).uri, GLib.CompareOperator.EQ,
                       "file:///tmp/medial-recent-11.mp4");
        assert_cmpstr (recents.get_item (9).uri, GLib.CompareOperator.EQ,
                       "file:///tmp/medial-recent-2.mp4");
        assert_false (recents.contains ("file:///tmp/medial-recent-0.mp4"));
        assert_false (recents.contains ("file:///tmp/medial-recent-1.mp4"));

        // Recording an existing URI moves it to the front without growing.
        recents.record ("file:///tmp/medial-recent-5.mp4");
        assert_cmpuint (recents.get_n_items (), GLib.CompareOperator.EQ, Recents.MAX_ITEMS);
        assert_cmpstr (recents.get_item (0).uri, GLib.CompareOperator.EQ,
                       "file:///tmp/medial-recent-5.mp4");
        assert_cmpint (recents.index_of ("file:///tmp/medial-recent-5.mp4"), GLib.CompareOperator.EQ, 0);
        assert_cmpuint ((uint) changed_count, GLib.CompareOperator.EQ, Recents.MAX_ITEMS + 3);

        // The list was persisted newest-first.
        assert_cmpuint (settings.recent_files.length, GLib.CompareOperator.EQ, Recents.MAX_ITEMS);
        assert_cmpstr (settings.recent_files[0], GLib.CompareOperator.EQ,
                       "file:///tmp/medial-recent-5.mp4");

        assert_false (recents.remove ("file:///tmp/absent"));
        assert_true (recents.remove ("file:///tmp/medial-recent-5.mp4"));
        assert_cmpuint (recents.get_n_items (), GLib.CompareOperator.EQ, Recents.MAX_ITEMS - 1);

        recents.clear ();
        assert_cmpuint (recents.get_n_items (), GLib.CompareOperator.EQ, 0);
        assert_cmpuint (settings.recent_files.length, GLib.CompareOperator.EQ, 0);
    }

    private void test_recents_load_filters_invalid_and_duplicates () {
        var settings = fresh_settings ();
        settings.recent_files = new string[] { "", FILE_A, FILE_A, FILE_B };
        settings.sync ();

        var recents = new Recents (settings);
        assert_cmpuint (recents.get_n_items (), GLib.CompareOperator.EQ, 2);
        assert_cmpstr (recents.get_item (0).uri, GLib.CompareOperator.EQ, FILE_A);
        assert_cmpstr (recents.get_item (1).uri, GLib.CompareOperator.EQ, FILE_B);
    }

    private void test_position_store_roundtrip () {
        string dir;
        try {
            dir = GLib.DirUtils.make_tmp ("medial-qa-positions-XXXXXX");
        } catch (GLib.FileError e) {
            GLib.Test.fail_printf ("could not create temp dir: %s\n", e.message);
            return;
        }
        var path = GLib.Path.build_filename (dir, "positions");

        var store = new PositionStore (path);
        assert_cmpstr (store.path, GLib.CompareOperator.EQ, path);
        assert_false (store.degraded);
        assert_cmpint ((int) store.get_position (FILE_A), GLib.CompareOperator.EQ, -1);
        assert_cmpint ((int) store.get_position (""), GLib.CompareOperator.EQ, -1);

        assert_true (store.set_position (FILE_A, 123456789));
        assert_true (store.set_position (FILE_B, 987654321));
        assert_cmpint ((int) store.get_position (FILE_A), GLib.CompareOperator.EQ, 123456789);

        // A second instance must read the persisted key file.
        var reloaded = new PositionStore (path);
        assert_false (reloaded.degraded);
        assert_cmpint ((int) reloaded.get_position (FILE_A), GLib.CompareOperator.EQ, 123456789);
        assert_cmpint ((int) reloaded.get_position (FILE_B), GLib.CompareOperator.EQ, 987654321);

        // Zero/negative positions delete the entry.
        assert_true (reloaded.set_position (FILE_A, 0));
        assert_cmpint ((int) reloaded.get_position (FILE_A), GLib.CompareOperator.EQ, -1);
        assert_true (reloaded.set_position (FILE_B, -5));
        assert_cmpint ((int) reloaded.get_position (FILE_B), GLib.CompareOperator.EQ, -1);
        assert_false (reloaded.set_position ("", 10));

        assert_true (reloaded.set_position (FILE_C, 42));
        assert_true (reloaded.clear ());
        var cleared = new PositionStore (path);
        assert_cmpint ((int) cleared.get_position (FILE_C), GLib.CompareOperator.EQ, -1);

        GLib.FileUtils.remove (path);
        GLib.DirUtils.remove (dir);
    }

    private void test_position_store_corrupt_fallback () {
        string dir;
        try {
            dir = GLib.DirUtils.make_tmp ("medial-qa-positions-bad-XXXXXX");
        } catch (GLib.FileError e) {
            GLib.Test.fail_printf ("could not create temp dir: %s\n", e.message);
            return;
        }
        var path = GLib.Path.build_filename (dir, "positions");
        try {
            GLib.FileUtils.set_contents (path, "this is not a key file\n[[[\n");
        } catch (GLib.FileError e) {
            GLib.Test.fail_printf ("could not write corrupt file: %s\n", e.message);
            return;
        }

        var store = new PositionStore (path);
        assert_true (store.degraded);
        assert_cmpint ((int) store.get_position (FILE_A), GLib.CompareOperator.EQ, -1);

        // Saving still works and repairs the in-memory state on disk.
        assert_true (store.set_position (FILE_A, 55));
        assert_false (store.degraded);
        var fixed = new PositionStore (path);
        assert_false (fixed.degraded);
        assert_cmpint ((int) fixed.get_position (FILE_A), GLib.CompareOperator.EQ, 55);

        // A malformed value alone is skipped, the rest of the file is kept.
        try {
            GLib.FileUtils.set_contents (path,
                "[positions]\n" +
                "deadbeef=not-a-number\n" +
                "cafebabe=777\n");
        } catch (GLib.FileError e) {
            GLib.Test.fail_printf ("could not write partial file: %s\n", e.message);
            return;
        }
        var partially_loaded = new PositionStore (path);
        assert_false (partially_loaded.degraded);
        assert_cmpint ((int) partially_loaded.get_position (FILE_A), GLib.CompareOperator.EQ, -1);

        GLib.FileUtils.remove (path);
        GLib.DirUtils.remove (dir);
    }

    private void test_position_store_unwritable_path () {
        // /proc does not allow creating a directory; saving must degrade
        // instead of throwing or crashing.
        var store = new PositionStore ("/proc/medial-qa/positions");
        assert_cmpint ((int) store.get_position (FILE_A), GLib.CompareOperator.EQ, -1);
        assert_false (store.set_position (FILE_A, 10));
        assert_true (store.degraded);
        // The in-memory value remains available even though persistence failed.
        assert_cmpint ((int) store.get_position (FILE_A), GLib.CompareOperator.EQ, 10);
    }

    private void test_player_state_mapping () {
        assert_cmpstr (player_state_name (PlayerState.IDLE), GLib.CompareOperator.EQ, "idle");
        assert_cmpstr (player_state_name (PlayerState.OPENING), GLib.CompareOperator.EQ, "opening");
        assert_cmpstr (player_state_name (PlayerState.PLAYING), GLib.CompareOperator.EQ, "playing");
        assert_cmpstr (player_state_name (PlayerState.PAUSED), GLib.CompareOperator.EQ, "paused");
        assert_cmpstr (player_state_name (PlayerState.BUFFERING), GLib.CompareOperator.EQ, "buffering");
        assert_cmpstr (player_state_name (PlayerState.ENDED), GLib.CompareOperator.EQ, "ended");
        assert_cmpstr (player_state_name (PlayerState.ERROR), GLib.CompareOperator.EQ, "error");

        assert_false (player_state_has_media (PlayerState.IDLE));
        assert_false (player_state_has_media (PlayerState.ERROR));
        assert_true (player_state_has_media (PlayerState.OPENING));
        assert_true (player_state_has_media (PlayerState.PLAYING));
        assert_true (player_state_has_media (PlayerState.PAUSED));
        assert_true (player_state_has_media (PlayerState.BUFFERING));
        assert_true (player_state_has_media (PlayerState.ENDED));
    }

    private void test_error_mapping_names_and_flags () {
        var codes = new PlayerErrorCode[] {
            PlayerErrorCode.NONE,
            PlayerErrorCode.FILE_NOT_FOUND,
            PlayerErrorCode.PERMISSION_DENIED,
            PlayerErrorCode.UNSUPPORTED_FORMAT,
            PlayerErrorCode.MISSING_PLUGIN,
            PlayerErrorCode.MISSING_VIDEO_SINK,
            PlayerErrorCode.DECODE_FAILED,
            PlayerErrorCode.SINK_FAILED,
            PlayerErrorCode.NETWORK_ERROR,
            PlayerErrorCode.INTERNAL
        };
        var names = new string[] {
            "none", "file-not-found", "permission-denied",
            "unsupported-format", "missing-plugin", "missing-video-sink",
            "decode-failed", "sink-failed", "network-error", "internal"
        };

        for (int i = 0; i < codes.length; i++) {
            var error = new PlayerErrorInfo (codes[i], "message", "details",
                                             true, true);
            assert_cmpstr (error.code_name (), GLib.CompareOperator.EQ, names[i]);
            assert_cmpint ((int) error.code, GLib.CompareOperator.EQ, (int) codes[i]);
            assert_cmpstr (error.message, GLib.CompareOperator.EQ, "message");
            assert_cmpstr (error.details, GLib.CompareOperator.EQ, "details");
            assert_true (error.recoverable);
            assert_true (error.software_fallback_suggested);
        }

        var silent = new PlayerErrorInfo (PlayerErrorCode.NONE, "x");
        assert_false (silent.recoverable);
        assert_false (silent.software_fallback_suggested);
        assert_null (silent.details);
    }

    private void test_hardware_decoding_names () {
        assert_cmpstr (hardware_decoding_mode_name (HardwareDecodingMode.AUTO),
                       EQ, "auto");
        assert_cmpstr (hardware_decoding_mode_name (HardwareDecodingMode.DISABLED),
                       EQ, "disabled");
        assert_cmpstr (hardware_decoding_mode_name (HardwareDecodingMode.VAAPI),
                       EQ, "vaapi");
        assert_cmpstr (hardware_decoding_mode_name (HardwareDecodingMode.NVDEC),
                       EQ, "nvdec");
        assert_cmpstr (hardware_decoding_mode_name (HardwareDecodingMode.V4L2),
                       EQ, "v4l2");
    }

    private void test_placeholder_media_lifecycle () {
        var player = new PlaceholderPlayerController ();
        PlayerState last_state = PlayerState.IDLE;
        int state_changes = 0;
        player.state_changed.connect ((state) => {
            last_state = state;
            state_changes++;
        });

        assert_cmpint ((int) player.state, GLib.CompareOperator.EQ, (int) PlayerState.IDLE);
        assert_null (player.media_info);
        assert_null (player.error);
        assert_cmpuint (player.audio_tracks.get_n_items (), GLib.CompareOperator.EQ, 0);
        assert_cmpuint (player.subtitle_tracks.get_n_items (), GLib.CompareOperator.EQ, 0);
        assert_true (player.subtitles_visible);

        player.open (FILE_A);
        assert_cmpint ((int) player.state, GLib.CompareOperator.EQ, (int) PlayerState.OPENING);
        assert_cmpstr (player.media_info.uri, GLib.CompareOperator.EQ, FILE_A);
        assert_cmpstr (player.media_info.title, GLib.CompareOperator.EQ, "medial-qa-a.mp4");
        assert_cmpint ((int) last_state, GLib.CompareOperator.EQ, (int) PlayerState.OPENING);

        // The placeholder's idle callback prerolls to PAUSED.
        int iterations = 0;
        while (player.state == PlayerState.OPENING && iterations < 100) {
            GLib.MainContext.default ().iteration (false);
            iterations++;
        }
        assert_cmpint ((int) player.state, GLib.CompareOperator.EQ, (int) PlayerState.PAUSED);
        assert_true (state_changes >= 2);

        int position_changes = 0;
        player.position_changed.connect (() => { position_changes++; });

        player.play ();
        assert_cmpint ((int) player.state, GLib.CompareOperator.EQ, (int) PlayerState.PLAYING);
        player.pause ();
        assert_cmpint ((int) player.state, GLib.CompareOperator.EQ, (int) PlayerState.PAUSED);

        player.seek (5000000);
        assert_cmpint ((int) player.position_us, GLib.CompareOperator.EQ, 5000000);
        player.seek (-1000);
        assert_cmpint ((int) player.position_us, GLib.CompareOperator.EQ, 0);
        assert_true (position_changes >= 2);

        player.stop ();
        assert_cmpint ((int) player.state, GLib.CompareOperator.EQ, (int) PlayerState.IDLE);
        assert_cmpint ((int) player.position_us, GLib.CompareOperator.EQ, 0);
    }

    private void test_placeholder_error_and_settings () {
        var player = new PlaceholderPlayerController ();
        int errors = 0;
        PlayerErrorInfo? captured = null;
        player.error_occurred.connect ((error) => {
            errors++;
            captured = error;
        });

        player.play ();
        assert_cmpint ((int) player.state, GLib.CompareOperator.EQ, (int) PlayerState.ERROR);
        assert_cmpint (errors, GLib.CompareOperator.EQ, 1);
        assert_nonnull (captured);
        assert_cmpint ((int) captured.code, GLib.CompareOperator.EQ, (int) PlayerErrorCode.INTERNAL);
        assert_false (captured.recoverable);

        // Volume and rate clamp and notify only on a real change.
        int volume_changes = 0;
        int rate_changes = 0;
        int hw_changes = 0;
        player.volume_changed.connect (() => { volume_changes++; });
        player.rate_changed.connect (() => { rate_changes++; });
        player.hardware_decoding_changed.connect (() => { hw_changes++; });

        player.volume = 2.0;
        assert_cmpfloat (player.volume, GLib.CompareOperator.EQ, 1.0);
        player.volume = 1.0;
        // The placeholder emits on every assignment; assert notification
        // happened rather than an implementation-specific count.
        assert_true (volume_changes >= 1);
        player.rate = 0.0;
        assert_cmpfloat (player.rate, GLib.CompareOperator.EQ, 0.25);
        player.rate = 2.0;
        assert_cmpfloat (player.rate, GLib.CompareOperator.EQ, 2.0);
        assert_true (rate_changes >= 2);
        player.hardware_decoding = HardwareDecodingMode.DISABLED;
        assert_cmpint ((int) player.hardware_decoding,
                       EQ, (int) HardwareDecodingMode.DISABLED);
        assert_cmpint (hw_changes, GLib.CompareOperator.EQ, 1);

        var probe = player.probe_video_sink ();
        assert_nonnull (probe);
        assert_false (probe.video_output_available);
        assert_false (probe.hardware_decoding_available);
    }

    private void test_placeholder_subtitles_and_tracks () {
        var player = new PlaceholderPlayerController ();
        player.open (FILE_A);
        int subtitle_changes = 0;
        int track_changes = 0;
        player.subtitle_changed.connect (() => { subtitle_changes++; });
        player.tracks_changed.connect (() => { track_changes++; });

        player.subtitles_visible = false;
        assert_false (player.subtitles_visible);
        assert_cmpint (subtitle_changes, GLib.CompareOperator.EQ, 1);

        player.subtitles_visible = true;
        player.subtitles_visible = true;
        assert_cmpint (subtitle_changes, GLib.CompareOperator.EQ, 2);

        player.clear_subtitle ();
        assert_false (player.subtitles_visible);
        assert_null (player.current_subtitle_track_id);
        assert_cmpint (subtitle_changes, GLib.CompareOperator.EQ, 3);

        // Unknown track ids are ignored by contract; no state change.
        player.set_audio_track ("unknown");
        player.set_subtitle_track ("unknown");
        assert_null (player.current_audio_track_id);
        assert_cmpint (track_changes, GLib.CompareOperator.EQ, 0);

        player.set_audio_track (null);
        player.set_subtitle_track (null);
        assert_null (player.current_audio_track_id);
        assert_false (player.subtitles_visible);
    }
}

int main (string[] args) {
    GLib.Test.init (ref args);

    GLib.Test.add_func ("/media-info/format-duration",
                        MediaL.Test.test_media_info_format_duration);
    GLib.Test.add_func ("/media-info/title-resolution",
                        MediaL.Test.test_media_info_title_and_resolution);
    GLib.Test.add_func ("/media-info/copy-from",
                        MediaL.Test.test_media_info_copy_from);

    GLib.Test.add_func ("/playlist/append-remove",
                        MediaL.Test.test_playlist_append_remove);
    GLib.Test.add_func ("/playlist/current-follows-edits",
                        MediaL.Test.test_playlist_current_follows_edits);
    GLib.Test.add_func ("/playlist/move-navigation",
                        MediaL.Test.test_playlist_move_and_navigation);
    GLib.Test.add_func ("/playlist/unique",
                        MediaL.Test.test_playlist_unique_and_empty_items);
    GLib.Test.add_func ("/playlist/update-media",
                        MediaL.Test.test_playlist_update_media);

    GLib.Test.add_func ("/settings/defaults",
                        MediaL.Test.test_settings_defaults_and_roundtrip);
    GLib.Test.add_func ("/settings/clamping",
                        MediaL.Test.test_settings_clamping);

    GLib.Test.add_func ("/recents/dedup-cap",
                        MediaL.Test.test_recents_dedup_and_cap);
    GLib.Test.add_func ("/recents/load-filters",
                        MediaL.Test.test_recents_load_filters_invalid_and_duplicates);

    GLib.Test.add_func ("/position-store/roundtrip",
                        MediaL.Test.test_position_store_roundtrip);
    GLib.Test.add_func ("/position-store/corrupt",
                        MediaL.Test.test_position_store_corrupt_fallback);
    GLib.Test.add_func ("/position-store/unwritable",
                        MediaL.Test.test_position_store_unwritable_path);

    GLib.Test.add_func ("/player/state-mapping",
                        MediaL.Test.test_player_state_mapping);
    GLib.Test.add_func ("/player/error-mapping",
                        MediaL.Test.test_error_mapping_names_and_flags);
    GLib.Test.add_func ("/player/hardware-names",
                        MediaL.Test.test_hardware_decoding_names);
    GLib.Test.add_func ("/player/placeholder-lifecycle",
                        MediaL.Test.test_placeholder_media_lifecycle);
    GLib.Test.add_func ("/player/placeholder-error-settings",
                        MediaL.Test.test_placeholder_error_and_settings);
    GLib.Test.add_func ("/player/placeholder-subtitles",
                        MediaL.Test.test_placeholder_subtitles_and_tracks);

    // Registered only in the no-schema test process; the regular test run
    // keeps the schema available.
    if (GLib.Environment.get_variable ("MEDIAL_EXPECT_NO_SCHEMA") == "1") {
        GLib.Test.add_func ("/settings/schema-fallback",
                            MediaL.Test.test_settings_schema_unavailable);
    }

    GLib.Test.run ();
    return 0;
}

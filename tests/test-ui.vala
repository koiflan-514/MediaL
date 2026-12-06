/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * GTK widget regression tests for the QA fixes:
 *   - a media-information window refreshes in place when media changes
 *   - screenshot file names are locale-independent
 *   - responsive breakpoints use effective pixels under text scaling
 *
 * The test creates widgets without presenting a window. It exits with 77
 * when no display is available, so `meson test` stays green in headless CI.
 */

using MediaL;

namespace MediaL.TestUI {

    private bool has_label_text (Gtk.Widget root, string wanted) {
        var child = root.get_first_child ();
        while (child != null) {
            var label = child as Gtk.Label;
            if (label != null && label.get_text () == wanted) {
                return true;
            }
            if (has_label_text (child, wanted)) {
                return true;
            }
            child = child.get_next_sibling ();
        }
        return false;
    }

    private MediaInfo info (string uri, string title, int64 duration_us) {
        var value = new MediaInfo (uri);
        value.title = title;
        value.duration_us = duration_us;
        value.video_codec = "H.264";
        value.video_width = 1920;
        value.video_height = 1080;
        return value;
    }

    private void test_media_info_live_update () {
        var parent = new Gtk.Window ();
        var first = info ("file:///tmp/first.mp4", "First Title", 1000000);
        var window = new MediaInfoWindow (parent, first, null);

        assert_true (has_label_text (window, "First Title"));
        assert_true (has_label_text (window, "00:01"));

        var second = info ("file:///tmp/second.mp4", "Second Title", 65000000);
        window.set_info (second);
        assert_true (has_label_text (window, "Second Title"));
        assert_true (has_label_text (window, "01:05"));
        assert_false (has_label_text (window, "First Title"));

        window.set_info (null);
        assert_true (has_label_text (window, "No media is currently open."));

        window.destroy ();
        parent.destroy ();
    }

    private void test_screenshot_filename () {
        var time = new GLib.DateTime.utc (2026, 12, 7, 1, 2, 3);
        assert_cmpstr (UiUtils.screenshot_filename (time),
                       GLib.CompareOperator.EQ,
                       "MediaL_2026-12-07_01-02-03.png");
    }

    private void test_responsive_breakpoints () {
        // 960 px at 200% text scaling behaves like 480 effective px.
        assert_true (UiUtils.layout_level_for_width (960, 2.0)
            == LayoutLevel.COMPACT);
        assert_true (UiUtils.layout_level_for_width (960, 1.0)
            == LayoutLevel.MEDIUM);
        assert_true (UiUtils.layout_level_for_width (1280, 1.0)
            == LayoutLevel.EXPANDED);
    }
}

int main (string[] args) {
    // An empty GTK_IM_MODULE makes GTK emit a warning that the GLib test
    // framework treats as fatal in some environments.
    GLib.Environment.unset_variable ("GTK_IM_MODULE");

    if (!Gtk.init_check ()) {
        GLib.stderr.printf ("SKIP: no display available for GTK tests\n");
        return 77;
    }

    GLib.Test.init (ref args);

    GLib.Test.add_func ("/ui/media-info-live-update",
                        MediaL.TestUI.test_media_info_live_update);
    GLib.Test.add_func ("/ui/screenshot-filename",
                        MediaL.TestUI.test_screenshot_filename);
    GLib.Test.add_func ("/ui/responsive-breakpoints",
                        MediaL.TestUI.test_responsive_breakpoints);

    GLib.Test.run ();
    return 0;
}

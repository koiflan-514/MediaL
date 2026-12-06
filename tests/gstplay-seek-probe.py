#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 MediaL contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Language-independent GstPlay seek probe (Python + GI).

This deliberately contains no Vala code: it uses the same GstPlay pipeline and
the same `pipeline.seek()` call the MediaL backend uses, with a realtime
fakesink instead of gtk4paintablesink. It exists to show that the large
non-flushing seek delay measured by `tests/bench-seek.vala` is a
GStreamer/playbin3 semantic, not a Vala binding or GTK main-loop artifact.

Usage: gstplay-seek-probe.py /absolute/path/to/video.mp4

Requires PyGObject with GstPlay-1.0 introspection data.
"""
import sys
import time

import gi

gi.require_version("Gst", "1.0")
gi.require_version("GstPlay", "1.0")
from gi.repository import GLib, Gst, GstPlay  # noqa: E402

Gst.init(None)

if len(sys.argv) != 2:
    print(f"usage: {sys.argv[0]} FILE", file=sys.stderr)
    raise SystemExit(2)

uri = GLib.filename_to_uri(sys.argv[1], None)
play = GstPlay.Play.new()
pipeline = play.get_pipeline()

video_sink = Gst.ElementFactory.make("fakesink", "sink")
video_sink.set_property("sync", True)
audio_sink = Gst.ElementFactory.make("fakesink", "asink")
audio_sink.set_property("sync", True)
pipeline.set_property("video-sink", video_sink)
pipeline.set_property("audio-sink", audio_sink)

play.set_property("uri", uri)
play.play()
context = GLib.MainContext.default()


def pump(seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        context.iteration(False)
        time.sleep(0.002)


def wait_position_ns(target_ns, timeout=6.0):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        context.iteration(False)
        position = play.get_position()  # nanoseconds
        if position >= target_ns:
            return position
        time.sleep(0.002)
    return -1


def reset_to_start():
    # Always start a trial from ~5 s so the measured seek is forward.
    pipeline.seek(
        1.0,
        Gst.Format.TIME,
        Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE,
        Gst.SeekType.SET,
        5_000 * 1_000_000,
        Gst.SeekType.NONE,
        -1,
    )
    pump(2.0)


def seek_and_measure(target_ms, flags, label):
    reset_to_start()
    start_ns = play.get_position()
    t0 = time.monotonic()
    ok = pipeline.seek(
        1.0,
        Gst.Format.TIME,
        flags,
        Gst.SeekType.SET,
        target_ms * 1_000_000,
        Gst.SeekType.NONE,
        -1,
    )
    sent_ms = (time.monotonic() - t0) * 1000
    reached = wait_position_ns(target_ms * 1_000_000)
    latency_ms = (time.monotonic() - t0) * 1000 if reached >= 0 else -1
    print(
        f"TRIAL {label:8} target_ms={target_ms} start_ms={start_ns / 1e6:.0f} "
        f"ok={int(ok)} sent_us={sent_ms * 1000:.0f} "
        f"pos_reach_ms={latency_ms:.1f} reached_ms={reached / 1e6:.0f}"
    )


pump(2.5)
print(f"GstPlay+fakesink realtime probe: {sys.argv[1]}")
# Forward seeks only: position polling cannot tell a stale backward position
# from a completed one; tests/bench-seek.vala uses sink pad probes for that.
for _ in range(3):
    seek_and_measure(45000, Gst.SeekFlags.ACCURATE, "nonflush")
for _ in range(3):
    seek_and_measure(
        45000, Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE, "flush"
    )

play.stop()
print("DONE")

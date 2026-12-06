# Language evaluation benchmark data (2026-12-07)

These files are evidence for [../../LANGUAGE_EVALUATION.md](../../LANGUAGE_EVALUATION.md).
They are documentation only: none of them is read by the Meson build, installed,
or used at runtime.

Base commit: `1643f7493435bf2e8424f53926727f4f57b47732` (`main`, MediaL 0.1.0).

| File | Contents |
| --- | --- |
| `environment.txt` | Machine, toolchain and session versions |
| `build-artifacts.txt` | Build time, binary size, generated C and micro-app build data |
| `ui-runtime.tsv` | 7 runs per language micro-app: startup ms, idle RSS KB, 8 s timer CPU ms |
| `ui-micro-summary.tsv` | Aggregated medians/min/max of the above |
| `seek-paused-summary.tsv` | GstPlay accurate seek in PAUSED, 30 samples × 3 repeats, median per case |

Raw per-seek logs and the temporary benchmark sources lived in
`/tmp/opencode/lang-eval/` during the evaluation and are not committed.

Method summary:

- UI micro-apps: identical GTK4 widget tree (HeaderBar, 12 buttons, Scale,
  Label, 100 ms timer), C23 / Vala / Rust (gtk4 0.10.3). Windows are not
  presented, so the numbers cover GTK init, widget construction, idle RSS and
  main-loop timer dispatch, not compositor presentation.
- Seek floor: `GstPlay`/playbin3 with `fakesink`, mirroring
  `src/backend/gst/gst-player-controller.vala`'s
  `pipeline.seek(..., ACCURATE[|FLUSH], SET target)`. Seek is performed in
  PAUSED (flushing accurate) and the first buffer at/after the target is
  measured. GTK/compositor cost is excluded. Decoders were verified with
  `GST_DEBUG=decodebin3:5`: `vah264dec0` by default, `avdec_h264-0` with
  `GST_PLUGIN_FEATURE_RANK=vah264dec:0`.
- Cross-check: independent gate report for the same commit at
  `/tmp/opencode/medial-retest/GATE_REPORT_1643f74.md` (startup 211 ms,
  idle RSS 79.5 MB, playback RSS 208.4 MB, 10 s CPU 15.8% for 1080p60).

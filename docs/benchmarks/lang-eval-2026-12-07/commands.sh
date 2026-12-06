#!/usr/bin/env bash
# Reproduction sketch for docs/LANGUAGE_EVALUATION.md (not part of the build).
set -eu
SRC=${SRC:-/home/kokoro/.local/share/opencode/worktree/723c72/team-617c3c4275af-lang-eval}
OUT=${OUT:-/tmp/opencode/lang-eval}

# 1. Clean Vala build and tests
meson setup "$OUT/build-vala" "$SRC" --prefix=/usr/local
meson compile -C "$OUT/build-vala"
meson test -C "$OUT/build-vala" --print-errorlogs

# 2. Prove the generated C also builds as C23
meson setup "$OUT/build-c23" "$SRC" --prefix=/usr/local -Dc_args=-std=c23
meson compile -C "$OUT/build-c23"

# 3. UI micro-benchmarks (sources under apps/, runner bench-runtime.sh)
#    C23: apps/c-gtk/bench-ui-c
#    Vala: apps/vala-gtk/bench-ui-vala
#    Rust: apps/rust-gtk (cargo build --release, gtk4 0.10.3)
"$OUT/bench-runtime.sh"

# 4. GStreamer seek floor (GOP2 / GOP10, hardware / software)
BENCH_MODE=paused "$OUT/bench-seek2" \
  /tmp/opencode/medial-bench/h264-1080p-60s-gop2.mp4 30
GST_PLUGIN_FEATURE_RANK=vah264dec:0 BENCH_MODE=paused "$OUT/bench-seek2" \
  /tmp/opencode/medial-bench/h264-1080p-60s-gop2.mp4 30

# 5. Rust GstPlay prototype (temporary, /tmp only)
cd "$OUT/proto/rust-gst" && cargo build --release && \
  ./target/release/prototype-rust-gst

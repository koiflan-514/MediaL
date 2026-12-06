#!/bin/sh
# SPDX-FileCopyrightText: 2026 MediaL contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Headless decoder matrix for MediaL.
#
# Decodes the generated QA samples through decodebin3 to fakesink and asserts
# which video decoder decodebin3 actually instantiated:
#   - default: VA-API hardware decoder when available
#   - rank demotion (GST_PLUGIN_FEATURE_RANK): software decoder
#   - invalid VA driver (LIBVA_DRIVER_NAME=bogus): software fallback
#
# Samples are not committed. Generate them under
# /tmp/opencode/medial-qa/media (see docs/TESTING.md) or point
# MEDIAL_QA_MEDIA_DIR at another directory. Without samples the test skips
# with exit code 77 (Meson "SKIP"), it never fakes a pass.

set -u

MEDIA_DIR=${MEDIAL_QA_MEDIA_DIR:-/tmp/opencode/medial-qa/media}
LOG_DIR=${MEDIAL_QA_LOG_DIR:-/tmp/opencode/medial-qa/decoder-matrix}
mkdir -p "$LOG_DIR" || exit 1

if ! command -v gst-launch-1.0 >/dev/null 2>&1; then
    echo "SKIP: gst-launch-1.0 not found"
    exit 77
fi

for file in h264-1080p.mp4 h264-high10-1080p.mp4 hevc10-1080p.mp4 \
            vp9-1080p.webm av1-1080p.mp4; do
    if [ ! -f "$MEDIA_DIR/$file" ]; then
        echo "SKIP: sample missing: $MEDIA_DIR/$file"
        exit 77
    fi
done

pass=0
fail=0
skip=0

has_element() {
    gst-inspect-1.0 "$1" >/dev/null 2>&1
}

# extract_video_decoder LOG -> prints video decoder element instance name
# (e.g. vah264dec0). Audio decoders such as avdec_aac0 are deliberately
# excluded: decodebin3 logs both, and the matrix only asserts video selection.
extract_video_decoder() {
    grep -oE 'created decoder <[^>]+>' "$1" 2>/dev/null \
        | sed -e 's/^created decoder <//' -e 's/>$//' \
        | grep -E '^(va[a-z0-9]+dec|avdec_h26[45]|avdec_vp[89]|avdec_av1|vp9dec|av1dec|dav1d|libde265|openh264|nv[a-z0-9]+dec|v4l2[a-z0-9]+dec)' \
        | head -1
}

# check_case NAME FILE EXPECT_MODE EXPECT_NAME [RANK] [VA_DRIVER]
# EXPECT_MODE is "exact" (decoder name must contain EXPECT_NAME) or
# "software" (must not be a VA-API decoder and must contain EXPECT_NAME).
check_case() {
    name=$1
    file=$2
    mode=$3
    expected=$4
    rank=${5:-}
    va_driver=${6:-}

    log="$LOG_DIR/$name.log"
    if [ -n "$rank" ] && [ -n "$va_driver" ]; then
        GST_DEBUG=decodebin3:5 GST_PLUGIN_FEATURE_RANK="$rank" \
            LIBVA_DRIVER_NAME="$va_driver" \
            timeout 90 gst-launch-1.0 -q filesrc location="$MEDIA_DIR/$file" \
            ! decodebin3 ! fakesink sync=false >"$log" 2>&1
    elif [ -n "$rank" ]; then
        GST_DEBUG=decodebin3:5 GST_PLUGIN_FEATURE_RANK="$rank" \
            timeout 90 gst-launch-1.0 -q filesrc location="$MEDIA_DIR/$file" \
            ! decodebin3 ! fakesink sync=false >"$log" 2>&1
    elif [ -n "$va_driver" ]; then
        GST_DEBUG=decodebin3:5 LIBVA_DRIVER_NAME="$va_driver" \
            timeout 90 gst-launch-1.0 -q filesrc location="$MEDIA_DIR/$file" \
            ! decodebin3 ! fakesink sync=false >"$log" 2>&1
    else
        GST_DEBUG=decodebin3:5 \
            timeout 90 gst-launch-1.0 -q filesrc location="$MEDIA_DIR/$file" \
            ! decodebin3 ! fakesink sync=false >"$log" 2>&1
    fi
    rc=$?
    decoder=$(extract_video_decoder "$log")
    echo "CASE $name rc=$rc decoder=${decoder:-none} log=$log"

    if [ "$rc" -ne 0 ]; then
        echo "FAIL $name: gst-launch exited $rc"
        fail=$((fail + 1))
        return
    fi
    if [ -z "$decoder" ]; then
        echo "FAIL $name: no video decoder was created"
        fail=$((fail + 1))
        return
    fi
    case "$mode" in
        exact)
            case "$decoder" in
                *"$expected"*)
                    echo "PASS $name: expected $expected"
                    pass=$((pass + 1))
                    ;;
                *)
                    echo "FAIL $name: expected $expected, got $decoder"
                    fail=$((fail + 1))
                    ;;
            esac
            ;;
        software)
            case "$decoder" in
                va*)
                    echo "FAIL $name: hardware decoder $decoder used, expected software"
                    fail=$((fail + 1))
                    ;;
                *"$expected"*)
                    echo "PASS $name: software fallback $decoder"
                    pass=$((pass + 1))
                    ;;
                *)
                    echo "FAIL $name: expected $expected, got $decoder"
                    fail=$((fail + 1))
                    ;;
            esac
            ;;
        *)
            echo "FAIL $name: bad expectation mode $mode"
            fail=$((fail + 1))
            ;;
    esac
}

# --- H.264 8-bit -----------------------------------------------------------
if has_element vah264dec; then
    check_case h264-default h264-1080p.mp4 exact vah264dec
else
    echo "SKIP h264-default: vah264dec not installed"
    skip=$((skip + 1))
fi
check_case h264-demoted h264-1080p.mp4 software avdec_h264 vah264dec:0
check_case h264-bogus-driver h264-1080p.mp4 software avdec_h264 "" bogus

# VA-API does not expose an H.264 High 10 profile decoder on this class of
# hardware; decodebin3 must select software without first failing playback.
check_case h264-high10-default h264-high10-1080p.mp4 exact avdec_h264

# --- HEVC 10-bit -----------------------------------------------------------
if has_element vah265dec; then
    check_case hevc10-default hevc10-1080p.mp4 exact vah265dec
else
    echo "SKIP hevc10-default: vah265dec not installed"
    skip=$((skip + 1))
fi
check_case hevc10-demoted hevc10-1080p.mp4 software avdec_h265 vah265dec:0
check_case hevc10-bogus-driver hevc10-1080p.mp4 software avdec_h265 "" bogus

# --- VP9 -------------------------------------------------------------------
if has_element vavp9dec; then
    check_case vp9-default vp9-1080p.webm exact vavp9dec
else
    echo "SKIP vp9-default: vavp9dec not installed"
    skip=$((skip + 1))
fi
check_case vp9-demoted vp9-1080p.webm software vp9dec vavp9dec:0
check_case vp9-bogus-driver vp9-1080p.webm software vp9dec "" bogus

# --- AV1 -------------------------------------------------------------------
if has_element vaav1dec; then
    check_case av1-default av1-1080p.mp4 exact vaav1dec
else
    echo "SKIP av1-default: vaav1dec not installed"
    skip=$((skip + 1))
fi
check_case av1-demoted av1-1080p.mp4 software av1dec vaav1dec:0
check_case av1-bogus-driver av1-1080p.mp4 software av1dec "" bogus

echo "SUMMARY pass=$pass fail=$fail skip=$skip"
if [ "$fail" -ne 0 ]; then
    exit 1
fi
if [ "$pass" -eq 0 ]; then
    echo "SKIP: no decoder case could run"
    exit 77
fi
exit 0

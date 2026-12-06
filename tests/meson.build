# SPDX-FileCopyrightText: 2026 MediaL contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Pure-logic unit tests. They intentionally link only the GTK-free and
# GStreamer-free modules so the suite runs in headless/CI environments.

unit_test_sources = files(
  'src/core/player-state.vala',
  'src/core/media-info.vala',
  'src/core/track-info.vala',
  'src/core/player-error.vala',
  'src/core/hardware-decoding.vala',
  'src/core/player-controller.vala',
  'src/core/placeholder-player-controller.vala',
  'src/library/playlist-model.vala',
  'src/library/recents.vala',
  'src/settings/settings.vala',
  'src/settings/position-store.vala',
)

unit_test_deps = [
  dependency('glib-2.0', version: '>= 2.76'),
  dependency('gio-2.0', version: '>= 2.76'),
]

unit_tests = executable(
  'medial-unit-tests',
  'test-unit.vala',
  unit_test_sources,
  dependencies: unit_test_deps,
  install: false,
)

# The schema is produced in the build tree by data/gnome.compile_schemas.
# `meson compile` runs before `meson test`, so gschemas.compiled is present.
qa_schema_dir = meson.project_build_root() / 'data'
qa_env = [
  'GSETTINGS_SCHEMA_DIR=' + qa_schema_dir,
  'GSETTINGS_BACKEND=memory',
  'G_DEBUG=fatal-criticals',
  'MEDIAL_EXPECT_NO_SCHEMA=0',
]

# MEDIAL_EXPECT_NO_SCHEMA is 0 here, so the fallback test is not registered
# and every other test function runs in this process.
test(
  'unit',
  unit_tests,
  env: qa_env,
  timeout: 120,
)

# Separate process with no MediaL schema, exercising the documented
# defaults/no-op degradation path (Settings.available == false).
test(
  'settings-schema-fallback',
  unit_tests,
  args: ['-p', '/settings/schema-fallback'],
  env: [
    'GSETTINGS_SCHEMA_DIR=' + meson.project_build_root() / 'tests/no-schema',
    'XDG_DATA_DIRS=' + meson.project_build_root() / 'tests/no-data',
    'GSETTINGS_BACKEND=memory',
    'G_DEBUG=fatal-criticals',
    'MEDIAL_EXPECT_NO_SCHEMA=1',
  ],
  timeout: 60,
)

# Headless decoder-selection matrix. This shells out to gst-launch-1.0 with
# fakesink and is skipped when the media samples or GStreamer tools are not
# available, so `meson test` stays green on minimal systems.
decoder_matrix = find_program('test-decoder-matrix.sh',
                                  dirs: meson.current_source_dir())
if decoder_matrix.found()
  test(
    'decoder-matrix',
    decoder_matrix,
    env: [
      'MEDIAL_QA_MEDIA_DIR=/tmp/opencode/medial-qa/media',
      'MEDIAL_QA_LOG_DIR=/tmp/opencode/medial-qa/decoder-matrix',
    ],
    timeout: 300,
    suite: 'integration',
  )
endif

# GTK widget regression tests. They create widgets without presenting a
# window and exit 77 when no display is available.
ui_test_sources = files(
  'src/core/player-state.vala',
  'src/core/media-info.vala',
  'src/core/track-info.vala',
  'src/core/player-error.vala',
  'src/core/hardware-decoding.vala',
  'src/core/player-controller.vala',
  'src/ui/ui-utils.vala',
  'src/ui/media-info-window.vala',
)

ui_tests = executable(
  'medial-ui-tests',
  'test-ui.vala',
  ui_test_sources,
  dependencies: [
    dependency('glib-2.0', version: '>= 2.76'),
    dependency('gio-2.0', version: '>= 2.76'),
    dependency('gtk4', version: '>= 4.14'),
  ],
  c_args: ['-DGETTEXT_PACKAGE="@0@"'.format(gettext_package)],
  install: false,
)

test(
  'ui-widgets',
  ui_tests,
  env: qa_env,
  timeout: 120,
  suite: 'ui',
)

# Seek/playback benchmark harness. Built (but not run) by `meson compile` so
# performance work can measure the real backend against a real sink. It needs
# a display, a media sample and gtk4paintablesink, so it is deliberately not
# registered with `meson test`.
bench_seek_sources = files(
  'src/core/player-state.vala',
  'src/core/media-info.vala',
  'src/core/track-info.vala',
  'src/core/player-error.vala',
  'src/core/hardware-decoding.vala',
  'src/core/player-controller.vala',
  'src/core/gst-sink-probe.vala',
  'src/backend/gst/gst-initializer.vala',
  'src/backend/gst/video-surface.vala',
  'src/backend/gst/hardware-decoder-policy.vala',
  'src/backend/gst/media-probe.vala',
  'src/backend/gst/gst-player-controller.vala',
)

bench_seek = executable(
  'medial-bench-seek',
  'bench-seek.vala',
  bench_seek_sources,
  dependencies: [
    dependency('glib-2.0', version: '>= 2.76'),
    dependency('gio-2.0', version: '>= 2.76'),
    dependency('gtk4', version: '>= 4.14'),
    dependency('gstreamer-1.0', version: '>= 1.26'),
    dependency('gstreamer-play-1.0', version: '>= 1.26'),
  ],
  c_args: ['-DGETTEXT_PACKAGE="@0@"'.format(gettext_package)],
  install: false,
)

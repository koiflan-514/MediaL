# Changelog

本文件记录 MediaL 的用户可见变化。格式参考 [Keep a Changelog](https://keepachangelog.com/)，版本号遵循 [Semantic Versioning](https://semver.org/)。变更条目使用英文，与提交标题和发布说明保持一致。

All notable user-visible changes to MediaL. The format follows Keep a Changelog and Semantic Versioning; entries are written in English.

## Unreleased

### Added

- `docs/GIT_WORKFLOW.md` and `CONTRIBUTING.md` documenting branch naming, Conventional Commits, scopes, review/merge rules, Semantic Versioning tags and the no-force-push policy for `main`.
- `.gitattributes` for UTF-8/LF normalization, binary asset handling and GitHub Linguist documentation/catalog markers.
- `.gitmessage` commit template and this changelog.
- `SECURITY.md` and `PRIVACY.md` covering vulnerability reporting, local data storage and cleanup.

### Changed

- `docs/CODING_STYLE.md` now lists `perf` and points to the detailed Git workflow.
- `.gitignore` now excludes local tool state, build/test artifacts, logs, screenshots, recordings and local media samples.

## 0.1.0 - 2026-12-07

First public MVP. Local audio/video playback, hardware decoding with software fallback, a responsive GTK4 interface and English/Simplified Chinese localization.

### Added

- GTK4 + Vala application with a modular `core`/`ui`/`library`/`settings`/`backend` layout and a Meson/Ninja build.
- GStreamer playback through GstPlay/playbin3 and `gtk4paintablesink`, with VA-API/NVDEC/V4L2 hardware decoding by default and software fallback.
- Playlist backed by `GListModel`, recent files, audio/subtitle track selection, media information, PNG screenshots, actionable error pages and EOS replay.
- Responsive layout with a 320 px minimum, two-row compact controls, overlay playlist drawer, and responsive settings, media-information and shortcuts dialogs.
- Mouse gestures (single/double click, middle click, context menu, wheel seek/volume), drag-to-preview seeking with a single commit on release, and keyboard shortcuts.
- GSettings wrapper with safe degradation when the schema is unavailable, and single-instance file handoff.
- Complete gettext setup with English source strings and a `zh_CN` catalog (0 untranslated, 0 fuzzy).
- Automated tests for pure logic, settings fallback, GTK widgets and a headless decoder matrix, run through `meson test` (4 suites).
- Planning, requirements, architecture, UI, build, testing, performance, i18n, ADR and research documentation.

### Changed

- Progress-bar seeks use flushing accurate seeks with 30 ms coalescing and stale-position filtering; drag preview is separated from the single release commit.
- Desktop entry, AppStream metadata and GSettings schema are translated at build time through `i18n.merge_file`.
- DESTDIR and `/usr/local` installation rules were validated for the binary, desktop entry, AppStream metadata, schema, icon and en/zh_CN catalogs.

### Fixed

- Missing `gtk4paintablesink` is reported with an actionable message instead of silently falling back or exiting.
- Playlist duration/title/resolution refresh in place after media probing; screenshot saving only applies to video and uses the Pictures directory.
- Responsive integration regressions, duplicated `text_scale` handling and live media-information updates.
- Decoder-matrix extraction no longer treats audio decoders as video results.
- SPDX headers added to desktop, AppStream, schema and icon metadata files.

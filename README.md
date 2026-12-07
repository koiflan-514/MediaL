# MediaL

**轻量、高效、流畅的 GTK4 多媒体播放器**

MediaL 是一个面向 Linux 桌面的开源多媒体播放器，使用 GTK4 与 Vala 编写，播放内核基于 GStreamer。项目目标是在保持界面简洁、与 GTK4 桌面风格一致的同时，提供低资源占用、默认硬件解码、自动回退和可诊断的播放体验。

> 当前状态：**v0.1 MVP**。基于 GstPlay/playbin3 与 `gtk4paintablesink` 的本地音视频播放已接通，默认硬件解码并支持软件回退；播放列表、音轨/字幕、错误提示和媒体信息可用；英文与简体中文界面完整。鼠标手势、无回跳的进度条与 flushing seek 已集成；干净构建、`meson test`（4 项，含解码矩阵与 UI 回归）、真机交互/seek 复测与 DESTDIR 安装检查通过，并已安装到 `/usr/local`（MediaL 0.1.0）。

[![License: GPL-3.0-or-later](https://img.shields.io/badge/License-GPL--3.0--or--later-blue.svg)](LICENSE)

---

## 项目目标

- 通过 GStreamer 使用硬件加速解码（VA-API、NVDEC、V4L2），默认自动选择，失败自动回退
- 使用 `gtk4paintablesink` 把视频嵌入 GTK4，Wayland 下优先 DMABuf 零拷贝
- 遵循标准 GTK4 样式，界面简洁、原生；MVP 不引入 libadwaita
- 完整鼠标操作：单击播放/暂停、双击全屏、右键上下文菜单、中键静音、滚轮 ±5 s、Shift ±1 s、Ctrl 音量，以及拖动预览/释放提交的进度条
- 提供简体中文（`zh_CN`）与英文界面（英文源字符串，`zh_CN` 目录已完整翻译，0 未翻译 / 0 fuzzy）
- 以 GPL-3.0-or-later 许可证开源，不复制上游播放器实现

## 文档

规划、架构、UI、构建、测试、性能、语言评估、国际化与决策记录集中在 [`docs/`](docs/README.md)：

| 文档 | 内容 |
| --- | --- |
| [docs/PROJECT_PLAN.md](docs/PROJECT_PLAN.md) | 愿景、目标、MVP 范围、非目标、成功标准 |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | 功能/非功能需求、硬解与双语验收标准 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 模块边界、数据流、线程、错误模型 |
| [docs/UI_DESIGN.md](docs/UI_DESIGN.md) | GTK4 布局、状态、快捷键、无障碍、i18n |
| [docs/UI_INTERACTION.md](docs/UI_INTERACTION.md) | 鼠标手势、进度条/seek 管线、交互实测数据 |
| [docs/UI_RESPONSIVE.md](docs/UI_RESPONSIVE.md) | 响应式断点、控制栏收纳、播放列表覆盖/侧栏、对话框与缩放验收 |
| [docs/ROADMAP.md](docs/ROADMAP.md) | M0–v1.0 里程碑与并行工作流 |
| [docs/CODING_STYLE.md](docs/CODING_STYLE.md) | Vala/GTK/GStreamer/Meson 规范 |
| [docs/BUILD.md](docs/BUILD.md) | 依赖、构建、`gtk4paintablesink` 检测、安装 |
| [docs/TESTING.md](docs/TESTING.md) | 单元、无头 fakesink、真实播放矩阵、seek/CPU/掉帧基准、安装门禁 |
| [docs/PERFORMANCE.md](docs/PERFORMANCE.md) | seek/播放性能基准方法、修改前后数据、热路径与语言评估 |
| [docs/LANGUAGE_EVALUATION.md](docs/LANGUAGE_EVALUATION.md) | Vala/C23/Rust 评估、微基准、seek 下限与迁移建议 |
| [docs/I18N.md](docs/I18N.md) | gettext 流程、`zh_CN` 术语表、locale 测试 |
| [docs/DECISIONS.md](docs/DECISIONS.md) | 架构决策记录（ADR） |

调研材料：[players](docs/research/players.md)、[gstreamer](docs/research/gstreamer.md)、[ux-packaging](docs/research/ux-packaging.md)。语言评估原始数据：[benchmarks/lang-eval-2026-12-07](docs/benchmarks/lang-eval-2026-12-07/README.md)。

安全与隐私：[SECURITY.md](SECURITY.md)（漏洞报告与支持范围）、[PRIVACY.md](PRIVACY.md)（数据收集声明与本地数据清理）。

贡献与仓库约定：[CONTRIBUTING.md](CONTRIBUTING.md)（贡献流程）、[docs/GIT_WORKFLOW.md](docs/GIT_WORKFLOW.md)（分支、提交、评审、标签与发布）、[CHANGELOG.md](CHANGELOG.md)（版本变化）。

## 技术栈

| 组件 | 用途 |
| --- | --- |
| GTK4（≥ 4.14） | 图形界面 |
| Vala（实测 0.56.19） | 应用开发语言 |
| GStreamer 1.x（≥ 1.26） | 播放、解码与渲染管线 |
| GstPlay / playbin3 | 播放控制、轨道、字幕、错误与缓冲 |
| `gtk4paintablesink` | 把视频作为 `GdkPaintable` 嵌入 `Gtk.Picture`（运行时插件） |
| Meson / Ninja | 构建系统 |
| gettext | 国际化与本地化 |

## 目录结构

```text
.
├── data/         # 桌面文件、AppStream 元数据、GSettings schema、图标
├── docs/         # 规划、架构、UI、构建、测试、性能、i18n、ADR
│   ├── benchmarks/ # 语言评估原始数据（只读证据）
│   ├── images/     # 响应式布局截图
│   └── research/   # 上游播放器与 GStreamer/GTK4 调研
├── po/           # gettext 翻译
├── src/
│   ├── core/     # 接口/枚举/值对象/错误/硬解偏好/sink 探测（不依赖 GTK）
│   ├── ui/       # MainWindow、PlayerView、Controls、PlaylistPanel、设置/信息/快捷键窗口
│   ├── backend/gst/ # GstPlay/playbin3、sink、硬解策略、媒体探测
│   ├── library/  # PlaylistModel（GListModel）、Recents
│   ├── settings/ # GSettings 封装与续播位置存储
│   ├── main.vala
│   └── application.vala
└── tests/        # 单元、UI、解码矩阵与 seek 基准（素材不进入仓库）
```

模块与接口契约见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。`core` 只暴露 MediaL 自有类型；GTK 仅在 `ui`/`application`，GStreamer 管线位于 `src/backend/gst/`。

## 构建

依赖：GTK4（≥ 4.14）、GStreamer（≥ 1.26，含 `gstreamer-play-1.0`）、Vala、Meson、Ninja、GCC、gettext。

```sh
rm -rf build
meson setup build --prefix=/usr/local
meson compile -C build
```

运行（构建目录；schema 未安装时指定 `GSETTINGS_SCHEMA_DIR` 以测试真实设置）：

```sh
GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
```

视频播放还需要系统运行时插件 `gtk4paintablesink`（Arch/CachyOS 包名 `gst-plugin-gtk4`）；缺少时应用会提示安装，而不会另开窗口或静默退出。详见 [docs/BUILD.md](docs/BUILD.md)。

安装规则先用 `DESTDIR=/tmp/opencode/medial-stage meson install -C build` 验证完整文件树（二进制、desktop、metainfo、GSettings、图标与 en/zh_CN 翻译），门禁通过后已用 `sudo meson install -C build` 安装到 `/usr/local`；卸载使用 `sudo ninja -C build uninstall`。

## 当前状态

- [x] Git 项目骨架、GPL-3.0-or-later、desktop/metainfo/schema/图标
- [x] 三份调研文档与完整规划/规范文档
- [x] `core`/`ui`/`library`/`settings`/`backend` 模块化组织与 Meson 构建
- [x] `GstPlayerController`：GstPlay/playbin3、`gtk4paintablesink`、默认硬件解码与软件回退
- [x] 播放控制、播放列表、音轨/字幕、媒体信息、截图、错误页与诊断
- [x] 进度条 seek 改为 flushing accurate + 30 ms 合并 + 过期位置过滤；1080p 长 GOP 到帧中位约 1.5 ms，4K 长 GOP 约 217–316 ms（典型 217–250 ms，见 [docs/PERFORMANCE.md](docs/PERFORMANCE.md)）
- [x] `PlaylistModel`（`GListModel`）、`Recents`、`Settings`、单实例文件转交
- [x] 响应式两行 Compact 控制栏、播放列表覆盖抽屉、设置/媒体信息/快捷键窗口适配；320/480/720/960 与 125%/200% 文本缩放实测
- [x] gettext 初始化、英文源字符串、`POTFILES.in` 覆盖全部含 `_()` 的源文件
- [x] 完整 `zh_CN` 翻译（0 未翻译 / 0 fuzzy），en 源字符串逐条校验
- [x] 鼠标手势（单击/双击/右键菜单/中键/滚轮）与拖动预览、释放单次提交、无向后回跳的进度条
- [x] flushing + accurate seek、交互 seek 合并与陈旧位置过滤；1080p/4K seek 与 12 次 seek 风暴基准
- [x] 真机复测：播放/全屏/播放列表/字幕/音轨/EOS、320–1280 与 100/125/200% 响应式、安装后启动
- [x] desktop/metainfo 构建时通过 `i18n.merge_file` 合并翻译；GSettings 使用 `gettext-domain`
- [x] 干净构建、`meson test` 4/4（unit、settings、ui-widgets、decoder-matrix）、DESTDIR 与 `/usr/local` 安装校验、中英文启动冒烟通过
- [ ] v0.2：更多格式/字幕样式/持久化轨道选择等后续增强

## 已知限制

- v0.1 仅在 Intel UHD Graphics（VA-API）＋ Wayland（niri）上实测；NVIDIA NVDEC、AMD、V4L2/ARM 与 X11 路径未在本机验证，硬解是否生效取决于系统驱动与 GStreamer 插件。
- 真实播放覆盖 1080p H.264、1080p HEVC 10-bit 与 4K HEVC；VP9/AV1 由解码矩阵覆盖。ASS/PGS 特效字幕与 HDR 未专门验证，最终效果由系统 GStreamer 插件决定。
- 切换内嵌字幕轨道后，当前已显示的字幕缓冲要到下一条字幕事件（或手动 seek）才刷新；轨道选择本身立即生效，这是既有 GStreamer/GstPlay 行为，尚未在 UI 层强制重绘。
- 截图把当前视频帧保存为 PNG 到用户图片目录（Pictures）；纯音频媒体不提供截图。
- 进度条使用 accurate seek：关键帧目标约 1–5 ms 出帧，但 4K 长 GOP 的 GOP 中间目标仍需约 217–316 ms（典型 217–250 ms，从上一关键帧解码）；1080p GOP 中间目标约 122–232 ms。拖动中的 keyframe 预览尚未实现，属于 UI 交互层后续项。
- 自动化测试位于 `tests/**`（纯逻辑单元测试、GTK 组件回归、无 schema 降级、无头解码矩阵），`meson test` 全部通过；显示不可用时 GTK 测试以 77 跳过。

## 许可证

MediaL 以 **GNU General Public License v3.0 or later**（GPL-3.0-or-later）发布。完整许可证文本见 [LICENSE](LICENSE)。所有源文件使用 SPDX 头；不复制上游播放器实现代码。

### 第三方依赖与致谢

MediaL 通过系统提供 GTK4、GStreamer（含 GstPlay/playbin3）、`gst-plugin-gtk4`、gettext、Meson/Ninja 与 C 工具链；不捆绑编解码器、不引入 libmpv/libVLC。`gst-plugin-gtk4` 使用 MPL-2.0，与 GPL-3.0-or-later 兼容；其余依赖按各自发行许可证分发。

[`docs/research/`](docs/research/) 中列出的 Clapper、Showtime、Totem、Celluloid、Haruna、Amberol、Parole、mpv、VLC 等仅用于架构、交互和许可证比较，未复制其实现代码。上游 GStreamer/GTK4 公开文档用于 API 与行为验证；具体来源见调研文档。

---

# MediaL (English)

**A lightweight, efficient and smooth GTK4 multimedia player**

MediaL is an open-source multimedia player for the Linux desktop, written in GTK4 and Vala with a GStreamer playback core. It aims to stay simple and native to GTK4 desktops while offering low resource usage, automatic hardware decoding, graceful fallback and diagnosable failures.

> Status: **v0.1 MVP**. Local audio/video playback through GstPlay/playbin3 and `gtk4paintablesink` is wired up, with hardware-accelerated decoding by default and software fallback. The playlist, audio/subtitle tracks, error reporting and media information are usable, and the English and Simplified Chinese interfaces are complete. Mouse gestures, snap-back-free seeking and flushing seeks are integrated; clean build, `meson test` (4 tests including the decoder matrix and UI regression), real-device interaction/seek retest and DESTDIR install checks pass, and MediaL 0.1.0 is installed in `/usr/local`.

## Goals

- Hardware-accelerated decoding through GStreamer (VA-API, NVDEC, V4L2), automatic by default with fallback
- Embed video in GTK4 with `gtk4paintablesink`; prefer DMABuf zero-copy on Wayland
- Standard GTK4 styling, clean and native; no libadwaita in MVP
- Simplified Chinese (`zh_CN`) and English UI (English source strings; the `zh_CN` catalog is complete with 0 untranslated / 0 fuzzy entries)
- GPL-3.0-or-later; no copied upstream player implementations

## Documentation

Start at [`docs/README.md`](docs/README.md). The set covers the product plan, numbered requirements, architecture and thread model, UI design, mouse/seek interaction, responsive layout, roadmap, coding style, build/packaging, testing, performance benchmarks, language evaluation, i18n and ADRs. Read-only evidence lives in `docs/research/` and `docs/benchmarks/`.

Security and privacy: [SECURITY.md](SECURITY.md) (vulnerability reporting and supported versions), [PRIVACY.md](PRIVACY.md) (data collection and local data cleanup).

Contributing and repository conventions: [CONTRIBUTING.md](CONTRIBUTING.md), [docs/GIT_WORKFLOW.md](docs/GIT_WORKFLOW.md) (branches, commits, review, tags and releases), [CHANGELOG.md](CHANGELOG.md).

## Stack

GTK4 ≥ 4.14, Vala, GStreamer ≥ 1.26, GstPlay/playbin3, `gtk4paintablesink` (runtime plugin), Meson/Ninja, gettext.

## Build

```sh
rm -rf build
meson setup build --prefix=/usr/local
meson compile -C build
GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
```

`gtk4paintablesink` is required at runtime for video output (Arch/CachyOS: `gst-plugin-gtk4`). The application reports a missing plugin instead of falling back to `autovideosink` or exiting silently. See [docs/BUILD.md](docs/BUILD.md).

MediaL 0.1.0 is installed in `/usr/local` from the integrated `main`. The install rules were first verified with `DESTDIR=/tmp/opencode/medial-stage meson install -C build` (binary, desktop entry, AppStream metadata, GSettings schema, icon and en/zh_CN catalogs), then installed with `sudo meson install -C build`. Uninstall with `sudo ninja -C build uninstall`.

## Status

The repository contains the research and planning documents, a `core`/`ui`/`library`/`settings`/`backend` implementation, real local playback through GstPlay/playbin3 with `gtk4paintablesink`, hardware decoding with software fallback, playlist and track/subtitle controls, media information, diagnostics and PNG screenshots, a responsive two-row compact control bar with an overlay playlist drawer, responsive dialogs, a `GListModel` playlist, recents, a GSettings wrapper, complete gettext catalogs, and clean-build/DESTDIR/i18n validation. Progress-bar seeks now use flushing accurate seeks with 30 ms coalescing and stale-position filtering: median seek-to-frame is about 1.5 ms on 1080p long-GOP media and 217–250 ms typical (up to about 316 ms worst) on 4K long-GOP media (see [docs/PERFORMANCE.md](docs/PERFORMANCE.md)).

## Known limitations

- v0.1 was verified only on Intel UHD Graphics (VA-API) with Wayland (niri); NVIDIA NVDEC, AMD, V4L2/ARM and X11 paths were not verified on this machine, and hardware decoding depends on the system drivers and GStreamer plugins.
- Real playback verification covers 1080p H.264, 1080p HEVC 10-bit and 4K HEVC; VP9/AV1 are exercised by the decoder matrix. ASS/PGS styled subtitles and HDR were not specifically validated; the result depends on the system GStreamer plugins.
- After switching embedded subtitle tracks, the currently displayed subtitle buffer only refreshes on the next subtitle event (or a manual seek); the track selection itself takes effect immediately. This is existing GStreamer/GstPlay behavior and is not forced to repaint by the UI.
- Screenshots save the current video frame as a PNG in the user's Pictures directory; audio-only media has no screenshot.
- Progress-bar seeks are accurate: keyframe targets reach the screen in about 1–5 ms, but a 4K long-GOP mid-GOP target still needs about 217–316 ms (typically 217–250 ms) to decode from the previous keyframe; 1080p mid-GOP targets take about 122–232 ms. A keyframe preview while dragging is not implemented yet and belongs to a follow-up UI change.
- Automated tests live under `tests/**` (pure-logic unit tests, GTK widget regressions, no-schema fallback and a headless decoder matrix) and pass via `meson test`; GTK tests skip with 77 when no display is available.

## License

MediaL is released under the **GNU General Public License v3.0 or later** (GPL-3.0-or-later). See [LICENSE](LICENSE). Source files carry SPDX headers, and no upstream player implementation code is copied.

### Third-party dependencies and acknowledgements

MediaL uses system-provided GTK4, GStreamer (including GstPlay/playbin3), `gst-plugin-gtk4`, gettext, Meson/Ninja and a C toolchain; it bundles no codecs and does not link libmpv/libVLC. `gst-plugin-gtk4` is MPL-2.0 and compatible with GPL-3.0-or-later; other dependencies are distributed under their respective licenses.

The players compared in [`docs/research/`](docs/research/) (Clapper, Showtime, Totem, Celluloid, Haruna, Amberol, Parole, mpv, VLC and auxiliary references) were used only for architecture, interaction and license comparison; no implementation code was copied. Public GStreamer/GTK4 documentation informed API and behavior validation; sources are listed in the research documents.

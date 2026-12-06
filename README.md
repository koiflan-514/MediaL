# MediaL

**轻量、高效、流畅的 GTK4 多媒体播放器**

MediaL 是一个面向 Linux 桌面的开源多媒体播放器，使用 GTK4 与 Vala 编写，播放内核基于 GStreamer。项目目标是在保持界面简洁、与 GTK4 桌面风格一致的同时，提供低资源占用、默认硬件解码、自动回退和可诊断的播放体验。

> 当前状态：**规划/规范完成 + 可构建模块骨架**。主窗口可启动，播放状态的接口、模型和 UI 占位已就位；真实解码/视频嵌入/字幕/音轨尚未实现（M1 开始）。

[![License: GPL-3.0-or-later](https://img.shields.io/badge/License-GPL--3.0--or--later-blue.svg)](LICENSE)

---

## 项目目标

- 通过 GStreamer 使用硬件加速解码（VA-API、NVDEC、V4L2），默认自动选择，失败自动回退
- 使用 `gtk4paintablesink` 把视频嵌入 GTK4，Wayland 下优先 DMABuf 零拷贝
- 遵循标准 GTK4 样式，界面简洁、原生；MVP 不引入 libadwaita
- 提供简体中文（`zh_CN`）与英文界面（英文源字符串；当前骨架 UI 已提供中文翻译，M1 新字符串持续补全）
- 以 GPL-3.0-or-later 许可证开源，不复制上游播放器实现

## 文档

规划、架构、UI、构建、测试、国际化与决策记录集中在 [`docs/`](docs/README.md)：

| 文档 | 内容 |
| --- | --- |
| [docs/PROJECT_PLAN.md](docs/PROJECT_PLAN.md) | 愿景、目标、MVP 范围、非目标、成功标准 |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | 功能/非功能需求、硬解与双语验收标准 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 模块边界、数据流、线程、错误模型 |
| [docs/UI_DESIGN.md](docs/UI_DESIGN.md) | GTK4 布局、状态、快捷键、无障碍、i18n |
| [docs/ROADMAP.md](docs/ROADMAP.md) | M0–v1.0 里程碑与并行工作流 |
| [docs/CODING_STYLE.md](docs/CODING_STYLE.md) | Vala/GTK/GStreamer/Meson 规范 |
| [docs/BUILD.md](docs/BUILD.md) | 依赖、构建、`gtk4paintablesink` 检测、安装 |
| [docs/TESTING.md](docs/TESTING.md) | 单元、无头 fakesink、真实播放矩阵、安装门禁 |
| [docs/I18N.md](docs/I18N.md) | gettext 流程、`zh_CN` 术语表、locale 测试 |
| [docs/DECISIONS.md](docs/DECISIONS.md) | 架构决策记录（ADR） |

调研材料：[players](docs/research/players.md)、[gstreamer](docs/research/gstreamer.md)、[ux-packaging](docs/research/ux-packaging.md)。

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
├── docs/         # 规划、架构、UI、构建、测试、i18n、ADR
│   └── research/ # 上游播放器与 GStreamer/GTK4 调研
├── po/           # gettext 翻译
└── src/
    ├── core/     # 接口/枚举/值对象/错误/硬解偏好/sink 探测（不依赖 GTK）
    ├── ui/       # MainWindow、PlayerView、Controls、PlaylistPanel
    ├── library/  # PlaylistModel（GListModel）、Recents
    ├── settings/ # GSettings 封装（schema 缺失时安全降级）
    ├── main.vala
    └── application.vala
```

模块与接口契约见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。当前 `core` 只暴露 MediaL 自有类型；GTK 仅在 `ui`/`application`，真实 GStreamer 管线将在 M1 放入 `src/backend/gst/`。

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

本阶段**不安装到系统**。安装/卸载、DESTDIR 检查和真机验收属于后续发布门禁。

## 当前状态

- [x] Git 项目骨架、GPL-3.0-or-later、desktop/metainfo/schema/图标
- [x] 三份调研文档与完整规划/规范文档
- [x] `core`/`ui`/`library`/`settings` 模块化骨架与 Meson 组织
- [x] `PlayerController`、`PlayerState`、`MediaInfo`、`PlayerErrorInfo`、硬解偏好、sink 探测
- [x] `MainWindow`/`PlayerView`/`Controls`/`PlaylistPanel` 占位
- [x] `PlaylistModel`（`GListModel`）、`Recents`、`Settings`
- [x] gettext 初始化、英文源字符串、`POTFILES.in` 覆盖
- [x] 当前骨架 UI/数据字符串的 `zh_CN` 翻译（`msgfmt --check` 通过）
- [x] 干净构建通过；Wayland 会话启动并显示主窗口（冒烟）
- [ ] M1：GstPlay + `gtk4paintablesink` 真实播放
- [ ] M1 新增字符串的完整 `zh_CN` 翻译与双语验收
- [ ] 单元/无头/真实播放矩阵、安装门禁

## 许可证

MediaL 以 **GNU General Public License v3.0 or later**（GPL-3.0-or-later）发布。完整许可证文本见 [LICENSE](LICENSE)。所有源文件使用 SPDX 头；不复制上游播放器实现代码。

---

# MediaL (English)

**A lightweight, efficient and smooth GTK4 multimedia player**

MediaL is an open-source multimedia player for the Linux desktop, written in GTK4 and Vala with a GStreamer playback core. It aims to stay simple and native to GTK4 desktops while offering low resource usage, automatic hardware decoding, graceful fallback and diagnosable failures.

> Status: **planning/specification complete + buildable modular skeleton**. The main window starts and the playback contracts, models and UI placeholders are in place; real decoding, video embedding, subtitles and track switching are not implemented yet (M1).

## Goals

- Hardware-accelerated decoding through GStreamer (VA-API, NVDEC, V4L2), automatic by default with fallback
- Embed video in GTK4 with `gtk4paintablesink`; prefer DMABuf zero-copy on Wayland
- Standard GTK4 styling, clean and native; no libadwaita in MVP
- Simplified Chinese (`zh_CN`) and English UI (English source strings; skeleton strings are translated, M1 strings follow)
- GPL-3.0-or-later; no copied upstream player implementations

## Documentation

Start at [`docs/README.md`](docs/README.md). The set covers the product plan, numbered requirements, architecture and thread model, UI specification, roadmap, coding style, build/packaging, testing, i18n and ADRs.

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

Installation is intentionally out of scope for this phase; it belongs to the v1.0 release gate.

## Status

The repository contains the research and planning documents, a buildable `core`/`ui`/`library`/`settings` skeleton, `PlayerController`/`PlayerState`/`MediaInfo`/`PlayerErrorInfo`, hardware-decoding preference and sink probing, UI placeholders, a `GListModel` playlist, recents, a GSettings wrapper, gettext plumbing and a clean-build/startup smoke test. Real playback and the complete Chinese catalog are next.

## License

MediaL is released under the **GNU General Public License v3.0 or later** (GPL-3.0-or-later). See [LICENSE](LICENSE).

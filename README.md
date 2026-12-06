# MediaL

**轻量、高效、流畅的 GTK4 多媒体播放器**

MediaL 是一个面向 Linux 桌面的开源多媒体播放器，使用 GTK4 与 Vala 编写。项目目标是在保持界面简洁、与 GNOME 桌面风格一致的同时，提供低资源占用和流畅的播放体验。

> 当前状态：**项目骨架**。仓库中只有可构建、可运行的最小 GTK4 应用，播放功能尚未实现。

## 项目目标

- 通过 GStreamer 使用硬件加速解码（VA-API、NVDEC 等），在可用时自动启用
- 遵循标准 GTK4 样式，界面简洁、原生
- 提供简体中文（`zh_CN`）与英文界面
- 以 GPL-3.0-or-later 许可证开源

## 计划技术栈

| 组件 | 用途 |
| --- | --- |
| GTK4 | 图形界面 |
| Vala | 应用开发语言 |
| GStreamer 1.x | 播放、解码与渲染管线 |
| Meson / Ninja | 构建系统 |
| gettext | 国际化与本地化 |

GStreamer 目前尚未纳入构建依赖，将在播放功能开发阶段加入。

## 当前状态

- 最小可运行的 `Gtk.Application`（应用 ID：`io.github.medial.MediaL`）
- 带 `Gtk.HeaderBar` 的主窗口与居中占位内容
- 桌面文件、AppStream 元数据、GSettings schema 与应用图标
- 预留 `po/` 翻译目录（`en`、`zh_CN`）

## 构建与运行

依赖：GTK4（>= 4.10）、Vala、Meson、Ninja、GCC、gettext。

```sh
meson setup build --prefix=/usr/local
meson compile -C build
./build/src/medial
```

可选：安装到系统（需要相应权限）。

```sh
sudo meson install -C build
```

## 目录结构

```text
.
├── data/     # 桌面文件、AppStream 元数据、GSettings schema、图标
├── docs/     # 设计与规划文档
├── po/       # gettext 翻译
└── src/      # Vala 源码
```

## 许可证

MediaL 以 **GNU General Public License v3.0 or later**（GPL-3.0-or-later）发布。完整许可证文本见 [LICENSE](LICENSE)。

---

# MediaL (English)

**A lightweight, efficient and smooth GTK4 multimedia player**

MediaL is an open-source multimedia player for the Linux desktop, written in GTK4 and Vala. It aims to stay simple and native to the GNOME desktop while offering low resource usage and smooth playback.

> Status: **project skeleton**. The repository currently contains only a minimal, buildable GTK4 application. Playback is not implemented yet.

## Goals

- Hardware-accelerated decoding through GStreamer (VA-API, NVDEC, ...) when available
- Standard GTK4 styling with a clean, native interface
- Simplified Chinese (`zh_CN`) and English user interface
- Released under GPL-3.0-or-later

## Planned stack

| Component | Purpose |
| --- | --- |
| GTK4 | User interface |
| Vala | Application language |
| GStreamer 1.x | Playback, decoding and rendering pipeline |
| Meson / Ninja | Build system |
| gettext | Internationalization |

GStreamer is intentionally not a build dependency yet; it will be added with the playback implementation.

## Current status

- Minimal `Gtk.Application` (application ID `io.github.medial.MediaL`)
- Main window with a `Gtk.HeaderBar` and centered placeholder content
- Desktop entry, AppStream metadata, GSettings schema and application icon
- Translation directory prepared for `en` and `zh_CN`

## Build and run

Dependencies: GTK4 (>= 4.10), Vala, Meson, Ninja, GCC, gettext.

```sh
meson setup build --prefix=/usr/local
meson compile -C build
./build/src/medial
```

Optional system installation (requires appropriate privileges):

```sh
sudo meson install -C build
```

## License

MediaL is released under the **GNU General Public License v3.0 or later** (GPL-3.0-or-later). See [LICENSE](LICENSE) for the full text.

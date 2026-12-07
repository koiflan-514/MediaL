# 开源 Linux 播放器调研：架构、硬解、UI 与许可

> 状态：调研完成，供 MediaL 规划与规范文档使用
> 日期：2026-12-06
> 调研范围：Clapper、Showtime、GNOME Videos (Totem)、Celluloid、Haruna、Amberol、Parole、mpv、VLC，以及 Dragon Player、`gst-play-1.0` 等辅助参考
> 约束：只做调研；未安装任何软件包；未复制任何上游代码；结论基于官方文档、上游源码快照与本机只读检查
> 时效性：安装/构建状态以 2026-12-06 调研时为准；当前实现与依赖见根 README 和 [BUILD.md](../BUILD.md)。

---

## 0. 结论摘要（给规划者的 TL;DR）

1. **MediaL 的 MVP 后端应选 GStreamer + `GstPlay`（`gstreamer-play-1.0`），而不是 libmpv 或 libVLC。**
   `GstPlay` 已覆盖播放/暂停、seek、倍速、音量/静音、音轨/字幕轨切换、外挂字幕、截图（`get_video_snapshot`）、错误与 EOS 信号，并可通过 `gtk4paintablesink` 把视频以 `GdkPaintable` 交给 `Gtk.Picture`。Showtime、Amberol 已采用这一组合；本机也确认存在 `gstreamer-play-1.0.vapi`，Vala 可直接绑定。
2. **视频显示的关键运行时依赖是 `gtk4paintablesink`（`gst-plugin-gtk4`）。**
   它支持 GTK 4.14+ 的 DMABuf 导入，在 Wayland 上可实现接近零拷贝；本机当前**未安装**该插件，但 Arch/CachyOS 仓库提供 `gst-plugin-gtk4`。MediaL 必须做“运行时探测 + 明确错误提示”，不能像 Showtime 那样直接 `sys.exit(1)`。
3. **硬件解码不要硬编码 `vaapi`。**
   Clapper 的经验是：让 `playbin3` 按插件 rank 自动选择；优先 `gst-plugins-bad` 的 `va` 插件（`vah264dec` 等），而不是旧的 `gstreamer-vaapi`；NVDEC、V4L2 同理。MediaL 应默认“自动”，提供“软件解码 / VA-API / NVDEC / V4L2”覆盖项，并在失败时**只回退一次**到软件解码。
4. **架构上最值得借鉴的是 Clapper 的“核心库 / GTK 集成库 / 应用”三层拆分，以及 Amberol 的“播放线程 → 主循环消息传递”。**
   MediaL 应保持 `core` 不依赖 GTK；播放状态通过信号/消息编组回主上下文；播放列表用 `GListModel`，直接绑定 `Gtk.ListView`。
5. **UI 上不必追随 GNOME 应用的 libadwaita 依赖。**
   Clapper、Showtime、Celluloid、Amberol 都使用 libadwaita；Parole 与 Totem 使用更传统的 GTK。MediaL 的需求写明“标准 GTK4 样式”，MVP 建议纯 GTK4（HeaderBar + Overlay + Revealer + Picture），把 libadwaita 留作后续可选决策。
6. **许可证总体安全，但“不复制代码”应成为硬规则。**
   上述项目均为 GPL-2.0+/GPL-3.0+/LGPL-2.1+，与 MediaL 的 GPL-3.0-or-later 可共存；但逐文件许可、GPL-2.0-only 片段、VLC 的部分 GPL-only 模块、以及 mpv 的 GPL/LGPL 构建差异都要求谨慎。参考架构与交互，不抄实现。
7. **最大规划风险不是功能，而是运行环境：** 缺失 `gtk4paintablesink`、缺失解码插件、VA-API/NVDEC 驱动差异、X11 无 EGL 导致零拷贝失效、以及 GstPlay 对高级管线控制有限。规划文档必须把“回退与可诊断性”写成验收项。

---

## 1. 调研方法与边界

- 阅读各项目官方 README、应用元数据、构建文件、部分核心源码（浅克隆到 `/tmp/opencode/research`，仅用于阅读，不进入 MediaL 仓库）。
- 阅读 GStreamer 官方教程、`gtk4paintablesink` 的 Centricular 技术说明、mpv 手册、VLC 维基与 libVLC 文档。
- 本机只读检查（未安装、未修改系统）：
  - GTK `4.24.2`、GStreamer `1.28.9`、Vala `0.56.19`
  - `pkg-config` 可找到 `gstreamer-play-1.0`、`gtk4`
  - `/usr/share/vala-0.56/vapi/gstreamer-play-1.0.vapi` 存在，含 `Gst.Play.Play`、`Gst.Play.VideoOverlayVideoRenderer.with_sink`
  - `gst-inspect-1.0 gtk4paintablesink` **失败**（插件未安装）；`pacman -Ss gst-plugin-gtk4` 显示仓库有 `0.15.4`
  - `gst-inspect-1.0` 可见 `va`、`nvcodec` 等插件库
- 版本以 2026-12-06 可见的上游/发行版信息为准；滚动发布项目（mpv、VLC）不强行标注精确小版本。

---

## 2. 总览对比表

### 2.1 技术栈、后端与许可证

| 项目 | 语言 / UI | 播放后端 | 硬件解码路径 | 许可证 | 中文 |
| --- | --- | --- | --- | --- | --- |
| **Clapper** | C；GTK4 + libadwaita | GStreamer，自建 `playbin3` 管线 + 自有 `clappersink` | 自动：`va`/`vaapi`、NVDEC、V4L2；按 rank 选择 | 应用 GPL-3.0-or-later；`libclapper`/`libclapper-gtk`/Gst 插件 LGPL-2.1-or-later | `zh_CN` 有 |
| **Showtime** | Python 3 + PyGObject；GTK4 + libadwaita + Blueprint | GStreamer `GstPlay` | 依赖 GStreamer rank；`gtk4paintablesink` + 可选 `glsinkbin`；Wayland DMABuf | GPL-3.0-or-later | `zh_CN` 有 |
| **GNOME Videos (Totem)** | C；GTK3 + libhandy | GStreamer `playbin`（`BaconVideoWidget`） | 依赖 GStreamer rank；无专门硬解 UI | GPL-3.0-or-later（仓库 COPYING/SPDX；旧资料有 GPL-2.0+ 说法，需逐文件确认） | `zh_CN` 有 |
| **Celluloid** | C；GTK4 + libadwaita | libmpv（`vo=libmpv`，OpenGL render API） | mpv `hwdec`；但 Celluloid 自身不设置，依赖 `mpv.conf`/用户选项 | GPL-3.0-or-later | `zh_CN` 有 |
| **Haruna** | C++ / Qt6 + KF6 + Kirigami + QML | libmpv（MpvQt） | mpv `hwdec`；设置项默认 `auto`，可选 `auto-safe`/`vaapi`/`nvdec`/`cuda` 等 | GPL-3.0-or-later | `zh_CN` 有（KDE ki18n） |
| **Amberol** | Rust + gtk-rs；GTK4 + libadwaita | GStreamer `gst_play::Play`（GstPlay） | 纯音频，不涉及视频硬解 | GPL-3.0-or-later | `zh_CN` 有 |
| **Parole** | C；GTK3 + libxfce4ui | GStreamer `playbin` | 无显式硬解选项；依赖 GStreamer 默认 | GPL-2.0-or-later | `zh_CN` 有 |
| **mpv** | C；无原生 GUI（OSD/CLI） | 自有播放核心 + FFmpeg/libplacebo | `hwdec=auto`/`auto-safe`/`auto-copy`；VA-API、NVDEC、Vulkan Video、DRM 等 | 核心默认 GPL-2.0-or-later；`-Dgpl=false` 可构建 LGPL-2.0+；客户端 API 头文件 ISC | 由前端决定 |
| **VLC** | C；Qt 主界面 | libVLC（libvlccore + 数百模块） | VA-API/VDPAU/DXVA 等；**libVLC 长期未向嵌入方暴露硬解开关** | 应用 GPL-2.0-or-later；libVLC LGPL-2.1-or-later；部分模块 GPL-only | `zh_CN` 有 |
| Dragon Player（辅助参考） | C++/Qt6 + KF6 + Kirigami | Qt Multimedia（FFmpeg 后端） | 由 Qt Multimedia/FFmpeg 决定 | GPL-2.0-or-later | 有（KDE） |

### 2.2 架构、功能与借鉴价值

| 项目 | 模块架构 | UI 组织 | 功能范围 | 可借鉴 | 不宜照搬 |
| --- | --- | --- | --- | --- | --- |
| **Clapper** | `libclapper`（播放/队列/特性）→ `libclapper-gtk`（视频控件/覆盖层）→ 应用；`libpeas-2` enhancer 插件；播放器在工作线程，事件编组回主线程 | HeaderBar；队列作为播放模型；控件自动隐藏；全屏/浮动；信息窗口/弹出层显示管线与解码器信息 | 队列、章节、字幕/音轨、倍速、音量 200%、MPRIS/WebSocket/发现器（0.10 起转为插件）、PiP 式浮动 | **三层拆分、GListModel 队列、线程模型、解码器可见性、插件边界** | 自研 Gst 视频 sink、完整插件系统、WebSocket 服务器；MVP 不需要 |
| **Showtime** | Python 模块：`play.py`（GstPlay + sink）、`playback_state.py`、`mpris.py`、`widgets/`；Blueprint UI | 无边框、控件淡出、单视频专注；`Gtk.Picture` 承载 `GdkPaintable` | 单视频、字幕、音轨、倍速、续播、截图、重复、旋转；无播放列表/媒体库/DVD | **GstPlay + gtk4paintablesink 的最小可用组合、缺插件检测、截图为 MVP 范例** | 缺 sink 直接退出；单视频模型不满足 MediaL 队列需求 |
| **GNOME Videos (Totem)** | `TotemObject` 应用控制 + `BaconVideoWidget`（playbin 封装）+ libpeas 插件 + Grilo 浏览 | 传统 HeaderBar + 侧栏播放列表 + 插件页；GTK3 | 本地/网络、DVD、播放列表、Grilo 媒体浏览、插件扩展 | 播放器与插件/浏览解耦；老牌 GStreamer 错误处理经验 | GTK3、playbin 旧封装、Grilo/插件带来的体积；已被 Showtime 取代 |
| **Celluloid** | 严格 MVC：Application → Controller → View → Model → Player → `CelluloidMpv`；GObject 属性绑定；mpv wakeup → `g_idle_add` | `AdwApplicationWindow` + `AdwToolbarView` + `AdwOverlaySplitView` 播放列表；`GtkGLArea` + `GtkGraphicsOffload`；浮动控件 | 播放列表、章节、MPRIS、mpv 配置/用户脚本、外挂字幕、截图、倍速 | **MVC/属性绑定、mpv 事件循环桥接、GtkGraphicsOffload、MPRIS 模块** | 强制 `vo=libmpv` 带来的 EGL/硬解坑；硬解交给用户配置导致“默认不硬解” |
| **Haruna** | QML 视图 + C++ Worker + MpvQt；KConfig 设置；MPRIS 项 | 菜单栏/工具栏可切换；播放列表悬停覆盖视频；可配置快捷键/鼠标；章节/预览 | 播放列表、进度条预览、章节、自定义命令、yt-dlp、硬解下拉、字幕/音轨 | **功能清单与设置项设计、硬解选项的 UX、快捷键可配置** | Qt/KF6 技术栈；功能面过宽，不适合作为 MVP 基线 |
| **Amberol** | `AudioPlayer` + `PlayerState` + `Queue` + `GstBackend` + `MprisController`；GLib channel 消息传递；`gst_play::Play` | 紧凑“正在播放”卡片、封面取色、可展开队列、自适应 | 纯音频、拖放队列、随机/重复、MPRIS、后台门户；无媒体库 | **消息传递避免跨线程 UI、PlayerState 单一状态源、纯音频路径** | 无视频、无媒体库的极简范围不能覆盖 MediaL |
| **Parole** | `ParoleProviderPlayer` 接口 + 运行时可加载插件（notify/tray/MPRIS）；playbin | 经典菜单/工具栏 + 播放列表；轻量、Xfce 风格 | 本地视频/字幕、音频 CD/DVD、直播流、播放列表、三个官方插件 | **轻量插件 ABI 的思路、Xfce 级资源占用目标** | GTK3、无硬解 UI、playbin 旧用法；插件 ABI 维护成本高 |
| **mpv** | 播放核心 + 客户端 API（C，ISC 头文件）+ render API（OpenGL/D3D11/软件） | 无原生 GUI；OSD + 前端（Celluloid/Haruna） | 几乎全部格式/协议；脚本、滤镜、硬解、HDR、色彩管理 | **`hwdec=auto/auto-safe` 的能力探测与回退思想、属性模型、render API 文档** | 直接把 mpv 嵌入 GTK 需要 GLArea/EGL 与事件桥接；与 GStreamer 生态割裂 |
| **VLC** | libvlccore + 模块图（access/demux/decode/filter/vout/interface），运行时加载 | Qt 主窗口、菜单、播放列表、皮肤/扩展 | 全格式、光盘、串流、转码、投屏、扩展 | **模块边界与“一切皆插件”的长期扩展性** | 体量巨大；libVLC 嵌入 GTK4 的渲染/硬解控制弱；不适合“轻量”目标 |
| Dragon Player（辅助） | Kirigami + Qt Multimedia | 极简单窗口：播放、进度、字幕/音轨、音量 | 单文件/流、DVD、字幕/音轨 | **“只做播放”的 MVP 克制** | Qt 技术栈；无播放列表/硬解控制 |

---

## 3. 逐项目要点

### 3.1 Clapper

- **技术栈**：C；GTK4（>= 4.10）+ libadwaita（>= 1.5）；GStreamer（>= 1.24）；Meson。
- **模块架构**：0.6 起重写为两个库 + 应用：
  - `libclapper`：`ClapperPlayer`（`GstObject`，在独立线程运行，事件序列化回创建线程）、`ClapperQueue`（`GListModel`）、媒体发现、MPRIS/Server/Discoverer 特性。
  - `libclapper-gtk`：`ClapperGtkVideo` 与可叠加的控件，自动显示/隐藏。
  - 应用：纯 C 的 GTK 应用；0.10 引入基于 `libpeas-2` 的 enhancer 插件，MPRIS/Server/Discoverer 迁出核心。
- **硬解**：默认开启；`playbin3` 按 rank 自动选择。AMD/Intel 用 `va`（`vah264dec` 等），旧版用 `gstreamer-vaapi`；NVIDIA 用 NVDEC（0.4 起自动）；移动端 V4L2。文档明确建议 Wayland：GTK4 在 X11 下不使用 EGL，无法用 DMABuf 零拷贝。
- **视频渲染**：0.5 起从 `GtkGLArea` 转向 `GdkPaintable`，自研 `clappersink` Gst 插件，字幕在 GTK 侧以独立 `GdkTexture` 叠加；插件也可被 `gst-launch-1.0` 使用。
- **UI**：队列模型、章节标记、信息窗口（可预览管线）、全屏/浮动、快捷键、RTL 反向 seek。
- **i18n**：gettext，应用与 `libclapper-gtk` 各自 `po/`，含 `zh_CN`。
- **许可**：应用 GPL-3.0-or-later；库与 Gst 插件 LGPL-2.1-or-later。LGPL 库可被 GPL-3 应用动态链接；但 API 在 1.0 前不稳定。
- **借鉴**：三层拆分、队列即 `GListModel`、播放线程与主循环的序列化、解码器可见性、插件只做“GStreamer 之外”的事。
- **不建议**：MVP 自研视频 sink；引入 libpeas 插件系统；绑定其未稳定的 LGPL 库（可作为备选，不作为基线）。

### 3.2 GNOME Showtime（GNOME 49 起的默认视频播放器）

- **技术栈**：Python 3 + PyGObject；GTK4（>= 4.18）+ libadwaita（>= 1.8）+ Blueprint；GStreamer `GstPlay`；Meson。
- **架构**：`showtime/play.py` 创建 `gtk4paintablesink`，把 `paintable` 赋给 `Gtk.Picture`；用 `GstPlay.PlayVideoOverlayVideoRenderer.new_with_sink()` 把 sink 交给 `GstPlay`；若 sink 有 GL context，再包一层 `glsinkbin`。`playback_state.py` 管理状态，`mpris.py` 提供 MPRIS，`widgets/window.py` 组织无边框窗口与控件淡出。
- **硬解**：完全交给 GStreamer rank 与 `gtk4paintablesink`；GTK 4.14+ 在 Wayland 走 DMABuf。NVIDIA 不支持 DMABuf，会走 GL/拷贝路径。
- **功能**：单视频、内嵌/外挂字幕、音轨/字幕轨、倍速、续播、截图、重复、旋转；无播放列表、无媒体库、无 DVD。
- **缺插件处理**：GstPlay 的 missing-plugin 消息会转成 UI；这是 MediaL 应学习的错误可诊断性。但缺 `gtk4paintablesink` 时直接打印并退出，是**反面教材**。
- **i18n**：gettext，`po/` 含 `zh_CN`。
- **许可**：GPL-3.0-or-later（与 MediaL 兼容；仍不复制代码）。
- **借鉴**：GstPlay + `gtk4paintablesink` 的最小组合、截图 API、缺插件提示、无边框专注模式。
- **不建议**：单视频模型；硬退出；Python 运行时依赖（MediaL 用 Vala 可避开）。

### 3.3 GNOME Videos / Totem

- **技术栈**：C；GTK3 + libhandy；GStreamer（`playbin`，封装在 `BaconVideoWidget`）；libpeas 插件；Grilo 媒体浏览；GStreamer 1.21+。
- **现状**：43.2 为最后稳定版（2025-05）；GNOME 49 起由 Showtime 取代，Totem 不再维护。仍被部分发行版打包。
- **硬解**：无专门 UI；依赖 `playbin` 自动选择与系统插件。视频 sink 是旧式 X11/GL 方案，不是 `GdkPaintable`。
- **功能**：本地/网络、DVD、播放列表、Grilo 浏览、插件（历史上含 YouTube 等）。功能面比 Showtime 广，但代码老化。
- **i18n**：gettext，`zh_CN` 完整。
- **许可**：仓库 `COPYING` 为 GPLv3，源码 SPDX 为 `GPL-3-or-later`，Meson 标注 `GPL-3-or-later`；部分旧资料称 GPL-2.0+，若未来参考需逐文件核对。与 GPL-3.0-or-later 兼容。
- **借鉴**：把“播放器核心 / 插件 / 媒体浏览”分开的历史经验；老 GStreamer 错误与 DVD 处理。
- **不建议**：GTK3、`playbin` 旧封装、Grilo/libpeas 的复杂度；Totem 已不是现代基线。

### 3.4 Celluloid

- **技术栈**：C；GTK4（>= 4.16）+ libadwaita（>= 1.8）；libmpv（>= 0.32）；epoxy；Meson。
- **架构**：严格 MVC：
  - `CelluloidApplication`（`AdwApplication`）
  - `CelluloidController`（动作/输入/信号协调）
  - `CelluloidView`（`AdwApplicationWindow`，属性绑定到控件）
  - `CelluloidModel` → `CelluloidPlayer` → `CelluloidMpv`
  - mpv 的 wakeup 回调通过 `g_idle_add` 把事件送回主循环；属性观察映射为 GObject 属性。
- **视频渲染**：强制 `vo=libmpv`，用 `GtkGLArea` + `mpv_render_context`（OpenGL）；`GtkGraphicsOffload`（GTK 4.14+）尝试直接扫描输出。Wayland 下这是唯一可行的嵌入方式。
- **硬解**：**Celluloid 自身没有设置 `hwdec`**（源码中无相关调用），因此默认继承 mpv 的“不开启硬解”，除非用户写 `mpv.conf` 或额外参数。这是“默认高效硬解”目标的明确反面案例。mpv 的 `vaapi` 直接模式要求 EGL；libmpv + GLX 下常见失败。
- **功能**：播放列表（拖放/搜索）、章节标记、MPRIS2、mpv 配置与用户脚本、外挂字幕、音轨、截图、倍速。
- **i18n**：gettext，`zh_CN` 完整。
- **许可**：GPL-3.0-or-later。
- **借鉴**：MVC/属性绑定、mpv 事件桥、`GtkGraphicsOffload`、MPRIS 模块化、播放列表交互。
- **不建议**：把硬解完全推给用户配置；强制 libmpv 带来的 EGL/驱动耦合；MVP 直接改用 mpv 后端。

### 3.5 Haruna

- **技术栈**：C++ / Qt6 / KF6 / Kirigami / QML；libmpv（MpvQt 封装）；CMake；KConfig。
- **架构**：QML 视图 + C++ `Worker` + `MpvAbstractItem`；mpv 属性通过 `MpvProperties` 暴露；设置用 KConfig；MPRIS 用 `MprisItem`。
- **硬解**：设置项 `HWDecoding` 默认 `auto`；下拉含 `disabled`、`auto`、`auto-safe`、`vaapi`、`nvdec`、`cuda`、`videotoolbox`、`d3d11va`；也允许自定义启动命令。UI 直接链接 mpv 手册解释。
- **功能**：播放列表、进度条悬停预览、章节、自定义命令/快捷键/鼠标、yt-dlp、字幕/音轨、截图。
- **i18n**：KDE ki18n + `po/`（含 `zh_CN`）。
- **许可**：GPL-3.0-or-later；仓库含 BSD-3-Clause、WTFPL、CC-BY-4.0 等兼容许可文件。
- **借鉴**：硬解选项的 UX（默认 auto + 明确覆盖 + 帮助链接）、功能清单、可配置快捷键。
- **不建议**：Qt/KF6 技术栈；功能面过宽；MVP 不需要“自定义 mpv 命令”。

### 3.6 Amberol

- **技术栈**：Rust + gtk-rs；GTK4 + libadwaita；GStreamer（`gst_play::Play`，即 GstPlay）；Meson + Cargo。
- **架构**：`AudioPlayer` 为协调者；`PlayerState` 是 UI 唯一状态源；`Queue` 为 `GListModel`；`GstBackend` 封装 `gst_play::Play`；`MprisController` 独立。GStreamer 线程与 UI 之间用 GLib channel 消息传递，避免跨线程触碰 GTK。
- **硬解**：纯音频，无视频硬解问题；播放格式取决于系统 GStreamer 插件。
- **功能**：拖放队列、随机/重复、封面取色、MPRIS、后台门户；明确“无媒体库、无标签编辑、无歌词、无智能播放列表”。
- **i18n**：gettext，`zh_CN` 完整；Blueprint UI。
- **许可**：GPL-3.0-or-later。
- **借鉴**：**消息传递模型**、PlayerState 单一状态源、`GListModel` 队列、纯音频路径的后台播放。
- **不建议**：无视频、无媒体库的极简范围；Rust 技术栈。

### 3.7 Parole

- **技术栈**：C；GTK3 + libxfce4ui；GStreamer `playbin`；Meson（4.20 起）；Xfce。
- **架构**：`ParoleProviderPlayer` 接口 + 运行时可加载插件（`lib/parole-0/*.so`）：notify、trayicon、MPRIS2。播放器本身轻量，插件只做桌面集成。
- **硬解**：没有显式硬解设置；旧版可选 `xvimagesink`/`ximagesink`，Clutter 后端已移除。依赖 GStreamer 默认 rank。
- **功能**：本地视频/字幕、音频 CD/DVD、直播流、播放列表；插件式通知/托盘/MPRIS。
- **i18n**：gettext，`zh_CN` 完整。
- **许可**：GPL-2.0-or-later（Arch 元数据；FreeBSD 标 GPLv2，需按文件确认）。GPL-2.0-or-later 可并入 GPL-3.0-or-later 组合作品。
- **借鉴**：轻量目标、插件只做桌面集成、Xfce 级资源占用。
- **不建议**：GTK3；无硬解 UI；插件 ABI 的长期维护成本；`playbin` 旧式 sink。

### 3.8 mpv

- **技术栈**：C；FFmpeg + libplacebo；无原生 GUI；客户端 API（`libmpv/client.h`，ISC）与 render API（OpenGL/D3D11/软件）。
- **硬解**：`--hwdec` 支持 `no`、`auto`、`auto-safe`（同 `auto`）、`auto-unsafe`、`auto-copy`，以及 `vaapi`、`vaapi-copy`、`nvdec`、`nvdec-copy`、`vulkan`、`drm` 等。官方建议默认不要强开，先用 `auto` 验证；`auto` 只选白名单方法，失败回退软件。VA-API 直接模式需要 `--vo=gpu`/`gpu-next` 与 EGL；NVIDIA 推荐 `nvdec`。
- **嵌入**：两种方式——原生窗口 `wid`（平台相关、Wayland 不佳）与 render API（推荐，OpenGL FBO，需自行处理 GL context、Wayland display、线程）。Celluloid/Haruna 走 render API。
- **功能**：几乎全部格式/协议、脚本、滤镜、HDR、色彩管理、截图、章节；由前端决定 UI。
- **i18n**：无统一 GUI；前端各自 i18n。
- **许可**：核心默认 GPL-2.0-or-later；`-Dgpl=false` 可构建 LGPL-2.0+；客户端 API 头文件 ISC。GPL-2.0+ 与 GPL-3.0-or-later 兼容；LGPL 构建更适合宽松嵌入。
- **借鉴**：`hwdec` 的能力探测/白名单/回退策略、属性模型、render API 文档、截图与色彩管理。
- **不建议**：MVP 引入 libmpv——会形成第二套多媒体栈，且 GTK4 嵌入要处理 GLArea/EGL/Wayland，和“GStreamer + GTK4 + Vala”的目标不一致。

### 3.9 VLC

- **技术栈**：C；libVLC（libvlccore + 数百个运行时模块）；Qt 主界面；应用 GPL-2.0-or-later，libVLC LGPL-2.1-or-later。
- **架构**：模块图——access → demux → decode → filter → video/audio output；模块运行时加载；核心负责线程、时钟、同步；解码与输出异步。
- **硬解**：VA-API（Linux/Intel）、VDPAU（NVIDIA 旧）、DXVA（Windows）等；历史上默认关闭。VLC 维基明确：**硬解“尚未通过 libVLC 提供给外部应用”**（截至其文档描述），这对嵌入方是明显短板。
- **功能**：全格式、光盘、串流、转码、投屏、扩展；体量远超 MediaL 目标。
- **i18n**：gettext，`zh_CN` 完整。
- **许可**：应用 GPL-2.0+；libVLC LGPL-2.1+；部分模块因依赖 GPL-only 库而是 GPL。链接 libVLC 可行，但复制模块代码需逐文件审计。
- **借鉴**：模块边界、长期扩展性、跨平台输出抽象。
- **不建议**：作为 MediaL 后端——体量大、GTK4 嵌入与硬解控制弱、与“轻量”目标冲突。

### 3.10 辅助参考

- **Dragon Player**：Qt6/KF6/Kirigami + Qt Multimedia（FFmpeg 后端），GPL-2.0+；单文件/流、DVD、字幕/音轨，极简 UI。借鉴“只做播放”的 MVP 克制，不借鉴技术栈。
- **`gst-play-1.0`**：GstPlay 的官方命令行示例，适合在无头环境验证管线、硬解与错误路径；可作为 MediaL 的测试参照，不是 UI 参考。

---

## 4. 横向专题

### 4.1 播放后端选型

| 方案 | 代表项目 | 优点 | 缺点 | 对 MediaL 的结论 |
| --- | --- | --- | --- | --- |
| **GstPlay**（`gstreamer-play-1.0`） | Showtime、Amberol、Totem（部分） | API 完整；Vala 绑定可用；自带状态/错误/缓冲/EOS/轨道/截图；代码量最小；硬解自动 | 管线控制有限；高级特性需访问 `pipeline`；依赖 `gtk4paintablesink` | **MVP 首选** |
| **playbin3 + 自建管线** | Clapper | 完全控制；可定制 sink、字幕、队列、插件 | 工作量大；需处理 bus、状态机、sink、线程、字幕 | 作为 Phase 2 演进方向，先以接口隔离 |
| **libmpv** | Celluloid、Haruna | 格式/硬解最成熟；HDR/色彩管理强 | 第二套栈；GTK4 嵌入需 GLArea/EGL；事件桥接；与 GStreamer 生态割裂 | 不用于 MVP；保留未来“可选后端” |
| **libVLC** | VLC | 格式全；模块化 | 体量大；嵌入/硬解控制弱；GTK4 集成差 | 不采用 |

**建议**：定义 `Player` 接口，MVP 实现 `GstPlayBackend`；接口只暴露 MediaL 自有类型（`int64` 微秒、枚举、值对象），不把 `Gst.*` 类型泄漏到 UI。这样未来可替换为 playbin3 后端而不改 UI。

### 4.2 硬件解码策略

- **自动优先**：默认让 `playbin3`/GstPlay 按 rank 选择；不要默认 `hwdec=vaapi` 这类硬编码。
- **插件选择**：
  - Intel/AMD：优先 `gst-plugins-bad` 的 `va` 元素（`vah264dec`、`vah265dec`、`vavp9dec`、`vaav1dec`），旧的 `gstreamer-vaapi` 仅作兼容；两者共存时注意 rank 冲突。
  - NVIDIA：`nvcodec` 的 `nvh264dec`/`nvh265dec`/`nvav1dec`；需专有驱动。无 DMABuf 导入，`gtk4paintablesink` 会走 GL/拷贝。
  - ARM/嵌入式：V4L2 stateless（`v4l2h264dec` 等），必要时用 `playbin3` 避免 `playbin2` 的 `GstVideoMeta` 拷贝问题。
- **覆盖项**：设置中提供 `自动（推荐）`、`软件解码`、`VA-API`、`NVDEC`、`V4L2`；只展示系统实际可用的项，避免用户选到不存在的解码器。
- **失败回退**：硬解管线创建/播放失败时，记录原因，**自动重试一次软件解码**，以非阻塞 toast 告知；不要无限重试或崩溃。
- **可观测性**：信息对话框展示容器/视频/音频编码、分辨率、帧率、当前解码器（尽力从 `play.pipeline` 枚举 `GstVideoDecoder` 子类）、以及“硬件/软件”标记。Clapper 的“信息窗口显示所用元素”是优秀实践。
- **平台注意**：
  - Wayland 优先；GTK4 在 X11 下不使用 EGL，DMABuf 零拷贝不可用（Clapper 文档明确）。
  - `gtk4paintablesink` 在 GTK 4.14+ 才支持 DMABuf 导入；MediaL 的最低 GTK 版本应至少 4.14，建议 4.16+。
  - NVIDIA 直接零拷贝不可用；不要对用户承诺“所有平台零拷贝”。

### 4.3 GTK4 视频渲染

- **首选**：`gtk4paintablesink` → `GdkPaintable` → `Gtk.Picture`。
  - Showtime 的模式：创建 sink，取 `paintable`，赋给 `Gtk.Picture`；若 `paintable.gl_context` 存在，用 `glsinkbin` 包裹 sink 以保留 GL 路径。
  - 需要 `GstPlay.PlayVideoOverlayVideoRenderer.new_with_sink(null, sink)` 把 sink 交给 GstPlay（Vala vapi 已确认支持）。
- **备选**：
  - 自研 `GstBaseSink` + `GdkPaintable`（Clapper 的 `clappersink`）——工作量大，MVP 不做。
  - `GtkGLArea` + `glimagesink`/`GstVideoOverlay`——Wayland/X11 行为复杂，且与 GTK4 的 DMABuf 优化脱节；仅作为极端回退调研项。
- **缺插件处理**：启动时 `Gst.ElementFactory.find("gtk4paintablesink")` 探测；缺失时显示可操作对话框（按发行版给出包名，如 Arch 的 `gst-plugin-gtk4`），并允许继续以音频模式运行/打开外部播放器；**不要直接退出**。
- **性能**：全屏时可用 `Gtk.GraphicsOffload`（4.14+）尝试直接扫描输出；避免在视频上叠加不必要的 CSS/阴影；控件用 `Gtk.Revealer` 而非频繁重建。

### 4.4 模块架构范式

| 范式 | 代表 | 要点 | MediaL 采用方式 |
| --- | --- | --- | --- |
| 核心库 / GTK 库 / 应用 | Clapper | 核心不依赖 GTK；GTK 层只做控件；应用做装配 | `core`（接口/模型）与 `ui` 分离；MVP 可单二进制但目录/依赖边界清晰 |
| MVC + 属性绑定 | Celluloid | View 不直接碰后端；Controller 协调；Model 映射属性 | `Player` 信号 → `PlayerState` → UI 绑定；避免 UI 直接调用 Gst |
| 消息传递 | Amberol | 播放线程只发消息；UI 线程消费 | GstPlay 回调统一 `Idle` 编组；禁止跨线程操作 GTK |
| 队列即模型 | Clapper、Amberol | `GListModel` 直接绑定列表控件 | `PlaylistModel : GListModel` + `Gtk.ListView` |
| 插件系统 | Clapper、Parole、Totem | 扩展点清晰，但 ABI/加载/版本成本高 | MVP 不做；保留 `MprisServer` 等可选模块边界 |

**线程规则（建议写入 ARCHITECTURE.md）**：
1. 所有 GTK 调用只在主上下文。
2. GStreamer 的 bus/信号回调如不在主上下文，统一 `GLib.Idle.add()` 编组；不阻塞主循环。
3. `Player` 的公开方法只做状态变更/命令投递，不做同步等待。
4. 退出时按“停止播放 → 释放 sink → 释放 player → 释放窗口”的顺序，避免 Gst 线程回调访问已销毁对象。

### 4.5 UI 组织

- **参考共性**：
  - 顶部 `Gtk.HeaderBar`：打开、标题、菜单、全屏。
  - 视频区：黑底 `Gtk.Picture` + `Gtk.Overlay` 叠加控件。
  - 控件自动隐藏：鼠标静止 2–3 秒后淡出；全屏时隐藏 HeaderBar。
  - 播放列表：侧栏（Celluloid/Totem）或悬停覆盖（Haruna）；MVP 用可切换的右侧 `Gtk.Revealer`/`Gtk.Paned`。
  - 设置：`Gtk.PreferencesWindow` 或普通窗口；MVP 只放必要项（硬解、字幕字体、续播、快捷键）。
  - 快捷键窗口：`Gtk.ShortcutsWindow`，与 Celluloid/Haruna 的惯例对齐。
  - OSD：音量/seek/倍速的短时提示；不要遮挡字幕。
- **libadwaita 取舍**：
  - 采用：更贴近 GNOME HIG，`AdwToolbarView`/`AdwOverlaySplitView`/`AdwStatusPage`/`AdwPreferencesDialog` 省代码；但增加依赖，且与“标准 GTK4 样式”的字面要求有张力。
  - 不采用：纯 GTK4 可控、轻量，所有参考项目的“GNOME 外观”需手工实现；但更符合需求原文。
  - **建议**：MVP 纯 GTK4；在 `DECISIONS.md` 记录该决策；若后续要 GNOME 自适应，再评估 libadwaita。
- **无障碍**：所有图标按钮设置 `tooltip-text` 与 `accessible-role`/label；支持键盘焦点；尊重 `gtk-enable-animations`；高对比度下不使用纯黑自定义背景覆盖主题。
- **窗口状态**：保存尺寸/最大化/播放列表可见性；全屏不持久化（避免下次启动黑屏困惑）。

### 4.6 国际化

- 参考项目全部使用 gettext（Haruna 用 KDE ki18n，底层仍是 gettext），`zh_CN` 均存在。
- MediaL 建议：
  - gettext 域 `medial`；`POTFILES.in` 覆盖 `src/**/*.vala`、`data/*.desktop.in`、`data/*.metainfo.xml`、GSettings 描述（如可提取）。
  - 源字符串英文；`po/zh_CN.po` 完整翻译；`po/en.po` 可保留用于校验，但英文通常作为源语言。
  - 所有用户可见字符串用 `_()`；复数用 `ngettext()`；不要拼接句子；文件过滤器、错误消息、快捷键描述都要可翻译。
  - UI 文件（若用 `.ui`/Blueprint）确保字符串可提取；Vala 中用 `_()` 包裹。
  - 日期/时间/数字用 GLib 本地化 API；RTL 用 `Gtk.Widget.set_direction`，seek 方向要反转（Clapper 有相关修复）。
  - CI 加 `msgfmt --check`；发布前做 `LANG=zh_CN` 与 `LANG=en` 截图核对。

### 4.7 许可证兼容性

MediaL 为 **GPL-3.0-or-later**。结论：

| 上游许可证 | 与 GPL-3.0-or-later 组合 | 复制代码到 MediaL | 说明 |
| --- | --- | --- | --- |
| GPL-3.0-or-later | 兼容 | 可行（保留版权/许可/变更说明） | Clapper 应用、Showtime、Amberol、Celluloid、Haruna、Totem |
| GPL-2.0-or-later | 兼容（可升级到 GPLv3） | 可行 | Parole、VLC 应用、mpv 默认构建、Dragon |
| GPL-2.0-only | **不兼容** | **禁止** | 逐文件检查；不要假设“GPLv2”就是 plus |
| LGPL-2.1-or-later / LGPL-3.0-or-later | 可链接；复制需满足 LGPL 条款 | 谨慎，需保留 LGPL 与重链接权利 | Clapper 库、libVLC |
| MIT / BSD-2/3 / ISC / CC0 | 兼容 | 可行（保留声明） | mpv 客户端 API、部分元数据 |
| Apache-2.0 | 与 GPLv3 兼容（单向） | 可行（保留 NOTICE） | 部分依赖可能使用 |
| 专有 / 无许可 | 不兼容 | 禁止 | 不要引入 |

**实践建议**：
- 设立硬规则：**不复制上游实现代码**；只参考架构、交互与文档。若确需片段，必须单独审计许可证、加 SPDX 头、在 `NOTICE`/提交说明中标注来源与作者。
- 所有源文件加 `SPDX-License-Identifier: GPL-3.0-or-later`；`LICENSES/` 或 `LICENSE` 保持 GPLv3 全文。
- 动态链接 LGPL 库（如未来用 libclapper）时，确保可替换/重链接；Flatpak/发行版打包要附许可文本。
- 注意编解码器专利与 `gst-plugins-ugly` 的分发问题：MediaL 不捆绑编解码器，依赖系统 GStreamer 插件；文档中说明用户需自行安装。

---

## 5. 对 MediaL 的具体建议

### 5.1 推荐架构（可直接写入 ARCHITECTURE.md）

```text
src/
├── main.vala                 # 入口：Gst.init、gettext、Application
├── application.vala          # Gtk.Application、命令行/单实例、打开文件
├── core/
│   ├── player.vala           # interface Player（后端无关）
│   ├── player_state.vala     # 状态枚举/值对象（Playing/Paused/Stopped/Buffering/Error）
│   ├── media_item.vala       # URI、标题、时长、封面、元数据
│   ├── track_info.vala       # 音频/视频/字幕轨描述
│   ├── playlist_model.vala   # GListModel<MediaItem>
│   └── player_error.vala     # 错误码 + 可诊断上下文
├── backend/
│   └── gst/
│       ├── gst_play_backend.vala      # implements Player，封装 Gst.Play.Play
│       ├── video_sink_factory.vala    # 探测/创建 gtk4paintablesink，返回 GdkPaintable
│       ├── plugin_probe.vala          # 缺插件/解码器能力探测
│       └── gst_init.vala              # Gst.init、rank 调整（可选）
├── ui/
│   ├── main_window.vala
│   ├── video_area.vala       # Gtk.Picture + Gtk.Overlay + GraphicsOffload
│   ├── control_bar.vala
│   ├── seek_bar.vala
│   ├── playlist_panel.vala
│   ├── preferences_window.vala
│   ├── shortcuts_window.vala
│   ├── media_info_dialog.vala
│   └── osd.vala
├── library/
│   ├── recent_manager.vala
│   └── mpris_server.vala     # Phase 2，可选编译
└── settings/
    └── settings.vala         # GSettings 包装
```

关键接口（建议）：

```vala
public interface Player : GLib.Object {
    public abstract PlayerState state { get; }
    public abstract int64 position_us { get; }   // 微秒，避免暴露 Gst.ClockTime
    public abstract int64 duration_us { get; }
    public abstract double volume { get; set; }
    public abstract bool mute { get; set; }
    public abstract double rate { get; set; }
    public abstract MediaItem? current_item { get; }

    public abstract void set_uri(string uri);
    public abstract void play();
    public abstract void pause();
    public abstract void stop();
    public abstract void seek(int64 position_us);
    public abstract bool set_audio_track(int index);
    public abstract bool set_subtitle_track(int index);
    public abstract void set_subtitle_uri(string? uri);

    public signal void state_changed(PlayerState state);
    public signal void position_changed(int64 position_us);
    public signal void duration_changed(int64 duration_us);
    public signal void media_info_changed();
    public signal void buffering(int percent);
    public signal void end_of_stream();
    public signal void error(PlayerError error);
}
```

> 注：`Gst.Play.Play` 的实际信号/属性以 Vala vapi 为准；上面的接口是 MediaL 的稳定契约，后端负责映射。

### 5.2 MVP 功能边界

**必须有（v0.1）**
- 打开本地文件（文件对话框、命令行、拖放）；最近文件。
- 播放/暂停/停止、seek、音量/静音、全屏。
- 播放列表/队列：添加、移除、重排、双击播放、当前项高亮。
- 音轨/字幕轨切换；加载外挂字幕；字幕开关。
- 倍速（0.5×–2.0×，至少 0.75/1.0/1.25/1.5/2.0）。
- 记忆播放位置（可选开关）；截图（`GstPlay.get_video_snapshot`）。
- 键盘快捷键 + `Gtk.ShortcutsWindow`；OSD。
- 媒体信息（容器/编码/分辨率/帧率/解码器）。
- 缺插件/解码失败的可操作错误提示。
- `zh_CN` 与 `en`；GSettings；desktop/metainfo/图标。

**下一阶段（v0.2+）**
- MPRIS2、章节、A-B 循环、逐帧、画面比例/裁剪/旋转、去隔行开关、随机/重复、后台音频播放、系统抑制（视频播放时禁止休眠）、命令行选项完善、播放列表文件（M3U）。

**明确不做（MVP）**
- 媒体库索引/元数据编辑、DLNA/UPnP、流媒体服务、投屏、DVD/Blu-ray 菜单、视频滤镜/均衡器、插件系统、移动端自适应、编码/转码、DRM 绕过、捆绑编解码器。

### 5.3 硬解与渲染落地清单

1. 启动时 `Gst.init()`；探测 `gtk4paintablesink`、`playbin3`、`va`/`nvcodec`/`v4l2` 元素。
2. 默认 `hwdec-mode = auto`；不写死解码器。
3. 创建 `gtk4paintablesink`，取 `paintable`；`Gtk.Picture.set_paintable()`；如 `paintable.gl_context != null`，用 `glsinkbin` 包裹。
4. `Gst.Play.Play` + `VideoOverlayVideoRenderer.with_sink(null, sink)`；连接 `error`/`warning`/`state-changed`/`position-updated`/`media-info-updated`/`end-of-stream`。
5. 硬解失败：记录 Gst 错误 → 切换软件模式重建管线一次 → toast 提示；仍失败则显示错误页（含“复制诊断信息”）。
6. 信息对话框展示当前解码器；无硬解时明确显示“软件解码”，避免用户误以为已硬解。
7. 全屏时启用 `Gtk.GraphicsOffload`（若可用）；Wayland 下验证 DMABuf 路径；X11 下接受拷贝路径并文档说明。
8. 测试矩阵：Intel VA-API（H.264/HEVC/AV1）、AMD Mesa VA、NVIDIA NVDEC（专有驱动）、软件回退；1080p/4K；Wayland/X11；含字幕/多音轨。

### 5.4 依赖与构建建议

- 构建依赖：`gtk4 >= 4.14`（建议 4.16+）、`vala`、`meson`、`ninja`、`gettext`、`gstreamer-1.0`、`gstreamer-play-1.0`（Vala vapi 已确认存在）。
- 运行依赖：`gst-plugins-base`、`gst-plugins-good`、`gst-plugins-bad`（`va`/`nvcodec`/`v4l2`）、`gst-libav`（常见编码）、`gst-plugin-gtk4`（`gtk4paintablesink`）。
- 可选：`gst-plugins-ugly`（部分格式，注意许可/专利）、`libpeas`（未来插件）、`libadwaita`（若决策采用）。
- **不要**把 `gst-plugin-gtk4` 作为编译期硬依赖；它是运行时 GStreamer 插件。构建阶段只依赖 `gstreamer-play-1.0`。
- 打包：desktop/metainfo 中写清 `Requires`/推荐依赖；Flatpak 清单需包含 `gst-plugin-gtk4` 与解码器扩展；Arch 包 `depends` 加 `gst-plugin-gtk4`。

### 5.5 代码质量与规范

- Vala 风格：4 空格；`snake_case` 方法/变量，`PascalCase` 类型；信号用过去式/名词；错误用 `GLib.Error` 域 `medial-error-quark`。
- 所有公开 API 写 Valadoc 注释；`core` 不 `using Gtk`。
- 资源：`.ui`/CSS 用 GResource 编译；图标用 symbolic SVG。
- 日志：`GLib.log` 域 `medial`；GStreamer 调试用 `GST_DEBUG`，默认不输出敏感路径。
- 测试：`meson test`；单元测试覆盖 `PlaylistModel`、设置迁移、时间格式化；集成测试用 `fakesink`/`gtk4paintablesink`（有显示时）+ 样例媒体；无头 CI 用 `GST_VIDEO_SINK=fakesink` 或 `gst-play-1.0` 冒烟。

---

## 6. 对规划的风险提示

| ID | 风险 | 概率/影响 | 说明 | 缓解 |
| --- | --- | --- | --- | --- |
| R1 | `gtk4paintablesink` 缺失 | 高/高 | 本机未安装；部分发行版不默认装；Showtime 直接退出 | 运行时探测；清晰包名提示；打包声明依赖；Flatpak 内置；提供“以音频模式继续/外部播放器打开” |
| R2 | 硬解驱动差异/回归 | 高/中 | Intel/AMD/NVIDIA、Wayland/X11、DMABuf 支持不同；NVIDIA 无 DMABuf | 默认 auto + 软件回退 + 用户覆盖 + 解码器显示；建立测试矩阵；不承诺“永远硬解” |
| R3 | 解码插件缺失 | 中/高 | `gst-libav`/`bad`/`ugly` 不一定装；H.265/AV1 常见缺失 | 用 GstPlay missing-plugin 消息做可操作对话框；文档列依赖；不捆绑编解码器 |
| R4 | GstPlay 高级能力不足 | 中/中 | 逐帧、复杂滤镜、精细管线控制可能受限 | 接口隔离；Phase 2 评估 playbin3 后端；先做技术 spike |
| R5 | Vala 绑定缺口 | 低/中 | vapi 存在，但个别新 API 可能滞后 | 锁定最低 GStreamer 版本；必要时用 GIR/`extern` 补齐；CI 编译验证 |
| R6 | X11 无 EGL / 零拷贝失效 | 中/中 | GTK4 在 X11 不使用 EGL；DMABuf 不可用 | 文档说明；X11 走 GL/拷贝；优先 Wayland；性能验收区分平台 |
| R7 | libadwaita 决策反复 | 中/低 | 采用/不采用影响 UI 代码与依赖 | 在 `DECISIONS.md` 一次定案；MVP 纯 GTK4 |
| R8 | 范围蔓延 | 高/高 | 参考项目功能极多（Haruna/VLC） | 以 MVP 清单为门禁；非目标写入 PROJECT_PLAN |
| R9 | 许可证污染 | 低/高 | 误抄 GPL-2.0-only/专有片段 | 禁止复制代码；SPDX；review checklist；REUSE |
| R10 | 翻译漂移 | 中/低 | 新增字符串未进 po | POTFILES 覆盖；CI `msgfmt --check`；字符串冻结 |
| R11 | 打包/安装依赖不全 | 中/中 | 最终安装步骤可能缺插件 | BUILD.md 列全依赖；安装前 `gst-inspect` 自检；提供诊断命令 |
| R12 | 性能宣称不可验证 | 中/中 | “轻量高效”需要指标 | 定义 CPU/内存/掉帧验收；对比软件/硬解；记录测试环境 |

---

## 7. 建议的验收标准（供 TESTING.md 参考）

1. `meson setup build && meson compile -C build` 在干净目录通过；无新增编译警告（至少不新增 error）。
2. 启动 3 秒内显示窗口；空闲内存基线记录（如 < 80 MB，按实测调整）。
3. 播放 1080p H.264 MP4：默认自动选择硬解（在支持环境），CPU 占用明显低于软件解码；信息对话框显示解码器。
4. 强制软件解码可正常播放；硬解失败时自动回退且不崩溃。
5. 缺失 `gtk4paintablesink` 时给出可操作错误，不直接退出。
6. 字幕（内嵌/外挂）、音轨切换、倍速、seek、全屏、播放列表重排均可用。
7. `LANG=zh_CN` 与 `LANG=en` 下无未翻译的关键字符串；`msgfmt --check` 通过。
8. 退出后无残留进程/线程；重复打开/关闭 20 次无崩溃（冒烟）。
9. 许可证检查：所有源文件 SPDX 为 GPL-3.0-or-later；无上游复制代码；第三方依赖许可清单完整。

---

## 8. 待决策问题（交给规划/架构负责人）

1. **是否采用 libadwaita？** 建议 MVP 不采用；若采用，需在需求文档中解释与“标准 GTK4 样式”的关系。
2. **MVP 是否包含 MPRIS？** 建议放到 v0.2；它不影响核心播放，但实现成本不低。
3. **是否支持网络 URL（http/https）？** Showtime 已支持；MediaL 可在 MVP 后期加，需处理缓冲/错误/超时。
4. **是否提供“可选 libmpv 后端”？** 建议不做；保持单一 GStreamer 栈，降低维护面。
5. **最低 GTK 版本？** 建议 4.16（兼顾 `Gtk.GraphicsOffload`、`Gtk.FileDialog` 与主流发行版）；若需更广兼容可降到 4.14，但需测试。
6. **是否在 Flatpak 中捆绑 `gst-plugin-gtk4` 与解码器？** 建议捆绑 gtk4 插件与开源解码器；专利编码器由用户/发行版决定。

---

## 9. 参考来源

访问日期均为 2026-12-06。源码仅作阅读，未复制。

- Clapper
  - https://github.com/Rafostar/clapper
  - https://rafostar.github.io/clapper/doc/clapper/class.Player.html
  - https://github.com/Rafostar/clapper/wiki/Hardware-acceleration
  - https://github.com/Rafostar/clapper/releases （0.5/0.6/0.8/0.10 说明）
  - https://archlinux.org/packages/extra/x86_64/clapper/
- Showtime
  - https://gitlab.gnome.org/GNOME/showtime
  - https://apps.gnome.org/Showtime/
  - https://github.com/GNOME/showtime （README、`showtime/play.py`）
  - https://archlinux.org/packages/extra/any/showtime/
- GNOME Videos / Totem
  - https://gitlab.gnome.org/GNOME/totem
  - https://en.wikipedia.org/wiki/GNOME_Videos
  - https://www.phoronix.com/news/GNOME-49-Video-Player-Showtime
- Celluloid
  - https://github.com/celluloid-player/celluloid
  - https://deepwiki.com/celluloid-player/celluloid/3-architecture-overview （架构概览，二手资料，已与源码交叉核对）
  - https://archlinux.org/packages/extra/x86_64/celluloid/
- Haruna
  - https://github.com/KDE/haruna
  - https://apps.kde.org/haruna/
  - https://github.com/KDE/mpvqt
  - https://archlinux.org/packages/extra/x86_64/haruna/
- Amberol
  - https://gitlab.gnome.org/World/amberol
  - https://apps.gnome.org/Amberol/
  - https://archlinux.org/packages/extra/x86_64/amberol/
- Parole
  - https://docs.xfce.org/apps/parole/introduction
  - https://gitlab.xfce.org/apps/parole
  - https://archlinux.org/packages/extra/x86_64/parole/
- mpv
  - https://mpv.io/manual/stable/ （`--hwdec`、`--vo`）
  - https://github.com/mpv-player/mpv/blob/master/include/mpv/client.h
  - https://github.com/mpv-player/mpv/blob/master/include/mpv/render.h
  - https://github.com/mpv-player/mpv-examples/blob/master/libmpv/README.md
- VLC
  - https://www.videolan.org/vlc/libvlc.html
  - https://wiki.videolan.org/Hacker_Guide/Core/
  - https://wiki.videolan.org/VLC_GPU_Decoding/
  - https://github.com/videolan/vlc/blob/master/README.md
- GStreamer / GTK4
  - https://gstreamer.freedesktop.org/documentation/tutorials/playback/hardware-accelerated-video-decoding.html
  - https://centricular.com/devlog/2024-04/gtk4-dmabuf-import/
  - 本机 `gst-inspect-1.0`、`pkg-config`、`/usr/share/vala-0.56/vapi/gstreamer-play-1.0.vapi` 只读检查
- 其他
  - https://apps.kde.org/dragonplayer/
  - https://en.wikipedia.org/wiki/Comparison_of_video_player_software

---

## 10. English summary

**Scope.** Reviewed Clapper, Showtime, GNOME Videos (Totem), Celluloid, Haruna, Amberol, Parole, mpv, VLC, plus Dragon Player and `gst-play-1.0` as secondary references. Findings are based on upstream docs/source snapshots and read-only local checks; no packages were installed and no code was copied.

**Key findings.**
- The modern GNOME stack converges on **GTK4 + GStreamer + `gtk4paintablesink`**: Showtime uses **GstPlay** with `Gtk.Picture`/`GdkPaintable`, Amberol uses GstPlay for audio, and Clapper uses a custom `playbin3` pipeline with its own `GdkPaintable` sink.
- **Clapper** offers the best architectural model for MediaL: a UI-free playback library, a GTK integration library, a `GListModel` queue, a worker-thread player with events marshalled to the main loop, and visible decoder information.
- **Celluloid** and **Haruna** show the libmpv route: excellent codec coverage and `hwdec` maturity, but a second multimedia stack, GLArea/EGL/ Wayland complexity, and (in Celluloid) hardware decoding effectively left to user configuration.
- **VLC/libVLC** is too heavy and historically does not expose hardware-decoding control to embedders; **Totem** is GTK3 and unmaintained; **Parole** is a lightweight GTK3/playbin reference; **Amberol** demonstrates clean cross-thread message passing.
- **Hardware decoding** should be automatic (GStreamer rank), with a software fallback and an explicit user override. Prefer the `va` plugin over legacy `gstreamer-vaapi`; NVDEC lacks DMABuf zero-copy; X11 lacks GTK4 EGL, so Wayland is the best path.
- **Licensing** is compatible overall (GPL-2.0+/GPL-3.0+/LGPL-2.1+ vs GPL-3.0-or-later), but per-file checks matter and code copying should be prohibited.

**Recommendation for MediaL.** Build the MVP on **Vala + GTK4 + GstPlay + `gtk4paintablesink`**, behind a backend-neutral `Player` interface. Keep `core` free of GTK, use a `GListModel` playlist, marshal all backend events to the main context, and make missing sinks/plugins a first-class, recoverable error. Defer libadwaita, MPRIS, plugins, media library, and libmpv/libVLC backends until after the MVP. The biggest planning risks are runtime plugin availability and hardware-decoder/driver variability, not UI features.

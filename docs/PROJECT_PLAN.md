# MediaL 项目规划

> 状态：基线（v0.1 MVP；2026-12-07 更新实现与安装状态）
> 日期：2026-12-06（2026-12-07 更新）
> 关联：[REQUIREMENTS.md](REQUIREMENTS.md)、[ARCHITECTURE.md](ARCHITECTURE.md)、[ROADMAP.md](ROADMAP.md)、[DECISIONS.md](DECISIONS.md)

---

## 1. 愿景

**MediaL 是一个轻量、高效、流畅、原生融入 Linux 桌面的 GTK4 多媒体播放器。**

它不做“全能媒体中心”，而是把“打开一个媒体文件并把它可靠、流畅地播放出来”做到足够好：启动快、界面克制、默认使用硬件解码、在硬解不可用时自动回退、出错时告诉用户发生了什么以及如何恢复。界面遵循标准 GTK4 外观，提供完整的键盘操作与简体中文/英文界面，并以 GPL-3.0-or-later 开放源代码。

一句话版本：

> 一个遵循标准 GTK4 风格、默认硬解、可诊断、可回退的轻量 Linux 播放器。

---

## 2. 产品原则

| 原则 | 含义 | 对实现的约束 |
| --- | --- | --- |
| **轻量** | 不引入第二套多媒体栈，不默认加载媒体库/插件系统/网络服务 | MVP 只依赖 GTK4 + GStreamer；不引入 libmpv/libVLC/libadwaita |
| **高效** | 默认走硬件解码和零拷贝渲染；避免不必要的 CPU 拷贝与 UI 重绘 | `AUTO` 硬解、`gtk4paintablesink`、Wayland DMABuf 优先；UI 不做逐帧轮询 |
| **流畅** | 播放线程不阻塞主循环；控件自动隐藏但不影响键盘与无障碍 | GStreamer 回调编组到主上下文；列表/进度更新节流 |
| **原生** | 只用标准 GTK4 控件、主题与 CSS class；跟随系统外观 | 不自绘播放器皮肤；不硬编码颜色；支持高对比度与文本缩放 |
| **可诊断** | 缺插件、硬解失败、文件损坏都有可操作提示 | 统一错误模型；显示实际解码器；不静默退出 |
| **可回退** | 硬解失败只回退一次软件解码，并保留位置 | 记录失败元素；不无限重试；不假装“已硬解” |
| **可维护** | 接口隔离后端，模块边界清晰，测试可在无头环境运行 | `core` 不依赖 GTK；后端可替换；无头 `fakesink` 测试 |
| **开放** | GPL-3.0-or-later；不复制上游实现；依赖许可证清晰 | SPDX 头；无专有代码；编解码器由系统提供 |

---

## 3. 目标

### 3.1 产品目标

- **G1 可靠播放**：本地常见音视频格式（H.264、HEVC、VP9、AV1、MP3、AAC、FLAC、Opus 等）能打开、播放、暂停、seek、停止。
- **G2 默认硬解**：在 Intel/AMD VA-API、NVIDIA NVDEC、V4L2 可用的机器上，默认由 GStreamer 自动选择硬件解码；用户可强制软件解码。
- **G3 零拷贝渲染**：在 Wayland + GTK ≥ 4.14 + `gtk4paintablesink` 环境优先使用 DMABuf；X11/NVIDIA 允许 GL/拷贝路径，但必须在文档中说明。
- **G4 原生体验**：标准 GTK4 布局、HeaderBar、Overlay、Revealer、ListView、ShortcutsWindow；跟随系统主题与动画设置。
- **G5 双语**：英文源字符串 + 完整 `zh_CN` 翻译；所有用户可见文本可提取、可测试。
- **G6 可诊断**：错误页包含原因、建议动作、可复制的诊断信息；信息页显示容器/编码/分辨率/实际解码器。
- **G7 可安装/可卸载**：Meson 安装到 `/usr/local`（开发）或发行版前缀；desktop/metainfo/schema/图标/翻译生效；卸载无残留。

### 3.2 工程目标

- **E1** 干净目录 `meson setup` + `meson compile` 可重复通过。
- **E2** `core` 不出现 `using Gtk`；UI 不出现 `Gst.*` 类型。
- **E3** 播放状态只有一个来源（`PlayerController`/`PlayerState`），UI 不维护第二套播放状态。
- **E4** 所有 GStreamer 回调在主上下文派发；退出顺序明确。
- **E5** 无头环境可用 `fakesink` 验证解码器选择与回退。
- **E6** 每个用户可见字符串都在 `POTFILES.in` 覆盖范围内。

---

## 4. 目标用户与场景

| 用户 | 场景 | 关键诉求 |
| --- | --- | --- |
| 桌面 Linux 用户 | 双击视频/音频文件，快速观看 | 启动快、默认能播、硬解省电 |
| 笔记本用户 | 1080p/4K 视频、长时间播放 | 低 CPU、低风扇噪音、少掉帧 |
| 字幕/多音轨用户 | MKV 多语言、外挂 SRT | 轨道切换清楚、字幕开关可发现 |
| 键盘用户/无障碍用户 | 不用鼠标完成播放控制 | 全操作有快捷键、焦点可见、屏幕阅读器可读 |
| 中文用户 | 系统语言为简体中文 | 菜单、错误、设置完整翻译，不截断 |
| 发行版打包者 | 构建、安装、依赖声明 | 依赖明确、无网络构建、安装路径标准 |
| 贡献者 | 修改播放后端或 UI | 模块边界清晰、文档可执行、测试可复现 |

**主要平台**：Linux 桌面，Wayland 优先（niri/GNOME/KDE 等），X11 为兼容路径。
**不在 MVP 平台范围**：Windows、macOS、移动端、嵌入式专有系统。

---

## 5. MVP（v0.1）范围

MVP 的定义是“可日常播放本地文件的最小完整体验”，不是“功能演示”。

### 5.1 Must（必须）

| 能力 | 说明 |
| --- | --- |
| 打开媒体 | 文件对话框、命令行参数、拖放；最近文件列表 |
| 基本播放 | 播放/暂停/停止、seek、音量/静音、全屏 |
| 播放列表 | 添加、移除、上移/下移、上一项/下一项、当前项高亮 |
| 轨道与字幕 | 音轨切换、内嵌/外挂字幕、字幕开关、倍速 0.5×–2.0× |
| 硬解 | 默认自动；强制软件；失败自动回退一次；当前解码器可见 |
| 错误处理 | 缺插件、缺 sink、解码失败、文件损坏均有可操作提示 |
| 双语 | `zh_CN` 与英文界面；关键流程无未翻译串 |
| 桌面集成 | GSettings、desktop、metainfo、图标、安装/卸载 |
| 键盘 | 播放、seek、音量、全屏、打开、列表、退出等完整快捷键 |

### 5.2 Should（应该，MVP 后段）

- 续播（按 URI 记忆位置）、截图、媒体信息页、OSD、快捷键窗口。
- 窗口尺寸/最大化/列表可见性/音量持久化。
- 播放列表文件（M3U）导入/导出。
- 基础 MPRIS2（播放状态、元数据、控制）。

### 5.3 Could（后续版本）

- 章节、A-B 循环、逐帧、画面比例/裁剪/旋转、去隔行开关。
- 随机/重复、后台音频播放、系统休眠抑制。
- HTTP/HTTPS/HLS 网络流与缓冲 UI。
- 可选 libadwaita 自适应布局。

### 5.4 Won't（MVP 明确不做）

| 非目标 | 原因 |
| --- | --- |
| 媒体库索引、标签编辑、封面墙 | 与“轻量播放器”目标冲突，工作量大 |
| DLNA/UPnP、投屏、流媒体服务 | 网络与设备发现复杂度高，非核心 |
| DVD/Blu-ray 菜单 | 需要额外导航与解密生态，MVP 不做 |
| 视频滤镜、均衡器、转码 | 属于编辑/处理工具，不是播放器 MVP |
| 插件系统/libpeas | ABI 与生命周期成本高；先用模块边界 |
| libmpv/libVLC 第二后端 | 维护两套栈，违背轻量目标 |
| 捆绑编解码器/DRM 绕过 | 许可证、专利、法律与体积风险 |
| 移动端/自适应 UI | 先做好桌面 GTK4 |
| 自研视频 sink | 使用 `gtk4paintablesink`，不自研 GstBaseSink |

---

## 6. 成功标准

### 6.1 v0.1 发布门槛（摘要，详见 TESTING）

1. 干净目录构建通过：`rm -rf build && meson setup build --prefix=/usr/local && meson compile -C build`。
2. 启动 3 秒内显示主窗口；空闲 RSS < 100 MB（按实测记录调整）。
3. 在 Intel VA-API + Wayland 真机播放 1080p H.264/HEVC 默认硬解；信息页显示实际解码器。
4. 强制软件解码可播；硬解失败自动回退一次且不崩溃；缺 `gtk4paintablesink` 有安装提示。
5. 播放/暂停/seek/音量/倍速/全屏/列表/字幕/音轨可用。
6. `LANG=zh_CN` 主流程无未翻译串；`msgfmt --check` 通过。
7. desktop/metainfo/schema/图标安装后生效；`DESTDIR` 安装与卸载演练通过。
8. 20 次打开/关闭、20 次切文件无崩溃/明显泄漏；SPDX 合规。

> 以上 v0.1 门槛已于 2026-12-07 通过；具体命令、结果与剩余限制见 [TESTING.md](TESTING.md) §6.2/§11 和根 README。

### 6.2 质量指标（目标值）

| 指标 | 目标 | 说明 |
| --- | --- | --- |
| 启动到窗口 | ≤ 3 s | 冷启动，含 GStreamer 初始化 |
| 空闲内存 | < 100 MB RSS | 空状态，不含视频 |
| 1080p 播放 CPU | 硬解明显低于软解 | 参考实测约 40% 节省，按环境记录 |
| 4K HEVC 10-bit | 可播放、不严重掉帧 | 零拷贝路径优先 |
| 长播内存增长 | 5 min 增长 < 20 MB | 记录环境 |
| 崩溃 | 0（MVP 冒烟矩阵） | 20 次开关/切文件 |
| 未翻译关键串 | 0 | 主流程 + 错误/设置/快捷键 |

> 指标不是营销承诺。不同 GPU、驱动、合成器、分辨率会显著影响结果；发布说明必须写明实测环境与未验证平台。

---

## 7. 约束与假设

- **技术栈固定**：GTK4 + Vala + GStreamer 1.x；不引入 Qt、Electron、libmpv。
- **最低版本**：GTK ≥ 4.14（DMABuf/GraphicsOffload 路径），建议 4.16+；GStreamer ≥ 1.26（stream-id 切换与 missing-plugin 错误）；Meson ≥ 0.61。
- **运行时依赖**：`gst-plugin-gtk4` 提供 `gtk4paintablesink`，缺失时视频无法嵌入；不退回 `autovideosink`。
- **编解码器**：由系统 GStreamer 插件提供；MediaL 不捆绑，不承诺“所有格式开箱即播”。
- **Wayland 优先**：X11 下 GTK4 不使用 EGL，DMABuf 零拷贝不可用；接受 GL/拷贝路径。
- **许可证**：GPL-3.0-or-later；依赖需兼容；不复制 GPL-2.0-only 或专有代码。
- **当前安装范围**：门禁通过后已安装到 `/usr/local`（MediaL 0.1.0，ADR-016）；发行版打包、Flatpak 与系统级回滚仍属后续发布工作。

---

## 8. 交付物与分支策略

- 每个任务在独立 worktree/分支完成，提交信息遵循 CODING_STYLE。
- 规划/骨架任务（M0，已完成）交付：文档集、可构建模块骨架、README 更新、干净构建日志、提交哈希。
- 播放实现按 ROADMAP 的 M1–M4 拆分，UI、后端、库/设置、测试可并行；共享文件（`meson.build`、schema、POTFILES）由集成者统一修改。
- 合并前必须通过构建与相关测试；不得把大体积测试素材提交到仓库。

---

## 9. 主要风险（概览）

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| `gtk4paintablesink` 缺失或发行版未打包 | 视频无法嵌入 | 运行时探测、包名提示、打包 depends、Flatpak 内置 |
| 硬解驱动差异（Intel/AMD/NVIDIA/V4L2） | “本机能播、别人不能” | 自动 + 回退 + 用户覆盖 + 解码器可见 + 测试矩阵 |
| GstPlay API 标记 unstable | 升级回归 | `PlayerController` 隔离；保留 playbin3 后端演进路径 |
| GStreamer rank/插件缺失 | 格式打不开 | missing-plugin 错误、依赖文档、不捆绑 |
| X11 无 EGL/零拷贝失效 | 4K 性能下降 | Wayland 优先；文档说明；性能验收区分平台 |
| 范围蔓延 | MVP 延期 | PROJECT_PLAN 非目标 + ROADMAP 门禁 |
| 翻译漂移/硬编码 | 中文界面破损 | POTFILES、`msgfmt --check`、字符串冻结 |
| 许可证污染 | 分发风险 | 禁止复制代码、SPDX、评审清单 |

详细风险矩阵见 [research/players.md](research/players.md) 第 6 节与 [TESTING.md](TESTING.md)。

---

## English summary

MediaL aims to be a lightweight, efficient and smooth GTK4 media player for Linux. The product principles are: stay small (GTK4 + GStreamer only), prefer hardware decoding and zero-copy rendering, keep the main loop responsive, look native, make failures diagnosable and recoverable, and remain GPL-3.0-or-later. MVP v0.1 covers local playback, playlist, seek/volume/speed/fullscreen, tracks and subtitles, automatic hardware decoding with one software fallback, actionable errors, `zh_CN`/English UI, GSettings and desktop integration. It explicitly excludes media-library indexing, streaming services, DVD/Blu-ray menus, filters, plugins, transcoding, DRM bypass, bundled codecs and alternative backends. Success is measured by a clean build, a 3-second window startup, real VA-API/Wayland playback, a passing test matrix, complete translations and a reproducible install/uninstall rehearsal. As of 2026-12-07 those v0.1 gates passed and MediaL 0.1.0 is installed in `/usr/local`.

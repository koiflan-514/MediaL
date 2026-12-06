# MediaL 架构决策记录（ADR）

> 状态：基线
> 日期：2026-12-06
> 格式：每条决策包含背景、决定、后果、被否决方案
> 规则：新增架构取舍必须追加 ADR，不覆盖历史；代码/文档与 ADR 冲突时先修正 ADR

---

## 索引

| ID | 决策 | 状态 |
| --- | --- | --- |
| ADR-001 | 许可证采用 GPL-3.0-or-later | 已接受 |
| ADR-002 | 技术栈 GTK4 + Vala + Meson | 已接受 |
| ADR-003 | 播放后端采用 GStreamer + GstPlay | 已接受 |
| ADR-004 | 视频输出强制 `gtk4paintablesink` | 已接受 |
| ADR-005 | 硬解默认自动 + 一次软件回退 | 已接受 |
| ADR-006 | MVP 纯 GTK4，不引入 libadwaita | 已接受 |
| ADR-007 | 模块化骨架，core 不依赖 GTK | 已接受 |
| ADR-008 | 播放列表使用 GListModel | 已接受 |
| ADR-009 | gettext + 英文源串 + `zh_CN` | 已接受 |
| ADR-010 | 开发前缀 `/usr/local`，本阶段不安装 | 已被 ADR-016 取代 |
| ADR-011 | MVP 不做插件系统/媒体库/第二后端 | 已接受 |
| ADR-012 | 最低 GTK 4.14、GStreamer 1.26 | 已接受 |
| ADR-013 | 错误模型与诊断信息一等公民 | 已接受 |
| ADR-014 | seek 使用 flushing + accurate，位置更新带过期过滤 | 已接受 |
| ADR-015 | 保留 Vala，暂不迁移到 C23/Rust | 已接受 |
| ADR-016 | 门禁通过后发布到 `/usr/local` | 已接受 |

---

## ADR-001：许可证采用 GPL-3.0-or-later

**背景**：项目要求开源；参考的播放器多为 GPL-2.0+/GPL-3.0+/LGPL。需要与 GTK/GStreamer 生态兼容，并允许未来分发。

**决定**：MediaL 以 **GPL-3.0-or-later** 发布；所有源文件使用 SPDX 头；依赖保持兼容；不复制 GPL-2.0-only/专有代码。

**后果**：
- 可与 GPL-3.0+、GPL-2.0+、LGPL、MIT/BSD/ISC、Apache-2.0（单向）组合。
- 分发时需提供许可证文本与对应源码获取方式。
- `gst-plugin-gtk4`（MPL-2.0）可链接/分发；`gst-libav`/FFmpeg 的许可按发行版构建而定。
- 编解码器不捆绑，避免专利/许可风险。

**否决**：MIT/Apache-2.0（与部分 GPL 参考/生态不匹配）；GPL-2.0-only（与 GPL-3 代码不兼容）。

---

## ADR-002：技术栈 GTK4 + Vala + Meson

**背景**：需求明确 GTK4 + Vala；需要轻量、原生、可维护的 Linux 桌面应用。

**决定**：UI 用 GTK4（≥ 4.14），语言 Vala（随发行版，实测 0.56.19），构建 Meson/Ninja，i18n gettext。

**后果**：
- 与 GNOME 生态一致，GObject 信号/属性/`GListModel` 自然集成。
- Vala 生成的 C 可读；但个别新 API 的 vapi 可能滞后，需要版本锁定/`extern` 补齐。
- 不使用 Rust/Python/Qt，减少运行时与体积。

**否决**：Rust + gtk-rs（可行但偏离需求）；Python + PyGObject（运行时与启动开销）；Qt/Kirigami（非 GTK）。

---

## ADR-003：播放后端采用 GStreamer + GstPlay

**背景**：需要覆盖常见格式、硬解、字幕/音轨、seek/倍速、错误/缓冲；同时保持代码量小。

**决定**：v1 使用 **GStreamer 1.x + `GstPlay`（`gstreamer-play-1.0`）**，底层 `playbin3`；用 `PlayerController` 接口隔离，UI 不直接持有 `GstPlay`。

**后果**：
- 用较少代码获得状态/错误/缓冲/EOS/轨道/截图 API；Vala 绑定可用。
- GstPlay 官方标记 unstable；升级需回归。接口隔离允许未来换成显式 playbin3。
- Vala 不能实现 `GstPlay.VideoRenderer`，需对 playbin3 直接设 `video-sink`。
- 不引入 libmpv/libVLC，避免第二套栈。

**否决**：libmpv（GLArea/EGL/事件桥接复杂，违背轻量/单一栈）；libVLC（体量大、嵌入/硬解控制弱）；直接 playbin3 自建（MVP 工作量大；作为 Phase 2 演进）。

---

## ADR-004：视频输出强制 `gtk4paintablesink`

**背景**：GTK4 没有稳定 API 挂接外部视频 surface；`autovideosink` 在本机会选 `xvimagesink` 并另开窗口；`waylandsink`/`glimagesink` 也不能直接嵌入控件。

**决定**：
- 视频输出使用 `gst-plugin-gtk4` 的 **`gtk4paintablesink`**，取 `paintable` 交给 `Gtk.Picture`。
- 它是**运行时依赖**，不进入编译期链接；启动时探测。
- 缺失时提示安装 `gst-plugin-gtk4`，允许音频继续；**不回退 `autovideosink`**。
- 不在 MVP 自研 GstBaseSink。

**后果**：
- Wayland + GTK ≥ 4.14 可走 DMABuf 零拷贝；X11/NVIDIA 走 GL/拷贝。
- 打包必须声明运行时依赖；Flatpak 需确认/内置。
- 首帧可能有 GL/DMABuf 初始化延迟。
- 未来若插件不可用，可评估 appsink → `Gdk.MemoryTexture` 兜底（每帧拷贝，非默认）。

**否决**：`autovideosink`（另开窗口）；`waylandsink`/`glimagesink`（不能嵌入）；自研 sink（MVP 成本过高）。

---

## ADR-005：硬解默认自动 + 一次软件回退

**背景**：硬编码 `vaapi` 会在 AMD/NVIDIA/V4L2 上失效；硬解声明 caps ≠ 驱动一定支持；用户需要“省电”默认值，但不能因硬解失败无法播放。

**决定**：
- 默认 `HardwareDecodingMode.AUTO`，由 `decodebin3` 按 rank/caps 选择。
- 设置提供“自动/关闭”；覆盖项（VA-API/NVDEC/V4L2）只显示实际可用者。
- 回退分层：
  1. caps/profile 不匹配 → decodebin3 选软件；
  2. 初始化失败 → decodebin3 尝试下一候选；
  3. 运行中失败 → 应用层保存位置、只降权失败元素、软件重试**一次**、恢复位置。
- 信息页显示实际解码器与硬/软标记；不误报。

**后果**：
- Intel/AMD 默认 VA；NVIDIA/V4L2 在对应平台自动生效。
- 需要错误注入测试与平台矩阵。
- 不承诺“所有平台硬解/零拷贝”。

**否决**：全局强制 VA-API；硬解失败无限重试；失败后静默；全局禁用 VA 插件。

---

## ADR-006：MVP 纯 GTK4，不引入 libadwaita

**背景**：需求写“标准 GTK4 样式”；libadwaita 提供 GNOME HIG 组件但增加依赖，非 GNOME 桌面可能突兀。

**决定**：MVP 只用 GTK4（HeaderBar、Overlay、Picture、Revealer、Popover、ListView、ShortcutsWindow），空状态/Toast 用 `Revealer`/普通控件实现；设置用普通 Window + Stack。

**后果**：
- 依赖少、外观跟随系统主题；符合字面需求。
- 需要自己实现 3–4 个复用小组件；自适应能力弱。
- 0.2 可评估可选 libadwaita 外观层，但不得破坏纯 GTK4 基线。

**否决**：AdwApplicationWindow/AdwOverlaySplitView（MVP 依赖与外观取舍）；同时链接两套 UI。

---

## ADR-007：模块化骨架，core 不依赖 GTK

**背景**：参考 Clapper 的三层拆分与 Amberol 的消息传递；需要可测试、可替换后端。

**决定**：
- `src/core/`：接口/枚举/值对象/错误/硬解策略/最小 sink 探测；**不依赖 GTK**。
- `src/settings/`：GSettings 封装；`src/library/`：`GListModel` 播放列表与最近文件；`src/ui/`：GTK 控件；`application` 为组合根。
- 真实 GStreamer 播放管线放 `src/backend/gst/`（M1），UI 不直接使用 `Gst.*`。
- `core` 中允许一个只查询注册表的 `GstSinkProbe`；它不是播放管线。

**后果**：
- 核心可无头测试；UI 可注入 fake 播放器。
- 需要维护接口与依赖规则；评审检查 `using Gtk`/`Gst.`。
- 未来后端替换不影响 UI。

**否决**：单文件应用；UI 直接调 GstPlay；把播放管线放 core。

---

## ADR-008：播放列表使用 GListModel

**背景**：GTK4 `ListView`/`DropDown` 需要 `GListModel`；Clapper/Amberol 均以队列为模型。

**决定**：`PlaylistModel` 实现 `GLib.ListModel`，内部用 `GLib.ListStore`，转发 `items_changed`；提供 append/insert/remove/move/clear/当前索引。

**后果**：
- 直接绑定 `Gtk.ListView`/`SingleSelection`；模型可单测。
- `move` 用 remove+insert 实现（MVP 不引入额外依赖）。
- 当前项/选择状态由模型与 `SingleSelection` 协同，需测试边界。

**否决**：`Gtk.ListBox` 手工管理行（难绑定、难测试）；把列表状态放 UI。

---

## ADR-009：gettext + 英文源串 + `zh_CN`

**背景**：需求支持中英文；GNOME 生态使用 gettext；参考项目均有 `zh_CN`。

**决定**：
- gettext domain `medial`；英文为源语言；交付完整 `zh_CN`。
- `_()`/`ngettext()`；`POTFILES.in` 显式列出文件；desktop/metainfo/schema 用 ITS/merge。
- `Config.GETTEXT_PACKAGE`/`LOCALEDIR` 由 Meson 生成；启动时初始化 gettext。

**后果**：
- 与 GNOME/发行版翻译流程一致；`msgfmt --check` 可 CI。
- 新增文件必须同步 POTFILES；Vala 提取依赖 gettext 版本。
- MVP 不提供运行时热切换；语言跟随系统，重启生效。

**否决**：硬编码中文/英文；只做中文；运行时自研翻译表。

---

## ADR-010：开发前缀 `/usr/local`，本阶段不安装（被 ADR-016 取代）

**背景**：当前任务只要求构建+骨架；安装到系统属于后续发布门禁，且不应污染包管理器。

**决定**：
- 开发构建 `--prefix=/usr/local`；文档给出安装/卸载步骤。
- 本阶段**不执行** `meson install`/`sudo`；不安装系统包。
- 构建目录运行用 `GSETTINGS_SCHEMA_DIR=build/data` 测试真实设置。

**后果**：
- 构建可复现、无系统副作用。
- 安装验证留到 v1.0：DESTDIR 暂存、desktop/schema/图标/翻译检查、真机冒烟。
- 用户配置/最近文件在 `~/.config`、`~/.local/share/medial`，卸载默认不删。

**否决**：直接安装到 `/usr`（污染系统、难回滚）；把 schema 硬编码到 build 目录。

---

## ADR-011：MVP 不做插件系统/媒体库/第二后端

**背景**：参考项目功能面很宽（Haruna/VLC/Totem），容易范围蔓延。

**决定**：MVP 明确不做媒体库索引、标签编辑、DLNA/投屏、DVD/BD 菜单、滤镜/EQ、插件系统、转码、DRM、捆绑编解码器、libmpv/libVLC 后端。

**后果**：
- 聚焦“打开-播放-控制-诊断”。
- 插件/媒体库/网络流留到 v0.2+ 评估；保留模块边界，不预留 ABI。
- 需求/路线图以非目标表为门禁。

**否决**：先做插件系统/媒体库再补播放（本末倒置）。

---

## ADR-012：最低 GTK 4.14、GStreamer 1.26

**背景**：DMABuf 导入需要 GTK ≥ 4.14；`set_audio_track_id`/`set_subtitle_track_id`/`MISSING_PLUGIN` 需要 GStreamer 1.26；过旧版本增加兼容负担。

**决定**：构建要求 `gtk4 >= 4.14`、`gstreamer-1.0 >= 1.26`、`gstreamer-play-1.0 >= 1.26`；建议 GTK 4.16+。Meson ≥ 0.61。

**后果**：
- 可使用 `Gtk.FileDialog`、`GraphicsOffload`、DMABuf、stream-id 切换、missing-plugin 分类。
- 老旧发行版需升级或自行构建；README/BUILD 写明。
- 新 API 用运行时/版本宏检测，避免不必要抬高。

**否决**：GTK 4.10（无 DMABuf 路径）；GStreamer 1.20/1.22（轨道 API 与错误分类不足）。

---

## ADR-013：错误模型与诊断信息一等公民

**背景**：播放器最大风险是运行环境（缺插件/驱动差异），不是 UI 功能；Showtime 缺 sink 直接退出是反面案例。

**决定**：
- 统一 `PlayerErrorCode`/`PlayerErrorInfo`；后端映射 GStreamer 错误，UI 不解析原始字符串。
- 错误页提供重试/软件解码/打开其他/复制诊断；不销毁窗口、不静默退出。
- 诊断包含版本、会话、实际解码器、sink 类型、脱敏 pipeline dump；默认不打印完整路径。
- `gtk4paintablesink` 缺失是可恢复错误（音频继续），不是进程退出。

**后果**：
- 用户能自助修复/反馈；测试需覆盖错误注入。
- 后端需维护错误映射与诊断字段。
- 日志/隐私需谨慎（路径脱敏）。

**否决**：直接 `sys.exit(1)`；只显示 GStreamer 原始错误；把诊断藏在 `GST_DEBUG`。

---

## ADR-014：seek 使用 flushing + accurate，位置更新带过期过滤

**状态**：已接受
**日期**：2026-12-07

**背景**：进度条 seek 的用户感知延迟达 0.57–0.94 s，且松手后进度条会被旧位置回拉。基准（[PERFORMANCE.md](PERFORMANCE.md)）表明：playbin3 的非 flushing seek 会先排空已排队 buffer，再让目标位置生效；`GstPlay` 的 100 ms 位置更新在 seek 后仍可能描述旧位置；后端还在每次 `PAUSED/PLAYING` 状态变化时遍历 playbin3 子树刷新解码器。

**决定**：
- `seek_pipeline()` 统一使用 `Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE`；解码在流线程完成，`gst_element_seek()` 立即返回。
- 交互式 seek 以 30 ms 窗口合并，只保留最后一个绝对目标；250 ms 内重复相同目标不再重发。
- seek 后 2 s 内丢弃明显偏离目标的旧 `position_updated`，到达目标即解除；相同位置值去重。
- 解码器信息只在 `media_info_updated` 时刷新，不再随状态变化遍历管线树。
- `duration_changed`、视频尺寸变化只在值实际改变时发出。

**后果**：
- 1080p 长 GOP 的 seek 到目标帧中位延迟从 ~842 ms 降到 ~1.5 ms（关键帧目标），GOP 中间目标为 129–232 ms；4K 长 GOP 为 217–250 ms（集成复测最差 315.8 ms，目标集更长）。
- 主线程单次 `seek()` 阻塞 ≤1.5 ms；无过期位置上报；启动、RSS、掉帧无回退。
- 验收分离两个口径：`seek()` 调用耗时（后端/主线程）与 seek 到帧（含 GStreamer/GOP 解码）；后者不是代码延迟。
- accurate seek 仍要解码到目标；若产品需要“拖动中即时预览”，应在 UI 层加 keyframe 预览 seek，松手后再 accurate 提交。

**否决方案**：
- 保持非 flushing seek：延迟由队列深度决定，与目标无关，无法满足进度条交互。
- 只改用 keyframe seek：快但位置不准确，字幕/关键帧依赖会错位。
- 把 seek 放到独立线程：`gst_element_seek()` 的同步部分只有毫秒级，真正的耗时为流线程解码；额外线程会增加管线生命周期与线程安全复杂度。
---

## ADR-015：保留 Vala，暂不迁移到 C23/Rust

**状态**：已接受
**日期**：2026-12-07
**证据**：[LANGUAGE_EVALUATION.md](LANGUAGE_EVALUATION.md)、`benchmarks/lang-eval-2026-12-07/`

**背景**：用户反馈交互不够流畅、鼠标操作偏少、进度条改动延迟明显，并提出在 Vala 前端/后端性能不足时考虑现代 C23 或 Rust。需要判断是否应重写，而不是凭语言偏好做决定。

**决定**：

- 保留 Vala + GTK4 + GStreamer 的 UI 与后端，不重写。
- C23 不作为迁移目标：GCC 已默认 C23，Vala 生成的 C 也可用 `-std=c23` 构建；为 C23 手写 GObject 样板没有性能或安全收益。
- Rust 仅作为**条件性备选**：只有当应用自有代码出现可测量热点（例如 1080p 播放中 >10% CPU 且 profiler 指向 Vala 生成代码）、UI 卡顿 >50 ms 归因于 Vala、或出现无法绕过的 GstPlay/vapi 阻塞时，才按“先后端、后 UI”的分阶段方案评估。
- 当前投入转向可测量的交互/播放打磨：seek 策略（拖动预览/自适应去抖/释放时 accurate）、鼠标操作补齐、位置更新与重绘预算；保留 `PlayerController` 契约作为未来迁移的隔离层。

**后果**：

- 避免 3–6 人月（估算）的全量重写及对应回归风险；发行版打包保持 `valac` + 系统 GTK/GStreamer。
- 仍需承担 Vala vapi 滞后、GstPlay unstable 的维护风险；已由 `PlayerController` 隔离和 ADR-003 的 playbin3 演进路径缓解。
- 如果未来触发迁移，必须先有 A/B 数据与回退开关；不得为了换语言而重写。

**否决**：

- 立即全量 Rust 重写：无性能证据，成本与回归风险高；gtk-rs/gstreamer-rs 与 GstPlay 绑定可用但不自动带来收益。
- 迁到 C23：需手写约 6 万行等价的 GObject C 样板，失去 Vala 的样板生成与部分编译期检查，且不解决延迟问题。
- 只迁 UI 或只迁后端但不做 A/B：无法证明收益，且混合语言增加构建/调试/打包复杂度。

---

## ADR-016：门禁通过后发布到 `/usr/local`

**状态**：已接受
**日期**：2026-12-07
**证据**：[../README.md](../README.md)、[TESTING.md](TESTING.md) §9、`DESTDIR` 暂存树与安装后启动记录。

**背景**：ADR-010 规定骨架阶段不安装到系统。集成任务要求在全部门禁通过后更新本机 `/usr/local` 安装，并用安装后的二进制做启动验证；用户也明确要求体验可用的最新版本。

**决定**：
- 先完成干净构建、`meson test`（含解码矩阵与 UI 回归）、真机交互/seek 复测与响应式检查，任何一项失败都不推送、不安装。
- 用本机 SSH 身份将 `main` 快进推送到 `git@github.com:koiflan-514/MediaL.git`，不使用 force；推送后比对本地与 `origin/main` 哈希。
- 安装前先用 `DESTDIR=/tmp/opencode/medial-stage meson install -C build` 校验文件树、desktop/AppStream/schema 与翻译；再用 `sudo meson install -C build` 安装到 `/usr/local`。
- 只写应用自身文件（二进制、desktop、metainfo、schema、图标、en/zh_CN 翻译），不改其他系统配置；卸载使用 `sudo ninja -C build uninstall`。

**后果**：
- 本机 `medial` 命令与桌面项来自最新 `main`；ADR-010 的“本阶段不安装”不再适用。
- 安装不是发行版包：系统升级/包管理器不会跟踪，回滚需保留旧二进制或重新安装。
- 用户配置与续播位置仍在 `~/.config` / `~/.local/share/medial`，卸载默认不删除。

---

## 新增 ADR 模板

```markdown
## ADR-0XX：标题

**状态**：提议/已接受/已废弃/被取代
**日期**：YYYY-MM-DD

**背景**：问题、约束、相关实测/文档。

**决定**：具体做法（可执行、可验收）。

**后果**：正面/负面/需要跟进的事项。

**否决方案**：方案与原因。
```

---

## English summary

The ADRs record the durable choices behind MediaL: GPL-3.0-or-later; GTK4 + Vala + Meson; GStreamer with GstPlay/playbin3 behind a backend-neutral `PlayerController`; mandatory `gtk4paintablesink` as a runtime plugin with no `autovideosink` fallback; automatic hardware decoding with profile/initialization fallback and one application-level software retry; flushing accurate seeks with 30 ms coalescing, stale-position filtering and no synchronous waiting on the GTK main loop; pure GTK4 without libadwaita for MVP; a GTK-free core with settings/library/UI modules and a future `src/backend/gst`; a `GListModel` playlist; gettext with English source strings and `zh_CN`; development prefix `/usr/local`; explicit MVP non-goals (plugins, media library, second backend, bundled codecs); minimum GTK 4.14/GStreamer 1.26; a first-class, diagnostic error model that never silently exits; a decision to keep Vala with GTK4/GStreamer rather than rewrite to C23 or Rust without measured evidence (ADR-014 for seek, ADR-015 for language, with the full evaluation in `LANGUAGE_EVALUATION.md`); and installation to `/usr/local` after the gates (ADR-016).

# MediaL 架构设计

> 状态：v0.1 实现基线（M1 已落地；2026-12-07 更新 seek/位置与安装状态，ADR-014/016）
> 日期：2026-12-06（2026-12-07 更新）
> 关联：[DECISIONS.md](DECISIONS.md)、[REQUIREMENTS.md](REQUIREMENTS.md)、[research/gstreamer.md](research/gstreamer.md)

---

## 1. 架构目标

1. **UI 与播放后端解耦**：UI 只依赖 MediaL 自己的接口、枚举和值对象，不直接持有 `GstPlay`、`Gst.Element` 或 `Gst.Pipeline`。
2. **`core` 不依赖 GTK**：核心模块可在无显示环境编译/测试；GTK 只出现在 `ui` 与 `main`/`application`。
3. **单一状态源**：播放状态、位置、时长、音量、倍率、错误只在 `PlayerController` 实现中维护；UI 只读并渲染。
4. **线程安全**：所有 GTK 操作在主上下文；GStreamer 回调经 `SignalAdapter`/`GLib.Idle` 编组后再发信号。
5. **可替换后端**：M1 用 GstPlay/playbin3；若 GstPlay 出现阻塞问题，可在 `src/backend/gst/` 内切换到显式 playbin3，而 UI 不变。
6. **可诊断**：sink/插件探测、实际解码器、错误分类都是一等公民，而不是调试日志里的偶然信息。

---

## 2. 模块与依赖

### 2.1 当前目录

```text
src/
├── main.vala                         # gettext + Gst.init + Application.run
├── application.vala                  # 组合根：Settings/Probe/Player/模型/MainWindow
├── config.vala.in                    # Meson 生成 APP_ID/VERSION/GETTEXT_PACKAGE/LOCALEDIR
├── core/
│   ├── player-state.vala             # PlayerState + 辅助函数
│   ├── media-info.vala               # MediaInfo + 时间格式化
│   ├── track-info.vala               # TrackInfo（音轨/字幕轨道值对象）
│   ├── player-error.vala             # PlayerErrorCode + PlayerErrorInfo
│   ├── hardware-decoding.vala        # HardwareDecodingMode + SinkProbeResult + SinkProbe/NullSinkProbe
│   ├── player-controller.vala        # PlayerController 接口与信号契约
│   ├── placeholder-player-controller.vala
│   └── gst-sink-probe.vala           # 仅查询注册表，不创建管线
├── backend/gst/
│   ├── gst-player-controller.vala    # GstPlay/playbin3 实现、seek、软解回退
│   ├── video-surface.vala            # gtk4paintablesink 探测/创建、GdkPaintable
│   ├── hardware-decoder-policy.vala  # 自动/关闭/失败元素降权
│   ├── media-probe.vala              # 容器/编码/轨道/实际解码器
│   └── gst-initializer.vala          # Gst.init、rank/调试环境准备
├── ui/
│   ├── main-window.vala              # HeaderBar + Overlay + Revealer + 动作/快捷键
│   ├── player-view.vala              # Gtk.Stack + Gtk.Picture/状态页
│   ├── controls.vala                 # 控制栏（含 Compact 两行布局）
│   ├── playlist-panel.vala           # Gtk.ListView + Gtk.SingleSelection
│   ├── media-info-window.vala        # 媒体信息窗口
│   ├── settings-window.vala          # 设置窗口
│   ├── shortcuts-window.vala         # 快捷键窗口（含 Mouse 页）
│   └── ui-utils.vala                 # 共享控件/格式化辅助
├── library/
│   ├── playlist-model.vala           # GListModel 实现
│   └── recents.vala                  # 最近文件（GSettings 持久化）
└── settings/
    ├── settings.vala                 # GSettings 类型化封装（schema 缺失时降级）
    └── position-store.vala           # 按 URI 保存/恢复续播位置
```

### 2.2 后端与占位实现

M1 的 `GstPlayerController` 已接入产品，文件与职责见 2.1 的 `src/backend/gst/`；`PlaceholderPlayerController` 只保留给无 GStreamer 环境的测试/注入。**架构约束是“core 不依赖 GTK”，不是“core 绝对不出现任何 GStreamer API”。** 真实播放管线必须位于 `backend`，不得进入 `ui`。

### 2.3 依赖规则

| 模块 | 允许依赖 | 禁止依赖 | 说明 |
| --- | --- | --- | --- |
| `core` | GLib、Gio、最小 GStreamer 探测 | GTK、`ui`、`library`、`settings` | 接口/枚举/值对象；可无头测试 |
| `settings` | GLib、Gio（GSettings） | GTK、GStreamer、`ui` | 只读写配置 |
| `library` | `core`、`settings`、Gio | GTK（模型本身）、GStreamer | `GListModel` 是 Gio 接口，不是 GTK |
| `ui` | GTK4、`core`、`library`、`settings` | 直接 `Gst.*`、直接 `GstPlay` | 只发命令/渲染状态 |
| `backend/gst` | `core`、GStreamer、GTK（仅 sink 表面） | `ui` 的具体控件 | 实现 `PlayerController` |
| `application` | 全部 | — | 组合根，负责装配与生命周期 |

**Lint 级规则**：
- `src/core/**` 中出现 `using Gtk` 或 `Gtk.` 即失败（代码评审硬规则）。
- `src/ui/**` 中出现 `Gst.`（除注释/文档）即失败；sink 类型只允许通过 `Gdk.Paintable` 暴露。
- `src/library/**` 不包含 `Gtk.ListView` 等控件代码；控件在 `ui`。

---

## 3. 运行时对象图

```text
Gtk.Application (MediaL.Application)
 ├─ Settings          (GSettings wrapper, graceful fallback)
 ├─ SinkProbe         (GstSinkProbe → SinkProbeResult)
 ├─ PlayerController  (GstPlayerController; Placeholder only for tests)
 ├─ PlaylistModel     (GListModel<MediaInfo>)
 ├─ Recents           (GListModel<MediaInfo>, GSettings persistence)
 └─ MainWindow
     ├─ HeaderBar (open / title / playlist / menu)
     ├─ PlayerView (Gtk.Stack: empty | media; Gtk.Picture)
     ├─ Controls   (requests only)
     └─ PlaylistPanel (Gtk.ListView + SingleSelection)
```

命令方向：`Controls/PlaylistPanel → MainWindow → PlayerController`。
状态方向：`PlayerController signals → MainWindow → Controls/PlayerView`。
**不存在** UI 直接调用 GStreamer 或后端直接操作控件的情况。

---

## 4. GstPlay + gtk4paintablesink 数据流（已实现）

```text
                 ┌─────────────────────────────────────────────────────┐
                 │ GstPlay (playbin3)                                  │
                 │                                                     │
 file:///… ─────▶│ urisourcebin/uridecodebin3 → decodebin3              │
                 │      ├─ video: vah264dec / vah265dec / nvdec / …    │
                 │      │          或 avdec_*（软件回退）              │
                 │      ├─ audio: autoaudiosink → pulsesink (PipeWire) │
                 │      └─ subtitle: subparse/assrender                │
                 │                    ↓ overlay meta                   │
                 │            gtk4paintablesink（video-sink）           │
                 │                    ↓ "paintable" 属性               │
                 └────────────────────┼────────────────────────────────┘
                                      │ Gdk.Paintable
                                      ▼
                              Gtk.Picture (PlayerView)
                              content-fit = CONTAIN
                                      ▲
                                      │ 由 GTK 负责缩放/合成
                              窗口/合成器（Wayland DMABuf 优先）

 GstPlay.SignalAdapter ──(主上下文)──▶ PlayerController 信号
      position/duration/buffering/error/media-info/eos
```

### 4.1 关键约束

- **必须显式设置 `video-sink`**：`gtk4paintablesink` 的 rank 为 `none`，不会被 `autovideosink` 自动选中；`autovideosink` 在 XWayland 下可能另开窗口，禁止作为回退。
- **Vala 不能实现 `GstPlay.VideoRenderer`**（vapi 中接口为空）。做法：`Gst.Play.Play.new(null)`，对 `play.get_pipeline()`（playbin3）设置 `video-sink` 属性。
- **sink 创建顺序**：GTK 初始化之后、主线程、窗口显示前后均可，但必须在任何工作线程创建之前。首次创建可能初始化 GL/DMABuf，接受短暂首帧延迟。
- **`Gtk.Picture` 与 sink 的宽高比**：只用 `ContentFit.CONTAIN`，不要再开 sink 的 `force-aspect-ratio`，避免双重 letterbox。
- **字幕**：文本字幕由 `subtitleoverlay` 烧录到视频帧；GTK 原生字幕叠加是 v0.2+ 的独立课题，不在 MVP。
- **音频**：使用 `autoaudiosink`，不要硬编码 `pipewiresink`（rank 0，不自动选中）。
- **HDR**：v1 明确 SDR 优先；HDR tone-mapping 与色彩管理作为后续专项。
- **DMABuf 零拷贝**：Wayland + Intel VA-API 实测 sink caps 为
  `video/x-raw(memory:DMABuf), format=DMA_DRM, drm-format=NV12`；不要在
  decoder 与 sink 之间插入 `videoconvert` 等回落系统内存的元素。
  `gtk4paintablesink` 的 `stats` 结构提供 `rendered`/`dropped`，用于验收。

### 4.2 初始化与退出顺序

**启动**：

1. `Intl.setlocale` + `bindtextdomain` + `textdomain`（窗口创建前）。
2. `Gst.init(ref args)`。
3. 构造 `Gtk.Application`；构造 `Settings`、`SinkProbe`、`PlayerController`、模型。
4. `activate()` 创建 `MainWindow`（GTK 已初始化）。
5. 第一次打开媒体时创建 `gtk4paintablesink` 与 `GstPlay`（主线程），设置 `video-sink`，连接 `SignalAdapter`。

**退出**：

1. `PlayerController.stop()`（停止管线，丢弃未处理事件）。
2. 断开 `SignalAdapter` 信号，避免回调访问已销毁对象。
3. 释放 sink/`Gdk.Paintable`（确保 GTK 不再引用）。
4. 释放 `GstPlay`，必要时 `Gst.deinit()`（通常进程退出可省略，但测试需要）。
5. 销毁窗口/应用。

> 顺序反过来会导致 GStreamer 线程回调触碰已销毁的 GTK 对象；这是播放器最常见的退出崩溃来源。

---

### 4.3 Seek、位置更新与主循环约束

提交的 seek 统一对 playbin3 pipeline 使用
`Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE`：

- 非 flushing accurate seek 会先排空 sink/队列里约 **0.57–0.94 s** 的旧
  buffer，目标位置才生效（1080p/4K 实测）；这是进度条“延迟很大”的主因。
- flushing seek 丢弃旧队列并立即返回，解码在 GStreamer 流线程执行：
  关键帧目标 **1–5 ms** 出帧；GOP 中间目标需从上一关键帧解码，
  1080p 约 **129–232 ms**、4K 约 **217–316 ms**（集成复测最差 315.8 ms）。
- PAUSED 下 seek 后立即重新断言 PAUSED，避免 playbin3 短暂回到 PLAYING；
  preroll 完成前到达的 seek 记入 `_pending_seek_us`，在 PAUSED/PLAYING
  后补发。

交互层只在拖动 release 时提交一次 seek；后端再做一层保护：

- 30 ms 合并窗口内只保留最后一个绝对目标；
- 250 ms 内相同目标不重复发送；
- seek 后 2 s 内丢弃明显偏离目标的旧 `position_updated`，到达目标即解除；
  相同位置值去重。

因此进度条不会在 seek 后先被旧位置回拉，也不需要 UI 轮询管线。

主循环约束：

- `seek()` 的同步部分只做参数检查与 `gst_element_seek()`（实测 ≤1.5 ms），
  不得 join 线程或阻塞等待 preroll；
- 不在 `PAUSED/PLAYING` 状态回调里遍历 playbin3 子树；解码器刷新只在
  `media_info_updated` 或显式诊断请求时执行；
- `duration_changed`/视频尺寸只在值变化时发信号；
- `position_updated` 由 GstPlay 每 100 ms 提供；后端已做去重与过期过滤，
  UI 可再按 100–250 ms 节流。

验收时必须把两个口径分开：**后端 seek 调用耗时**（`seek()` 进入到返回，
含主线程阻塞）与 **seek 到首帧/目标帧**（含 GStreamer seek、解码器与
GOP 解码）。后者不是 Vala/代码延迟；1080p GOP 中间目标约 129–232 ms、
4K 约 217–316 ms 是解码成本。独立语言评估见 `docs/lang-eval` @
`f8880d6`（`docs/LANGUAGE_EVALUATION.md`）：不建议迁移，继续 Vala。

基准方法、修改前后数据与语言评估见 [PERFORMANCE.md](PERFORMANCE.md)；
验收阈值见 [TESTING.md](TESTING.md) §8.1；决策记录见 ADR-014。

---

## 5. 线程与主循环模型

### 5.1 硬规则

1. **所有 GTK 调用只在主上下文**（创建、属性修改、信号、销毁）。
2. **GStreamer bus/流线程不直接发 UI 信号**；使用 `GstPlay.SignalAdapter`（其信号在主上下文派发）或 `GLib.Idle.add()` 编组。
3. `PlayerController` 的公开方法只做“命令投递/状态变更”，**不做同步等待**（不 join 线程、不阻塞等待 preroll）。
4. 进度/时长更新由后端过滤与去重（seek 后 2 s 过期窗口、相同值去重），UI 侧可再按 100–250 ms 节流；不得因 `position-updated` 每帧重绘整个窗口。
5. 列表模型变更只在主上下文；`GListModel` 的 `items_changed` 必须与真实增删一致。
6. 退出时先停播放再销毁对象，禁止在回调中直接 `destroy()` 窗口。

### 5.2 事件路径

```text
GStreamer streaming thread
   → GstPlay.SignalAdapter (marshals to GLib main context)
      → GstPlayerController (updates cached state)
         → PlayerController signals
            → MainWindow (main context)
               → Controls / PlayerView
```

如果未来使用自定义 bus 同步，必须使用 `gst_bus_add_watch`（主上下文）或 `GLib.Idle`；不得在回调里调用 GTK。

### 5.3 状态机

```text
IDLE ──open()──▶ OPENING ──preroll──▶ PAUSED ──play()──▶ PLAYING
  ▲                  │                   ▲                 │
  │                  └──error──▶ ERROR   └──pause()────────┘
  │                                      │
  └────────stop()────────────────────────┘
PLAYING ──buffering<100──▶ BUFFERING ──100──▶ PLAYING（自动）
PLAYING/PAUSED ──EOS──▶ ENDED ──play()/next──▶ OPENING/PLAYING
```

- `OPENING` 期间禁用 seek，允许取消/打开其他。
- `BUFFERING` 保留暂停能力；进度条可显示百分比。
- `ERROR` 不销毁窗口；保留列表与设置。
- `ENDED` 有下一项时“下一项”为主操作。

---

## 6. 硬件解码策略

### 6.1 自动选择（默认）

- `HardwareDecodingMode.AUTO`：不指定解码器，让 `decodebin3` 按 rank + caps 选择。
- VA-API（Intel/AMD）通常 rank 高于软件解码器；NVDEC、V4L2 在对应平台自动注册。
- **不要硬编码元素名**；元素名只用于诊断/强制调试。
- 声明 caps ≠ 驱动一定支持；运行期错误仍需应用层重试。

### 6.2 两级回退 + 一次应用层重试

```text
尝试播放
  ├─ decodebin3 按 caps/rank 选择（自动跳过不支持的 profile）
  ├─ 解码器 setup/state-change 失败 → decodebin3 尝试下一个候选
  └─ 仍失败 / 运行中 error
       ├─ 记录当前位置、错误域、元素名、pipeline dump（脱敏）
       ├─ 只对失败元素 set_rank(NONE)（本次会话/可选持久化）
       ├─ 以 HardwareDecodingMode.DISABLED 重建/重启一次
       ├─ seek 回原位置
       └─ 成功：OSD/信息页标记“软件回退”；失败：ERROR 页 + 诊断
```

**禁止**：
- 无限重试；
- 全局禁用整个 VA 插件（会影响其他编码硬解）；
- 失败后静默假装成功；
- 在用户明确“关闭硬解”时仍尝试硬解。

### 6.3 sink 探测

```text
GstSinkProbe.probe()
  → gtk4paintablesink 是否存在
  → playbin3 是否存在
  → va/nvdec/v4l2 解码器是否存在
  → GStreamer 版本
```

结果用于：
- 启动时提示缺 `gst-plugin-gtk4`（不直接退出；音频可继续）；
- 设置页只显示实际可用的硬解覆盖项；
- 信息页/诊断信息。

`sink probe` 只查询工厂，不创建元素；可安全在启动时执行一次并缓存。

---

## 7. 错误模型

### 7.1 分类

| 代码 | 触发 | UI 动作 |
| --- | --- | --- |
| `FILE_NOT_FOUND` | URI 不存在/被移除 | “文件不存在”，打开其他/重试 |
| `PERMISSION_DENIED` | 无读权限 | 提示权限，打开其他 |
| `UNSUPPORTED_FORMAT` | 无解复用/解码能力 | 提示缺失能力/插件，打开其他 |
| `MISSING_PLUGIN` | GStreamer missing-plugin | 显示插件/包名，复制诊断 |
| `MISSING_VIDEO_SINK` | `gtk4paintablesink` 缺失 | 安装 `gst-plugin-gtk4`；音频继续 |
| `DECODE_FAILED` | 解码器初始化/运行失败 | 建议软件解码，自动回退一次 |
| `SINK_FAILED` | sink 创建/协商失败 | 提示 DMABuf/GL/平台问题，复制诊断 |
| `NETWORK_ERROR` | HTTP/HLS 超时/断开 | 重试/停止（v0.2） |
| `INTERNAL` | 未分类 | 复制诊断 + 报告入口 |

### 7.2 错误对象

`PlayerErrorInfo` 包含：稳定分类、用户可读消息（已翻译）、可选技术细节、是否可恢复、是否建议软件回退。UI 不解析 GStreamer 原始错误字符串；后端负责映射。

### 7.3 诊断信息

“复制诊断”应包含：MediaL 版本、GTK/GStreamer 版本、会话类型（Wayland/X11）、实际解码器、sink 类型（DMABuf/GL/内存）、错误域/代码、脱敏后的 pipeline dump。默认不包含完整用户路径；用户主动复制时才带 URI。

---

## 8. 接口契约摘要

### 8.1 `PlayerController`

| 成员 | 语义 |
| --- | --- |
| `state : PlayerState` | 唯一播放状态 |
| `media_info : MediaInfo?` | 当前媒体元数据 |
| `position_us/duration_us : int64` | 微秒；未知时长用 ≤ 0 |
| `volume/mute/rate` | 0–1 / bool / 0.25–4.0 |
| `hardware_decoding : HardwareDecodingMode` | 自动/关闭/覆盖 |
| `error : PlayerErrorInfo?` | 最近错误 |
| `audio_tracks / subtitle_tracks : GLib.ListModel` | `TrackInfo` 列表；实现持有并保持对象稳定，媒体变化时整体替换；无媒体时为空列表 |
| `current_audio_track_id : string?` | 当前音轨 id；null = 后端自动选择 |
| `current_subtitle_track_id : string?` | 当前字幕轨 id；null = 未选中/无字幕；隐藏状态仍保留 id |
| `subtitles_visible : bool` | 字幕渲染开关；关闭不丢失已选轨道，可恢复 |
| `set_audio_track(string? id)` | 按 `TrackInfo.id` 切换音轨；null 恢复自动；未知 id 忽略且不改状态 |
| `set_subtitle_track(string? id)` | 按 id 切换字幕并显示；null 仅隐藏（等价 `subtitles_visible = false`） |
| `load_subtitle(string uri)` | 加载并选中外挂字幕（SRT）；失败经 `error_occurred` 上报，不中断播放 |
| `clear_subtitle()` | 移除外挂字幕、关闭渲染并清空当前字幕 id；内嵌轨保留在列表中 |
| `open/play/pause/stop/seek` | 命令，非阻塞 |
| `probe_video_sink()` | 缓存的能力探测 |
| 信号 | `state_changed`、`position_changed`、`duration_changed`、`media_info_changed`、`buffering`、`volume_changed`、`rate_changed`、`hardware_decoding_changed`、`tracks_changed`、`subtitle_changed`、`end_of_stream`、`error_occurred` |

### 8.2 模型与设置

| 类型 | 契约 |
| --- | --- |
| `MediaInfo` | URI、标题、时长、容器、视频/音频编码、分辨率、帧率、声道数、采样率、比特率、解码器、硬解标记；`format_duration()` 可单测 |
| `TrackInfo` | `id`（后端不透明标识，非空、非本地化）、`title`、`language`（ISO 639 码）、`codec`、`is_default`；空字符串表示未知；同一类型用于音轨与字幕轨，由所属列表区分 |
| `PlaylistModel` | `GListModel`；append/insert/remove/move/clear；当前索引；`current_changed` |
| `Recents` | 最多 10 条；GSettings `recent-files`；去重、最新在前；`changed` |
| `Settings` | 类型化 GSettings；schema 缺失时返回默认值/写入 no-op；`sync()` |
| `SinkProbeResult` | sink/playbin3/VA/NVDEC/V4L2/版本/消息；只读能力快照 |

### 8.3 依赖注入

- `PlaceholderPlayerController` 接受 `SinkProbe`，测试可注入 `NullSinkProbe` 或 fake。
- `MainWindow` 接受 `Settings`、`PlayerController`、`PlaylistModel`、`Recents`，不自行构造后端。
- M1 的 `GstPlayerController` 同样通过 `PlayerController` 接口注入 `MainWindow`。

---

## 9. 安全与资源

- 不执行媒体内脚本；不自动加载外部字幕以外的媒体内容。
- GStreamer 插件解析不可信媒体，保持系统更新；未来 Flatpak/沙箱。
- 日志默认不打印完整路径；`GST_DEBUG` 由用户显式开启。
- 大文件/网络流不读入内存；由 GStreamer 流式处理。
- 退出释放顺序见 4.2；测试使用 `GST_TRACERS=leaks` 检查对象泄漏。

---

## 10. 演进路径

| 阶段 | 变化 | 保持不变的契约 |
| --- | --- | --- |
| M1（已交付） | `GstPlayerController` 替换占位实现；创建 sink/GstPlay | `PlayerController`、UI |
| M3（进行中） | 失败元素降权、按编码记忆、诊断页 | 错误模型 |
| v0.2 | MPRIS、章节；截图/续播已随 v0.1 交付 | 模型接口 |
| 未来 | 若 GstPlay 不足，`src/backend/gst/` 内改用显式 playbin3 | `PlayerController` |
| 未来 | 可选 libadwaita 外观层 | 纯 GTK4 基线仍可构建 |

---

## English summary

MediaL separates a GTK-free core (state, media info, errors, hardware-decoding policy, sink probe), a settings module (including position storage), a library module (`GListModel` playlist and recents) and a GTK4 UI module. The application object is the composition root. The GStreamer backend wraps `GstPlay`/playbin3, explicitly sets `gtk4paintablesink` as `video-sink`, and forwards its `GdkPaintable` to `Gtk.Picture`. All GStreamer callbacks are marshalled to the GLib main context through `GstPlay.SignalAdapter` or `GLib.Idle`; UI code never calls GStreamer directly. Committed seeks use `FLUSH | ACCURATE` on the playbin3 pipeline, coalesce requests within 30 ms, suppress stale position updates for up to 2 s after a seek, and keep the synchronous part of `seek()` at about a millisecond, so the GTK main loop is never blocked by queue draining or decoder-tree walks. Hardware decoding defaults to automatic rank/caps negotiation, falls back through decodebin3 and then through one application-level software retry that only demotes the failing element, preserves the position and surfaces a recoverable error. The error model is backend-neutral and diagnostic-first, and the shutdown order is stop → disconnect → release sink → release player → destroy window.

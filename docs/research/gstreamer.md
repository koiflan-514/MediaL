# GStreamer 1.x 硬件解码与 GTK4 渲染调研

> 状态：调研完成（只读环境验证，未安装任何软件包）
> 日期：2026-12-06
> 时效性：本文的“当前/未安装”指 2026-12-06 调研时状态；`gtk4paintablesink` 已在 v0.1 安装门禁中作为运行时依赖安装，当前依赖与安装状态见 [BUILD.md](../BUILD.md) 与根 README。
> 范围：MediaL 播放内核选型、硬解/回退策略、GTK4 视频嵌入、播放控制、性能与风险
> 验证环境：CachyOS / Linux 7.3.7 / GTK 4.24.2 / GStreamer 1.28.9 / Intel Raptor Lake-P iGPU / Wayland + niri

本文所有结论都来自本机实际检查与可复现实验。`gst-plugin-gtk4` 当前**未安装**，
验证时仅把官方 Arch 包解压到 `/tmp` 并通过 `GST_PLUGIN_PATH` 加载（没有写入系统），
详见第 6 节与第 14 节。

---

## 1. 结论摘要（TL;DR）

1. **播放内核推荐 `GstPlay` + `playbin3`**，底层自动使用
   `playbin3 → uridecodebin3 → decodebin3`。`GstPlayer` 已废弃，不应新用；
   `GstPlay` 用更少代码覆盖硬解、音轨/字幕选择、seek、倍速、缓冲、截图。
   注意官方仍标注 `GstPlay` API 为 *unstable*，必须用 MediaL 自己的 `Player`
   封装隔离（见 §5、§12）。
2. **视频输出必须显式使用 `gtk4paintablesink`**（`gst-plugin-gtk4`，MPL-2.0）。
   默认 `autovideosink` 在本机会选中 `xvimagesink`（XWayland）并**另开窗口**，
   无法嵌入 GTK4；`waylandsink` 也不能直接嵌入 GTK4 控件。`gtk4paintablesink`
   在 Wayland 下走 DMABuf 零拷贝，已实测通过。
3. **VA-API 在本机完整可用**：`vah264dec`、`vah265dec`（含 10-bit）、`vavp9dec`、
   `vaav1dec`、`vampeg2dec`、`vajpegdec` 均已注册；H.264 8-bit、HEVC 10-bit、
   VP9、AV1 实测可解码。Intel Raptor Lake-P（UHD Graphics，`8086:a720`）适合
   1080p/4K 硬解；H.264 High 10 / 4:4:4 不在 VA 解码 profile 内，会自动落到
   `avdec_h264`。
4. **自动回退实测有效**：
   - 按 profile/caps 选择：H.264 High 10 文件由 `decodebin3` 直接选择 `avdec_h264`，
     根本没有尝试 `vah264dec`；
   - VA 设备初始化失败（`LIBVA_DRIVER_NAME=bogus`）时，`decodebin3` 自动改用
     `avdec_h264`，管线仍正常完成；
   - 运行时手动降权（`GST_PLUGIN_FEATURE_RANK=vah264dec:0`）同样落到软件解码。
   - **未验证**“播放中途解码器崩溃”的自动恢复；这类错误需要在应用层捕获
     `GstPlay` 的 `error` 信号、降权失败元素并从上次位置重试（§4.4）。
5. **性能**（合成 1080p 素材，fakesink，关闭同步）：
   - H.264 1080p 600 帧：VA-API 用户态 CPU `0.658 s` vs 软件 `1.769 s`（约 2.7× 节省）；
   - HEVC 10-bit 1080p 600 帧：`0.575 s` vs `1.567 s`（约 2.7×）；
   - 4K HEVC 10-bit 90 帧：`1.757 s` vs `5.097 s`（系统内存下载路径）；
     强制 `video/x-raw(memory:VAMemory)` 时仅 `0.413 s`（约 218 fps），说明
     零拷贝链路对 4K 至关重要；
   - 1080p H.264 实时播放 6 s（含 `gtk4paintablesink` 与音频）：
     VA 总 CPU 约 `0.78 s` vs 软件约 `1.37 s`（约 43% 节省）；
   - `gtk4paintablesink` 在 Wayland 下实测走 DMABuf：1080p 6 s 记录 175 帧
     `DmabufTextureBuilder`，4K 记录 91/91 帧。
6. **Vala 集成可行**：`vala 0.56.19` 自带 `gstreamer-play-1.0.vapi`，
   `GstPlay` + `gtk4paintablesink` 的 Vala 示例已编译并运行成功。
   但 vapi 中 `Gst.Play.VideoRenderer` 接口为空（无法在 Vala 实现自定义
   renderer），因此推荐：`Play.new(null)` 后直接设置 playbin3 的 `video-sink`
   属性（已实测可行，见 §7.2）。
7. **音频**：`autoaudiosink` 在本机解析为 `pulsesink`（PipeWire 的 Pulse 兼容层），
   实测创建了 PipeWire sink-input；`pipewiresink` 存在但 rank 为 0，不建议硬编码。
8. **依赖风险**：`gtk4paintablesink` 不在当前系统中，必须加入运行时依赖
   （Arch/CachyOS 包名 `gst-plugin-gtk4`）。缺少它时不能退回 `autovideosink`
   （会另开窗口），应给出安装提示或实现 appsink→`Gdk.MemoryTexture` 降级。

---

## 2. 本机验证环境

| 项目 | 值 | 检查方式 |
| --- | --- | --- |
| 发行版/内核 | CachyOS / `7.3.7-2-cachyos` | `uname -r` |
| 桌面会话 | Wayland，niri 26.04 | `$XDG_SESSION_TYPE`、`niri --version` |
| CPU | Intel Core i7-13700H（13th Gen，20 线程） | `lscpu` |
| iGPU | Intel Raptor Lake-P UHD Graphics `8086:a720` | `lspci -nn` |
| 内核驱动 | `i915`（同时加载了 `xe`，本机 VA 走 i915） | `lsmod` |
| GTK | 4.24.2 | `pkg-config --modversion gtk4` |
| GStreamer | 1.28.9（core/base/good/bad/ugly/libav/va 均 1.28.9-3.1） | `gst-inspect-1.0 --version`、`pacman -Q` |
| GstPlay | `libgstplay-1.0.so`、`libgstplayer-1.0.so`、`GstPlay-1.0.typelib` 均在 | `pkg-config`、`ls /usr/lib` |
| VA-API | `libva 2.24.1` + `intel-media-driver 26.3.5`（iHD） | `pacman -Q` |
| 渲染节点 | `/dev/dri/renderD128`，权限 `crw-rw-rw-`，用户可访问 | `ls -l /dev/dri` |
| 音频 | PipeWire 运行中；Pulse 兼容 socket 可用 | `systemctl --user is-active pipewire`、`pactl info` |
| 包管理器仓库 | `gst-plugin-gtk4 0.15.4` 可安装但**未安装** | `pacman -Ss` / `pacman -Q` |
| Vala | 0.56.19，包含 `gstreamer-play-1.0.vapi` | `valac --version`、`pacman -Qo` |
| 构建工具 | Meson 1.12.1 | `meson --version` |

`vainfo` 命令不存在，但 VA-API 已通过 GStreamer 插件验证（`vainfo` 不是必需依赖）。

---

## 3. 组件盘点

### 3.1 已安装的关键 GStreamer 插件/元素

```text
playbin3 / decodebin3 / uridecodebin3 / parsebin / subtitleoverlay   （playback 插件）
va:  vah264dec vah265dec vavp9dec vaav1dec vampeg2dec vajpegdec
     vapostproc（含 hdr-tone-mapping 属性） vadeinterlace
libav: avdec_h264 avdec_h265 avdec_vp9 avdec_* ...
aom:   av1dec / av1enc
audio: autoaudiosink → pulsesink（PipeWire）；pipewiresink、alsasink 可用
video: gtk4paintablesink（未安装，仓库中有包）
       glimagesink、waylandsink、xvimagesink、autovideosink
subtitle: subtitleoverlay、subparse、ssaparse、assrender、textrender、dvdsubdec
```

- `gst-plugin-va` 提供 Intel/AMD 的 VA-API 编解码器。
- `gst-libav` 提供软件解码回退。
- `nvcodec`（NVDEC/NVENC）与 `v4l2codecs` 插件文件存在，但本机分别因
  “无 NVIDIA/CUDA” 与 “无 V4L2 M2M 设备” 而 **0 个特性**；不要据此认为
  它们不可用，在对应硬件上会正常注册。
- `gst-plugin-gtk4` 包里是 Rust 实现的 `gtk4paintablesink`；本机未安装。

### 3.2 解码器 rank（决定 decodebin3 自动选择）

| 元素 | Rank | 说明 |
| --- | --- | --- |
| `vah264dec` / `vah265dec` / `vavp9dec` / `vaav1dec` | `primary + 1` (257) | 高于软件解码器，默认优先 |
| `avdec_h264` / `avdec_h265` | `primary` (256) | 软件回退 |
| `avdec_vp9` | `marginal` (64) | 软件回退 |
| `av1dec`（aom/dav1d） | 参考本机注册结果 | AV1 软件回退；实测可用 |
| `waylandsink` | `marginal` (64) | 不能嵌入 GTK4 控件 |
| `glimagesink` | `secondary` (128) | 自建窗口/表面，不适合嵌入 |
| `autovideosink` | `none` (0) | 自动选择，实测选中 `xvimagesink` |
| `gtk4paintablesink` | `none` (0) | 必须显式指定 |
| `pulsesink` | `primary + 10` (266) | autoaudiosink 实际选中 |
| `pipewiresink` | `none` (0) | 原生 PipeWire sink，不自动选中 |

---

## 4. 硬件解码：选择与自动回退

### 4.1 平台解码器矩阵

| 平台 | 推荐元素 | 依赖 | 本机状态 |
| --- | --- | --- | --- |
| Intel / AMD（VA-API） | `vah264dec`、`vah265dec`、`vavp9dec`、`vaav1dec`、`vampeg2dec` | `gst-plugin-va` + iHD/Mesa VA 驱动 | ✅ 已实测 H.264/HEVC10/VP9/AV1 |
| NVIDIA（NVDEC） | `nvh264dec`、`nvh265dec`、`nvav1dec` 等 | 闭源驱动 + CUDA + `gst-plugins-bad` 的 nvcodec | ⚠️ 本机无 NVIDIA，未验证；插件已随 bad 安装 |
| ARM/SBC（V4L2 stateless） | `v4l2h264dec`、`v4l2vp9dec` 等 | `v4l2codecs` + 内核 M2M 设备 | ⚠️ 本机无 M2M 设备，插件 0 特性 |

**不要按元素名硬编码 VA-API**。`decodebin3` 会按 rank + caps 自动选择；
MediaL 只需保证对应插件存在、rank 正常，并提供“禁用硬解”开关。

Intel VA 解码器声明的 profile 比硬件实际能力强（例如 `vah265dec` 声明了
`main-444`、`main-422-10` 等）。**声明 caps ≠ 驱动一定支持**；遇到不支持的
profile 时可能在运行期失败，因此应用层重试仍然必要（§4.4）。

本机 `vah264dec` 的 profile 列表不含 `high-10`/`high-4:4:4`；H.264 High 10
实测会自动使用 `avdec_h264`。

### 4.2 自动选择实测

用自建素材（`vah264enc` 生成 1080p H.264、`vah265enc` 生成 HEVC 10-bit、
`svtav1enc` 生成 AV1、`vp9enc` 生成 VP9）验证：

```text
# decodebin3 选择 VA
GST_DEBUG=decodebin3:5 gst-launch-1.0 filesrc location=test1080p.mp4 \
  ! decodebin3 ! fakesink
→ created decoder <vah264dec0>

# H.264 High 10（VA 不支持该 profile）
GST_DEBUG=decodebin3:5 gst-launch-1.0 filesrc location=test1080p.hi10p.mp4 \
  ! decodebin3 ! fakesink
→ Trying decoder <avdec_h264-0>   （未尝试 vah264dec）
```

### 4.3 初始化失败自动回退（关键验证）

模拟 VA 设备初始化失败：

```sh
LIBVA_DRIVER_NAME=bogus gst-launch-1.0 -q filesrc location=test1080p.mp4 \
  ! decodebin3 ! fakesink sync=false
```

结果：

```text
vadisplay ... vaInitialize: unknown libva error
decodebin3: Trying decoder <avdec_h264-0>
decodebin3: created decoder <avdec_h264-0>
exit=0
```

说明 `decodebin3` 在当前 GStreamer 1.28.9 上会在解码器 **setup/state change
失败**时自动尝试下一个候选解码器。这是 MediaL 应依赖的第一层回退。

手动降权也可复现：

```sh
GST_PLUGIN_FEATURE_RANK=vah264dec:0 \
  gst-launch-1.0 -q filesrc location=test1080p.mp4 ! decodebin3 ! fakesink
→ created decoder <avdec_h264-0>
```

### 4.4 推荐的解码策略（MediaL）

1. **默认 Auto**：不指定解码器，让 `decodebin3` 按 rank + caps 选择；
   VA-API 在 Intel/AMD 上自然优先，NVDEC/V4L2 在对应平台自然生效。
2. **按 profile 回退**：由 caps 协商完成（已验证 High 10 → `avdec_h264`）。
3. **初始化失败回退**：由 `decodebin3` 完成（已验证）。
4. **运行中失败回退**（需应用层实现，GStreamer 不保证）：
   - 监听 `GstPlay` 的 `error` 信号（推荐用 `GstPlay.SignalAdapter`，信号在
     GLib 主上下文派发，见 §7.3）；
   - 保存当前位置，记录出错元素（错误详情中的 pipeline dump / element 名）；
   - 对该元素调用 `gst_plugin_feature_set_rank(feature, GST_RANK_NONE)`
     （本次会话或按用户配置持久化），重建/重启播放并从上次位置 seek；
   - 只降权失败的具体元素（如 `vah264dec`），不要全局禁用 VA，以免影响
     其他编码的硬解。
5. **用户开关**：设置项“硬件解码：自动 / 关闭”。关闭时可在 `Gst.init()`
   之前设置 `GST_PLUGIN_FEATURE_RANK`，或在运行时降权 VA/NVDEC/V4L2 解码器。
6. **可观测性**：播放开始后遍历 `GstPlay.get_pipeline()` 找到实际
   `vah264dec`/`avdec_h264` 等元素，在“媒体信息/调试”里显示当前是否硬解，
   便于用户反馈问题。
7. **不要**把 `vah264dec` 等名字写死到主管线；仅在诊断或“强制硬解”调试
   选项中显式指定。

### 4.5 NVDEC / V4L2 说明

- NVDEC：`gst-plugins-bad` 的 `nvcodec` 插件在本机已安装但无特性（无 NVIDIA
  驱动/CUDA）。在 NVIDIA 机器上会注册 `nvh264dec`/`nvh265dec`/`nvav1dec`，
  由 `decodebin3` 按 rank 自动选择；MediaL 无需改代码，但需要在 NVIDIA 上
  做回归测试（驱动版本、CUDA 兼容性、Wayland 下色彩/同步）。
- V4L2：`v4l2codecs` 同样是 bad 的一部分；在树莓派等设备上可提供 stateless
  解码。本机 Intel 用 VA-API，不需要 V4L2，且没有 M2M 设备可测。
- 结论：**“自动 + 回退”架构对三家硬解通用**；当前唯一实测平台是 Intel
  VA-API。

---

## 5. 播放器 API 取舍：GstPlayer vs GstPlay vs 直接 playbin3

| 维度 | GstPlayer（旧） | GstPlay（推荐） | 直接 playbin3 / uridecodebin3 |
| --- | --- | --- | --- |
| 状态 | **已废弃**，由 GstPlay 取代 | 1.20 起提供，本机 1.28.9 | 长期稳定 |
| 底层 | playbin（旧） | **playbin3**（实测 `get_pipeline()` 为 `GstPlayBin3`） | playbin3 或自建 |
| 媒体信息/轨道 | 有，旧 API | `get_media_info()`、audio/video/subtitle stream 列表、按 stream-id 切换 | 需自己处理 `STREAM_COLLECTION` + `SELECT_STREAMS` |
| 字幕 | 有 | 内嵌/外挂字幕、轨道启用/禁用、字体与偏移 | 自己接 `subtitleoverlay`/`subparse` |
| 缓冲/错误 | 有 | `BUFFERING`、`ERROR`（1.26 起含 `MISSING_PLUGIN`）、`WARNING` | 自己解析 bus |
| seek/倍速 | 有 | `seek()`、`set_rate()`、`seek-done`、accurate-seek 配置 | 自己发 seek 事件，可完全控制 flags |
| 自定义视频 sink | 通过 renderer | 见下方限制 | 直接设 `video-sink` |
| Vala 绑定 | 存在但旧 | **存在**（`gstreamer-play-1.0.vapi`） | 存在 |
| API 稳定性 | 废弃 | 官方标注 **unstable** | 稳定 |

### 5.1 结论

- **不采用 GstPlayer**：已废弃，且同样面临 API 不稳定问题。
- **v1 采用 GstPlay**：用最少代码获得完整播放语义，避免自己实现
  stream-collection、缓冲、错误、字幕轨道等大量逻辑；Totem/GNOME Videos
  等成熟项目也使用该路线（具体项目对比见 `docs/research/players.md`）。
- **用 `MediaL.Player` 封装**：UI 只依赖 MediaL 自己的枚举/信号/数据结构，
  不直接把 `GstPlay` 类型泄漏到界面层。若未来 GstPlay 出现阻塞性问题，
  可在封装层内切换到显式 `playbin3` 管线。
- **需要完全控制 seek flags、自定义字幕渲染、自定义缓冲策略时**，再考虑
  直接 `playbin3`/`uridecodebin3`。v1 不需要。

### 5.2 GstPlay 的实际限制（本机验证）

- 官方文档明确写着 *“This library API is considered unstable”*；需要
  跟随 GStreamer 版本做回归。
- Vala 的 `Gst.Play.VideoRenderer` 接口在 vapi 中是**空接口**，不能实现
  `create_video_sink`；`VideoOverlayVideoRenderer` 需要 `GstVideoOverlay`
  窗口句柄，而 `gtk4paintablesink` 不实现该接口。**因此不能按官方 C 示例
  在 Vala 里自定义 renderer**。
- 可行做法：`Gst.Play.Play.new(null)`，然后对 `play.get_pipeline()`
  （playbin3）设置 `video-sink` 属性。已在 Python 与 Vala 中验证，seek、
  倍速、切音轨、外挂字幕后仍保持 `gtk4paintablesink` 与 DMABuf 路径。
- `get_config()` 默认值（实测）：
  `position-update-interval=100ms`、`accurate-seek=false`、
  `pipeline-dump-error-in-details=false`。默认 `play.seek()` 偏向快速
  （关键帧）；需要帧精确时显式打开 `accurate-seek`（代价是更慢）。
  注意：`accurate-seek` 只控制精度，**不控制 flush**。MediaL 不使用
  `play.seek()` 的默认路径，而是对 playbin3 显式发
  `FLUSH | ACCURATE` seek；非 flushing accurate seek 实测会先排空
  0.57–0.94 s 旧 buffer（见 §9.5）。

---

## 6. GTK4 视频嵌入

### 6.1 为什么必须用 gtk4paintablesink

本机默认 `autovideosink` 的选择（`gst-launch-1.0 -v playbin3 ...`）：

```text
GstAutoVideoSink:videosink
  └── GstXvImageSink:videosink-actual-sink-xvimage
```

即回退到 XWayland 的 `xvimagesink` 并**创建自己的窗口**。这会造成：

- 视频不在 MediaL 窗口内，无法与 GTK4 控件/字幕/控制栏组合；
- 全屏、焦点、窗口层级、niri 平铺行为不可控；
- 多显示器/HiDPI 下缩放不一致。

`waylandsink` 创建的是 Wayland subsurface，也不能直接作为 GTK4 widget；
GTK4 没有向应用暴露可挂接子 surface 的稳定 API。`glimagesink` 同样自建
窗口/表面。

### 6.2 gtk4paintablesink 可用性（实测）

- 包：Arch `extra` / CachyOS `cachyos-extra-v3` 的 `gst-plugin-gtk4 0.15.4`
  （`x86_64` / `x86_64_v3`），许可证 **MPL-2.0**（与 GPL-3.0-or-later 兼容）。
- 本机**未安装**；本次将官方包解压到 `/tmp/opencode/gtk4pkg`，用
  `GST_PLUGIN_PATH` 加载验证，未修改系统。
- 元素：`gtk4paintablesink`，Rank `none`，必须显式指定。
- 插件构建包含 `wayland`、`x11egl`、`x11glx`、`dmabuf` 特性（从 .so 字符串
  与实测 DMABuf 路径确认）。
- 在 niri/Wayland 下成功创建 `GdkWaylandGLContext`，并走 EGL。
- Sink caps 同时支持：
  - `video/x-raw(memory:DMABuf)`（零拷贝，GTK ≥ 4.14）
  - `video/x-raw(memory:GLMemory)`
  - `video/x-raw`（系统内存）
  - 以上均带 `meta:GstVideoOverlayComposition` 变体（字幕 overlay 可用）

实测 DMABuf：

```text
GST_DEBUG=gtk4*:5 ... → "Created frame using DmabufTextureBuilder"
1080p 30fps 播放 6 s：175 帧
4K HEVC 10-bit 90 帧：91 帧（全部）
Vala 示例 4 s：122 帧
```

### 6.3 推荐嵌入方式

```text
GstPlay(playbin3)
   └─ video-sink = gtk4paintablesink
        └─ "paintable" (GdkPaintable)
             └─ Gtk.Picture (content-fit = CONTAIN)
```

- 用 `Gtk.Picture` 承载 `Gdk.Paintable`，由 GTK 负责缩放/裁剪；
  推荐 `ContentFit.CONTAIN` 保持宽高比，黑边由 GTK 绘制。
- 不要把 `gtk4paintablesink` 的 `force-aspect-ratio` 与 `Gtk.Picture`
  的 content-fit 同时开启，避免双重 letterbox。
- 窗口尺寸变化时，按需设置 sink 的 `window-width`/`window-height`；
  `reconfigure-on-window-resize` 默认 `overlay-only`，如需上游重配可改为
  `always`（会增加重配成本，按实际测试决定）。
- 在 GTK 初始化之后、主线程创建 sink；不要在工作线程第一次创建它
  （插件会报 “GTK was not actually initialized”/GL context 相关错误）。
- 先在主线程创建 `GstPlay`、sink、`Gtk.Picture`，再 `set_uri()` + `play()`。

### 6.4 缺少 gtk4paintablesink 时的降级

按优先级：

1. **硬依赖（推荐）**：运行时依赖 `gst-plugin-gtk4`；启动时检测
   `Gst.ElementFactory.find("gtk4paintablesink")`，缺失则提示安装并禁用
   视频窗口（音频仍可播），而不是回退到 `autovideosink`。
2. **appsink → Gdk.MemoryTexture（后续实现）**：`appsink` 取 `GstSample`，
   映射为 `Gdk.MemoryTexture` 上传。通用但每帧 CPU 拷贝，1080p 可能占用
   明显；仅作为最后兜底。
3. 不建议 `Gtk.Video`/`Gtk.MediaFile`：它们内部虽然使用 GStreamer，但无法
   注入自定义管线/硬解 sink，不能满足 MediaL 的控制需求。

---

## 7. 推荐管线与 Vala 集成

### 7.1 管线

```text
                                   ┌─ audio: autoaudiosink → pulsesink (PipeWire)
urisourcebin/uridecodebin3          │
  → decodebin3 ── video ── vah264dec/vah265dec/vavp9dec/vaav1dec
        │                       └→ subtitleoverlay → gtk4paintablesink
        │                                               └→ GdkPaintable → Gtk.Picture
        └─ subtitle: subparse/assrender → subtitleoverlay（overlay meta 烧进视频帧）
```

- `GstPlay` 内部就是 `playbin3`；`playbin3` 自动创建
  `uridecodebin3`/`decodebin3`，无需手工拼接。
- `decodebin3` 负责动态流、解码器选择、caps 协商；`uridecodebin3` 额外负责
  URI source、typefind、网络缓冲。不要再用旧的 `uridecodebin`/`decodebin`。
- 字幕由 `playbin3` 的 `subtitleoverlay` 渲染为
  `GstVideoOverlayCompositionMeta`；`gtk4paintablesink` 的 caps 明确支持该
  meta，实测管线中存在 `subtitleoverlay`，外挂 SRT 由 `subparse` 解析。

### 7.2 Vala 初始化示例（已编译运行）

```vala
using Gtk;
using Gst;

int main (string[] args) {
    Gst.init (ref args);          // 先初始化 GStreamer
    Gtk.init ();                  // 再初始化 GTK（GTK4 无 Gtk.main）

    var sink = ElementFactory.make ("gtk4paintablesink", "video-sink");
    if (sink == null) {
        // 提示安装 gst-plugin-gtk4；不要回退 autovideosink
        return 2;
    }

    // GstPlay 的 VideoRenderer 在 Vala vapi 中不可实现；
    // 直接对 playbin3 设置 video-sink。
    var play = new Gst.Play.Play (null);
    play.get_pipeline ().set ("video-sink", sink);

    GLib.Value pv = GLib.Value (typeof (Gdk.Paintable));
    sink.get_property ("paintable", ref pv);
    var picture = new Gtk.Picture.for_paintable ((Gdk.Paintable) pv);
    picture.set_content_fit (ContentFit.CONTAIN);

    var window = new Gtk.Window ();
    window.set_child (picture);
    window.set_default_size (960, 540);
    window.present ();

    play.set_uri ("file:///path/to/video.mkv");
    play.play ();

    var loop = new GLib.MainLoop ();
    // 实际项目用窗口关闭/应用退出控制 loop
    loop.run ();
    play.stop ();
    return 0;
}
```

编译命令（本机验证通过）：

```sh
valac --pkg gtk4 --pkg gstreamer-1.0 --pkg gstreamer-play-1.0 \
      player.vala -o player
```

### 7.3 用 SignalAdapter 接 UI 信号

`GstPlay.SignalAdapter` 会把播放信号派发到 GLib 主上下文，适合 GTK：

```vala
var adapter = new Gst.Play.SignalAdapter (play);
adapter.position_updated.connect ((pos) => { /* 更新进度条 */ });
adapter.duration_changed.connect ((dur) => { /* 更新总时长 */ });
adapter.buffering.connect ((percent) => { /* 显示缓冲 */ });
adapter.error.connect ((err, details) => { /* 错误/回退重试 */ });
adapter.end_of_stream.connect (() => { /* 下一集/停止 */ });
adapter.media_info_updated.connect ((info) => { /* 刷新音轨/字幕菜单 */ });
```

`SignalAdapter` 的 `error` 回调带 `GLib.Error` 与 `Gst.Structure` 详情；
1.26+ 可通过 `GST_PLAY_ERROR_MISSING_PLUGIN` 区分“缺插件”，给用户可操作提示。

---

## 8. 播放控制：seek、倍速、缓冲、字幕、音轨

### 8.1 已实测

| 功能 | 验证结果 |
| --- | --- |
| `play.seek(5s)` | 约 1.5 s 后 position 为 6.48 s，seek 生效 |
| `play.set_rate(2.0)` | position 以约 2× 推进，rate 生效 |
| 多音轨 | `get_media_info()` 列出 2 条 AAC；`set_audio_track_id()` 切换成功，`get_current_audio_track()` 变为第二条 |
| 内嵌字幕 | `multi.mkv` 含 1 条字幕；`subtitleoverlay` 在管线中；sink caps 含 overlay meta |
| 外挂字幕 | `set_subtitle_uri("file:///.../test.srt")` 后管线加入 `subparse`，media-info 出现字幕流 |
| 音轨输出 | `autoaudiosink` → `pulsesink`；`pactl` 可见 PipeWire sink-input |

> 上表是早期 `play.seek()` 的定性验证；seek 到帧的定量数据、flush 语义与
> 复现命令见 §9.5。

### 8.2 设计建议

- **seek**：普通拖动用 pipeline 级 `FLUSH | ACCURATE` seek（MediaL 已采用），
  不要对 PLAYING 中的 playbin3 使用非 flushing seek：实测它会先排空
  0.57–0.94 s 旧 buffer，目标位置才生效，并且本次调用会阻塞主线程
  4–25 ms（最大 122 ms）。关键帧目标约 1–5 ms 出帧；GOP 中间目标仍需
  从上一关键帧解码（1080p 129–232 ms、4K 217–250 ms）。UI 在拖动结束
  （release）时只提交一次，后端可按 30 ms 窗口合并连续请求。
  `accurate-seek` 配置只影响精度，不改变 flush 语义。数据与复现命令见
  [../PERFORMANCE.md](../PERFORMANCE.md) 与 §9.5。
- **倍速**：`play.set_rate()` 可用；但 GstPlay 未暴露
  `INSTANT_RATE_CHANGE`（库中无相关字符串），变速时音频可能出现短暂停顿/
  变调。若 v2 需要“无级变速/保持音调”，在封装层改用 pipeline 级 seek +
  `GST_SEEK_FLAG_INSTANT_RATE_CHANGE` 并自行处理音频。
- **缓冲**：`SignalAdapter.buffering(percent)`；网络流在 <100% 时保持
  PAUSED，100% 后恢复 PLAYING（playbin3 文档语义）。可通过
  `play.get_pipeline()` 设置 `buffer-duration`（默认极大）、`buffer-size`、
  `ring-buffer-max-size`；**本机未做网络/限速测试**，实现时需补 HTTP/HLS
  回归。
- **字幕**：
  - 内嵌/外挂文本字幕走 `subtitleoverlay` + overlay meta，已验证；
  - 样式化 ASS：系统有 `assrender`，但 `playbin3` 是否自动选用需用实际
    ASS 文件回归（本次未测）；若不满足，可在封装层改用 `subparse`/`assrender`
    的自定义文字管线；
  - 位图字幕（PGS/DVD）依赖对应 decoder（本机 `dvdsubdec` 存在；
    `pgsdec` 未安装，PGS 需额外插件），需作为兼容性测试项；
  - 字幕默认烧录在视频分辨率上，窗口缩放时不如 GTK 原生文字锐利；若追求
    UI 级字幕，可在 GTK 层叠加 `Gtk.Label`，但那需要自行读取字幕 buffer，
    复杂度高，v1 不建议。
- **音轨切换**：用 `get_stream_list()` 展示语言/标题，按 `stream_id` 切换
  （`set_audio_track_id()`，1.26+）；不要用已废弃的
  `set_audio_track(index)`。字幕同理使用 `set_subtitle_track_id()`；
  对已选中的轨道调用可能返回 `false`（实测），调用方应容忍。
- **截图**：`gst_play_get_video_snapshot()` 可用；若 sink 输出 DMABuf，
  可能需 `convert-sample` 转为系统内存/RGB 后再保存 PNG/JPEG。
- **循环/连播**：1.28 的 `GstPlayLoop`（`config_set_loop`）可用，但为
  兼容更旧 GStreamer，可在应用层用 EOS 信号实现播放列表下一项。
- **色彩/HDR**：`vapostproc` 有 `hdr-tone-mapping` 属性，可用于 HDR→SDR；
  默认不会自动 tone-map。HDR 显示、色彩管理应列为后续版本专项，v1 先保证
  SDR/10-bit 正确。

---

## 9. 性能实测

测试素材均由本机生成（`videotestsrc` + 硬件/软件编码），`fakesink sync=false`
测量解码吞吐；实时播放测试包含 `gtk4paintablesink` 与音频。CPU 时间为
`bash time` 的 user+sys，仅用于相对比较，不代表绝对功耗。

### 9.1 解码 CPU 对比（600 帧 1080p，除注明外）

| 素材 | 解码器 | real | user | sys | 结论 |
| --- | --- | --- | --- | --- | --- |
| H.264 8-bit 1080p | `vah264dec` | 0.863 s | 0.658 s | 0.051 s | 基准 |
| H.264 8-bit 1080p | `avdec_h264` | 0.857 s | 1.769 s | 0.092 s | VA 省约 63% CPU |
| HEVC 10-bit 1080p | `vah265dec` | 0.887 s | 0.575 s | 0.064 s | — |
| HEVC 10-bit 1080p | `avdec_h265` | 0.570 s | 1.567 s | 0.118 s | VA 省约 63% CPU |
| AV1 1080p（300 帧） | `vaav1dec` | 2.722 s | 1.557 s | 0.163 s | 可用，但此低码率片段收益小 |
| AV1 1080p（300 帧） | `av1dec`(dav1d) | 2.191 s | 1.964 s | 0.034 s | 软件已很快；4K/省电另测 |

### 9.2 4K HEVC 10-bit

90 帧 3840×2160：

| 路径 | real | user | sys | 说明 |
| --- | --- | --- | --- | --- |
| `vah265dec ! fakesink` | 2.258 s | 1.757 s | 0.107 s | 解码器下载到系统内存（P010），拷贝开销大 |
| `vah265dec ! video/x-raw(memory:VAMemory) ! fakesink` | 0.413 s | 0.171 s | 0.133 s | 保持 VA 内存，约 218 fps |
| `avdec_h265 ! fakesink` | 1.539 s | 5.097 s | 0.560 s | 软件解码，CPU 高但多线程墙钟快 |

结论：4K 硬解本身有充足余量（零拷贝约 218 fps），但**必须避免到系统内存的
往返拷贝**；`gtk4paintablesink` 在 Wayland 下正是零拷贝路径。

### 9.3 实时播放（6 s，1080p H.264 + 音频 + gtk4paintablesink）

| 配置 | real | user | sys | 总 CPU |
| --- | --- | --- | --- | --- |
| VA-API（默认） | 6.006 s | 0.298 s | 0.479 s | 0.777 s |
| 强制软件（`vah264dec:0`） | 6.010 s | 0.635 s | 0.737 s | 1.372 s |

实时播放中硬解节省约 43% CPU（合成器、音频、启动开销占比较大，因此低于
纯解码的 2.7×）。对 1080p 软件解码已足够流畅；硬解的主要价值在 4K、
10-bit、高码率、低功耗和风扇噪音。

### 9.4 延迟与流畅度（定性）

- `gtk4paintablesink` 以 `GstVideoSink` 时钟同步，compositor 负责最终呈现；
  在 niri 下未观察到撕裂，但未做高速摄像机/帧时间统计。
- 4K 60 fps、HDR、多显示器可变刷新率需要后续专项测量；本次仅验证
  4K 30 fps HEVC 10-bit 可完整播放（91 帧无丢帧迹象）。
- 首帧延迟主要为管线 preroll + GL context/DMABuf 初始化；建议在窗口显示后
  预热 sink，或接受首次播放的短暂黑屏。
- 2026-12-07 已用 sink pad probe 做帧级 seek 统计，见 §9.5；仍未做高速摄像机
  或长时间掉帧回归。

### 9.5 2026-12-07 seek/实时播放复测（MediaL 后端）

使用 `tests/bench-seek.vala`（真实 `GstPlayerController` + 真实
`gtk4paintablesink` + sink pad probe）对 60 s 素材做 A/B；基线为
`main @ 1643f74`，优化为 `perf/backend-seek`。计时口径是“seek 请求 →
新 SEGMENT 后首个 PTS 达到目标的 buffer”，不是 `gst_element_seek()`
返回值。

| 素材 | 非 flushing accurate（基线） | flushing accurate（优化后） |
| --- | --- | --- |
| 1080p H.264 GOP 2 s | 中位 842 ms | 中位 1.4 ms（关键帧目标） |
| 1080p H.264 GOP 10 s | 中位 842 ms，最差 944 ms | 中位 1.5 ms；GOP 中间目标 129–232 ms |
| 1080p HEVC GOP 10 s | 中位 570 ms | 中位 1.5 ms；中间目标 118–199 ms |
| 4K HEVC GOP 5 s | 中位 706 ms，最差 762 ms | 中位 217 ms，最差 250 ms；关键帧 2.6–5 ms |

补充观测：

- 基线的延迟与目标是否关键帧无关，说明主因是旧队列排空，不是解码成本；
- `seek()` 同步阻塞：基线中位 3.9–9.5 ms、最大 25 ms（另一次 122.8 ms）；
  优化后中位 0.5–1.0 ms、最大 1.5 ms；
- 12 次、间隔 25 ms 的 seek 风暴：基线主线程累计阻塞 453–456 ms、
  7 次过期位置；优化后 6.5–7.2 ms、0 次过期位置；
- 1080p 稳定播放 CPU 基线/优化均约 8.5%，4K HEVC 约 31%，RSS 约
  173/185 MB，5 s 内 `rendered=150`、`dropped=0`；sink caps 为
  `memory:DMABuf/DMA_DRM/NV12`，零拷贝生效；
- 独立的 Python + GI `GstPlay` + 实时 fakesink 探针（无 Vala 代码）
  对 45 s 目标复现：非 flushing 850.7/850.1/921.6 ms，flushing 2.5 ms。

口径说明：上表是 **seek 到目标帧**（含 GStreamer/GOP 解码），不是后端
`seek()` 调用耗时；调用耗时见上一段的 0.5–1.0 ms。独立语言评估
（`docs/lang-eval` @ `f8880d6`）在无 GTK 的 fakesink 上测得
`gst_element_seek()` 仅 0.49–3.19 ms，而 seek 到首帧为
3/14/119/188 ms（GOP2/GOP10、硬解/软解），与本文结论一致；该评估的
迁移结论为“不建议迁移，继续 Vala”，本文只引用、不重写。

结论：seek 延迟由 GStreamer seek 语义与 GOP 结构决定，不是 Vala/GTK
绑定问题。完整方法、素材生成命令与阈值见
[../PERFORMANCE.md](../PERFORMANCE.md) 和 [../TESTING.md](../TESTING.md) §8.1。

---

## 10. 依赖与打包建议

### 10.1 构建依赖（Meson / pkg-config）

```meson
gtk_dep      = dependency('gtk4', version: '>= 4.14')  # DMABuf 路径需要 4.14+
gst_dep      = dependency('gstreamer-1.0', version: '>= 1.26')
gst_video    = dependency('gstreamer-video-1.0', version: '>= 1.26')
gst_play     = dependency('gstreamer-play-1.0', version: '>= 1.26')
```

Vala 编译参数：

```sh
--pkg gtk4 --pkg gstreamer-1.0 --pkg gstreamer-video-1.0 --pkg gstreamer-play-1.0
```

本机 `gstreamer-play-1.0.pc` 由 `gst-plugins-bad-libs` 提供，
`gstreamer-play-1.0.vapi` 由 `vala` 包提供。建议最低 GStreamer 版本
**1.26**（当前验证 1.28.9）：`set_audio_track_id` /
`set_subtitle_track_id` 与 `GST_PLAY_ERROR_MISSING_PLUGIN` 均为 1.26 引入
（GIR `version="1.26"`），使用 stream-id 切换比旧的 index API 更可靠。
1.28 的 `GstPlayLoop` 等 API 用版本宏/运行时特性检测，避免不必要地抬高要求。

### 10.2 运行时依赖（Arch/CachyOS 包名）

| 包 | 用途 | 本机 |
| --- | --- | --- |
| `gstreamer` | core | ✅ |
| `gst-plugins-base` | playback/视频基础、`playbin3` | ✅ |
| `gst-plugins-good` | matroska、VP9、音频等 | ✅ |
| `gst-plugins-bad` (+`-libs`) | `subtitleoverlay`、`assrender`、nvcodec、v4l2codecs、GstPlay | ✅ |
| `gst-libav` | `avdec_*` 软件回退 | ✅ |
| `gst-plugin-va` | VA-API 解码器 | ✅ |
| `intel-media-driver` + `libva` | Intel VA 驱动（AMD 用 Mesa） | ✅ |
| **`gst-plugin-gtk4`** | **`gtk4paintablesink`，GTK4 嵌入必需** | ❌ **需加入依赖** |
| `pipewire`/`pipewire-pulse` | 音频输出 | ✅ |
| `gst-plugins-ugly` | 额外专利格式（可选） | ✅ |

其他发行版注意：

- Fedora 包名 `gstreamer1-plugin-gtk4`；Debian/Ubuntu 的包名与可用性需在
  目标发行版核实（部分版本可能未打包，需要自行构建 gst-plugins-rs）。
- Flatpak：需要 Wayland socket、`--device=all`（或 VA-API 设备访问）以及
  runtime 中的 GStreamer/VA 插件；GNOME runtime 是否自带
  `gtk4paintablesink` 需在打包阶段验证，否则需随应用打包。
- MPL-2.0（gtk4 插件）与 GPL-3.0-or-later 兼容；GStreamer 为 LGPL，
  `gst-libav`/FFmpeg 的许可证按发行版构建而定，MediaL 的 GPL-3.0 不构成
  冲突，但分发时仍需保留相应许可证与源码获取说明。

**本任务未修改 Meson 依赖**；以上供“架构骨架/构建文档”阶段落地。调研时
skeleton 仍只依赖 GTK4，`meson setup build && meson compile -C build` 不受影响；实现后
`src/backend/gst/` 与 Meson 依赖已按本调研接入，见 [BUILD.md](../BUILD.md)。

---

## 11. 已知坑与风险

1. **`gtk4paintablesink` 默认不存在**：Arch 有包但未预装；`ElementFactory.make`
   返回 NULL。**不要用 `autovideosink` 兜底**（本机实测另开 XWayland 窗口）。
   → 启动检测 + 安装提示 + 可选的 appsink 降级。
2. **Rank 为 none**：不会自动被 `autovideosink` 选中；必须显式设置
   `video-sink`。这与“硬解自动选择”是两件事，不要混淆。
3. **Vala 无法实现 `GstPlay.VideoRenderer`**：vapi 接口为空。按 §7.2 直接设置
   playbin3 的 `video-sink`；不要照搬 C 的 renderer 示例。
4. **GstPlay API unstable**：升级 GStreamer 时需回归；封装层隔离，
   避免 UI 直接调用 `GstPlay`。
5. **DMABuf 条件**：需要 GTK ≥ 4.14、Wayland、compositor 支持 dmabuf；
   X11 下走 GL 上传。NVIDIA 专有驱动/Wayland 的 dmabuf modifier 兼容性需
   单独验证；失败时应自动落到 GL/系统内存（插件会协商）。
6. **首次创建 sink 的线程/初始化顺序**：必须在 GTK 初始化后、主线程创建；
   否则 GL context/GTK 未初始化报错。
7. **VA 解码器声明 profile 过宽**：HEVC 4:4:4 等可能声明支持但驱动失败；
   需要应用层 error→软件重试（§4.4），不要假设“注册了就能解”。
8. **系统内存往返拷贝**：VA 解码器仅在下游支持 `VAMemory`/`DMABuf` 时保持
   零拷贝；若中间插入 `videoconvert` 或 sink 只接受系统内存，4K 性能会大幅
   下降（实测 4K 从 218 fps 降到约 40 fps 墙钟）。排查时看 sink caps 与
   `GST_DEBUG=*:6` 是否插入 `videoconvert`。
9. **默认 seek 不精确**：`accurate-seek=false` 会跳到关键帧附近（快速但
   不帧精确）；拖动预览与最终 seek 要分开处理。
10. **倍速无 instant-rate-change**：GstPlay 未暴露该 flag，变速可能有音频
    停顿/音调变化；需要高品质变速时改 pipeline 级 seek。
11. **缓冲策略**：playbin3 默认 `buffer-duration` 极大，网络场景需显式配置；
    本机未做弱网/限速测试。
12. **字幕样式/位图字幕**：文本 SRT 已验证；ASS/PGS 需要实际素材回归。
    字幕烧录在视频分辨率上，缩放清晰度不如 GTK 原生文字。
13. **HDR**：默认不 tone-map；`vapostproc` 有 `hdr-tone-mapping`，但 HDR
    显示/色彩管理未验证，v1 建议明确“SDR 优先”。
14. **NVDEC/V4L2 未在本机验证**：不要因为本机 `nvcodec`/`v4l2codecs`
    0 特性就在代码中排除它们；按平台自动选择，并在目标硬件回归。
15. **音频**：`pipewiresink` rank 为 0，`autoaudiosink` 实际用 `pulsesink`
    （PipeWire 兼容层），工作正常；不要强行指定 `pipewiresink`，除非有明确
    需求并完成测试。
16. **安全**：GStreamer 插件解析不可信媒体，历史上有多起解析漏洞；应保持
    插件更新，后续考虑 Flatpak/沙箱。

---

## 12. 对 MediaL 的实施建议

### 12.1 模块落点

```text
src/player/
  player-controller.vala     # GstPlay + SignalAdapter 封装，暴露 MediaL 状态/信号
  video-surface.vala         # gtk4paintablesink 检测、Gtk.Picture、窗口尺寸同步
  hardware-decoder.vala      # 硬解策略、rank 调整、失败元素记录/重试
  media-tracks.vala          # 音轨/字幕列表与切换（stream-id）
  playback-config.vala       # accurate seek、缓冲、音量、循环
```

- UI 只依赖 `PlayerController` 的枚举/信号，不直接持有 `GstPlay`。
- `main.vala` 中 `Gst.init()` 先于 GTK 初始化；sink 创建在主线程。
- 错误分类：
  - `MISSING_PLUGIN` → 提示缺少的插件/安装方式；
  - 解码/协商错误 → 询问是否用软件解码重试，并记住该编码的偏好；
  - sink 缺失 → 提示安装 `gst-plugin-gtk4`。
- 设置页：
  - 硬件解码：自动/关闭；
  - 精确 seek（默认关）；
  - 音频输出设备（后续用 `GstDeviceMonitor`）；
  - 调试信息：当前解码器、是否 DMABuf、GStreamer 版本。

### 12.2 里程碑建议

1. **M1 播放核心**：GstPlay + gtk4paintablesink + 打开文件/URL、播放/暂停、
   进度、音量、全屏；验证 1080p H.264/HEVC/AV1 与 4K HEVC。
2. **M2 轨道与字幕**：音轨/字幕菜单、外挂字幕、字体/偏移、截图。
3. **M3 硬解策略**：错误回退、按编码记忆、硬件信息展示、性能回归脚本。
4. **M4 网络与体验**：HTTP/HLS、缓冲 UI、倍速、播放列表/记忆位置。
5. **M5 打包**：依赖声明、Flatpak、NVIDIA/AMD/ARM 回归。

### 12.3 测试建议

- 生成固定素材（本机可用 `vah264enc`/`vah265enc`/`svtav1enc`），覆盖
  H.264 8-bit、HEVC 10-bit、AV1、VP9、H.264 High 10（回退）。
- 集成测试用 `fakesink` 验证解码器选择与回退，不依赖显示器：
  - 断言 `decodebin3` 选择 `vah264dec`；
  - 设置 `GST_PLUGIN_FEATURE_RANK=vah264dec:0` 后断言 `avdec_h264`；
  - 用无效 `LIBVA_DRIVER_NAME` 断言仍能播放。
- GUI 测试在 CI 中跳过或使用虚拟 compositor；本机手工验证
  `gtk4paintablesink` DMABuf（可用 `GST_DEBUG=gtk4*:5` 统计帧）。
- 性能回归记录 user+sys CPU 与丢帧数，重点 4K HEVC 10-bit。

---

## 13. 未验证项（诚实边界）

- 无 NVIDIA GPU / 无 AMD GPU：NVDEC、AMD VA-API 未实测。
- 无 V4L2 M2M 设备：`v4l2codecs` 未实测。
- 无 HDR 显示器：HDR/10-bit 色彩正确性只验证了“能解码、能输出 DMABuf”，
  未做色彩测量。
- 未做弱网/HTTP/HLS 缓冲与 seek 测试；缓冲设计基于 playbin3 文档与 API。
- 未做 ASS/PGS 字幕实际渲染测试；仅确认 `assrender` 存在、文本字幕链路工作。
- 未做 4K 60 fps 实时 GUI 播放、长时间 A/V 同步、可变刷新率测试。
- `gst-plugin-gtk4` 通过 `/tmp` 解包 + `GST_PLUGIN_PATH` 验证，未安装到系统；
  系统级安装与包依赖解析属于后续打包阶段。
- 未测量功耗/温度；CPU 数据仅代表用户态时间。
- 音频只确认 PipeWire sink-input 建立，未做听感/延迟/多设备测试。

---

## 14. 复现命令（本机只读验证）

```sh
# 环境
gst-inspect-1.0 --version
pkg-config --modversion gtk4 gstreamer-1.0 gstreamer-video-1.0 gstreamer-play-1.0
pacman -Q gstreamer gst-plugins-base gst-plugins-bad gst-libav gst-plugin-va \
          libva intel-media-driver gst-plugin-gtk4
lspci -nn | grep -Ei 'vga|display'
ls -l /dev/dri

# 解码器与 rank
gst-inspect-1.0 va | head -40
gst-inspect-1.0 vah264dec | grep -A2 'profile:'
gst-inspect-1.0 vah265dec | grep -A2 'profile:'

# 生成测试素材（示例：1080p H.264 / HEVC 10-bit / AV1）
gst-launch-1.0 -q videotestsrc num-buffers=600 pattern=ball \
  ! video/x-raw,format=NV12,width=1920,height=1080,framerate=30/1 \
  ! vah264enc ! h264parse ! mp4mux ! filesink location=test1080p.mp4

gst-launch-1.0 -q videotestsrc num-buffers=600 pattern=ball \
  ! video/x-raw,format=P010_10LE,width=1920,height=1080,framerate=30/1 \
  ! vah265enc ! h265parse ! mp4mux ! filesink location=test1080p10.mp4

gst-launch-1.0 -q videotestsrc num-buffers=300 pattern=ball \
  ! video/x-raw,format=I420,width=1920,height=1080,framerate=30/1 \
  ! svtav1enc preset=12 ! av1parse ! mp4mux ! filesink location=test1080p.av1.mp4

# 解码器选择/回退
GST_DEBUG=decodebin3:5 gst-launch-1.0 -q filesrc location=test1080p.mp4 \
  ! decodebin3 ! fakesink sync=false 2>&1 | grep -E 'created decoder'

GST_PLUGIN_FEATURE_RANK=vah264dec:0 gst-launch-1.0 -q \
  filesrc location=test1080p.mp4 ! decodebin3 ! fakesink sync=false

LIBVA_DRIVER_NAME=bogus gst-launch-1.0 -q filesrc location=test1080p.mp4 \
  ! decodebin3 ! fakesink sync=false

# gtk4paintablesink 临时验证（不安装）
# 从 Arch 镜像下载 gst-plugin-gtk4 包后解压到 /tmp/opencode/gtk4pkg
GST_PLUGIN_PATH=/tmp/opencode/gtk4pkg/usr/lib/gstreamer-1.0 \
  gst-inspect-1.0 gtk4paintablesink

GST_PLUGIN_PATH=/tmp/opencode/gtk4pkg/usr/lib/gstreamer-1.0 \
GST_GTK4_WINDOW=1 GST_DEBUG=gtk4*:5 \
  gst-launch-1.0 -q playbin3 uri=file:///tmp/opencode/gsttest/test1080p.mp4 \
  video-sink=gtk4paintablesink

# Vala 编译验证
valac --pkg gtk4 --pkg gstreamer-1.0 --pkg gstreamer-play-1.0 \
      valatest.vala -o valatest
```

实测输出要点：

- `decodebin3` 选择 `vah264dec0`；
- 降权/无效 VA 驱动后选择 `avdec_h264-0` 且退出码 0；
- `gtk4paintablesink` 日志出现 `GdkWaylandGLContext`、
  `Created frame using DmabufTextureBuilder`；
- Vala 程序输出 `VALA_OK`，4 s 内 122 帧 DMABuf。

---

## 15. 参考资料

- GStreamer Play Library（含 “API unstable” 说明）：
  <https://gstreamer.freedesktop.org/documentation/play/index.html>
- GstPlay API：<https://gstreamer.freedesktop.org/documentation/play/gstplay.html>
- playbin3 文档（流选择、缓冲、自定义 sink）：
  <https://gstreamer.freedesktop.org/documentation/playback/playbin3.html>
- gtk4paintablesink 文档（DMABuf、GTK 版本要求、属性）：
  <https://gstreamer.freedesktop.org/documentation/gtk4/index.html>
- gst-plugins-rs 仓库（gtk4 插件，MPL-2.0）：
  <https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs>
- Centricular：GTK4 GStreamer sink 的 DMABuf 导入：
  <https://centricular.com/devlog/2024-04/gtk4-dmabuf-import/>
- Arch Linux `gst-plugin-gtk4` 包：
  <https://archlinux.org/packages/extra/x86_64/gst-plugin-gtk4/>
- VA-API：<https://github.com/intel/libva>
- Intel media driver：<https://github.com/intel/media-driver>
- GStreamer 1.28 发布说明：
  <https://gstreamer.freedesktop.org/releases/1.28/>

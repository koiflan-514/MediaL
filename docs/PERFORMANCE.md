# MediaL 播放与 seek 性能报告

> 日期：2026-12-07
> 分支：`perf/backend-seek`（已合入 `main`；§4.6 为集成后复测）
> 基线：`main` @ `1643f74`（MediaL 0.1.0）
> 范围：后端 `src/backend/gst/gst-player-controller.vala` 与基准测试/文档；UI 交互层的复测见 [UI_INTERACTION.md](UI_INTERACTION.md) §4.6
> 关联：[ARCHITECTURE.md](ARCHITECTURE.md)、[TESTING.md](TESTING.md)、[DECISIONS.md](DECISIONS.md)（ADR-014）

---

## 1. 结论

进度条 seek 的“很大延迟”主要不是 GTK/Vala 渲染慢，而是 **playbin3 的非 flushing seek 会先把已排队的约 0.57–0.94 s 数据播完/排空，才真正跳到目标位置**。旧实现还把这个阻塞调用放在 GTK 主线程上，并在 seek 后继续把旧位置上报给 UI，导致：

- 用户松手后 0.57–0.94 s 才看到目标画面；
- 主线程单次 `seek()` 中位 3.9–25.1 ms、最大 122.8 ms（1080p 另一次运行），期间界面不能重绘；
- seek 后进度条先被旧位置回拉（每次 seek 约 3–9 次过期 `position_changed`），再跳到目标。

改为 **flushing + accurate seek**，加上 seek 合并、过期位置过滤和去除每次状态变化时的解码器树遍历后：

| 指标 | 修改前 | 修改后 |
| --- | --- | --- |
| 1080p H.264 长 GOP seek 到目标帧（中位） | 842 ms | 1.4–1.5 ms |
| 1080p H.264 最差目标（GOP 内 5 s 处，accurate） | 944 ms | 129–232 ms |
| 1080p HEVC 长 GOP（中位） | 570 ms | 1.5 ms |
| 4K HEVC（中位 / 最差） | 706 / 762 ms | 217 / 250 ms |
| `seek()` 调用阻塞主线程（中位） | 4–22 ms | 0.5–1.0 ms |
| 12 次 seek 风暴的主线程总阻塞 | 453–456 ms | 6.5–7.2 ms |
| seek 后过期位置上报（8 次 seek 合计） | 24–36 次 | 0 次 |
| 启动首帧（从窗口 activate 计） | 77.7–83.4 ms | 79.3–83.4 ms（无回退） |
| 5 s 稳定播放掉帧 | 0 | 0 |
| 硬件解码 / DMABuf 零拷贝 | 已生效 | 已生效（未改路径） |

4K 长 GOP 的 217–250 ms 是 accurate seek 从上一关键帧解码到目标的真实成本（不是主线程阻塞）；目标正好落在关键帧时为 2.6–5 ms。集成分支用更长的目标集复测最差为 315.8 ms（§4.6），同样属于解码成本。

---

## 2. 测试环境

```text
Distro:      CachyOS（Arch 系）
Kernel:      Linux 6.x
CPU:         20 线程 x86_64
GPU:         Intel Meteor Lake（i915/xe），VA-API
Session:     Wayland（niri），1280x720 窗口
GTK:         4.24.2
GStreamer:   1.28.9
Vala:        0.56.19
Meson:       1.12.1
Sink:        gtk4paintablesink 0.15.4
```

播放实测解码器：`vah264dec` / `vah265dec`（`hardware_decoded=true`）。sink 当前 caps：

```text
video/x-raw(memory:DMABuf), format=DMA_DRM, drm-format=NV12,
width=1920, height=1080, framerate=30/1
```

即 **DMABuf 零拷贝路径生效**；没有看到系统内存回拷。4K 的 CPU 主要花在 VA 解码、缩放/合成上，不是 Vala 业务代码。

---

## 3. 测量方法

新增 `tests/bench-seek.vala`（只在 `meson compile` 时构建，不注册进 `meson test`，因为它需要显示器和素材）。它驱动**真实的** `GstPlayerController` 和真实的 `gtk4paintablesink`：

1. 创建 1280x720 的 `Gtk.ApplicationWindow` + `Gtk.Picture`，接上 `video_surface` 的 `Gdk.Paintable`。
2. 在 sink 的 sink pad 上安装 `BUFFER | EVENT_DOWNSTREAM` probe：
   - 只在 seek 后出现**新的 SEGMENT** 事件时开始计时新数据，避免把旧位置的高 PTS buffer 误当成目标帧；
   - 记录“seek 请求 → 首个 PTS 达到目标的新 buffer”；
   - 同时记录 `Gdk.Paintable::invalidate_contents`（帧交给 GTK 的时间）。
3. 连接 `PlayerController.position_changed`：
   - 忽略 `seek()` 内部同步发出的目标位置；
   - 统计“到达目标前、仍为旧位置”的过期更新次数；
   - 记录“请求 → 位置到达目标”的延迟。
4. 每个目标先播放 3 s 再 seek，避免把首次 preroll 混进数据；连续目标之间等待 500 ms。
5. 稳定播放阶段读取 `/proc/self/stat`、`/proc/self/status` 和 sink 的 `stats` 结构，得到 CPU、RSS、rendered/dropped。
6. 基线二进制用 `main` @ `1643f74` 在独立 worktree 中构建，测试 harness 与优化分支完全相同。
7. 所有 `TRIAL` 同时记录两个口径：`sent_us`（后端 `seek()` 调用耗时，含主线程阻塞）与 `target_buf_us`（seek 到目标帧，含 GStreamer/GOP 解码）；报告和阈值必须分列，不能把后者当作代码延迟。UI 的 250 ms 去抖属于前端，不计入后端指标。

素材（本地生成，不进入仓库）：

```sh
# 60 s 1080p H.264，GOP 2 s / 10 s
gst-launch-1.0 -q videotestsrc num-buffers=1800 pattern=ball \
  ! video/x-raw,format=NV12,width=1920,height=1080,framerate=30/1 \
  ! vah264enc key-int-max=60 ! h264parse ! mp4mux ! filesink location=h264-1080p-60s-gop2.mp4

# 60 s 1080p HEVC，GOP 10 s
gst-launch-1.0 -q videotestsrc num-buffers=1800 pattern=ball \
  ! video/x-raw,format=NV12,width=1920,height=1080,framerate=30/1 \
  ! vah265enc key-int-max=300 ! h265parse ! mp4mux ! filesink location=hevc-1080p-60s-gop10.mp4

# 20 s 4K HEVC，GOP 5 s
gst-launch-1.0 -e -q videotestsrc num-buffers=600 pattern=ball \
  ! video/x-raw,format=NV12,width=3840,height=2160,framerate=30/1 \
  ! vah265lpenc key-int-max=150 ! h265parse ! mp4mux ! filesink location=hevc-4k-20s-gop5.mp4
```

运行：

```sh
meson compile -C build
./build/tests/medial-bench-seek /path/to/file.mp4 \
  --targets 45,10,50,20 --trials 2 --settle 3000
```

`--targets` 单位是秒；`TRIAL` 行输出原始数据，`SUMMARY` 行输出启动、CPU、RSS、rendered/dropped、解码器和 sink caps。`--burst` 连续发 12 个请求（间隔 25 ms）并输出 `BURST` 汇总；`--steady-only` 只测启动/CPU/RSS/掉帧。

语言无关对照（不需要 Vala/GTK，只用 PyGObject 的 GstPlay + 实时 fakesink）：

```sh
./tests/gstplay-seek-probe.py /path/to/file.mp4
```

---

## 4. 修改前后数据

### 4.1 seek 到目标帧（请求 → 新 SEGMENT 后的目标 PTS buffer）

每次运行 4 个目标 × 2 轮，共 8 次 seek；单位 ms。

| 素材 | 基线 min / 中位 / p95 / max | 优化后 min / 中位 / p95 / max |
| --- | --- | --- |
| H.264 1080p GOP 2 s | 839.2 / 842.3 / 845.7 / 845.7 | 1.2 / 1.4 / 37.9 / 37.9 |
| H.264 1080p GOP 10 s | 840.5 / 842.1 / 943.7 / 943.7 | 1.1 / 1.5 / 128.6 / 128.6 |
| HEVC 1080p GOP 10 s | 568.5 / 570.0 / 572.7 / 572.7 | 1.1 / 1.5 / 118.4 / 118.4 |
| HEVC 4K GOP 5 s | 582.3 / 706.1 / 762.0 / 762.0 | 2.6 / 216.8 / 250.4 / 250.4 |

`p95/max` 在多次运行间有波动（同机其他任务占用 CPU），GOP 中间目标的 1080p H.264 实测为 **129–232 ms**、HEVC 1080p 为 **118–199 ms**、4K HEVC 为 **216–250 ms**；min/中位稳定。基线中位始终在 570–842 ms。

解读：

- 基线几乎是一个**固定 ~0.57–0.94 s** 的延迟，与目标是否关键帧无关 —— 这是非 flushing seek 在排空队列。
- 优化后目标若正好是关键帧（如 10 s、50 s、20 s、15 s），约 **1–5 ms** 就出帧。
- 目标在 GOP 中间时，accurate seek 需要从上一关键帧解码到目标：
  - 1080p H.264 GOP 10 s 的 45 s 目标：约 129–232 ms（解码 150 帧）；
  - 4K HEVC GOP 5 s 的 3/8/18 s 目标：约 216–250 ms；15 s（关键帧）为 2.6–5 ms。
- 4K 最短 2.6 ms，说明 15 s 关键帧目标同样是一帧到达；其余目标稳定在 216–250 ms，可预测。

### 4.2 `seek()` 调用本身（GTK 主线程阻塞）

`TRIAL sent_us` 是 `GtkPlayerController.seek()` 从进入到返回的时间；基线是同步非 flushing seek，优化后是同步 flushing seek。

| 素材 | 基线中位 / 最大 | 优化后中位 / 最大 |
| --- | --- | --- |
| H.264 1080p | 8.7–9.5 / 11.0–12.8 ms（另一次运行最大 122.8 ms） | 0.5 / 0.6–0.9 ms |
| HEVC 1080p | 3.9 / 6.5 ms | 0.6 / 0.7 ms |
| HEVC 4K | 21.8 / 25.1 ms | 1.0 / 1.5 ms |

flushing seek 的 `gst_element_seek()` 立即返回，解码在流线程完成；主线程不再被一次 seek 卡住几十毫秒。

### 4.3 seek 后过期位置上报（进度条回拉）

基线在每次向前 seek 后会把旧位置继续 `position_changed` 给 UI：8 次 seek 合计 24–36 次；优化后仅发布一次同步目标位置，其他旧位置被 `SEEK_POSITION_GUARD_US` 过滤，合计 **0 次**。

### 4.4 seek 风暴（12 次、间隔 25 ms）

| 指标 | 基线 | 优化后 |
| --- | --- | --- |
| 12 次 `seek()` 主线程总耗时 | 453–456 ms | 6.5–7.2 ms |
| 单次 `seek()` 最大阻塞 | 173–174 ms | 0.71–0.78 ms |
| 过期位置上报 | 7 | 0 |
| 风暴结束 2.5 s 后管线位置 | 21.9 s | 22.5 s |

优化后 30 ms 合并窗口把 12 个请求压缩成少量实际 seek，只保留最新绝对目标；基线则逐个同步执行，主线程累计阻塞近半秒。

### 4.5 启动、CPU、RSS、掉帧

`--steady-only` 播放 5 s，3 次运行：

| 素材 | 实现 | 首帧 | RSS | CPU | rendered / dropped |
| --- | --- | --- | --- | --- | --- |
| H.264 1080p | 基线 | 77.7–83.4 ms | ~173.3 MB | 8.2–8.8% | 150 / 0 |
| H.264 1080p | 优化 | 79.3–83.4 ms | ~173.2 MB | 8.4–8.8% | 150 / 0 |
| HEVC 4K | 基线 | 77.7–79.8 ms | ~184.6 MB | 31.2–32.2% | 150 / 0 |
| HEVC 4K | 优化 | 78.2–81.1 ms | ~184.7 MB | 30.2–32.6% | 150 / 0 |

首帧、RSS、掉帧没有回退；CPU 在基线/优化的重叠范围内（1080p 约 8.5%，4K 约 31% 是 VA 解码+缩放+合成总量）。`rendered=150` 对应 5 s × 30 fps，`dropped=0`。

### 4.6 集成分支复测（`main` 合并 UI + 后端，同一台机器）

在集成构建上重跑同一 `medial-bench-seek`、同一素材与目标（4 目标 × 2 轮）：

| 素材 | 基线中位 | 集成后中位 | 集成后最差 | 关键帧目标最短 |
| --- | ---: | ---: | ---: | ---: |
| 1080p H.264 GOP 10 s | 842 ms | **1.61 ms** | 222.7 ms（45 s，GOP 中间） | 1.22 ms |
| 1080p H.264 GOP 2 s | 842 ms | **1.34 ms** | 34.9 ms（45 s） | 1.08 ms |
| 1080p HEVC GOP 10 s | 570 ms | **1.45 ms** | 119.2 ms（45 s） | 1.30 ms |
| 4K HEVC GOP 5 s | 706 ms | **220.8 ms** | 315.8 ms（3 s） | 2.42 ms（15 s） |

- 12 次 seek 风暴：`sent_sum=3121 µs`、单次最大 `928 µs`、`stale=0`，最终位置正常前进。
- 稳态 5 s：H.264 1080p 首帧 81.3 ms、CPU 9.6%、RSS 173 MB、rendered 150 / dropped 0；4K HEVC 首帧 78.3 ms、CPU 31.6%、RSS 185 MB、rendered 150 / dropped 0；两者均为 `vah264dec`/`vah265dec`、`hw=1`、DMABuf NV12。
- 4K 的 315.8 ms 是 accurate seek 从上一关键帧解码的真实成本，不是主线程阻塞；同一构建的关键帧目标仍为 2.4–5.7 ms。
- 交互层复测（拖动中 seek、向后回跳、释放提交）见 [UI_INTERACTION.md](UI_INTERACTION.md) §4.6：向后回跳 35 → 0，释放→`seek()` 返回 8.6–22.0 → 1.25–1.80 ms。

---

## 5. 热路径分析

1. **非 flushing seek 的队列排空（最大头）**
   - `pipeline.seek(..., ACCURATE)` 不带 `FLUSH` 时，sink/队列里已有的约 0.57–0.94 s buffer 会先被消费，目标位置才生效。
   - 基线数据：所有目标（关键帧/非关键帧、向前/向后）都约 0.84 s，说明不是解码成本，而是队列深度。
   - 修复：`FLUSH | ACCURATE`。flush 丢弃旧队列，decoder 只从目标前的关键帧解到目标。

2. **主线程同步调用**
   - 旧 `seek()` 在主线程调用 `pipeline.seek()`；实测单次中位 3.9–25.1 ms、最大 122.8 ms，期间 GTK 不能处理输入/重绘。
   - 修复后 ≤1.5 ms；剩余解码在 GStreamer 流线程。

3. **seek 后的位置回拉**
   - `GstPlay` 的 `position_updated` 默认 100 ms 一次，seek 后的消息可能仍描述旧位置；UI 会把进度条拉回旧值。
   - 修复：记录最后一次 seek 目标，在 ±时间窗内丢弃远离目标的旧位置，到达目标或 2 s 超时后解除；同时去重相同位置。

4. **每次状态变化的解码器树遍历**
   - 旧代码在 GstPlay 每次 `PAUSED/PLAYING` 状态变化时 `schedule_decoder_refresh()`，递归遍历 playbin3 子树；flushing seek 会触发 BUFFERING/PLAYING，导致每次 seek 都在主线程走一遍管线树。
   - 修复：只在 `media_info_updated`（媒体/解码器真正变化）时刷新，状态变化不再遍历。

5. **重复的 UI 更新**
   - `duration_changed` / `media_info_changed` / 视频尺寸变化现在只在值实际变化时发出，减少启动阶段和 seek 前后的主线程工作。

6. **seek 风暴**
   - 30 ms 内到达的多个绝对 seek 只保留最后一个；相同目标 250 ms 内不重复发。UI 的拖动提交和键盘连发不会给 decoder 排一串 restart。

---

## 6. Vala/GTK 是否是瓶颈？是否需要 C23/Rust？

结论与独立语言评估一致（`docs/lang-eval` 分支 `f8880d6`，
`docs/LANGUAGE_EVALUATION.md`）：**不建议迁移，继续 Vala**。本分支只做
后端可测量部分的优化，不重写语言/架构评估。

先把两个口径分开：

| 口径 | 含义 | 本分支数据 |
| --- | --- | --- |
| 后端 seek 调用耗时（`sent_us`） | `GtkPlayerController.seek()` 进入到返回；代码路径 + 主线程 | 优化后中位 **0.5–1.0 ms**、最大 **1.5 ms** |
| seek 到首帧/目标帧（`target_buf_us`） | 请求 → 新 SEGMENT 后目标 PTS buffer 到达 sink；包含 GStreamer seek、解码器与 GOP 解码 | 关键帧 **1–5 ms**；1080p GOP 中间 **129–232 ms**；4K **217–250 ms** |

后者包含从上一关键帧解码到目标的时间，**不是 Vala 代码延迟**；不应把
GOP 解码成本算作后端实现开销。

证据：

- 独立语言评估（`docs/lang-eval` @ `f8880d6`）用无 GTK 的 fakesink
  测量：`gst_element_seek()` 调用本身 **0.49–3.19 ms**；seek 到首帧
  在 GOP 2 s / 10 s、硬解/软解下为 **3 / 14 / 119 / 188 ms**。调用耗时
  与首帧耗时明显是两回事。
- 本分支用 **Python + GI** 的独立 `GstPlay` 探针
  （`tests/gstplay-seek-probe.py`，完全不经过 Vala 代码）复现：
  非 flushing 到 45 s 为 **850.7 / 850.1 / 921.6 ms**，flushing 为
  **2.5 / 2.5 / 2.5 ms**；调用本身非 flushing 11.9–17.2 ms、
  flushing 0.32–0.39 ms。说明耗时由 GStreamer seek 语义与队列/解码
  决定，而不是 Vala 绑定。
- 每一帧的数据路径是 GStreamer → `vah264dec`/`vah265dec` →
  `gtk4paintablesink`（DMABuf）→ GTK 合成，**没有逐帧 Vala 代码**；
  sink caps 实测为 `memory:DMABuf`，零拷贝生效。
- 4K 稳定播放 CPU 约 **30–33%**（1080p 约 8.5%）的差距来自分辨率、
  解码与缩放；换成 C23/Rust 不会改变 VA-API 解码或 GTK 合成成本。
- 250 ms 级 UI 去抖属于前端交互（`gui/ui-interaction` 分支），不是
  后端延迟；本分支只做 30 ms seek 合并与主线程阻塞消除。
- 本次实际热路径（seek flags、主线程阻塞、过期位置、管线树遍历）都是
  GStreamer/GTK API 使用方式问题；C23/Rust 重写仍要面对同样的 API 语义。

建议：保持 Vala + GTK4 + GStreamer。迁移只应在有逐帧 CPU 采样证据、
且瓶颈位于 Vala 生成的 C 代码时考虑；目前没有这种证据。若未来出现
逐帧 UI 计算瓶颈，应先用 `perf`/sysprof 定位，再局部用 C/Rust 实现，
而不是整体重写。

---

## 7. 修改清单

- `src/backend/gst/gst-player-controller.vala`
  - `seek_pipeline()` 改为 `Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE`。
  - `seek()` 增加相同目标去重与 30 ms 合并窗口（`dispatch_seek` / `send_seek_now`）。
  - `on_position_updated()` 增加过期位置窗口过滤与相同值去重。
  - 移除 `PAUSED/PLAYING` 状态变化时的 `schedule_decoder_refresh()`；保留 `media_info_updated` 路径。
  - `duration_changed` / 视频尺寸变化去重。
  - 新增 `pipeline_position_us()` 诊断接口（基准/诊断用，不属于 UI 契约）。
  - `open/stop/shutdown` 清理合并计时器与 seek 保护状态。
- `tests/bench-seek.vala`、`tests/gstplay-seek-probe.py`、`tests/meson.build`
  - 新增真实后端 seek/播放基准工具（需显示器与素材，不注册进 `meson test`）。
- `docs/PERFORMANCE.md`（本文）、`docs/DECISIONS.md`（ADR-014）、`docs/ARCHITECTURE.md`（§4.3/§5.1）、`docs/REQUIREMENTS.md`（FR-PLAY-03、NFR-PERF-04/07/08）、`docs/TESTING.md`（§8.1、§9、§11）、`docs/research/gstreamer.md`（§5.2/§8.2/§9.5）、`docs/BUILD.md`（§4）、`docs/README.md`、`README.md`。

未修改：`src/ui/` 的拖动/提交逻辑、播放列表、设置、字幕/轨道、硬件解码策略。

---

## 8. 剩余限制与后续

- 4K 长 GOP 的 accurate seek 仍需 217–316 ms（从上一关键帧解码；集成复测最差 315.8 ms，与 backend-perf 的 217–250 ms 基线一致）。如果产品要求“拖动时立刻有画面”，可在 UI 的 `seek_previewed` 上增加 keyframe/flushing 预览 seek，松手后再 accurate 提交；这属于 UI 交互层改动，本次范围外。
- 倍速切换沿用原有 `apply_rate()` 的 flushing seek 路径；本次没有改变其语义，也没有把倍速纳入基准（基线本身在同一探针下位置增量也不稳定，属于既有问题）。
- 基准依赖显示器、`gtk4paintablesink` 和本地素材，不能作为 CI gate；CI 仍以 `meson test` 的 unit/ui/decoder-matrix 为准。
- CPU 数据受同机其他任务影响，表中给出的是 3 次运行范围；比较时看基线/优化是否重叠，而不是单次绝对值。

---

## 9. 规范文档对应关系

| 规范文档 | 同步内容 | 本文数据 |
| --- | --- | --- |
| [ARCHITECTURE.md](ARCHITECTURE.md) §4.3/§5.1 | seek flags/flush、位置过滤、主循环约束、DMABuf 路径 | §4.1–4.5 |
| [REQUIREMENTS.md](REQUIREMENTS.md) FR-PLAY-03、NFR-PERF-04/07/08 | seek/播放验收阈值与参考环境说明 | §4.1–4.5 |
| [TESTING.md](TESTING.md) §8.1/§9/§11 | 可复现流程、参考阈值、安装前基准门禁 | §3、§4 |
| [research/gstreamer.md](research/gstreamer.md) §5.2/§8.2/§9.5 | GStreamer seek 语义、flush 与 accurate 的区别、复测数据 | §4.1、§6 |
| [BUILD.md](BUILD.md) §4 | 基准工具/Python 探针的构建与运行 | §3 |
| [README.md](../README.md) | 当前状态、4K 长 GOP 已知限制 | §1、§8 |
| [DECISIONS.md](DECISIONS.md) ADR-014 | 决策、后果与否决方案 | §5、§6 |
| 语言评估 `docs/lang-eval` @ `f8880d6`（`docs/LANGUAGE_EVALUATION.md`） | 不建议迁移 Vala；seek 调用 0.49–3.19 ms 与首帧 3/14/119/188 ms 分列 | §6 |

---

## English summary

The large seek delay came from GStreamer, not from Vala or GTK: a non-flushing accurate seek first drains roughly 0.57–0.94 s of already queued buffers before the target position takes effect, and the old backend also ran that blocking call on the GTK main thread and forwarded stale positions to the UI. The report keeps two metrics separate: the backend `seek()` call (`sent_us`, median 0.5–1.0 ms, max 1.5 ms after the change) and seek-to-frame (`target_buf_us`, 1–5 ms for keyframe targets but 129–232 ms for 1080p mid-GOP and 217–250 ms for 4K mid-GOP because the decoder replays from the previous keyframe). The latter is GStreamer/GOP decode time, not Vala code latency. This matches the independent language evaluation on `docs/lang-eval` @ `f8880d6` (seek call 0.49–3.19 ms; first frame 3/14/119/188 ms for GOP2/GOP10 hardware/software), which is cited here rather than rewritten. Switching to `FLUSH | ACCURATE` seeks, coalescing rapid absolute seeks, filtering stale position updates, and removing a per-state decoder-tree walk reduced median seek-to-frame latency from ~842 ms to ~1.5 ms on long-GOP 1080p H.264 (worst accurate case 944 → 129–232 ms across runs), from ~570 ms to ~1.5 ms on 1080p HEVC, and from ~706 ms to ~217 ms on long-GOP 4K HEVC. A 12-seek storm's total main-thread blocking fell from ~455 ms to ~7 ms, and stale position emissions dropped from 24–36 per 8 seeks to zero. Startup, RSS and frame-drop numbers did not regress, and hardware decode plus DMABuf zero-copy were confirmed. An independent Python + GI `GstPlay` probe (no Vala code at all) reproduced the same split: 850–922 ms for non-flushing seeks versus 2.5 ms for flushing seeks to 45 s, so a C23/Rust rewrite is not justified by this evidence.

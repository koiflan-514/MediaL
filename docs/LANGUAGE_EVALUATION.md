# MediaL 语言与架构评估：Vala / C23 / Rust

> 状态：评估报告（只改文档，不改产品代码）
> 基线：`main @ 1643f74`（MediaL 0.1.0，2026-12-07）
> 日期：2026-12-07
> 关联：[ARCHITECTURE.md](ARCHITECTURE.md)、[DECISIONS.md](DECISIONS.md)、[TESTING.md](TESTING.md)、[research/gstreamer.md](research/gstreamer.md)
> 结论：**当前不值得迁移**。保留 Vala + GTK4 + GStreamer；C23 不是迁移目标；Rust 只在出现可测量的瓶颈或维护阻塞时，按“先后端、后 UI”的分阶段方案评估。
>
> **集成后注记（2026-12-07，integrate/team-617c3c4275af）**：本报告的测量基线是 `main @ 1643f74`。该结论已被后续实现验证：UI 侧移除了 250 ms 拖动中途去抖（`gui/ui-interaction`），后端改用 flushing seek 并过滤陈旧位置（`perf/backend-seek`），鼠标手势也已补齐。集成后 seek 到目标帧的中位延迟为 1.1–2.6 ms（关键帧目标）/ 122–232 ms（GOP 中间目标），见 [PERFORMANCE.md](PERFORMANCE.md)；因此文中“当前等待 250 ms”均指**评估基线时**的行为，不是集成后的代码。

---

## 1. 执行摘要

| 问题 | 结论 | 关键证据 |
| --- | --- | --- |
| Vala 前端是否性能不足？ | **没有证据支持**。Vala 编译为原生 C，无 VM/GC；UI 热路径与 C/Rust 微基准在同一量级。 | 10 Hz 定时器 8 秒 CPU 中位数 10 ms（3 种语言相同）；100 ms 定时器抖动 C23/Vala/Rust 均为 median 100 ms、p95 101 ms；Vala 生成的 C 直接调用 `gst_element_seek()`。 |
| 后端是否性能不足？ | **瓶颈不在语言，而在 GStreamer/解码/媒体本身**。 | `seek()` 调用本身 0.5–3.2 ms；seek 到新帧的 GStreamer 下限 3–188 ms（取决于 GOP 与硬/软解）。 |
| 进度条延迟大的原因？ | 评估基线时主要是 **250 ms UI 去抖（debounce）** + accurate seek/preroll + 100 ms 位置更新，不是 Vala 开销（该去抖已在集成分支移除）。 | `src/ui/controls.vala:971` 的 250 ms 定时器；`src/backend/gst/gst-player-controller.vala:646` 的 accurate seek；实测 seek 下限见 §3.4。 |
| 鼠标功能偏少是否因为语言？ | **不是**。是交互实现缺口；评估基线时右键菜单、双击全屏、移动唤出控制栏已有，单击播放/暂停、滚轮 seek/音量、中键等尚未接入（集成后已补齐）。 | `src/ui/main-window.vala:714`（双击）、`:779`（右键）；评估时未发现滚轮/中键/单击播放控制器。 |
| 应该迁哪一层？ | **现在都不迁**。若未来必须迁移：优先后端（Rust），UI 最后；不建议 C23。 | 后端有 `PlayerController` 契约，可独立替换并 A/B；UI 迁移成本最高且无性能收益。 |
| 迁移成本？ | 全量对齐约 **3–6 人月（估算）**，后端单独约 **3–6 周**；不含回归和发版风险。 | 代码量、33 项门禁矩阵与响应式/i18n 验收；见 §5。 |
| C23 是否值得？ | **不值得作为迁移目标**。C23 只是编译器方言；Vala 生成的 C 已经能在 `-std=c23` 下构建。 | GCC 16 默认 `__STDC_VERSION__ = 202311L`；`build-c23` 用 Vala 生成的 C 构建成功。 |

**一句话建议**：把“换语言”从当前路线图移除；把同样的时间投入到可测量的 seek 策略、鼠标交互和位置更新节流上，收益更大且风险更低。

---

## 2. 方法与边界

### 2.1 评估对象

- 基线：当前 `main` 提交 `1643f7493435bf2e8424f53926727f4f57b47732`，工作区为同一提交的独立 worktree。
- 产品代码：**未修改**。本报告只新增/修改 `docs/`。
- 微基准/原型：全部位于 `/tmp/opencode/lang-eval/`，不进入 Meson 构建、不进入安装包。
- 现有性能数据：引用同一提交的独立安装门禁报告 `/tmp/opencode/medial-retest/GATE_REPORT_1643f74.md` 及其日志；只作为交叉验证，不替代本次测量。

### 2.2 环境

| 项 | 值 |
| --- | --- |
| 发行版 / 内核 | CachyOS Linux / `7.3.7-2-cachyos` |
| CPU / GPU | 20 线程；Intel Raptor Lake-P UHD Graphics（VA-API） |
| 会话 | Wayland + niri，eDP-1 1920×1200@60 |
| Vala | 0.56.19 |
| GCC | 16.2.1（默认 `__STDC_VERSION__ = 202311L`，即 C23） |
| Rust | rustc 1.100.1 / cargo 1.100.1 |
| GTK / GStreamer | 4.24.2 / 1.28.9（`vah264dec`、`gtk4paintablesink` 可用） |
| Meson / Ninja | 1.12.1 / 1.13.2 |

### 2.3 三类证据

1. **静态与产物证据**：Vala 源码量、生成的 C、符号/动态依赖、二进制大小、构建时间；验证 Vala 生成的 C 可由 C23 编译器构建。
2. **语言微基准**：同一套 GTK4 控件树分别用 C23、Vala、Rust（gtk4 0.10.3）实现，测量进程启动到控件树就绪、空闲 RSS、10 Hz 定时器 CPU 与主循环抖动。**不显示窗口**，因此测的是 GTK 初始化 + 控件构造 + 主循环，不包含合成器上屏；这正好用于比较语言开销。
3. **GStreamer seek 下限**：用 C23 写一个与 MediaL 后端同路径的 `GstPlay/playbin3 + fakesink` 基准，测量 `gst_element_seek()` 调用耗时、位置稳定时间与目标帧到达时间。fakesink 排除 GTK/合成器，得到的是 GStreamer/解码/媒体下限。

### 2.4 限制（必须与结论一起读）

- 单机、单会话、未做 CPU 绑核；3 次重复取中位数，仍有噪声。
- 微基准是**合成控件树**，不是完整 MediaL；它回答“语言/运行时开销”，不回答“某个具体功能是否流畅”。
- seek 基准使用 `fakesink`，**不包含** `gtk4paintablesink` 上屏、合成器调度和显示器刷新；真实感知延迟会更高，但更高的部分同样不由应用语言决定。
- 迁移成本是基于代码量、API 面与现有门禁的**工程估算**，不是实测团队速度；实际值取决于团队熟悉度。
- 未在本机验证 NVIDIA/AMD/V4L2、X11、HDR 或 4K 路径；语言结论不依赖这些平台，但性能数字不能外推到所有平台。

---

## 3. 现状与测量结果

### 3.1 代码结构与产物

| 模块 | Vala 行数（`src/`） | 职责 |
| --- | ---: | --- |
| `src/core/` | 844 | `PlayerController` 契约、状态、媒体信息、错误、硬解偏好、sink 探测 |
| `src/backend/gst/` | 2,196 | GstPlay/playbin3、视频 surface、硬解策略、媒体探测 |
| `src/ui/` | 5,940 | 主窗口、响应式控制栏、播放列表、设置/信息/快捷键窗口 |
| `src/library/` | 575 | `GListModel` 播放列表、最近文件 |
| `src/settings/` | 497 | GSettings 封装、续播位置 |
| `src/`（main/application） | 141 | 入口与组合根 |
| **合计** | **10,193** | 27 个 class、2 个 interface、4 个 enum、46 个 signal |

构建与产物（干净构建，`/tmp/opencode/lang-eval/build-vala`）：

| 指标 | 值 |
| --- | --- |
| `meson setup` | 0.74 s elapsed（0.49 user / 0.16 sys） |
| `meson compile` | 3.28 s elapsed（23.31 user / 3.53 sys），60/60 target |
| `meson test` | 4/4 OK（unit、settings-schema-fallback、ui-widgets、decoder-matrix） |
| 二进制（未 strip） | 2,149,048 bytes |
| 二进制（strip 后） | 362,896 bytes |
| 动态依赖（`ldd`） | 113 个共享库 |
| Vala 生成的 C（仅应用） | 61,303 行 / 28 个文件 |

**含义**：Vala 不是解释执行。它把 1 万行 Vala 展开成约 6 万行 C（主要是 GObject 样板、属性/信号包装和引用计数），再交给 GCC。运行时没有 Vala VM、没有 tracing GC；对象生命周期仍是 GObject 引用计数。生成的 C 中可以直接看到：

```c
/* build-vala/src/medial.p/backend/gst/gst-player-controller.c:2015 */
ok = gst_element_seek (_tmp9_, self->priv->_rate, GST_FORMAT_TIME,
                       _tmp8_ | GST_SEEK_FLAG_ACCURATE,
                       GST_SEEK_TYPE_SET, target * 1000,
                       GST_SEEK_TYPE_NONE, (gint64) 0);
```

这与手写 C 调用的是同一个函数，参数准备只有少量临时变量和属性读取。

### 3.2 “现代 C23”已经是当前编译目标

- GCC 16 默认方言就是 C23（`__STDC_VERSION__ = 202311L`）。
- 额外做了一次独立构建：`meson setup build-c23 ... -Dc_args=-std=c23`，Vala 生成的 C **原样构建成功**（rc=0，0 个 `error:`）。
- 结论：使用 C23 语法/标准库并不需要“从 Vala 迁移到 C”；如果只是想用 C23 特性，可以通过编译选项和少量 `extern`/`[CCode]` 在现有工程内获得。真正需要论证的是“是否放弃 Vala 的 GObject 样板生成和类型检查”，而不是“是否用 C23 编译器”。

### 3.3 三语言 UI 微基准

三个程序构建同一控件树：HeaderBar、12 个按钮、水平 Scale、Label，以及 100 ms 定时器（模拟 10 Hz 位置更新）。不显示窗口，使用 Wayland GDK 初始化；每项 7 次。

| 实现 | 构建 | 二进制 | 启动到控件树就绪（median / min–max） | 空闲 RSS（median） | 8 s 内定时器 CPU（median） |
| --- | ---: | ---: | ---: | ---: | ---: |
| C23（gcc -std=c23 -O2） | 0.211 s | 17,424 B | 54 ms / 49–72 ms | 48,096 KB | 10 ms |
| Vala（valac -O2） | 0.433 s | 21,744 B | 60 ms / 49–71 ms | 48,172 KB | 10 ms |
| Rust（gtk4 0.10.3, release） | 42.05 s 冷构建（含依赖）；0.52 s 增量 | 524,360 B | 55 ms / 53–62 ms | 48,184 KB | 10 ms |

主循环抖动（120 个 100 ms tick，C23/Vala/Rust 各一组）：

| 实现 | interval median | p95 | max |
| --- | ---: | ---: | ---: |
| C23 | 100 ms | 101 ms | 101 ms |
| Vala | 100 ms | 101 ms | 101 ms |
| Rust | 100 ms | 101 ms | 101 ms |

**解读**：

- 启动、RSS、定时器 CPU、主循环抖动在三者之间没有有意义的差异；Vala 的 60 ms 与 C23 的 54 ms 落在 49–72 ms 的同一噪声带内。
- Rust 的启动优势不存在；它的二进制更大（静态链接 Rust 标准库/绑定），冷构建明显更慢。Rust 的编译期安全收益不能从这组数据中推出性能收益。
- 这些是**语言/运行时开销的上限**：完整 MediaL 的 UI 逻辑更复杂，但同一结论仍成立——10 Hz 级别的更新不是 CPU 热点。

原始数据：`/tmp/opencode/lang-eval/results/ui-micro-summary.tsv`、`ui-runtime.tsv`。

### 3.4 GStreamer seek 下限（与语言无关的基线）

基准路径与 MediaL 后端一致：`GstPlay`/playbin3，`pipeline.seek(1.0, TIME, ACCURATE[|FLUSH], SET target)`。为了得到干净的下限，seek 在 **PAUSED** 状态执行（flushing accurate seek，等待 preroll 与新 segment 的第一帧）；`fakesink` 排除 GTK/合成器。30 个样本、3 次重复，取中位数；解码器已用 `GST_DEBUG=decodebin3:5` 确认（默认 `vah264dec0`，`GST_PLUGIN_FEATURE_RANK=vah264dec:0` 时 `avdec_h264-0`）。

| 素材 / 解码 | `seek()` 调用 median | 调用 p95 | 位置稳定 median | 稳定 p95 | 首帧 median | 最差单次 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1080p H.264，GOP≈2，VA-API | 0.52 ms | 0.76 ms | **3 ms** | 27 ms | 3 ms | 30 ms |
| 1080p H.264，GOP≈2，软件解码 | 3.18 ms | 4.34 ms | **14 ms** | 55 ms | 14 ms | 61 ms |
| 1080p H.264，GOP≈10，VA-API | 0.49 ms | 0.89 ms | **119 ms** | 205 ms | 119 ms | 212 ms |
| 1080p H.264，GOP≈10，软件解码 | 3.19 ms | 4.41 ms | **188 ms** | 321 ms | 188 ms | 437 ms |

**关键比值**：

- 应用侧 `seek()` 调用成本 **0.5–3.2 ms**；seek 到新画面下限 **3–188 ms（中位数）**，最差 437 ms。
- 也就是说，即使把 Vala 调用开销优化到 0，用户仍会看到毫秒到数百毫秒的 GStreamer/媒体延迟；语言最多影响其中很小一段。
- GOP 从 2 变到 10，硬件解码的稳定时间从 3 ms 升到 119 ms；软件解码从 14 ms 升到 188 ms。**这是媒体/GOP/解码器差异，不是语言差异**。
- 评估基线时 MediaL 的 UI 还在 seek 值变化后等待 **250 ms** 才提交（`src/ui/controls.vala:971`），所以“拖动进度条后很久才跳”在当时的实现中有至少 250 ms 是 UI 去抖策略（集成后已改为释放即提交）；对 GOP2 硬解，它比 GStreamer 下限还大。这个策略可以调整，而不需要换语言。
- GstPlay 默认位置更新间隔为 100 ms（调研记录：[research/gstreamer.md](research/gstreamer.md) 第 263 行）；UI 的进度条本身按 10 Hz 更新，不是逐帧重绘。

原始数据：`/tmp/opencode/lang-eval/results/seek-paused-summary.tsv`；每个 case 的原始输出在 `/tmp/opencode/lang-eval/seek2/`。

### 3.5 现有 MediaL 安装门禁数据（交叉验证）

同一提交的独立门禁报告记录（`/tmp/opencode/medial-retest/GATE_REPORT_1643f74.md`）：

| 指标 | 值 | 备注 |
| --- | ---: | --- |
| 启动（20 次，窗口上屏） | 平均 **211 ms**，最大 266 ms | 含 GTK 初始化、schema、窗口/合成器 |
| 空闲 RSS | **79.5 MB** | 3 s→13 s 不变 |
| 1080p60 播放 RSS | **208.4 MB** | 3 s→23 s 不增长 |
| 10 s 播放平均 CPU | **15.8%** | 1080p H.264，硬解 |

这些数字由 GTK 控件树、GStreamer 缓冲/解码器、纹理/合成器共同决定；没有证据表明其中存在“Vala 运行时”这一项。RSS 主要由帧缓冲、GTK 缓存和 GStreamer 管线贡献；把同样的 GTK/GStreamer 调用换成 Rust 不会自动降低这些 C 库的内存占用。

---

## 4. 语言影响分析

### 4.1 播放与渲染热路径在哪里

```text
用户操作 → Vala/GTK 控件 → PlayerController 方法 → GstPlay/playbin3 (C)
        → demux/decode (C/asm, VA-API/NVDEC) → gtk4paintablesink (C/GL)
        → GTK 合成/上屏 (C)
```

应用语言只负责最左边的一小段编排：构造参数、发信号、更新少量控件状态。真正的时间花在 GStreamer 元素、解码器、GPU/合成器上。因此：

- **换 UI 语言不会让解码更快**；解码器仍是同一个 `vah264dec`/`avdec_h264`。
- **换后端语言不会让 seek 更快**；`gst_element_seek()` 仍要在同一个 pipeline 上完成 flush/preroll/decode。
- 如果瓶颈是“拖动时频繁 seek”，正确做法是减少 seek 次数/选择关键帧预览，而不是换语言。

### 4.2 内存与线程安全

| 维度 | Vala 现状 | Rust（gtk-rs/gstreamer-rs） | C23 |
| --- | --- | --- | --- |
| 运行时 | 原生 C，无 VM/GC | 原生，无 GC | 原生 |
| 对象生命周期 | GObject 引用计数；Vala 的 `owned/unowned/weak` 由编译器生成 | GObject 引用计数 + Rust 所有权/借用检查 | 手写 `g_object_ref/unref` |
| 释放后使用 | 编译器能查一部分，GObject 回调/信号仍可能悬垂 | Rust 代码内可在编译期排除大部分 UAF；`unsafe`/FFI 边界仍需审计 | 完全靠人工 |
| 数据竞争 | GLib 主循环 + `GLib.Idle` 编组；跨线程共享靠约定 | `Send/Sync` 排除 Rust 侧数据竞争；GTK 主线程亲和性仍需遵守 | 人工 |
| GObject 循环引用 | 仍可能泄漏，需要 weak/断开信号 | 仍可能泄漏；Rust 不能自动解决 GObject 环 | 更容易泄漏 |
| 现有架构 | `core` 不依赖 GTK；GStreamer 回调经 `SignalAdapter` 编组；已有明确退出顺序 | 可沿用同一契约 | 需要重写同样的边界 |

结论：Rust 的编译期安全是真实收益，但收益主要在**应用自有对象和并发逻辑**；它不会自动修复 GObject 循环、GTK 主线程误用或 GStreamer 回调生命周期。当前架构已经把线程边界集中到后端，迁移的边际安全收益小于重写引入的新风险。

### 4.3 Vala 的具体成本与可优化点

Vala 生成代码中的一些已知成本：

- 信号使用 `g_signal_emit_by_name()`（字符串查找）而不是缓存 `signal id` 的 `g_signal_emit()`；46 个信号、10 Hz 级别的更新下，绝对开销可忽略（本次微基准的定时器回调已包含 GObject 属性/控件更新，三种语言 CPU 相同）。
- 生成的 C 行数约为 Vala 的 6 倍；这是**源码体积/调试成本**，不是运行时成本。
- vapi 对新 API 可能滞后；当前 `gstreamer-play-1.0.vapi` 已覆盖 GstPlay 的主要 API，仍可能遇到新属性/新枚举缺口。这是真实的维护风险，但现有 ADR-003 已用 `PlayerController` 隔离，GstPlay 不足时可换显式 playbin3，而不必换语言。
- Vala 编译器/语言生态比 Rust 小；但本项目只依赖发行版自带的 `valac` + GTK/GStreamer vapi，构建 3.3 秒、二进制 363 KB，发行版打包简单。

如果未来 profiling 证明 UI 自身是热点，优先做这些 Vala 内优化，而不是迁移：

1. 缓存常用 GObject 属性/信号（避免重复字符串查找）。
2. 位置更新只改 label/scale，不重建菜单/不触发布局（当前 `Controls.set_position()` 已在做，保持）。
3. 控制栏显隐用 `Gtk.Revealer`/CSS 过渡，避免整窗重排。
4. 对高频状态变化做合并（`GLib.Idle` 或 100 ms 节流）。

---

## 5. 三种方案对比

| 维度 | 保留 Vala（推荐） | Rust：gtk-rs + gstreamer-rs | C23 |
| --- | --- | --- | --- |
| 可行性 | 已运行、已过门禁 | 可行；`gstreamer-play 0.25.0` 存在，原型成功构造 playbin3 | 可行但工作量最大；GObject/GTK 全手写 |
| 播放性能 | 基线 | 同一 C 库，预期无可测量提升 | 同一 C 库，预期无可测量提升 |
| UI 延迟 | 基线 | 同一 GTK C 渲染，预期无提升 | 同一 GTK C 渲染，预期无提升 |
| 启动/RSS | 基线（211 ms / 79.5 MB 空闲） | 微基准与 Vala 相同；二进制更大 | 微基准与 Vala 相同；二进制最小 |
| 内存安全 | GObject 引用计数 + 编译器部分检查 | Rust 所有权检查更强；FFI/GObject 边界仍 unsafe | 手写引用计数，最弱 |
| 构建 | 3.3 s；valac + Meson | 42 s 冷构建（含依赖）；增量 <1 s；cargo/MSRV | 0.2 s 级；gcc |
| 打包 | 发行版 valac/vapi；无 vendoring | 需 Rust 工具链/MSRV 或 vendoring；crate 供应链 | 只需 C 编译器；但代码量最大 |
| 维护风险 | vapi 滞后、GstPlay unstable | 重写回归、gtk-rs/gstreamer-rs 版本对齐、GstPlay 绑定 | GObject 样板与手写生命周期，缺陷率最高 |
| 迁移成本 | 0 | 全量 3–6 人月（估算）；后端单独 3–6 周 | 全量 4–8 人月（估算，且无性能收益） |
| 结论 | **保留** | **条件性备选**：仅在后端出现明确阻塞时 | **否决**：不作为迁移目标 |

### 5.1 Rust 原型验证

在 `/tmp/opencode/lang-eval/proto/rust-gst/` 做了最小验证（不进入产品构建）：

- 依赖：`gstreamer 0.25.4`、`gstreamer-play 0.25.0`、`gstreamer-video 0.25.4`，启用 `v1_28`。
- `cargo build --release` 成功；release 二进制 519,800 bytes；运行后成功构造 GstPlay，输出 `pipeline=playbin3 gst=GStreamer 1.28.9`。
- `gstreamer-play 0.25.0` 声明 `rust-version = 1.92`；本机 rustc 1.100.1 满足，但老发行版可能不满足。
- 说明：GstPlay 的 Rust 绑定可用，**但可用不等于值得重写**；它仍是对同一 C 库的包装，且 GstPlay 本身被上游标记为 unstable（见 [DECISIONS.md](DECISIONS.md) ADR-003）。

---

## 6. 迁移成本估算（明确标注为估算）

### 6.1 全量 Rust 迁移

| 工作包 | 代码量/范围 | 估算 | 主要风险 |
| --- | --- | ---: | --- |
| core + settings + library | 1,916 行；值对象、`GListModel`、GSettings、续播 | 1–2 周 | `GListModel` 子类化、GSettings 降级语义 |
| backend/gst | 2,196 行；GstPlay、硬解回退、seek/rate/pause 状态机、外挂字幕 | 3–6 周 | playbin3 的 seek/pause/rate 怪癖、错误映射、线程/退出顺序 |
| ui | 5,940 行；响应式 320–1920、125%/200% 文本、弹出层、a11y、i18n | 6–10 周 | 行为回归、布局/焦点/快捷键、截图门禁 |
| application/glue | 141 行；单实例、文件转交、生命周期 | 0.5–1 周 | GApplication/D-Bus 行为 |
| 测试/i18n/打包/复测 | 4 个 meson test + 33 项安装门禁 + 256 条翻译 | 2–4 周 | 需重跑硬解矩阵、真机、DESTDIR、AppStream |
| **合计（parity）** | 10,193 行 Vala | **约 13–23 人周 ≈ 3–6 人月** | 不含 30–50% 应急；不是实测团队速度 |

### 6.2 仅迁后端（Rust）

- 3–6 周（含 A/B 与解码矩阵），UI 不动；通过 `PlayerController` 契约替换。
- 收益：只有在 GstPlay/vapi 成为实际阻塞，或需要 Rust 的并发/解析能力时才成立。
- 风险：Rust 后端与 Vala UI 的 GObject 互操作、构建系统双栈、打包/调试复杂度；需要并行运行和回退开关。

### 6.3 C23 全量

- 需要手写 GObject 属性/信号/`GListModel`/GSettings 绑定；以 Vala 生成 C 的 61k 行为参照，手写量最少同量级，估算 **4–8 人月**，且不提供内存安全或性能收益。
- 否决理由不是“C23 不好”，而是“它不解决当前问题，且把 Vala 已自动化的样板变成人工维护”。

---

## 7. 明确建议

### 7.1 保留 Vala，不重写

- 保留 GTK4 + Vala + GStreamer 技术栈与现有模块边界。
- 保留 `PlayerController` 作为唯一后端契约；这是未来任何迁移的保险，不需要现在付出迁移成本。
- 把“语言迁移”从 v0.2 路线图中移除，改为“可测量的交互/播放打磨”。

### 7.2 用同样的时间做这些（按收益排序）

1. **Seek 交互策略**（最高收益）
   - 评估基线时拖动后固定等 250 ms 再提交（`src/ui/controls.vala:971`），比 GOP2 硬解的 3 ms 下限大两个数量级；集成后已改为释放即提交。
   - 建议：拖动中只做预览/关键帧 seek（`KEY_UNIT`/`SNAP_BEFORE`），释放时再做 accurate seek；或按素材 GOP/解码器自适应去抖。用 §3.4 的同一基准复测“感知 seek 延迟”。
2. **鼠标操作补齐**（用户直接感知；集成中已补齐）
   - 单击播放/暂停、滚轮 seek/音量、中键静音、点击进度条区域跳转、拖动进度条预览；右键/双击已有。
   - 这些都是 `src/ui/` 的 GTK 控制器与 action，与语言无关。
3. **位置更新与重绘**
   - 保持 100 ms 级别的位置更新；只更新 label/scale，不在每次 `position_changed` 重建菜单、触发整窗布局或重复格式化。
   - 用 `MEDIAL_DEBUG_LAYOUT`/帧计时器记录 UI 帧耗时，设定 16 ms 预算。
4. **启动与内存**
   - 当前 211 ms 启动、79.5 MB 空闲 RSS 已在可接受范围；若继续优化，优先减少启动时的插件/模型初始化，而不是换语言。
5. **测量文化**
   - 每个交互改动都记录“操作→可见反馈”的时间戳（seek 提交、首帧、UI 帧），并保留 §3.4 的 fakesink 基线作为对照，避免把 GStreamer 延迟误判为语言问题。

### 7.3 重新评估的触发条件

只有满足以下**可测量条件**之一，才重新打开迁移评估：

- 应用自身代码（排除 libgstreamer/解码器/GTK）在 1080p 播放中持续占 CPU > 10%，且 profiler 定位到 Vala 生成的代码；
- UI 主线程出现 > 50 ms 的卡顿，且归因于 Vala 运行时/生成代码，而非 GStreamer/合成器/磁盘；
- 每季度出现 ≥ 2 次无法用 `extern`/vapi 补丁解决的 GstPlay/GTK API 阻塞；
- 新功能必须依赖 Rust 生态（复杂异步网络、媒体索引、波形/缩略图并行计算），且 C/Vala 实现成本明显更高；
- GstPlay 被上游移除/不再维护，必须换后端（此时优先换显式 playbin3，而不是先换语言）。

如果触发的是“后端稳定性”而不是“语言性能”，应先按 ADR-003 的演进路径换成显式 playbin3；仍不足再考虑 Rust 后端。

---

## 8. 如果未来迁移：分阶段方案

> 原则：先测量、先隔离、先后端、后 UI；每一步都有回退开关和 A/B 数据。

### Phase 0：基线与预算（1–2 周）

- 固定 `PlayerController` 契约；为启动、seek（调用/稳定/首帧）、位置更新、UI 帧、CPU/RSS 建立自动记录。
- 用本报告的 fakesink 基线和真机门禁作为对照；定义“迁移收益”门槛（例如 seek 首帧降低 ≥ 20%，或 UI 卡顿减少 ≥ 50%），否则不进入下一阶段。

### Phase 1：隔离热点（2–4 周，可选）

- 只把**可测量的计算热点**（缩略图/波形/媒体索引/复杂解析）做成独立 Rust 库，通过 C ABI 被 Vala 调用；不碰 GTK 主线程对象。
- 收益验证后再决定是否扩大；这一步通常就能解决“需要 Rust 生态”的诉求，而无需重写播放器。

### Phase 2：Rust 后端（3–6 周）

- 用 `gstreamer-rs`（优先显式 playbin3，必要时 `gstreamer-play`）实现 `PlayerController`。
- 与 Vala 后端并行构建，feature flag/环境变量切换；跑同一套 decoder matrix、seek/pause/rate/字幕/错误/退出测试。
- A/B 记录 CPU/RSS、seek 调用/首帧、启动、崩溃率；只有达到 Phase 0 门槛才继续。

### Phase 3：UI（仅在有证据时，6–10 周）

- 不建议 Vala/Rust 混写同一窗口树（双运行时/双 GLib 绑定、调试与打包复杂度高）。
- 若必须迁移，整体重写 UI，沿用现有 `docs/UI_RESPONSIVE.md` 的断点/截图门禁与 256 条翻译，逐窗口替换并保留可回退二进制。
- 如果没有明确的维护/性能收益，**停在 Phase 2 或保持 Vala**。

### Phase 4：切换与打包

- 更新 Meson/打包（cargo vendoring、MSRV、许可证清单），重跑 33 项安装门禁、DESTDIR、AppStream、i18n、真机矩阵。
- 保留上一版二进制/回滚路径；不 force push、不覆盖远端历史。

---

## 9. 打包与维护风险

| 风险 | Vala（现状） | Rust | C23 |
| --- | --- | --- | --- |
| 工具链 | 发行版 `valac` + vapi；本机 0.56.19 | 需 rustc/cargo；`gstreamer-play 0.25` 要求 rustc ≥ 1.92 | 任意 C23 编译器 |
| 依赖获取 | 系统 GTK/GStreamer | crates.io + 系统 C 库；离线构建需 vendoring | 系统库 |
| 二进制 | 363 KB strip | 520–524 KB（原型/微基准） | 17 KB 微基准 |
| 构建时间 | 3.3 s | 42 s 冷构建（含依赖）；增量 <1 s | 0.2 s 级 |
| API 绑定 | vapi 可能滞后；GstPlay unstable | GIR 生成绑定；版本对齐（glib 0.22 / gtk4 / gstreamer 0.25） | 无绑定，直接 C |
| 许可 | GPL-3.0-or-later | gtk-rs/gstreamer-rs 为 MIT/Apache-2.0，兼容 | 同左 |
| 维护 | 代码量小、生态成熟 | 重写回归 + 双栈 + MSRV | 手写样板/引用计数，缺陷率最高 |

**打包结论**：Vala 的发行版集成成本最低；Rust 的供应链/MSRV/离线构建是实际负担；C23 没有生态收益。

---

## 10. 复现命令

以下命令均不修改产品代码；基准产物在 `/tmp`。

```sh
# 1) 当前提交的干净构建与测试
SRC=/home/kokoro/.local/share/opencode/worktree/723c72/team-617c3c4275af-lang-eval
meson setup /tmp/opencode/lang-eval/build-vala "$SRC" --prefix=/usr/local
meson compile -C /tmp/opencode/lang-eval/build-vala
meson test -C /tmp/opencode/lang-eval/build-vala --print-errorlogs

# 2) 验证 Vala 生成的 C 可由 C23 构建
meson setup /tmp/opencode/lang-eval/build-c23 "$SRC" --prefix=/usr/local -Dc_args=-std=c23
meson compile -C /tmp/opencode/lang-eval/build-c23

# 3) UI 微基准（源码与运行脚本）
ls /tmp/opencode/lang-eval/apps/
/tmp/opencode/lang-eval/bench-runtime.sh

# 4) GStreamer seek 下限
BENCH_MODE=paused /tmp/opencode/lang-eval/bench-seek2 \
  /tmp/opencode/medial-bench/h264-1080p-60s-gop2.mp4 30
GST_PLUGIN_FEATURE_RANK=vah264dec:0 BENCH_MODE=paused \
  /tmp/opencode/lang-eval/bench-seek2 \
  /tmp/opencode/medial-bench/h264-1080p-60s-gop2.mp4 30

# 5) Rust GstPlay 原型（仅 /tmp）
cd /tmp/opencode/lang-eval/proto/rust-gst && cargo build --release
./target/release/prototype-rust-gst
```

原始数据与汇总：

- `results/environment.txt`
- `results/ui-runtime.tsv`、`results/ui-micro-summary.tsv`
- `results/seek-paused-summary.tsv`、`seek2/*.txt`
- `results/build-artifacts.txt`
- 交叉验证：`/tmp/opencode/medial-retest/GATE_REPORT_1643f74.md`

---

## 11. 结论

1. **不迁移**。当前 MediaL 的性能/流畅度问题不是 Vala 运行时造成的；Vala 生成原生 C，UI 10 Hz 更新与 C/Rust 无差异，seek 的语言侧开销只有 0.5–3.2 ms。
2. **进度条延迟**在评估基线上主要由 250 ms UI 去抖与 GStreamer accurate seek/preroll 组成（GOP2 硬解 3 ms，GOP10/软解 119–188 ms 中位数），应通过 seek 策略与交互优化解决；集成分支已按此执行。
3. **鼠标功能少**是 UI 交互实现缺口，不是语言限制；补齐单击/滚轮/中键/点击跳转即可。
4. **C23 不是迁移目标**；GCC 已默认 C23，Vala 生成的 C 也能用 `-std=c23` 构建。为了 C23 重写等于手工维护 6 万行 GObject 样板，风险高、收益为零。
5. **Rust 仅在条件触发时考虑**；若未来必须迁移，先做 Rust 后端（`gstreamer-rs`/`gstreamer-play`）并通过 `PlayerController` A/B，UI 最后；保留回退与完整门禁。

---

## English summary

This evaluation compares MediaL's current Vala + GTK4 + GStreamer stack with modern C23 and Rust (gtk-rs/gstreamer-rs). It is a docs-only report; all benchmarks and prototypes live under `/tmp` and do not enter the product build.

Evidence: Vala compiles to native C (10,193 Vala lines → 61,303 generated C lines; 363 KB stripped binary; 3.3 s clean build); GCC 16 already defaults to C23 and the generated C also builds with `-std=c23`. Identical GTK micro-apps in C23, Vala and Rust show the same startup (49–72 ms), idle RSS (~48 MB), 10 Hz timer CPU (~10 ms per 8 s) and main-loop jitter (median 100 ms, p95 101 ms). A GstPlay/playbin3 + fakesink benchmark mirroring the backend's accurate seek path shows the seek call itself takes 0.5–3.2 ms, while seek-to-first-frame takes 3–188 ms (median) depending on GOP and hardware/software decoding. At the evaluation baseline MediaL also waited 250 ms in its UI seek debounce (since removed), and GstPlay updates position at 100 ms intervals; these, not Vala, dominate perceived seek latency. The existing gate at the same commit reports 211 ms startup, 79.5 MB idle RSS, 208.4 MB playback RSS and 15.8% CPU for 1080p60.

Recommendation: do not migrate. Keep Vala for UI and backend, keep the `PlayerController` contract, and spend the effort on seek strategy (keyframe preview/adaptive debounce, accurate commit), mouse interactions (single click, wheel, middle click, click-to-seek), and position-update/repaint budgets. C23 is not a migration target: it is a compiler dialect, not a safer application framework, and Vala already emits C23-compatible C. Rust is a conditional fallback only if a measured app-code hotspot or a concrete GstPlay/vapi blocker appears; if that happens, migrate the backend first behind `PlayerController`, keep the Vala UI, and only rewrite the UI after an A/B proves a maintainability or performance gain. A gstreamer-play 0.25 / gstreamer-rs prototype was built and successfully constructed a playbin3 pipeline, confirming feasibility but not justifying a rewrite.

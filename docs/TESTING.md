# MediaL 测试策略

> 状态：v0.1 MVP（2026-12-07 复测；原骨架阶段内容保留为基线）
> 日期：2026-12-06（2026-12-07 更新复测与安装结果）
> 关联：[REQUIREMENTS.md](REQUIREMENTS.md)、[BUILD.md](BUILD.md)、[research/gstreamer.md](research/gstreamer.md)、[research/ux-packaging.md](research/ux-packaging.md)

---

## 1. 测试层次

| 层次 | 内容 | 环境 | 门禁 |
| --- | --- | --- | --- |
| 构建 | 干净目录 setup + compile | 本机/CI | 无 error；产物存在 |
| 单元 | 模型、时间格式化、URI/标题、设置默认值、错误映射 | 无显示 | `meson test` 全绿 |
| 无头集成 | GstPlay/playbin3 + `fakesink`、解码选择/回退 | 无显示 | 断言解码器/退出码 |
| 真实播放 | 样例矩阵、seek/轨道/字幕/倍速/全屏 | Wayland | 手工/半自动冒烟 |
| UI | niri/Wayland、自动隐藏、快捷键、DnD、无障碍 | 本机 | 检查表全过 |
| i18n | `zh_CN`/`en`、`msgfmt`、POT 覆盖 | 本机/CI | 无关键未翻译串 |
| 性能/稳定性 | CPU/RSS/掉帧/泄漏/长播 | 真机 | 门槛内 |
| 打包/安装 | DESTDIR、desktop/schema/图标/翻译、卸载 | 暂存/虚拟机 | 安装/卸载各一次 |

> 测试不是“跑一次 gst-launch”。硬解/渲染依赖运行环境，必须记录环境与证据；不能把本机结果当成所有平台承诺。

---

## 2. 构建门禁

```sh
cd "$(git rev-parse --show-toplevel)"   # MediaL 仓库根目录
rm -rf build
meson setup build --prefix=/usr/local
meson compile -C build
meson test -C build --print-errorlogs
```

通过标准：
- `meson setup` 找到 `gio-2.0`、`gtk4`、`gstreamer-1.0`、`gstreamer-play-1.0`。
- `meson compile` 生成 `build/src/medial`，无 error。
- `meson test` 全绿（无测试时返回 0，但不得伪装有测试）。
- 构建日志保存到测试报告；记录提交哈希。

构建后的额外冒烟：

```sh
GSETTINGS_SCHEMA_DIR="$PWD/build/data" timeout 3 ./build/src/medial
# 退出码 124（timeout）说明进程持续运行；日志应无 fatal/warning 刷屏
```

Wayland 会话中可确认窗口：

```sh
niri msg windows | grep -A4 'io.github.medial.MediaL'
```

---

## 3. 单元测试

使用 `GLib.Test`；测试进程设 `GSETTINGS_BACKEND=memory`，避免污染用户配置。纯函数/模型不依赖 GTK。

| 测试 | 覆盖 | 断言 |
| --- | --- | --- |
| `test_media_info_format_duration` | 0、59 s、1 h、未知（负数） | `00:00`、`00:59`、`1:00:00`、`--:--` |
| `test_media_info_title` | `file:///a/b.mp4`、URL、空 | 标题去路径；不崩溃 |
| `test_playlist_append_remove` | 增删、当前索引 | 数量/当前项正确；`items_changed` 转发 |
| `test_playlist_move` | 上移/下移、边界 | 顺序正确；当前项跟随 |
| `test_playlist_clear` | 清空 | 数量 0、当前 -1 |
| `test_recents_dedup` | 重复 URI、超过 10 条 | 去重、最新在前、截断 |
| `test_recents_persist` | `GSETTINGS_BACKEND=memory` | 写入/读取一致 |
| `test_settings_defaults` | schema 缺失/可用 | 返回默认值；写入 no-op 不崩溃 |
| `test_error_mapping` | 各 `PlayerErrorCode` | 文案/可恢复标志正确 |
| `test_placeholder_state` | open/play/pause/stop/seek | 状态迁移与信号顺序正确 |

测试注入：
- `PlaceholderPlayerController(NullSinkProbe())` 验证无 GStreamer 环境。
- `Settings` 在 schema 缺失时降级；测试用内存后端。
- UI 不直接单测；通过接口注入 fake player 做模型/信号测试。

---

## 4. 无头 GStreamer 测试（fakesink）

前提：有测试素材。素材用脚本生成或外部存放，**不进仓库**。

生成示例（参考 research/gstreamer.md 第 14 节）：

```sh
gst-launch-1.0 -q videotestsrc num-buffers=600 pattern=ball \
  ! video/x-raw,format=NV12,width=1920,height=1080,framerate=30/1 \
  ! vah264enc ! h264parse ! mp4mux ! filesink location=test1080p.mp4

gst-launch-1.0 -q videotestsrc num-buffers=600 pattern=ball \
  ! video/x-raw,format=P010_10LE,width=1920,height=1080,framerate=30/1 \
  ! vah265enc ! h265parse ! mp4mux ! filesink location=test1080p10.mp4
```

用例与断言：

| 用例 | 命令/条件 | 断言 |
| --- | --- | --- |
| 默认 H.264 1080p | `decodebin3 ! fakesink sync=false` | Intel/AMD 选 `vah264dec`；无硬解环境选 `avdec_h264`，退出码 0 |
| 硬解降权 | `GST_PLUGIN_FEATURE_RANK=vah264dec:0` | 选 `avdec_h264` |
| VA 初始化失败 | `LIBVA_DRIVER_NAME=bogus` | 自动回退软件，退出码 0 |
| H.264 High 10 | 真实 High 10 素材 | 不尝试不支持的 VA profile，落到 `avdec_h264` |
| HEVC 10-bit | 1080p/4K 素材 | 解码到 fakesink；记录实际元素 |
| VP9/AV1 | WebM/MP4 | 解码完成；记录硬/软 |
| 缺 `gtk4paintablesink` | fake probe/无插件环境 | 应用不崩溃、不另开窗口；提示安装 |
| EOS | 播放到结尾 | 收到 EOS；列表推进正确 |
| 退出 | 播放中 quit | 无残留进程/线程 |

命令模板：

```sh
GST_DEBUG=decodebin3:5 gst-launch-1.0 -q filesrc location=sample.mp4 \
  ! decodebin3 ! fakesink sync=false 2>&1 | grep 'created decoder'

GST_PLUGIN_FEATURE_RANK=vah264dec:0 gst-launch-1.0 -q \
  filesrc location=sample.mp4 ! decodebin3 ! fakesink sync=false

LIBVA_DRIVER_NAME=bogus gst-launch-1.0 -q \
  filesrc location=sample.mp4 ! decodebin3 ! fakesink sync=false
```

> 无头只验证解码/管线/回退，不验证画面。CI 不用 `autovideosink`，避免 XWayland 另开窗口。

---

## 5. 真实播放矩阵

每个样例流程：打开 → 播放 10 s → seek 中间 → 暂停/继续 → 切字幕/音轨 → 倍速 → 全屏 → 退出。记录解码器、DMABuf、CPU/RSS。

| 类别 | 样例 | 检查点 |
| --- | --- | --- |
| H.264 8-bit | MP4 1080p | 打开、播放、seek、暂停、全屏；默认硬解 |
| H.264 High 10 | MP4 | 自动软件回退；信息页显示 `avdec_h264` |
| HEVC 10-bit | MKV 1080p/4K | 硬解优先；4K 不严重掉帧；记录 DMABuf |
| VP9/AV1 | WebM/MP4 1080p | 解码、seek、音画同步；记录硬/软 |
| 音频 | MP3/AAC/FLAC/Opus | 纯音频窗口、标题、音量、下一项 |
| 多音轨 | MKV 双音轨 | 切换后声音变化；菜单状态正确 |
| 内嵌字幕 | MKV | 显示/关闭/切换；不遮挡控制栏 |
| 外挂字幕 | SRT | 加载/关闭；编码（UTF-8）正确 |
| 样式字幕 | ASS | 记录已知限制/渲染是否正常 |
| 异常 | 损坏/空/无权限文件 | 错误页可操作，不崩溃 |
| 缺 sink | 临时隐藏插件/注入 | 提示安装；音频可继续；不另开窗口 |
| 强制软解 | 设置关闭硬解 | 不使用 VA/NVDEC/V4L2；不误报硬解 |

### 5.1 硬件 vs 软件验证

```sh
# 管线中实际解码器（应用信息页或 GstPlay pipeline dump）
# DMABuf 证据（Wayland）
GST_DEBUG=gtk4*:5 ./build/src/medial 2>&1 | grep -i dmabuf
```

- 信息页遍历 `GstPlay` 管线中的 `GstVideoDecoder` 子类，显示实际元素与硬/软标记。
- 硬解 CPU 应明显低于软解（参考实时约 40% 节省）；记录 `user+sys` 与时长。
- 4K HEVC 10-bit 记录是否 DMABuf、丢帧、RSS。
- 无 NVIDIA/AMD/V4L2 的机器不阻塞 MVP，但发布说明写明未验证平台。

---

## 6. UI 冒烟（Wayland / niri）

| 检查项 | 通过标准 |
| --- | --- |
| 启动/空闲 | 3 s 内出窗口；无 warning 刷屏；空状态/打开/拖放提示可见 |
| 播放/特殊状态 | 控件 2.5 s 自动隐藏且可唤回；暂停/缓冲/EOS/错误符合 UI_DESIGN 状态表 |
| 全屏/键盘 | F11/双击进入、Esc 退出并恢复尺寸；快捷键表逐项验证 |
| 拖放 | 单/多文件、文件夹、非媒体行为正确；字幕拖入当前媒体 |
| 鼠标手势 | 单击暂停/播放；双击全屏且不暂停；右键菜单；中键静音；滚轮 ±5 s、Shift ±1 s、Ctrl 音量；控制栏可唤回 |
| 进度条 | 拖动中不 seek；释放后一次 seek；按住期间滑块不被位置回调改写；提交后不回跳 |
| 列表 | 添加、移除、上移/下移、单击仅选中、双击播放、当前项高亮 |
| 设置/持久化 | 硬解开关、续播、窗口尺寸/最大化/列表可见性/音量重启后恢复 |
| 缩放/多屏 | 1.0/1.5/2.0 不破版；窗口不跑到屏外 |
| 主题/无障碍 | 浅/深/高对比度可读；Orca 读出主要按钮与状态 |
| 退出 | 关闭窗口后进程退出；无残留 |

自动 UI 测试可在 `weston --backend=headless` 或嵌套合成器跑冒烟，但 DMABuf/全屏仍以 niri/Wayland 手工为准。每次 UI 改动至少跑“空闲→播放→暂停→全屏→退出”。

进度条/鼠标的可重复测量（root 侧 `uinput` 注入 + `MEDIAL_TRACE_INPUT=1` trace）方法与
修改前后数据见 [UI_INTERACTION.md](UI_INTERACTION.md) 第 4 节；回归时对比“拖动中 seek 次数”、
“按住期间滑块覆盖次数”、“回跳次数”和“帧 p95/最大间隔”。

### 6.1 交互延迟与鼠标门禁

可重复方法：真实 Wayland 会话、全屏 1920×1200、root 侧 `uinput` 注入指针，应用以
`MEDIAL_TRACE_INPUT=1` 输出单调时钟 trace；每次场景至少 3 轮。修改前后对照见
[UI_INTERACTION.md](UI_INTERACTION.md) §4。以下阈值作为合并门禁：

| 场景 | 通过标准 |
| --- | --- |
| 拖动→预览 | 按下→首个预览 ≤ 5 ms；指针移动→滑块更新 p95 ≤ 5 ms（同一次事件循环） |
| 释放→提交 | 释放→`seek_emit` ≤ 5 ms；释放→`player.seek()` 返回（含 GstPlay 调用）≤ 50 ms |
| 拖动进度条 | 按住期间 `seek_emit` = 0；释放后恰好 1 次 |
| 拖动稳定性 | 按住期间被位置回调改写的滑块更新 = 0；提交后 800 ms 内与目标偏差 > 500 ms 的回跳 = 0 |
| 拖动帧率 | frame p95 ≤ 20 ms；单次最大间隔 ≤ 34 ms；> 25 ms 帧 ≤ 2 次/场景（60 Hz 基准） |
| 单击进度条 | 提交 1 次；释放→提交 ≤ 5 ms；后端位置确认前不显示旧位置（无 > 500 ms 回跳） |
| 滚轮 | 连续 5 格只产生 ≤ 1 次 `seek_player`；OSD 目标立即可见；`Shift`/`Ctrl` 分支正确 |
| 单击/双击视频区 | 单击在 `min(400, max(120, 系统双击间隔+20))` ms 内触发播放/暂停；双击只切换全屏，不暂停；EOS 按钮只触发一次动作 |
| 自动隐藏 | 播放中 2.5 s 后隐藏；鼠标移动 150 ms 内可唤回；菜单/滚轮/焦点在控制栏时不隐藏 |
| 键盘/无障碍 | `Space`、方向键、`M`、`F`、`Menu`、`F1` 与修改前一致；Tab 可到控制栏；焦点可见 |

若阈值失败，先检查是否在 UI 去抖/提交路径引入了额外 seek 或 position 回写。`player.seek()`
之后的首帧时间（本机 2.4–88.6 ms；语言评估 `docs/lang-eval` f8880d6 的 GstPlay 基准为
3/14/119/188 ms，GOP2/GOP10 × 硬/软解）属于后端，不计入本表；旧 250 ms 拖动中途去抖已删除，
键盘/滚轮保留 120 ms 去抖。

### 6.2 集成复测记录（2026-12-07）

环境：CachyOS / Wayland / niri 1920×1200@60、Intel VA-API、GTK 4.24.2、GStreamer 1.28.9、Vala 0.56.19。提交见仓库 `main`；原始日志在 `/tmp/opencode/medial-integrate-*`（不进入仓库）。

| 门禁 | 命令/方法 | 结果 |
| --- | --- | --- |
| 干净构建 | `meson setup build --prefix=/usr/local && meson compile -C build` | 75/75 目标，无 error |
| 单元/UI/解码 | `meson test -C build --print-errorlogs` | 4/4 OK；decoder-matrix 13/13（H.264/HEVC/VP9/AV1 × 默认/降权/伪造 VA 驱动），0 skip |
| i18n | `msgfmt --check --check-format` + POT 对比 | zh_CN/en 各 276 条，0 未翻译、0 fuzzy；POT 与目录 msgid 完全一致 |
| 后端 seek | `medial-bench-seek` 4 素材 × 2 轮 + `--burst` | 中位 1.3–1.6 ms（1080p）/ 220.8 ms（4K）；风暴 stale=0；详见 PERFORMANCE §4.6 |
| 交互延迟 | `bench.py` + root uinput + `MEDIAL_TRACE_INPUT`，基线/集成各 3 轮 | 拖动中 seek 2.67→0、按住覆盖 8.33→0、向后回跳 35→0、释放提交 0.31–0.46→0.39–0.46 ms；详见 UI_INTERACTION §4.6 |
| 响应式 | 320/480/720/960/1280 × 100/125/200% 文本缩放，`MEDIAL_DEBUG_LAYOUT` + grim | 全部无横向裁切；Compact seek ≥200 px、720 宽 ≥166 px；200% 下 960/1280 自动进入 Compact |
| 功能矩阵 | 私有 DBus + uinput 键盘/指针 | 21/21：播放/暂停/继续、5 s seek、2×/1×、Shift+滚轮 1 s、Ctrl+滚轮音量、滚轮 5 s、播放列表增删/切换、音轨切到汉语 MP3、字幕切到汉语、EOS 重播、F11 全屏、英文/中文/C locale 启动 |
| 安装 | DESTDIR 暂存 + `sudo meson install` | 7 个文件；binary/desktop/metainfo/schema/icon/en+zh_CN `.mo`；desktop-file-validate、appstreamcli --no-net、glib-compile-schemas --strict 通过；安装后启动正常 |

说明：字幕轨道选择立即生效，但已显示的当前字幕缓冲要到下一条字幕事件或手动 seek 才刷新（既有 GstPlay 行为，已记录为限制）。

---

## 7. 国际化测试

```sh
msgfmt --check --check-format -o /dev/null po/zh_CN.po
msgattrib --untranslated po/zh_CN.po
msgattrib --only-fuzzy po/zh_CN.po
LANG=zh_CN.UTF-8 LANGUAGE=zh_CN MEDIAL_LOCALEDIR="$PWD/build/po" \
  GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
LANG=en_US.UTF-8 LANGUAGE=en MEDIAL_LOCALEDIR="$PWD/build/po" \
  GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
LC_ALL=C MEDIAL_LOCALEDIR="$PWD/build/po" \
  GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
```

检查：
- HeaderBar、菜单、空状态、错误、设置、快捷键、About、文件过滤器、OSD。
- 100/125/200% 缩放下中文截断/按钮挤压。
- `POTFILES.in` 覆盖所有含 `_()` 的源文件；desktop/metainfo/schema 条目进入 POT。
- `appstreamcli validate --no-net` 通过。

验收：主流程无未翻译串；`msgfmt --check` 通过；两种 locale 无乱码/布局破裂。

---

## 8. 性能、内存与泄漏

```sh
/usr/bin/time -v ./build/src/medial
ps -o pid,rss,%cpu,cmd -C medial
GST_TRACERS=leaks ./build/src/medial
```

| 指标 | 门槛 |
| --- | --- |
| 空闲 60 s RSS | < 100 MB |
| 1080p 播放 5 min RSS 增长 | < 20 MB |
| 20 次打开/关闭 | 无崩溃、无残留进程、RSS 回落基线 20% 内 |
| 20 次切文件 | 无 Gst 对象泄漏（debug 构建） |
| 硬解 CPU | 低于同机软解的 50%（参考约 40% 节省） |
| 4K HEVC | 可播；记录丢帧/CPU/是否 DMABuf |

记录环境/分辨率/解码器；不把相对数据写成绝对承诺。

### 8.1 seek/播放基准（手动，需显示器与素材）

```sh
meson compile -C build
./build/tests/medial-bench-seek <file> --targets 45,10,50,20 --trials 2 --settle 3000
./build/tests/medial-bench-seek <file> --steady-only --settle 3000   # 启动/CPU/RSS/掉帧
./build/tests/medial-bench-seek <file> --targets 45,10,50,20 --burst  # seek 风暴
```

输出 `TRIAL`（每次 seek 的 `sent_us`/`target_buf_us`/`pos_us`/`stale`）与 `SUMMARY`（首帧、CPU、RSS、rendered/dropped、解码器、sink caps）。该工具不注册进 `meson test`，因为它依赖窗口、`gtk4paintablesink` 和本地素材。门槛与历史数据见 [PERFORMANCE.md](PERFORMANCE.md)。

#### 8.1.1 口径与流程

1. 基线：在 `main` 的待比较提交上建立独立 worktree，用**同一** harness、素材和目标构建二进制；不得用不同版本工具对比。
2. 素材至少包含：1080p H.264 GOP 2 s/GOP 10 s、1080p HEVC GOP 10 s、4K HEVC GOP 5 s；生成命令见 PERFORMANCE.md §3。
3. 每次 seek 先播放 3 s，再发目标；每个素材 4 个目标 × 2 轮；`TRIAL` 的 `target_buf_us` 才是“到帧”延迟，`sent_us` 是主线程阻塞。
4. 记录 `stale`（seek 后仍上报旧位置的次数）；优化目标应为 0。
5. `--steady-only` 连续跑 3 次，记录首帧、CPU、RSS、`rendered/dropped` 与 sink caps；`--burst` 记录 12 次请求的主线程总耗时。
6. 同一机器交替运行基线与优化，避免只跑一侧；CPU 受其他任务影响时报告范围而不是单次绝对值。
7. **口径分离**：`sent_us` 是后端 `seek()` 调用耗时（代码/主线程），`target_buf_us` 是 seek 到目标帧（含 GStreamer/GOP 解码）。不得把后者写成代码延迟；UI 的 250 ms 去抖属于前端（`gui/ui-interaction`），不计入后端指标。语言评估结论（不迁移，继续 Vala）见 `docs/lang-eval` @ `f8880d6`（`docs/LANGUAGE_EVALUATION.md`）。

#### 8.1.2 参考阈值（Intel VA-API + Wayland，1080p/4K）

| 指标 | 门槛 |
| --- | --- |
| `seek()` 主线程阻塞 | 中位 ≤ 5 ms，最大 ≤ 20 ms |
| 关键帧目标到帧 | ≤ 50 ms |
| 1080p GOP 中间目标到帧 | ≤ 300 ms（记录实际值） |
| 4K HEVC GOP 中间目标到帧 | ≤ 500 ms（记录实际值） |
| seek 后过期位置上报 | 0 |
| 12 次 seek 风暴主线程总阻塞 | ≤ 50 ms |
| 5 s 稳定播放掉帧 | `dropped / rendered` ≤ 1%，理想为 0 |
| 首帧（窗口 activate 起） | ≤ 500 ms（NFR-PERF-01 的 3 s 为窗口上限） |
| CPU/RSS | 与基线同机对比不得回退 > 20%；4K 需记录是否 DMABuf |

其他硬件/平台先记录实际值并注明环境，不得把参考阈值写成跨平台承诺。“到帧”阈值包含 GOP 解码时间，`sent_us` 才代表后端调用/主线程成本。

---

## 9. 安装门禁（v1.0）

- [ ] 依赖表在目标发行版干净环境验证；`gst-inspect-1.0 gtk4paintablesink` 成功；`pkg-config` 版本满足。
- [ ] `meson test` 全绿；无 blocker/critical 缺陷。
- [ ] `DESTDIR` 暂存树文件列表正确；安装/卸载各跑一次。
- [ ] desktop/metainfo/schema/图标/翻译被系统识别；`desktop-file-validate`、`appstreamcli validate`、`glib-compile-schemas --strict` 通过。
- [ ] 至少一台 Intel VA-API + Wayland 真机通过播放/硬解/全屏/字幕冒烟。
- [ ] 按 §8.1 在目标机跑一次 seek/CPU/RSS/掉帧基准，记录基线对比、sink caps 与解码器。
- [ ] README/BUILD 与依赖表同步；已知限制（NVIDIA/AMD/V4L2 未验证、ASS/PGS、HDR）写明。
- [ ] 回滚方案：保留旧二进制或可重装包；卸载不自动删用户数据。
- [ ] 许可证/依赖清单完整；无复制上游代码。

```sh
DESTDIR=/tmp/medial-stage meson install -C build
find /tmp/medial-stage -type f | sort
sudo ninja -C build uninstall
```

---

## 10. 证据记录模板

每个测试报告至少包含：

```text
Commit: <hash>
Date:
Distro/kernel:
CPU/GPU/driver:
Session: Wayland/X11 + compositor
GTK/GStreamer/Vala/Meson:
Build: <clean command + result>
Test: <command/case + result>
Decoder/sink: <vah264dec/DMABuf ...>
CPU/RSS/frames:
Known limitations:
```

**禁止**：把未跑的测试写成通过；把本机硬解结果写成“所有平台支持”；把缺 sink 的崩溃写成“已知问题”而不修。

---

## 11. 当前状态

- v0.1 MVP 主流程已实现（2026-12-07，本机验证）：干净构建、`meson test` 4/4、真机交互/seek/功能/响应式复测、DESTDIR 与 `/usr/local` 安装校验通过。
- 集成后的 `main` 已安装到 `/usr/local`（MediaL 0.1.0）；安装后二进制与构建产物哈希一致，desktop/AppStream/schema/图标/翻译均通过校验。
- zh_CN 与 en 界面经启动冒烟：播放/暂停、全屏、播放列表、媒体信息、错误页均可见；1080p H.264 实测硬解 `vah264dec`，强制降权后回退 `avdec_h264`；1080p HEVC 与 4K HEVC 实测 `vah265dec`、DMABuf 零拷贝、5 s rendered=150/dropped=0。
- `meson test` 4/4 通过：`medial:unit`、`medial:settings-schema-fallback`、`ui - medial:ui-widgets`、`integration - medial:decoder-matrix`；GTK 测试在无显示时按约定跳过。
- 2026-12-07 已按 §8.1 完成 seek/播放基准并修复主因（ADR-014、[PERFORMANCE.md](PERFORMANCE.md)）：1080p 长 GOP 到帧中位 842 → 1.5–1.6 ms，主线程 seek 最大 25 → 1.5 ms，过期位置 24–36 → 0；4K 长 GOP 217–316 ms。
- 未把未运行的平台/格式写成通过；NVIDIA/AMD/V4L2、ASS/PGS、HDR 仍按本文件其余章节在对应硬件上复测。
- 字幕轨道切换后当前字幕缓冲要到下一条字幕事件或手动 seek 才刷新（既有 GstPlay 行为）。

---

## English summary

Testing is layered: clean build, unit tests for models/formatting/settings/error mapping, headless GStreamer `fakesink` tests for decoder selection and fallback, a real-media playback matrix, Wayland UI smoke checks, i18n verification, performance/leak checks, and an installation gate. The headless matrix asserts VA-API selection, rank demotion, invalid-driver fallback, High 10 profile fallback, HEVC/VP9/AV1 decode, missing sink behavior and EOS. The real playback matrix covers H.264/HEVC/VP9/AV1, audio, multiple audio tracks, embedded/external subtitles and corrupted files; the current v0.1 run verified 1080p H.264, 1080p HEVC 10-bit and 4K HEVC, while VP9/AV1 are exercised by the decoder matrix. The performance section defines a reproducible A/B procedure with `tests/medial-bench-seek` (same harness on a baseline worktree, GOP-aligned and mid-GOP targets, steady CPU/RSS/rendered/dropped, 12-request seek storm) and reference thresholds: main-thread `seek()` ≤5 ms median/≤20 ms max, keyframe target ≤50 ms, 1080p mid-GOP ≤300 ms, 4K mid-GOP ≤500 ms, zero stale position updates, and ≤1% dropped frames. It reports the backend `seek()` call and seek-to-frame separately, because seek-to-frame includes GStreamer/GOP decode time rather than code latency; the 250 ms UI debounce belongs to the UI layer and is excluded from backend metrics. The language evaluation on `docs/lang-eval` @ `f8880d6` concluded against a Vala migration and is cited, not rewritten. The install gate requires a DESTDIR rehearsal, validated desktop/AppStream/schema/icon/translation files, one real VA-API/Wayland run, one target-machine benchmark run, documented limitations and a rollback plan. Every report must record environment, commands, decoder/sink, CPU/RSS/frames and the commit hash; unverified claims are not allowed.

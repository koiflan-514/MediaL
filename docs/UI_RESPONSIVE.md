# MediaL GUI 布局与响应式设计规范

> 状态：已实现并合入 main（v0.1 基线之上）
> 更新（2026-12-07）：Compact 两行控制栏与 More 收纳、播放列表覆盖抽屉/真实最小宽度、设置/媒体信息/快捷键窗口、125%/200% 文本缩放已实现；主窗口 320/480/720/960、200% 下 320/960 实测通过。错误/空状态页低高度滚动与完整 Orca 验收仍待后续。
> 日期：2026-12-06（2026-12-07 更新实现状态）
> 适用范围：`src/ui/**` 的主窗口、控制栏、播放列表、视频状态页、设置/媒体信息/快捷键窗口
> 关联：[UI_DESIGN.md](UI_DESIGN.md)、[REQUIREMENTS.md](REQUIREMENTS.md)、[I18N.md](I18N.md)、[TESTING.md](TESTING.md)

> **阅读提示**：§0–§1、§8 中标为“现状/改造前”的描述、§10.2、§14–§16 的差距表/清单/截图，记录的是 2026-12-06 改造前的基线，用于对照和回归；P0/P1 项已在 `main` 实现，当前验收结果以本节和根 README 为准。仍待补的主要是低高度错误/空状态页滚动、完整 Orca/AT-SPI 验收、高对比度复测与截图重拍。

本文把“增强 GUI 布局和响应式”拆成可实现的规则、验收口径和按优先级排列的代码清单。具体实现位于 `src/ui/**`，本文保留设计与回归口径，不重复维护代码。

---

## 0. 结论摘要

改造前（2026-12-06 基线）的 v0.1 主窗口只有一套固定布局：HeaderBar + 视频区 + 底部控制栏 + 右侧 300 px 播放列表。它在 960×600、100% 文本缩放下可用，但在窄窗口、125%/200% 文本缩放、小屏对话框和错误页上会出现**不可恢复的裁切**，而不是“收纳/换行/滚动”。

实测确认的 Top 问题：

1. **控制栏不会响应式收纳**：320、480、720 px 下右侧按钮被窗口边缘直接裁掉；720 px 已经看不到“全屏/更多”，960 px 在显示播放列表（视频区 660 px）时也看不到“全屏/更多”。这是 P0。
2. **播放列表固定 300 px 且与视频并排**：320/480 px 请求下窗口被撑到 **569×364**；569 px 时视频只剩约 269 px，控制栏只剩前 4 个控件。这是 P0。
3. **最小尺寸是假的**：窗口声明 `set_size_request(320, 240)`，但 320×240 请求实际得到 **320×343**（100%）、**372×362**（125%）、**566×434**（200%）。隐藏的 Stack 页面（空状态/错误页）和单行控制栏共同抬高最小尺寸。这是 P0。
4. **文本缩放挤爆布局**：200% 下 960×600 虽然“所有按钮都在”，但 seek 只剩约 10 px；720×480 在 200% 下只能看到“上一项/播放/下一项/时间/音量/1×”，其余被裁切。这是 P0。
5. **设置窗口默认高度塌陷**：`SettingsWindow` 没有 `default_height`，实测打开为 **540×93**（100%）、**540×103**（200%），只显示标题和“硬件解码”第一行；手动拉高到 540×600 才完整。这是 P0。
6. **快捷键窗口不可缩小**：`Gtk.ShortcutsWindow` 实测固定 **700×760**，请求 700×400/500 仍保持 760；在 720p 高度或 200% 下超出工作区。这是 P1。
7. **重复关闭按钮**：设置、媒体信息窗口的 HeaderBar 由代码 `pack_end(close_button)`，同时 GTK 又按 decoration layout 生成一个关闭按钮，截图可见两个“×”。这是 P1。
8. **错误/空状态被控制栏压住**：480×360 错误页只露出“重试”，“使用软件解码”被控制栏压住，“打开其他文件/复制诊断”在视口外；320×343 空状态“键盘快捷键”按钮完全不可见。这是 P1。
9. **OSD 使用固定 `margin_bottom=96`**：不与控制栏实际高度、字幕安全区联动；EOS 时中央“播放完毕”卡片与 OSD “播放完毕”重复出现。这是 P2。
10. **长中文标题本身是合格的**：320/200% 下长中文文件名会省略并保留按钮，说明 HeaderBar 的 ellipsize 方向正确；问题主要在控制栏和播放列表，不在标题。这是已通过的项，不应回退。

---

## 1. 测试环境与证据

### 1.1 环境

| 项目 | 值 |
| --- | --- |
| 会话 | Wayland / niri，单输出 1920×1200，scale 1 |
| GTK | 4.24.2 |
| 主题 | `adw-gtk3-dark`，`prefer-dark`；桌面启用了暖色/护眼滤镜 |
| 语言 | `zh_CN.UTF-8`（截图中的中文即真实翻译） |
| 文本缩放 | 通过独立 `XDG_CONFIG_HOME` + `GSETTINGS_BACKEND=keyfile` 设置 `org.gnome.desktop.interface text-scaling-factor` 为 1.0/1.25/2.0 |
| 二进制 | 复制 `build/src/medial` 为 `medial-responsive` 运行，避免干扰并行 QA 的 `pkill -x medial`；当时未安装 MediaL（当前安装状态见根 README） |
| 隔离 | 每个场景使用独立 `dbus-run-session`，避免 GApplication 单实例把文件转交给 QA 实例 |
| 截图 | `grim` 按窗口实际尺寸裁切；窗口放在输出可用区左上角（y=44，niri 顶栏下方） |

> 截图偏红、部分窗口能透出壁纸，是测试桌面的护眼滤镜/半透明主题造成的，不是 MediaL 的布局问题。几何、控件裁切和文本尺寸不受影响。
>
> 私有 D-Bus 会话没有可用的 AT-SPI registry，因此本文的无障碍结论来自代码审计和可见状态检查；完整 Orca/AT-SPI 朗读验收仍需在真实会话中补做（见 §13）。

### 1.2 复现命令（摘要）

```bash
# 独立配置与缩放
export XDG_CONFIG_HOME=/tmp/opencode/responsive/config-200
export GSETTINGS_BACKEND=keyfile
export GSETTINGS_SCHEMA_DIR=$PWD/build/data
export MEDIAL_LOCALEDIR=$PWD/build/po

# 私有一致性总线，避免与 QA 实例互抢
dbus-run-session -- /tmp/opencode/responsive/bin/medial-responsive \
  /tmp/opencode/responsive/media/test720.mp4

# 尺寸/位置（niri）
niri msg action focus-window --id <ID>
niri msg action move-window-to-floating --id <ID>
niri msg action move-floating-window --id <ID> -x 0 -y 0
niri msg action set-window-width  --id <ID> 480
niri msg action set-window-height --id <ID> 360
grim -g "0,44 480x360" shot.png
```

### 1.3 改造前实测尺寸矩阵

请求尺寸 → 实际尺寸（宽度×高度，niri 报告值；未列出的组合为刚好等于请求值）：

| 请求 | 100% 空状态 | 100% 有媒体 | 100% 有媒体+播放列表 | 125% 有媒体 | 200% 有媒体 |
| --- | --- | --- | --- | --- | --- |
| 320×240 | 320×343 | 320×343 | **569×364** | **372×362** | **566×434** |
| 480×360 | 480×360 | 480×360 | **569×364** | 480×360* | 480×360* |
| 720×480 | 720×480 | 720×480 | 720×480 | 720×480 | 720×480 |
| 960×600 | 960×600 | 960×600 | 960×600 | 960×600 | 960×600 |
| 1280×800 | 1280×800 | 1280×800 | — | — | — |

\* 125%/200% 的 480 组合未逐项截图；由 320 和 720 两端结果及控制栏自然宽度可推断其最小宽度仍由控制栏决定；实现后已按本文 §15/§16 的验收矩阵复测。

结论：

- 高度最小 343/362/434 不是 `set_size_request` 的 240，而是**隐藏页面/控制栏的自然最小高度**。
- 播放列表可见时，100% 最小宽度从 320 提高到 569，正好是“300 px 侧栏 + 视频区里控制栏的最小宽度”叠加的结果；侧栏参与窗口最小尺寸是设计缺陷。
- 200% 下最小宽度 566，对应单行控制栏的自然宽度；说明缩放后必须换行或收纳，而不是继续单行。

### 1.4 改造前控制栏可见性（100%）

| 窗口宽 | 可见到 | 被裁掉 |
| --- | --- | --- |
| 320 | 上一项/播放/下一项/当前位置/seek 圆点/时长（半截） | 静音、音量、倍速、音轨、字幕、列表、全屏、更多 |
| 480 | 上述 + 静音 + 音量（半截） | 倍速及之后全部 |
| 720 | 上述 + 倍速 + 音轨 + 字幕 | 列表（半截）、全屏、更多 |
| 960（无列表） | 全部；seek 约 100 px | 无 |
| 1280（无列表） | 全部；seek 约 400 px | 无 |
| 960（列表开，视频 660） | 上述到字幕（半截） | 列表、全屏、更多 |
| 960 @125% | 全部；seek 约 40 px | 无（但 seek 已难用） |
| 960 @200% | 全部；seek 约 10 px | 无（但 seek 基本不可用） |
| 720 @200% | 到“1×”（半截） | 音轨、字幕、列表、全屏、更多 |

这批数据说明：**仅按窗口像素做断点不够**；必须把文本缩放折算进去，或直接按控件自然宽度收纳。

---

## 2. 断点模型

### 2.1 有效宽度

GTK4 没有 CSS media query。用代码监听窗口/内容区宽度，并折算文本缩放：

```text
text_scale   = 当前 org.gnome.desktop.interface text-scaling-factor（默认 1.0）
effective_px = content_width_px / text_scale
```

`content_width_px` 指**视频/控制栏可用宽度**，不是整窗宽度；播放列表停靠时要减去侧栏宽度。

以 `effective_px` 判定断点：

| 名称 | effective 宽度 | 典型场景 |
| --- | --- | --- |
| Compact | `< 720` | 320/480/720 窄窗；960 @200%；720 @125% |
| Medium | `720–999` | 720–999 正常缩放；1280 @125% 附近 |
| Expanded | `>= 1000` | 960/1280 正常缩放；全屏 |

这样 960 px @200% 会进入 Compact，而不是“按钮全在但 seek 只有 10 px”。图标不随文本缩放，所以折算不是像素级精确；实现时应同时保留一个“自然宽度兜底”：当控制栏 `measure()` 的最小宽度大于可用宽度时，继续降级一档（见 §4.3）。

### 2.2 高度断点

| 条件 | 规则 |
| --- | --- |
| 内容高度 `< 420` | 空/错误页必须可滚动；底部为控制栏预留高度；空状态图标缩到 48 px 或隐藏 |
| 内容高度 `< 320` | 控制栏允许两行；对话框以“最大化/接近全屏 + 滚动”呈现 |
| 全屏 | 不受窗口最小尺寸限制；按输出工作区布局 |

### 2.3 最小尺寸目标

| 缩放 | 主窗口最小 | 说明 |
| --- | --- | --- |
| 100% | **320×240** | 必须真正达到；所有状态页可滚动，控制栏两行 |
| 125% | 320×240（优先）/ 360×300 | 允许 32 px 图标和更紧凑间距 |
| 200% | 320×240（必须仍可用）/ 480×360（舒适） | 控制栏两行、隐藏次要按钮、seek 独占一行；不要求 320 下所有文字不换行，但不允许水平裁切或不可达按钮 |

“可用”的验收定义：所有动作可通过鼠标或键盘到达；没有控件被窗口边缘裁切；没有横向滚动；seek 可操作宽度 ≥ 120 px（Compact 两行时）。

---

## 3. 主窗口骨架

### 3.1 Expanded（effective ≥ 1000）

```text
┌──────────────────────────────────────────────────────────────┐
│ HeaderBar: [打开]   文件名（省略+tooltip）   [列表][菜单][×] │
├──────────────────────────────────────────┬───────────────────┤
│                                          │ Playlist 300–360  │
│              Video (CONTAIN, 黑底)        │ 标题/当前项/操作  │
│                                          │                   │
│  ┌────────────────────────────────────┐  │                   │
│  │ Controls 单行：全部控件 + seek     │  │                   │
│  └────────────────────────────────────┘  │                   │
└──────────────────────────────────────────┴───────────────────┘
```

- 播放列表停靠右侧，用 `Gtk.Paned` 或固定 320 px；宽度不参与视频区最小宽度（见 §6）。
- 控制栏叠在视频底部；字幕安全区由 §7.3 的动态底部内边距保证。
- 窗口 ≥ 1400 px 时控制栏内容最大宽度 1200 px 并居中，避免 seek 被拉成超长条。

### 3.2 Medium（effective 720–999）

```text
┌──────────────────────────────────────────────────────────────┐
│ HeaderBar（同 Expanded）                                      │
├──────────────────────────────────────────────────────────────┤
│                    Video（全宽，无侧栏）                      │
│  ┌────────────────────────────────────────────────────────┐  │
│  │ Controls 单行：主传输 + 时间 + seek + 音量 + [列表][全屏][更多] │
│  └────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────┘
播放列表：覆盖在视频右侧，宽 min(320, 窗口-48)；带遮罩/关闭。
```

### 3.3 Compact（effective < 720）

```text
┌──────────────────────────────────────────────────────────────┐
│ HeaderBar: [打开] 文件名省略        [列表/菜单][×]           │
├──────────────────────────────────────────────────────────────┤
│                    Video（全宽）                              │
│  ┌────────────────────────────────────────────────────────┐  │
│  │ 行1：⏮ ▶ ⏭   00:12 / 00:20   🔊   ⋮                  │  │
│  │ 行2：──────── seek 全宽 ────────                        │  │
│  └────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────┘
播放列表：全宽覆盖层（sheet）或右侧 90% 宽覆盖层。
```

- 两行控制栏高度约 84–96 px（100%），200% 下约 120 px；通过容器自然高度，不写死。
- Compact 下 HeaderBar 的“列表”按钮和“更多”菜单都可以开播放列表；控制栏行 1 的列表图标可省略以节省宽度。

### 3.4 实现方式

- 在 `MainWindow`/内容根节点监听 `notify::width`（或子类化容器，在 `size_allocate` 中取 `get_width()`），计算 `effective_px`。
- 给根节点加语义 class：`medial-compact`、`medial-medium`、`medial-expanded`；子控件只按 class 显隐，不在各处散落宽度判断。
- 断点切换必须是幂等的：反复跨断点不应重建控件、丢失播放状态、播放列表选择或焦点。
- 断点切换后调用一次 `queue_resize()`，并重新计算 OSD/字幕底部内边距。

---

## 4. 控制栏

### 4.1 结构

把当前单个 `Gtk.Box(HORIZONTAL)` 改为：

```text
Controls (Gtk.Box VERTICAL)
├── primary_row (Gtk.Box HORIZONTAL)
│   ├── previous / play / next
│   ├── time_current / time_total（可合并为一个 label）
│   ├── seek_scale（Medium/Expanded 放在本行；Compact 放到第二行）
│   ├── mute / volume_scale（Medium/Expanded）
│   ├── rate / audio / subtitle（仅 Expanded）
│   └── playlist / fullscreen / more（按断点）
└── seek_row (Gtk.Box HORIZONTAL，仅 Compact)
    └── seek_scale（hexpand，min-width 120）
```

### 4.2 收纳矩阵

| 控件 | Expanded ≥1000 | Medium 720–999 | Compact <720 |
| --- | --- | --- | --- |
| 上一项/播放/下一项 | 显示 | 显示 | 显示 |
| 当前位置 / 总时长 | 分开显示 | 合并 `00:12 / 00:20` | 合并，`caption`/`numeric` |
| Seek | 行内，min 160 px | 行内，min 120 px | 第二行，min 120 px |
| 静音 | 显示 | 显示 | 显示（仅图标） |
| 音量滑杆 | 显示（100 px） | 显示（80 px） | 收进“更多”→音量 |
| 倍速 | 显示 | 收进“更多” | 收进“更多” |
| 音轨 | 显示 | 收进“更多” | 收进“更多” |
| 字幕 | 显示 | 收进“更多” | 收进“更多” |
| 播放列表 | 显示 | 显示（列表开时可用 HeaderBar） | HeaderBar + “更多” |
| 全屏 | 显示 | 显示 | 收进“更多”（或放在 HeaderBar 菜单） |
| 更多 | 显示 | 显示 | 显示（必须） |
| 停止/媒体信息/设置/快捷键/关于 | 更多 | 更多 | 更多 |

收纳原则：

1. **任何被隐藏的控件，其动作必须仍可通过“更多”菜单和快捷键到达**；不允许出现鼠标-only 功能。
2. 收缩顺序固定：倍速 → 音轨 → 字幕 → 音量滑杆 → 播放列表/全屏图标。不要先压缩 seek；seek 是主操作。
3. “更多”菜单增加播放相关分组（当前只有停止/信息/全屏/截图/设置/快捷键/关于）：
   - 播放：停止、播放/暂停、上一项、下一项；
   - 轨道：倍速子菜单、音轨子菜单、字幕子菜单、字幕开关；
   - 视图：播放列表、全屏；
   - 其他：媒体信息、截图、设置、快捷键、关于。
4. Compact 的音量用 `Gtk.Popover` 承载一个 `Gtk.Scale`（或“静音 / -5% / +5%”行），宽度不超过 `min(320, 窗口-32)`；键盘 Up/Down 仍然全局可用。
5. 所有 Popover 内容放进 `Gtk.ScrolledWindow`，最大高度 `min(480, 窗口高-96)`；宽度 `min(360, 窗口宽-32)`，替换当前固定 190/240/220 px 的绝对宽度。

### 4.3 自适应兜底

在断点 class 之外，每次尺寸变化后：

```text
required = controls.measure(HORIZONTAL, -1).minimum
if required > available_width and level != compact:
    collapse_one_more_level()
```

即使用户只把窗口从 1000 拉到 990，但系统字体/主题让控件更宽，也要继续降级，而不是裁切。

### 4.4 时间与数值

- 未知时长显示 `--:--`；超过 1 小时用 `H:MM:SS`。
- 合并时间 label 使用 `numeric`，`max-width-chars` 按内容设置，不要两个固定 `width_chars(7)` 把宽度锁死；200% 下总宽度会翻倍。
- seek 交互在任何断点下语义一致：拖动只更新预览（滑块、当前位置、OSD），释放提交一次 seek
  （释放路径无 250 ms 拖动中途去抖）；键盘/滚轮 120 ms 去抖；按住期间位置回调不改写滑块；
  提交后短暂抑制远离目标的陈旧位置。
  验收阈值见 [UI_DESIGN.md](UI_DESIGN.md) §2.3 与 [TESTING.md](TESTING.md) §6.1。

### 4.5 触控/指针

- 不引入移动端优先布局，但 Compact 下按钮最小点击区 32×32（100%）/ 40×40（200%）。
- 控制栏的 10 px 上下 margin 在 Compact 改为 6 px；左右 12 px 改为 8 px。
- 鼠标手势不受断点影响：视频区单击播放/暂停、双击全屏、右键菜单、中键静音、滚轮 seek/音量、
  中键与拖放在 Expanded/Medium/Compact 行为相同；不得把鼠标-only 功能随布局收纳隐藏。
- 单击等待双击间隔（系统 `gtk-double-click-time + 20 ms`，限制 120–400 ms）在所有宽度一致；
  Compact 下双击全屏仍可用。
- 视频区手势覆盖 `ContentFit.CONTAIN` 的实际区域（含黑边）；占位/spinner 等非交互覆盖层
  `can-target=false`，EOS/错误页按钮优先获得点击。
- 右键菜单与子菜单宽度不超过 `min(360, 窗口宽-32)`，过高时滚动；菜单打开或滚轮 seek 累积期间
  控制栏保持可见；Compact 下菜单不得超出窗口或遮挡到无法关闭。

---

## 5. HeaderBar

- 左侧：打开按钮；中间：标题；右侧：播放列表、主菜单、窗口关闭（由 GTK decoration 提供）。
- 标题必须 `ellipsize=END` + `tooltip` 全路径 + `max-width-chars`，并允许收缩到 0；已实测 320/200% 长中文标题可以省略，保留按钮。不要把标题改成固定宽度。
- Compact 下可隐藏 HeaderBar 的播放列表按钮（列表仍可从控制栏/菜单打开），给标题更多空间；播放列表按钮使用 `Gtk.ToggleButton` 或加 `.active` class，表达“当前已打开”，并提供“打开/关闭播放列表”的可访问名称。
- 设置/媒体信息窗口：**不要手工再 `pack_end` 一个关闭按钮**；使用 GTK 自带的窗口按钮，或 `header.set_show_title_buttons(false)` 后只保留一个自定义按钮。验收：标题栏只能有一个“×”，且 accessible name 唯一。
- 全屏时隐藏 HeaderBar（现有 `header.set_visible(false)` 可保留），退出全屏恢复；`Esc` 退出。
- 窗口控制按钮在小宽度下可能变成只有关闭；不要把关闭从 decoration layout 中移除，否则用户无法退出。

---

## 6. 播放列表

### 6.1 Expanded：停靠侧栏

- 宽 300–360 px，默认 320 px；用 `Gtk.Paned` 可拖动，或固定 320 px。
- 侧栏宽度不得计入视频区的最小宽度；用 `Gtk.Paned` 时设置 `shrink_start_child=false`/`resize_start_child=true`，并给视频区 `hexpand`。
- 分隔线保留；播放列表头部按钮（添加、移除、上移、下移）在宽度 < 280 px 时收进行菜单。
- 记住宽度（新增 `playlist-width`，v0.2 可做；MVP 可固定 320）。

### 6.2 Medium/Compact：覆盖层

- 用 `Gtk.Overlay` 把播放列表覆盖在视频区右侧：`halign=END`，宽度 `min(320, content_width - 48)`；Compact 下宽度 `content_width`（全宽 sheet）。
- 加半透明遮罩（scrim）和关闭按钮；点击遮罩、按 `Esc`、再次点列表按钮都关闭。
- 覆盖层打开时，控制栏仍在视频下方，但被列表覆盖；列表关闭后焦点回到列表按钮。
- 所有断点下均为“单击仅选中、双击/Enter 播放”；Compact 下双击/Enter 播放列表项后自动关闭覆盖层，
  Expanded 下保持打开。双击当前项是继续播放，不重新打开文件。
- 覆盖层不能参与窗口最小宽度：`PlaylistPanel` 不能对外提供 300 px 的 minimum；用 `Gtk.ScrolledWindow` + 宽度约束，父容器设置 `set_size_request(-1, -1)`，由覆盖层分配宽度。
- 切换断点时：侧栏 ↔ 覆盖层转换不丢选中项、滚动位置和当前播放标记。

### 6.3 行与空状态

- 行：标题省略、时长/分辨率、当前项图标 + 粗体（现有 `medial-playlist-current`），不只靠颜色。
- 空状态：“播放列表为空” + 打开按钮；在 320 px/200% 下按钮可换行，不横向溢出。
- 列表为空时，播放列表按钮仍可打开空状态；不要因为空列表隐藏按钮。

---

## 7. 视频区、比例、黑边与字幕

### 7.1 比例与黑边

- `Gtk.Picture` + `ContentFit.CONTAIN` + `can_shrink=true`，保持现有行为。
- 视频区背景保持黑色；空/错误页不要用视频黑底承载文本（当前错误页是主题背景，和 UI_DESIGN 的“黑底或最后一帧”不一致；统一为黑色视频区 + 半透明/主题卡片）。
- 16:9 内容在 4:3/窄窗口下出现上下黑边是正确行为；不要用 `FILL` 拉伸。全屏 1920×1200 下 16:9 内容上下各约 60 px 黑边，实测正常。
- 不要给视频叠加阴影/模糊/大圆角；控制栏和 OSD 的圆角只作用于自身。

### 7.2 控制栏遮挡

- Expanded/Medium：控制栏 overlay 在视频底部；播放中自动隐藏，暂停/缓冲/错误时显示。
- Compact：控制栏两行 overlay 高度更大；如果窗口高度 < 420，优先把控制栏放到视频**下方**的独立区域（不 overlay），保证字幕和画面不被遮挡；这是“响应式”的允许分支。
- 计算底部安全区：`control_height = controls.get_preferred_size().minimum.height`；字幕/OSD 使用 `bottom_inset = controls_visible ? control_height + 12 : 24`。

### 7.3 字幕安全区

- 当前字幕由 GStreamer sink 渲染，应用无法直接移动；如果 sink 支持 subtitle overlay，使用其 bottom margin 属性；否则至少在非全屏时把控制栏移出视频区（Compact），避免长期遮挡。
- 不允许 OSD/控制栏**长期**压住底部字幕；播放中自动隐藏应覆盖这一点。
- 字幕字体/大小设置改变后重新计算底部安全区；200% 下字幕行高变大，安全区随之增加。

### 7.4 OSD

- 位置：水平居中，底部偏移 = 控制栏实际高度 + 12 px（不是固定 96）；最大宽度 `min(480, content_width - 32)`，`wrap=true`。
- 时长 1.5–2 s；seek 预览可以更短；位置更新不触发 OSD。拖动时 OSD 按显示秒去重（不逐像素重排），
  滚轮 seek 目标立即显示，待 80 ms 累积窗口结束后只提交一次 pipeline seek。
- EOS 时中央已有“播放完毕”卡片，**不再显示同名 OSD**；错误/缓冲用状态页/overlay 表达，OSD 只做短提示。
- 全屏下 OSD 不得与底部控制栏重叠；200% 下 OSD 文字变大，偏移按实际高度计算。
- 无障碍：OSD 不是唯一状态表达；见 §13。

---

## 8. 对话框

### 8.1 通用规则

- 默认尺寸必须显式设置；同时设置最小尺寸和“工作区裁剪”：
  ```text
  default_w = min(preferred_w, workarea.width  - 48)
  default_h = min(preferred_h, workarea.height - 96)
  min_w     = min(360, default_w)
  min_h     = min(320, default_h)
  ```
- 内容一律放进 `Gtk.ScrolledWindow`，`hscrollbar-policy=NEVER`、`vscrollbar-policy=AUTOMATIC`；禁止横向滚动。
- 文本 `wrap=true`；长路径/解码器名 `ellipsize` + tooltip 或可选中换行；不要用固定 `max_width_chars` 作为唯一保护。
- 所有对话框支持 `Esc` 关闭、关闭后焦点回到触发它的按钮；`transient_for` 已设置，保留。
- 只保留一个关闭按钮（见 §5）。
- 对话框不作为主窗口最小尺寸的来源；主窗口缩到 320×240 时，对话框按工作区裁剪并可滚动。

### 8.2 设置窗口

现状（改造前）：`src/ui/settings-window.vala` 只有 `default_width: 540`，没有 `default_height`，实测 540×93/103。

目标：

| 属性 | 值 |
| --- | --- |
| 默认 | 540×600（100%）；按工作区裁剪 |
| 最小 | 360×420 |
| 最大 | `min(720, workarea.width-48)` × `min(820, workarea.height-96)` |
| 滚动 | 始终纵向滚动；`Gtk.ScrolledWindow.min-content-height=320` |
| 行布局 | 内容宽 < 480 时，标题/说明在上，控件在下一行（垂直）；≥480 保持左右 |
| 分段 | 硬件解码、恢复播放、语言、快捷键；用 `title-4`/`dim-label`/`caption`，不新增颜色 |

- 硬件解码下拉在 200% 下不能被裁切；当前解码器文本可换行。
- 语言说明是长中文，必须允许 3–4 行换行；不要把控件挤出窗口。
- 设置窗口记住尺寸（v0.2，可选）；MVP 至少默认高度正确。

### 8.3 媒体信息窗口

现状（改造前）：540×520，ScrolledWindow；200% 下首屏只能看到“视频编码器”，音频/解码器信息在下方滚动。

目标：

| 属性 | 值 |
| --- | --- |
| 默认 | 540×`min(640, workarea.height-96)`；200% 建议 600×720 |
| 最小 | 360×320 |
| 网格 | 内容宽 ≥ 520 用两列 label/value；< 520 改为上下两行（value 在下一行） |
| 长值 | 位置/解码器名可换行；`selectable=true`；不横向滚动 |
| 其他 | 单关闭按钮；Esc；空状态“当前没有打开的媒体”居中且可滚动 |

### 8.4 快捷键窗口

现状（改造前）：`Gtk.ShortcutsWindow` 默认 700×760，实测最小也是 700×760，无法缩到 400/500 高。

目标（二选一，推荐 A）：

- **A. 自定义窗口**：`Gtk.Window` + `Gtk.Stack`/`Gtk.StackSwitcher`（或 `Gtk.ListBox` 分节）+ `Gtk.ScrolledWindow`；默认 680×720，最小 360×320，最大按工作区裁剪；每个 section 可滚动。这样 320×240/200% 也能用。
- **B. 保留 `Gtk.ShortcutsWindow`**：只允许在 effective ≥ 720 且工作区高度 ≥ 820 时使用；小屏改用 A 的简化列表。不能只改 `set_default_size` 就假设能缩小（实测不会）。

无论 A/B：分组与快捷键表保持 UI_DESIGN §5 一致；每个条目可翻译；F1 打开；Esc 关闭；焦点回到主窗口。

### 8.5 关于窗口

`Gtk.AboutDialog` 是原生对话框，尺寸由 GTK 决定；在 320×240 下可能超出工作区。验收时需检查：能关闭、能滚动/缩放、许可文本可读。若不能，使用自定义 About 窗口（P2）。

### 8.6 设置/信息/快捷键的通用焦点

- 打开后焦点落在第一个可操作控件（设置：硬件解码下拉；信息：关闭或滚动区；快捷键：section switcher）。
- 关闭后焦点回到触发按钮（HeaderBar 菜单项或设置里的“显示快捷键”）。
- 不要因为 `modal=false` 让对话框跑到主窗口后面；`present()` 后 `grab_focus()`。

---

## 9. 状态页规则

| 状态 | 布局 | 操作 | 响应式要求 |
| --- | --- | --- | --- |
| IDLE/空 | 居中图标 + 标题 + 提示 + 打开/快捷键 | 打开、快捷键 | 320×240 可滚动；图标 72→48；按钮可换行；快捷键按钮不能被控制栏压住 |
| OPENING | 居中 spinner + “正在打开…” | 取消/打开其他（当前缺取消） | 文本 wrap；不阻塞窗口缩放；200% 下 spinner 上方留白 |
| PLAYING | 画面；控制栏 2.5 s 自动隐藏 | 全部 | 控制栏收纳规则；字幕安全区 |
| PAUSED | 最后一帧；控制栏保持 | 全部 | 暂停时控制栏不得自动隐藏；OSD 不遮字幕 |
| BUFFERING | 最后一帧 + spinner + 百分比 | 暂停、停止、受限 seek | 百分比文本 wrap；保持暂停可用 |
| ENDED/EOS | 中央卡片：图标 + “播放完毕” + 重播/下一项 | 重播、下一项 | Compact 按钮纵向；不重复 OSD；焦点到“重播” |
| ERROR | 黑色视频区 + 错误卡片：标题、消息、技术细节、重试/软解/打开其他/复制诊断 | 重试、软解、打开其他、复制诊断 | 卡片可滚动；控制栏不覆盖按钮；320 下至少“重试”可见且可滚动到其余动作 |

### 9.1 空状态

- 结构：图标（72/48）、`title-2` 标题、`dim-label` 提示（`max_width_chars=48`，wrap）、主按钮“打开媒体…”、次按钮“键盘快捷键”。
- Compact/低高度：图标 48 或隐藏；间距 12→8；两个按钮垂直排列；整个内容放 `Gtk.ScrolledWindow`，底部留出控制栏高度。
- 改造前实测 480×360 下“键盘快捷键”只露出半截，320×343 完全不可见；窄窗可见性已随 P0/P1 改善，低高度完整滚动仍按顶部状态待补。

### 9.2 错误页

- 错误卡片最大宽度 520；标题 `title-2`、消息 wrap、`Gtk.Expander` 技术细节（monospace/caption/selectable）。
- 操作顺序：重试（suggested）→ 使用软件解码（仅建议时）→ 打开其他文件… → 复制诊断信息；Compact 全部纵向排列。
- 内容放 `Gtk.ScrolledWindow`，初始滚动位置在顶部；底部留出控制栏高度，避免 480×360 时“重试”被压住。
- 错误出现时把焦点移到“重试”或错误标题（可朗读），并 `Gtk.Accessible.announce()` 错误摘要。
- 视频区背景用黑色；错误卡片用主题背景/半透明，保证浅色/深色/高对比度都可读。

### 9.3 缓冲/打开/EOS

- 缓冲百分比 `%d%%` 可翻译；文本 max width 80%，wrap；不要用固定宽度。
- EOS 卡片：`medial-state-overlay` 最大宽度 420；按钮在内容宽 < 360 时纵向；`Next` 仅在有下一项时显示。
- EOS 时抑制同名 OSD；全屏下同样规则。
- EOS/错误不销毁窗口；播放列表/设置保留（现有行为）。

---

## 10. 中文长文案与 200% 缩放

### 10.1 已通过

- 长中文文件名在 320/200% 下会省略为“这是一个非常长的中文视频…”，HeaderBar 按钮保留；说明 `ellipsize` 方向正确。实现时不要改成固定宽度或 `wrap` 标题。
- 时间、时长、音量等使用 `numeric`；100% 下 960 宽度可完整显示。

### 10.2 改造前必须修复（P0/P1 已处理）

- 控制栏在 200% 下把 seek 压到 10 px；这不是“文案变长”，而是单行布局不允许换行。用两行 + 收纳解决。
- 设置窗口 200% 下默认 540×103；语言说明/硬件说明会换行，必须给足默认高度和滚动。
- 媒体信息 200% 下首屏信息不全；允许滚动，但默认高度应至少显示标题/位置/时长/分辨率/编码器；位置路径换行不能把 value 列挤成 1 个字符宽。
- 播放列表行标题 `max_width_chars(32)` 在 200% 下相当于更少的汉字；允许省略，但 tooltip 必须可读，且当前项标记仍可见。
- 菜单/Popover 的固定 190/240/220 px 在 200% 下会让中文标签省略；改为 `min(360, 窗口-32)`，并给菜单项 `wrap` 或 tooltip。

---

## 11. 全屏

- 进入：F11 / 双击视频 / 菜单；退出：Esc / F11 / 菜单。
- 全屏隐藏 HeaderBar，保留视频黑底；控制栏 overlay 在底部，暂停/缓冲/错误时可见，播放中 2.5 s 隐藏。
- 控制栏在全屏使用 Expanded 规则；1920×1200 实测全部控件可见，seek 很宽，正常。
- OSD 底部偏移按控制栏实际高度计算；全屏 EOS 不重复 OSD。
- 退出全屏恢复原尺寸/最大化；不持久化全屏状态（现有行为保留）。
- 全屏下鼠标指针静止时隐藏（P2）；键盘焦点仍可达控制栏；`Esc` 不被其他控件吞掉。
- 多显示器：按当前显示器工作区计算对话框/OSD 尺寸；不要用主显示器固定值。

---

## 12. CSS 与 GTK4 实现约束

### 12.1 允许/推荐

- 继续使用标准 class：`toolbar`、`flat`、`suggested-action`、`title-1..4`、`dim-label`、`caption`、`numeric`、`monospace`、`warning`。
- 语义 class 仅用于布局/状态：
  - 现有：`medial-video-area`、`medial-controls`、`medial-playlist`、`medial-osd`、`medial-state-overlay`、`medial-drop-active`、`medial-playlist-current`；
  - 新增建议：`medial-compact`、`medial-medium`、`medial-expanded`、`medial-controls-row`、`medial-seek-row`、`medial-playlist-overlay`、`medial-scrim`。
- 布局用 `Gtk.Box`/`Gtk.Overlay`/`Gtk.Paned`/`Gtk.ScrolledWindow`/`Gtk.Stack`；不要自绘、不要 CSS 动画表达唯一状态。
- 宽度监听用代码（`notify::width` 或 `size_allocate`），不要尝试 CSS media query（GTK CSS 不支持）。
- 颜色只用主题变量（`@theme_fg_color`、`@theme_bg_color`、`@accent_bg_color`）；视频黑底可保留，但错误/空状态卡片必须允许高对比度主题覆盖。

### 12.2 禁止

- 固定像素宽度锁死内容：`set_size_request(100, -1)` 的音量滑杆、190/240/220 的 Popover、300 的播放列表、`width_chars(7)` 的两段时间。
- 让隐藏的 Stack 页面参与最小尺寸；用 `ScrolledWindow`/`Gtk.Stack` 的按需测量或切换页面时重建。
- 在视频上叠加阴影/模糊/大圆角卡片；在 200% 下用负 margin 硬塞。
- 手工 `pack_end` 关闭按钮同时保留 GTK decoration 按钮（重复“×”）。

### 12.3 建议的响应式容器伪代码

```vala
// 只示意；实际实现见 src/ui/main-window.vala 的断点更新逻辑
private void update_layout () {
    int w = (int) (content_width / text_scale);
    string klass = w < 720 ? "medial-compact"
                 : w < 1000 ? "medial-medium"
                 : "medial-expanded";
    root.remove_css_class ("medial-compact");
    root.remove_css_class ("medial-medium");
    root.remove_css_class ("medial-expanded");
    root.add_css_class (klass);

    bool compact = klass == "medial-compact";
    controls.set_compact (compact);
    playlist.set_overlay_mode (klass != "medial-expanded");
    update_osd_offset ();
}
```

---

## 13. 无障碍与缩放验收

### 13.1 无障碍

> 下表记录 2026-12-06 改造前的审计结果；重复关闭按钮、Esc/焦点返回等 P1 项已修复，状态 announce 与完整 Orca/AT-SPI 朗读仍按本表验收。

| 要求 | 改造前证据 | 验收 |
| --- | --- | --- |
| 图标按钮有可访问名称 | `controls.vala` 的 `make_icon_button`/`make_menu_button` 设置 tooltip + `Gtk.AccessibleProperty.LABEL`；HeaderBar/播放列表按钮也有 | 用 AT-SPI 检查每个按钮 name 非空、唯一 |
| 播放/暂停状态可朗读 | 图标和 label 会切换（Play/Pause/Replay） | 状态变化时 name 同步；不要只换图标 |
| 当前播放列表项不只靠颜色 | 图标 + 粗体 + tooltip | AT-SPI 可读到“正在播放”状态/名称 |
| 焦点可见 | 未移除焦点环；控制栏聚焦时暂停自动隐藏（`focus_in_controls`） | Tab 顺序：HeaderBar → 控制栏 → 播放列表；覆盖层打开时焦点进入并返回 |
| 状态变化可感知 | 有可见文字，但没有 `Gtk.Accessible.announce`；错误出现不移动焦点 | 暂停/播放/缓冲/EOS/错误调用 announce 或 status live region |
| 键盘完整 | 全局 action + 快捷键表；收纳后动作仍在菜单 | Compact 下所有动作可键盘到达；音量 Up/Down、M、A、V 不受影响 |
| 对话框 | 两个关闭按钮会重复朗读；Esc 未绑定 | 单一关闭；Esc；焦点回到触发者 |
| 高对比度 | OSD 用主题色 alpha；错误卡片主题背景；视频黑底 | 高对比度主题下 OSD/错误/焦点环可读 |
| 屏幕阅读器 | 未在真实会话跑 Orca | 主要按钮、状态、错误、播放列表各跑一次 Orca |

### 13.2 文本缩放验收矩阵

| 场景 | 100% | 125% | 200% |
| --- | --- | --- | --- |
| 320×240 主窗口 | 可达；两行控制栏；空/错误可滚动 | 可达；允许 360×300 | 仍可用；不横向裁切；seek ≥120 px |
| 720×480 主窗口 | 无裁切；Medium 收纳 | Compact 规则 | Compact 两行；所有动作可达 |
| 960×600 主窗口 | Expanded；seek ≥160 px | Medium；seek ≥120 px | Compact；seek ≥120 px |
| 1280×800 主窗口 | Expanded | Expanded/Medium | Medium/Compact 按有效宽度 |
| 播放列表打开 | 视频不因侧栏变窄到不可用 | 覆盖层/侧栏切换不丢状态 | 覆盖层全宽/90% |
| 设置窗口 | 540×600 完整 | 540×600 可滚动 | 默认高度足够，行可换行，无横向滚动 |
| 媒体信息 | 首屏显示主要字段 | 可滚动 | 可滚动；value 不窄于 8 字符 |
| 快捷键 | 680×720 可滚动 | 可滚动 | 可滚动；最小 360×320 |
| 全屏 | 控制栏/OSD 不重叠 | 同左 | 同左；OSD 按实际高度偏移 |

### 13.3 必跑命令/检查

1. 每个尺寸组合记录 `niri msg -j windows` 的实际 `window_size`，与请求对比；任何“实际 > 请求”都要解释（允许对话框裁剪，不允许主窗口因内容抬高）。
2. 截图检查：右边缘最后一个控件完整；seek 宽度 ≥120 px（Compact/Medium）；没有横向滚动条。
3. 键盘检查：Tab 到每个控件；Compact 下用菜单/快捷键操作被收纳的功能；Esc 关闭覆盖层/对话框/全屏。
4. AT-SPI/Orca（真实会话）：主按钮名称、播放状态、错误、播放列表当前项、设置/信息/快捷键对话框。
5. 高对比度主题 + 浅色/深色各跑一次 320×240 与 960×600。

---

## 14. 改造前与代码的差距（历史记录）

> 下表记录 2026-12-06 改造前的差距，用于回归对照；P0/P1 项已在 `main` 实现。

| 位置 | 现状 | 差距/风险 | 优先级 |
| --- | --- | --- | --- |
| `src/ui/controls.vala` 构造函数 | 单行 `Gtk.Box`，固定音量 100 px、时间 7 字符、三个固定宽度菜单 | 320/480/720/660 视频区裁切；200% seek 10 px；无收纳逻辑 | P0 |
| `src/ui/controls.vala` `build_more_menu` | 只有停止/信息/全屏/截图/设置/快捷键/关于 | 收纳后倍速/音轨/字幕/音量没有入口 | P0 |
| `src/ui/main-window.vala` `build_ui` | `content = Gtk.Box(HORIZONTAL)` + `playlist_revealer` 直接并排 | 侧栏参与最小宽度；320/480 被撑到 569；无宽度监听/断点 class | P0 |
| `src/ui/main-window.vala` | `set_size_request(320,240)` | 隐藏 Stack 页面/控制栏把实际最小高度抬到 343/362/434 | P0 |
| `src/ui/playlist-panel.vala` | `set_size_request(300,-1)` | 固定 300；不能做覆盖层；空状态按钮可能溢出 | P0 |
| `src/ui/settings-window.vala` | 只有 `default_width:540`，无 `default_height` | 实测 540×93/103 塌陷；行布局不响应 | P0 |
| `src/ui/player-view.vala` 空/错误页 | 空页无滚动；错误页有滚动但被控制栏覆盖 | 480×360 只露“重试”；320 快捷键按钮不可见 | P1 |
| `src/ui/shortcuts-window.vala` | `Gtk.ShortcutsWindow`，默认/最小 700×760 | 小屏/200% 不可用；不能缩小 | P1 |
| `src/ui/settings-window.vala`、`media-info-window.vala` | 手工 `pack_end(close_button)` | 与 GTK decoration 重复“×” | P1 |
| `src/ui/media-info-window.vala` | 固定 540×520 网格 | 200% 首屏信息被截；长路径挤压 value 列 | P1 |
| `src/ui/main-window.vala` OSD | `margin_bottom=96` 固定 | 不随控制栏/字幕/缩放变化；EOS 重复 | P2 |
| `src/ui/main-window.vala` 错误/状态 | 无 `announce`/焦点转移 | 屏幕阅读器可能不知道错误/状态变化 | P2 |
| `src/ui/controls.vala` Popover | 固定 190/240/220，无滚动 | 200% 长菜单/多音轨超出屏幕 | P2 |
| `src/ui/main-window.vala` HeaderBar | 标题 ellipsize 合格；播放列表按钮无 pressed 状态 | 可访问状态不明确；Compact 可考虑隐藏重复按钮 | P2 |
| `src/ui/main-window.vala` 自动隐藏 | 焦点在控制栏时保持；播放列表/对话框焦点不参与 | 一般可接受；覆盖层打开时需确保控制栏不闪隐 | P2 |

---

## 15. 实施清单（历史；P0/P1 已实现）

> 以下清单是 2026-12-06 的立项记录；P0/P1 已在 `main` 实现并通过 320–1280/100–200% 复测，P2 中的无障碍/低高度滚动等仍按 §13 与顶部状态待补。

### P0 — 先让窄窗/缩放不裁切

1. **控制栏响应式**
   - 文件：`src/ui/controls.vala`
   - 控件：`Controls` 根容器、`seek_scale`、`volume_scale`、`rate_button`、`audio_button`、`subtitle_button`、`playlist_button`、`fullscreen_button`、`more_button`
   - 预期：实现 §4.1 两行结构 + §4.2 收纳矩阵；Compact 下 seek 独立一行且 ≥120 px；所有被隐藏动作进入“更多”；200%×720 无裁切；960@200% seek ≥120 px。
2. **主窗口宽度监听与断点 class**
   - 文件：`src/ui/main-window.vala`
   - 控件：`video_overlay`/`content`/根 `Gtk.Box`
   - 预期：`medial-compact/medium/expanded` 随 `effective_px` 切换；切换幂等；调用 `controls.set_compact()` 与 `playlist.set_overlay_mode()`；窗口最小尺寸不再被隐藏页面抬高。
3. **播放列表覆盖/侧栏切换**
   - 文件：`src/ui/main-window.vala`、`src/ui/playlist-panel.vala`
   - 控件：`playlist_revealer`、`playlist_panel`、新增 scrim/overlay
   - 预期：Expanded 侧栏 300–360 px 可拖动/固定；Medium/Compact 覆盖层宽 `min(320, content-48)`/全宽；320/480 请求不再被撑到 569；关闭后焦点回按钮；空列表按钮不溢出。
4. **真正的最小尺寸**
   - 文件：`src/ui/player-view.vala`、`src/ui/main-window.vala`
   - 控件：空状态/错误页 `Gtk.Stack` 页面、`Gtk.ScrolledWindow`
   - 预期：320×240 请求实际 320×240（100%）；空/错误内容可滚动；控制栏不压住按钮；200% 下 320 宽仍可用（可两行/滚动）。
5. **设置窗口默认高度与滚动**
   - 文件：`src/ui/settings-window.vala`
   - 控件：`SettingsWindow`、`Gtk.ScrolledWindow`、`make_row`
   - 预期：默认 540×600（按工作区裁剪）、最小 360×420；打开即完整显示四节；200% 可滚动；内容宽 <480 时行改垂直；去掉重复关闭按钮。

### P1 — 对话框、错误页、快捷键

6. **错误页布局与焦点**
   - 文件：`src/ui/player-view.vala`、`src/ui/main-window.vala`
   - 控件：`build_error_page`、`error_*`、`software_decode_button`
   - 预期：480×360 至少“重试”完整可见，其余可滚动；320 可滚动到所有动作；视频区黑底；错误出现时焦点/announce。
7. **媒体信息响应式**
   - 文件：`src/ui/media-info-window.vala`
   - 控件：`build_grid`、`add_row`、`Gtk.Grid`
   - 预期：默认高度按工作区裁剪；200% 可滚动；<520 改单列；长路径换行不挤压 value；单关闭按钮；Esc。
8. **快捷键窗口可缩放**
   - 文件：`src/ui/shortcuts-window.vala`
   - 控件：`Gtk.ShortcutsWindow` 或替换为 `Gtk.Window + ScrolledWindow`
   - 预期：默认 680×720、最小 360×320；320×240/200% 可滚动；F1/Esc/焦点返回；分组不丢。
9. **空状态紧凑化**
   - 文件：`src/ui/player-view.vala`
   - 控件：`build_empty_page` 图标/标题/提示/按钮
   - 预期：320×343 下“键盘快捷键”可见（或可滚动到）；480×360 不被控制栏压住；200% 按钮换行。
10. **重复关闭按钮清理**
    - 文件：`src/ui/settings-window.vala`、`src/ui/media-info-window.vala`
    - 控件：HeaderBar close 按钮
    - 预期：每个对话框只有一个“×”；可访问名称唯一。

### P2 — 体验与无障碍收尾

11. **OSD 动态偏移与 EOS 去重**
    - 文件：`src/ui/main-window.vala`
    - 控件：`osd_revealer`、`osd_label`、`show_osd`
    - 预期：偏移 = 控制栏高度 + 12；200%/全屏不重叠；EOS 不同时显示同名 OSD。
12. **Popover 尺寸与滚动**
    - 文件：`src/ui/controls.vala`、`src/ui/playlist-panel.vala`
    - 控件：`rate_box`/`audio_box`/`subtitle_box`/`more_box`/上下文菜单
    - 预期：宽 `min(360, 窗口-32)`、高 `min(480, 窗口高-96)`；多音轨可滚动；200% 标签不裁切。
13. **状态 announce 与焦点**
    - 文件：`src/ui/main-window.vala`、`src/ui/player-view.vala`
    - 控件：`Gtk.Accessible.announce`/live label
    - 预期：暂停/播放/缓冲/EOS/错误可朗读；错误页焦点到“重试”。
14. **HeaderBar 状态与 Compact 去重**
    - 文件：`src/ui/main-window.vala`
    - 控件：播放列表按钮（ToggleButton/.active）、标题
    - 预期：按钮状态可读；Compact 下不出现重复列表入口；长标题仍省略。
15. **能力警告条收纳**
    - 文件：`src/ui/main-window.vala`
    - 控件：`capability_revealer`/`capability_label`
    - 预期：320 下最多 3 行，可折叠/从菜单查看详情；不把视频区压到 0。
16. **持久化与恢复**
    - 文件：`src/settings/settings.vala`（不在本票据允许修改范围，留给实现票据）、`main-window.vala`
    - 预期：窗口尺寸/最大化/列表可见性在小屏恢复时按工作区裁剪；播放列表宽度（v0.2）；不持久化全屏。

---

## 16. 验收矩阵与截图索引

### 16.1 主窗口

| 用例 | 请求 | 期望 | 截图 |
| --- | --- | --- | --- |
| 基线 | 960×600 | 全部控件可见；seek 宽；HeaderBar 正常 | `images/ui-responsive/01-empty-960-baseline.webp` |
| 空状态窄窗 | 480×360 | 空状态可滚动；快捷键按钮完整；控制栏不压内容 | `02-empty-480-overflow.webp` |
| 媒体窄窗 | 720×480 | Medium 收纳；seek ≥120；列表/全屏/更多可达 | `03-media-720-overflow.webp` |
| 列表最小宽 | 320×240 + 列表 | 不被撑到 569；列表覆盖；视频不消失 | `04-media-playlist-569-minwidth.webp` |
| 125% | 960×600 | Medium；seek ≥120；不裁切 | `05-media-scale125-960-seek-squeezed.webp` |
| 200% | 960×600 | Compact；seek ≥120；全部动作可达 | `06-media-scale200-960-seek-collapsed.webp` |
| 200% 最小 | 320×240 | 实际 320×240 或可解释；两行控制栏 | `07-media-scale200-320-actual-566.webp` |
| 错误页 | 480×360 | 重试完整；其余可滚动；不被控制栏覆盖 | `08-error-480-actions-hidden.webp` |
| 设置 | 默认 | 540×600 完整；无塌陷；单关闭 | `09-settings-collapsed-540x93.webp`（现状） |
| 快捷键 | 720×480 | 360×320 可滚动；不固定 700×760 | `10-shortcuts-700x760-min.webp`（现状） |
| 全屏 | 1920×1200 | 无 HeaderBar；控制栏/OSD 不重叠；黑边正常 | `11-fullscreen-1920x1200.webp` |
| 长中文标题 | 320×240 @200% | 标题省略、按钮保留 | `12-long-title-200-title-ellipsis.webp` |

> 截图是**改造前证据**，不是目标效果；09/10 展示的是需要修复的塌陷/固定尺寸。P0/P1 已实现并按 320/480/720/960 与 125%/200% 复测，截图重拍仍待补。

### 16.2 逐项通过条件

> 以下保留为完整验收矩阵；主窗口尺寸/缩放/对话框项已复测通过，AT-SPI/Orca、高对比度与截图重拍仍待补。

- [ ] 320×240（100%）空/媒体/错误三态均无水平裁切；所有动作可达。
- [ ] 480×360 控制栏不裁切；空/错误按钮完整或可滚动到。
- [ ] 720×480 控制栏按 Medium 收纳；seek ≥120 px。
- [ ] 960×600 + 播放列表：视频区不再被侧栏压到 660 以下；控制栏不裁切。
- [ ] 125%/200%：960 与 720 无裁切；seek ≥120 px（Compact 两行）。
- [ ] 播放列表覆盖层在 320/480 不参与最小宽度；关闭/Esc/焦点返回正常。
- [ ] 设置窗口默认高度正确；媒体信息/快捷键在 320×240 可滚动。
- [ ] 每个对话框只有一个关闭按钮；Esc 可关。
- [ ] 全屏：HeaderBar 隐藏；EOS 不重复 OSD；OSD 在控制栏上方。
- [ ] AT-SPI/Orca：主按钮、状态、错误、列表当前项、三个对话框各朗读一次。
- [ ] 高对比度 + 浅色/深色：OSD、错误卡片、焦点环可读。

---

## English summary

At the 2026-12-06 baseline, MediaL v0.1 had a single fixed layout that worked at 960×600/100% but clipped control-bar buttons and collapsed minimum sizes at narrow widths and at 125%/200% text scaling. Measurements showed a requested 320×240 became 320×343 at 100%, 372×362 at 125% and 566×434 at 200%; showing the 300 px playlist forced 569×364 at 100%; a 960×600 window with the playlist left only 660 px for video and clipped “fullscreen/more”; at 200% the seek slider shrank to about 10 px. The Settings window opened at 540×93 because no default height was set; the shortcuts window could not shrink below 700×760; Settings and Media Info showed two close buttons; the empty/error pages were covered by the overlaid control bar. This document defines effective-width breakpoints (`effective_px = content_width / text_scale`, compact <720, medium 720–999, expanded ≥1000), a two-row compact control bar with a functional overflow menu, playlist docking versus overlay, responsive dialog defaults/minima/scroll rules, fullscreen and state-page rules, CSS/GTK4 constraints, accessibility and text-scale acceptance, a gap table and a P0/P1/P2 implementation checklist with file/widget/expected outcome plus baseline screenshots. The P0/P1 items have since been implemented on `main` and retested at 320/480/720/960 and 200% scaling; low-height error/empty-page scrolling, full Orca/AT-SPI acceptance, high-contrast retesting and screenshot refresh remain. The specification keeps pure GTK4 and preserves the existing long-Chinese-title ellipsis behavior.

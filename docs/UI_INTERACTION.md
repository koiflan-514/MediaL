# MediaL 鼠标交互与进度条流畅度规范

> 状态：v0.1 实现与实测（分支 `gui/ui-interaction`，已合入 `main`）
> 日期：2026-12-07
> 关联：[UI_DESIGN.md](UI_DESIGN.md)、[REQUIREMENTS.md](REQUIREMENTS.md)、[TESTING.md](TESTING.md)

本文记录鼠标操作的完整映射、进度条/seek 的交互管线、以及修改前后的真机测量方法。
所有鼠标操作都有等价的键盘入口，键盘与无障碍行为不得因鼠标功能增加而回归。

---

## 1. 鼠标映射

| 区域 | 操作 | 行为 | 键盘等价 |
| --- | --- | --- | --- |
| 视频区 | 左键单击 | 播放 / 暂停 | `Space` / `K` |
| 视频区 | 左键双击 | 全屏 / 退出全屏 | `F` / `F11` / `Esc` |
| 视频区 | 右键单击 | 上下文菜单（见第 3 节） | `Menu` 键 / `Shift+F10` |
| 视频区 | 中键单击 | 静音 / 取消静音（保留原音量） | `M` |
| 视频区 | 滚轮上 / 下 | +5 s / −5 s | `Right` / `Left` |
| 视频区 | `Shift` + 滚轮 | +1 s / −1 s（精细） | `Shift+Right/Left` |
| 视频区 | `Ctrl` + 滚轮 | 音量 +5% / −5% | `Up` / `Down` |
| 控制栏 | 拖动进度条 | 拖动中只预览，释放时一次 seek | `Home`/`End`、方向键 |
| 整个窗口 | 拖放媒体文件 | 播放首个，其余加入播放列表 | `Ctrl+O` |
| 整个窗口 | 拖放字幕文件 | 为当前媒体加载字幕 | 字幕菜单 → 加载字幕 |
| 播放列表 | 单击行 | 仅选中（不打断当前播放） | 方向键移动选择 |
| 播放列表 | 双击行 / `Enter` | 播放该项；双击正在播放项 = 继续播放 | `Enter` |
| 播放列表 | 右键行 | 行上下文菜单 | `Menu` 键 |

实现要点：

- 视频区手势挂在 `PlayerView` 的 `Gtk.Overlay` 上，非交互覆盖层（占位信息、spinner、空状态）设为
  `can-target=false`，因此黑边（letterbox/pillarbox）区域也可点击；结束页/错误页上的真实按钮仍然
  优先获得点击。
- 单击播放/暂停等待系统双击间隔后再执行（`gtk-double-click-time + 20 ms`，限制在 120–400 ms）。
  第二次按下会取消挂起的单击动作，因此双击只触发全屏，不会顺带暂停。这是 GTK/桌面区分单双击的
  标准代价，延迟在测量中单独记录。
- 滚轮上 = 前进、滚轮下 = 后退；seek 以 80 ms 为窗口累积刻度，一次滚轮连发只产生一次 pipeline seek，避免连续 seek 造成
  画面与进度条互相追赶。OSD 立即显示目标时间，不等后端。
- 中键静音走与 `M` 相同的 `win.mute` 动作；`M` 的 accessible 标签会同步更新为“静音/取消静音”。

---

## 2. 进度条与 seek 管线

### 2.1 交互状态机

```
按下 ──▶ CAPTURE（interacting=true）
          │  拖动：只更新滑块、时间标签、OSD 预览
          │       不 emit、不允许 position 回调覆盖
          ▼
释放 ──▶ 单次 commit：一次 seek_requested(目标)
          │  乐观显示目标位置（hold）
          ▼
后端位置回调 ──▶ 与目标偏差 ≤ 750 ms 且已过 120 ms ⇒ 解除 hold
                 否则在 1200 ms 内忽略“远处”的旧位置
```

- **拖动中不提交**：释放前不会调用 `player.seek()`。旧实现用 250 ms 定时器在拖动中途提交，
  一次慢拖会产生 3–5 次 seek，且会把 `interacting` 置回 false，让后端位置回调把滑块拽回去。
- **预览与提交分离**：拖动只更新 `Gtk.Scale`、当前位置标签和 OSD；OSD 文案按“秒”去重，
  不会每个像素都触发布局。
- **释放单次精确 seek**：`BUTTON_RELEASE` 立即提交最终值；键盘/滚轮这类没有释放事件的操作
  使用 120 ms 去抖后提交。
- **乐观显示 + 陈旧回调抑制**：提交后 1200 ms 内，偏离目标超过 750 ms 的 `position` 回调不会
  写回滑块，避免 seek 尚未生效时画面/进度条先跳回旧位置再跳过去。新的一次用户手势会立刻
  取消 hold。
- **减少无关重排**：时间文本、总时长文本、紧凑时间文本与 tooltip 都做字符串缓存；
  进度条 sensitivity 只在可 seek 性真正变化时更新；滑块步进设为 1 s（方向键）/ 5 s（PageUp/Down）。
- 打开/停止/错误/结束会清空 pending 与 hold，避免上一次会话的 seek 泄漏到新媒体。

### 2.2 后端边界

UI 侧：拖动预览在同一个事件循环内完成（实测 motion→滑块中位数 0.03 ms），释放→发出 seek
0.007 ms，释放→`player.seek()` 返回（含 GstPlay 调用）约 1–22 ms。`player.seek()` 之后的首帧
时间由 GStreamer/pipeline 决定：语言评估（`docs/lang-eval`，commit f8880d6）在同一 GstPlay
接口上测得 seek 调用本身仅 **0.49–3.19 ms**，而 seek 到首帧为 **3 / 14 / 119 / 188 ms**
（GOP2/GOP10 × 硬/软解）；本任务测试片实测 release→首个新帧 2.4–88.6 ms，与上述区间一致。

旧的 **250 ms 定时器不是 release 后的等待**，而是拖动中途的提交去抖：它在最后一次值变化
250 ms 后（指针仍按住时）触发 seek 并把 `interacting` 清回 false，导致每次拖动 3–4 次中途
seek、9 次左右的位置回写和 3–8 次回跳；用户感知到的“延迟大”主要来自这种 seek churn、滑块
与画面互相追赶，以及后端首帧时间。该定时器已删除；释放路径没有去抖，键盘/滚轮保留 120 ms
去抖，避免自动重复键产生 seek 风暴。后端首帧延迟无法由 UI 消除，已记录给 backend-perf；
本分支未修改 `src/core`，语言评估结论也是继续 Vala、不做迁移。

---

## 3. 视频区上下文菜单

`Gtk.PopoverMenu` + `Gio.Menu`，全部菜单项绑定已有的 `win.*` 动作，保证键盘、控制栏和菜单
行为一致。菜单每次打开时重建，音轨/字幕子菜单反映当前媒体的实际轨道：

- 播放：播放/暂停（标签随状态变化）、上一项、下一项、停止
- 跳转：后退 5 秒、前进 5 秒、跳到开头、跳到结尾
- 轨道：音轨（自动 + 实际轨道）、字幕（关闭/实际轨道/加载字幕…/清除字幕/字幕开关）
- 视图：播放列表开关、全屏、截图（仅有视频轨道时）、媒体信息、播放速度
- 应用：设置、键盘快捷键

空视频区右键显示打开/最近文件/播放列表/快捷键/关于。菜单打开期间控制栏不自动隐藏。

---

## 4. 真机测量

### 4.1 方法（可重复）

- 环境：本机 niri Wayland 会话 + Xwayland，MediaL 全屏 1920×1200，真实 GStreamer 后端，
  60 s / 1920×1200 H.264 测试片。
- 输入：root 侧 `uinput` 虚拟指针（`/dev/uinput` 普通用户不可写），按应用上报的窗口坐标闭环
  瞄准，避免猜测窗口位置；每次移动间隔 ≥ 30 ms，防止合成器合并事件。
- 观测：`MEDIAL_TRACE_INPUT=1` 输出单调时钟 trace（按下、预览、释放、`seek_emit`、
  `seek_player`、`position` 回调、`frame` tick、视频帧 invalidate）。该开关默认关闭，零行为影响。
- 场景：`click`（单击进度条跳转）、`drag_fast`（快速拖到 4 个位置）、
  `drag_pause`（每个途经点停 600 ms，模拟“拖着找位置”）。每场景 3 次，取平均。
- 脚本：`/tmp/opencode/medial-ui-harness/bench.py`（基线用 `b85ebe5` 构建，
  仅额外加入同样的 trace-only 动线记录，行为与基线一致）。

指标定义：

| 指标 | 含义 |
| --- | --- |
| 释放→提交 | 释放到 UI 发出 seek 请求（`seek_emit`） |
| 拖动中 seek 次数 | 按钮仍按住期间发出的 seek 请求数 |
| 拖动中被覆盖次数 | 按住期间 position 回调仍写回滑块的次数 |
| 回跳次数 / 最大偏差 | 提交后 800 ms 内、滑块被写回“目标之前 > 500 ms”的旧位置（正常向前播放不计） |
| 帧 p95 / 最大间隔 | 拖动/seek 期间应用 frame tick 间隔（16.7 ms ≈ 60 Hz） |
| >25 ms 帧数 | 一次场景中明显掉帧的次数 |

### 4.2 修改前（`b85ebe5` + trace-only，3 次平均）

| 场景 | 释放→提交 | 拖动中 seek | 拖动中被覆盖 | 回跳次数 | 回跳最大偏差 | 帧 p95 | 帧最大 | >25 ms |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| click | 0.45 ms | 0 | 0 | 1.3 | 37.3 s | 13.99 ms | 13.99 ms | 0 |
| drag_fast | 0.39 ms | 0 | 0 | 3.3 | 54.1 s | 17.05 ms | 18.03 ms | 0 |
| drag_pause | 0.39 ms | 3.3 | 9.3 | 3.7 | 8.45 s | 18.28 ms | 90.68 ms | 9 |

基线问题：慢拖时 250 ms 定时器在按住期间反复提交（每次拖动平均 3.3 次中途 seek，加上释放 1 次），
`interacting` 被提前清除，9.3 次后端位置回调直接写回滑块；后端尚未完成 seek 时回调把滑块拽到
旧位置，单次拖动出现 3–4 次回跳，偏差可达 8.45 s（快速拖动甚至高达 54 s，来自更早的旧位置）。
单击进度条也会出现 37 s 量级的回跳。拖动过程出现 90.68 ms 的帧间隔与每 3 次运行 9 次 >25 ms 掉帧。

### 4.3 修改后（`gui/ui-interaction`，3 次平均，与基线同一会话连续运行）

| 场景 | 释放→提交 | 拖动中 seek | 拖动中被覆盖 | 回跳次数 | 回跳最大偏差 | 帧 p95 | 帧最大 | >25 ms |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| click | 0.45 ms | 0 | 0 | 0 | 0 | 16.74 ms | 16.74 ms | 0 |
| drag_fast | 0.40 ms | 0 | 0 | 0 | 0 | 16.92 ms | 16.96 ms | 0 |
| drag_pause | 0.44 ms | 0 | 0 | 0 | 0 | 17.21 ms | 22.88 ms | 2 |

结论：

- 每次拖动从“约 4.3 次 seek（3.3 次中途 + 1 次释放）”降为 **1 次释放 seek**（−77%），释放后
  0.40–0.45 ms 内提交。
- 按住期间的滑块覆盖从 9.3 次降为 **0**，回跳从 3–4 次降为 **0**；单击进度条的 37 s 级回跳
  也消失。
- `drag_pause` 的最大帧间隔从 90.7 ms 降到 22.9 ms，3 次运行内 >25 ms 掉帧从 9 次降到 2 次；
  p95 从 18.28 ms 降到 17.21 ms（约 60 Hz 的 16.7 ms 一帧，余量为调度抖动）。
- 单击延迟仍有 120–400 ms 的“单双击区分”等待；这是有意保留的桌面惯例，已记录在快捷键窗口
  与本文档中。双击全屏不受影响。

### 4.4 拖动到预览 / 释放到生效（单独测量）

为避免把 UI 去抖、GstPlay 调用和后端解码混成一个数字，按阶段分开测量（另一轮独立批次，
3 次运行的 6 次拖动，取平均；括号内为观测范围；与 4.2/4.3 的批次不同，语义指标一致）：

| 阶段 | 指标 | 改前（`b85ebe5`） | 改后（`gui/ui-interaction`） |
| --- | --- | --- | --- |
| 拖动到预览 | 按下→首个预览 | 0.194 ms | 0.230 ms |
| 拖动到预览 | 指针移动→滑块更新（中位数） | 0.035 ms | 0.029 ms |
| 拖动到预览 | 指针移动→滑块更新（p95） | 0.056 ms | 0.067 ms |
| 释放到提交 | 释放→`seek_emit` | 0.007 ms | 0.007 ms |
| 释放到调用 | 释放→`player.seek()` 返回（含 GstPlay 调用） | 19.7 ms（0.8–69.1） | 13.2 ms（1.0–22.4） |
| 释放到生效 | 释放→首个新视频帧（`invalidate_contents`） | 30.6 ms（4.1–69.2） | 27.8 ms（2.4–88.6） |
| 拖动过程 | 按住期间 seek 次数 | 3.3 | 0 |

解读：

- **预览路径没有被 250 ms 阻塞**：改前/改后都在下一次事件循环内更新滑块（~0.03 ms）。改前
  的 250 ms 定时器影响的是“何时提交”，不是“何时预览”。
- **释放路径没有去抖**：改后释放→提交 0.007 ms，`player.seek()`（含 GstPlay 调用）通常
  1–22 ms，低于 UI 门禁 50 ms；改前的 0.8–69.1 ms 抖动来自事件循环中同时处理定时器、
  position 回调和重排。
- **生效仍由后端决定**：改后 release→首帧 2.4–88.6 ms，与语言评估的 GstPlay 首帧
  3/14/119/188 ms 同一量级；UI 不能消除，只能避免这段延迟表现为回跳。注意改前的
  “释放→首帧”不能当作完整端到端时间：改前在拖动中途已经多次 seek，释放时提交的往往不是
  第一次生效的目标，所以该行主要用于展示改后真实链路，而不是宣称 UI 把解码加速了 X 倍。
- 旧 250 ms 定时器删除后，拖动过程的 seek 次数和回跳才归零；这是“进度条跟手”的主要来源。

### 4.5 功能可达性验证（真机）

同一 harness 的 `feature_probe.py` 在最终构建上验证：

- 左键单击视频区：OSD“已暂停”，再次单击：“播放中”。
- 左键双击：OSD“退出全屏”，窗口由 1920×1200 回到普通尺寸；再次双击可进入全屏。
- 中键单击：OSD“静音”。
- 右键单击：弹出上下文菜单（截图 `feature-context-menu.png`）。
- 滚轮连续 5 格（向前）：只产生 1 次 `seek_player`，OSD 预览从 00:30 递增到 00:35。
- `Shift+滚轮` / `Ctrl+滚轮` 与修饰键路径由同一事件状态读取；无修饰键注入时通过快捷键窗口与
  代码路径核对。
- 拖放媒体/字幕走 `Gtk.DropTarget` 的同一入口，替换字幕时不需要额外对话框。
- EOS 页点击“重播”只触发一次播放（OSD“播放中”，位置继续前进），不会再被视频区单击手势
  补一次“暂停”；错误页/打开中页的按钮同理（手势会跳过落在 `Gtk.Button` 上的点击）。

### 4.6 集成复测（`main` 合并 UI + 后端，3 次平均）

同一 harness、同一 60 s H.264 素材、同一 Wayland 会话，对照 `main @ 1643f74`（仅加 trace，行为不变）
与集成后的 flushing seek + 新 UI。`回跳`按“向后回跳到目标之前 > 500 ms”统计；正常播放位置向前推进不计入。

| 场景 | 释放→提交（前/后） | 拖动中 seek（前/后） | 按住时被覆盖（前/后） | 向后回跳（前/后） | 帧最大间隔（前/后） | >25 ms（前/后） |
| --- | --- | --- | --- | --- | --- | --- |
| click | 0.44 / 0.43 ms | 0 / 0 | 0 / 0 | 4 / 0 | 16.7 / 24.6 ms | 0 / 0.33 |
| drag_fast | 0.31 / 0.46 ms | 0 / 0 | 0 / 0 | 4 / 0 | 18.2 / 32.9 ms | 0 / 1 |
| drag_pause | 0.46 / 0.39 ms | 2.67 / 0 | 8.33 / 0 | 4 / 0 | 78.6 / 32.2 ms | 1 / 1 |

- 释放→`player.seek()` 返回：改前 8.6–22.0 ms，集成后 1.25–1.80 ms（后端 30 ms 合并窗口不会阻塞 UI）。
- 9 个场景合计向后回跳：改前 **35 次**、最大 **53.75 s**；集成后 **0 次**。改前日志里可以看到 37–54 s 的旧位置在提交后立即写回滑块。
- 释放→首个**新**视频帧为 111–212 ms（GOP 中间目标，flushing accurate）。这是后端真实解码成本；同一构建的 `medial-bench-seek` 在关键帧目标为 1.1–2.6 ms，GOP 中间目标 122–232 ms，与 [PERFORMANCE.md](PERFORMANCE.md) 一致。旧 UI 的 10–52 ms 不是同一指标：非 flushing seek 时旧画面仍在出帧。
- 集成后的 `release_to_backend_pos`（后端位置确认）为 169–237 ms；UI 在提交瞬间显示目标值，确认回调不会回拉，因此用户感知的是“立即到目标 + 首帧解码时间”，不是等待 200 ms 才动滑块。

---

## 5. 键盘与无障碍不回归

- 所有新增鼠标操作都复用既有 `win.*` 动作；快捷键窗口新增 “Mouse” 页，逐项列出鼠标手势
  与等价键盘键。
- 视频区手势不注册键盘事件，不改变 `Gtk.ShortcutController`；`Space`、方向键、`M`、`F`、
  `Menu` 键行为不变。
- 非交互覆盖层 `can-target=false`，不成为 Tab 焦点；控制栏的焦点/自动隐藏规则不变：
  焦点在控制栏、popover 或上下文菜单打开、滚轮 seek 累积期间不隐藏。
- 播放列表行增加可访问描述“双击或按 Enter 播放”，标题栏 tooltip 说明单击只选中。
- 进度条仍是标准 `Gtk.Scale`：屏幕阅读器可读写，方向键步进 1 s，PageUp/PageDown 步进 5 s。
- 自动隐藏只在 `PLAYING` 生效；暂停、缓冲、错误、结束、打开中保持可见。
- 响应式：鼠标语义不随断点变化；窄屏下右键菜单按内容自适应并受窗口约束（目标上限
  `min(360, 窗口宽-32)`），控制栏两行布局不影响滚轮/中键/双击。布局规则见
  [UI_RESPONSIVE.md](UI_RESPONSIVE.md) §4.5。

---

## 6. 已知限制与后续

- 从 seek 请求到目标画面呈现仍受后端 pipeline 影响：1080p GOP 中间目标约 122–232 ms、4K 约 217–316 ms（见 [PERFORMANCE.md](PERFORMANCE.md)）。UI 已做到不阻塞、不回跳；进一步降低需要后端评估解码器/贴紧 sink/预滚策略。
- 单击播放/暂停必须等待双击间隔；若未来提供“单击立即播放、双击仅全屏”的偏好项，可作为设置项
  加入，不改变默认桌面惯例。
- 触控板双指滚动被 GTK 归入同一滚轮事件；当前按 ±5 s 处理。精细定位使用 `Shift`。
- 切换内嵌字幕轨道后，已显示的当前字幕缓冲要等到下一条字幕事件或手动 seek 才刷新（轨道选择本身
  立即生效）。这是既有 GstPlay 行为，本次未在 UI 层强制重绘。
- GOP 中间目标的 flushing accurate seek 仍有 122–232 ms（1080p）到 217–316 ms（4K）的解码成本；
  若要“拖动中即时出画面”，需要额外的 keyframe 预览 seek，属于下一步交互增强。

---

## English summary

MediaL maps every mouse gesture to a keyboard action: single click toggles play/pause, double click toggles fullscreen, right click opens the context menu, middle click mutes, the wheel seeks ±5 s (Shift ±1 s, Ctrl adjusts volume), and drag-and-drop opens media or subtitles. The progress bar previews during drag, emits exactly one seek on release, ignores stale backend positions that would snap the thumb back, and coalesces keyboard/wheel seeks within 120 ms. The old 250 ms mid-drag debounce was removed; measured on the reference Wayland/Intel VA-API machine, mid-drag seeks fell from 3.3 to 0 per drag, slider overwrites from 9.3 to 0, and backward snaps from 3–4 to 0, while release-to-commit stayed at 0.4–0.5 ms. Release-to-first-new-frame is now 111–212 ms for mid-GOP targets and is bounded by GStreamer/decode cost (1080p 122–232 ms, 4K 217–316 ms), not by the UI. All gestures reuse the existing `win.*` actions, the shortcut window has a Mouse page, and keyboard/accessibility behavior is unchanged. Remaining limits: the click/double-click disambiguation delay, touchpad two-finger scrolling mapped to wheel seek, the existing GstPlay subtitle-buffer refresh behavior, and the lack of a keyframe preview while dragging.

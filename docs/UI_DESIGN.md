# MediaL UI 设计规范

> 状态：v0.1 MVP（已实现）
> 日期：2026-12-06（2026-12-07 更新实现映射）
> 关联：[REQUIREMENTS.md](REQUIREMENTS.md)、[ARCHITECTURE.md](ARCHITECTURE.md)、[I18N.md](I18N.md)

---

## 1. 设计原则

1. **视频优先**：画面占主要面积；HeaderBar、控制栏、播放列表都可隐藏。
2. **标准 GTK4**：只使用 GTK4 自带控件、标准 CSS class 与主题；不自绘皮肤，不复制其他播放器实现。
3. **状态唯一**：UI 只读 `PlayerController`/`PlayerState`；不维护第二套“正在播放”标志。
4. **可恢复**：缺插件、解码失败、文件损坏都有可操作错误页；不崩溃、不静默退出。
5. **键盘完整**：所有鼠标操作都有快捷键；焦点可见；自动隐藏不伤害键盘/无障碍。
6. **中英文都留余量**：按钮/菜单按较长字符串布局；不硬编码中文；100/125/200% 缩放不破版。

**MVP 采用纯 GTK4，不引入 libadwaita**（ADR-006）。这不是排斥 GNOME 风格，而是满足“标准 GTK4 样式”的字面要求并减少依赖。

---

## 2. 主窗口布局

```text
┌──────────────────────────────────────────────────────────────────────┐
│ HeaderBar: [打开]        文件名（省略 + tooltip）      [列表][菜单]  │
├───────────────────────────────────────────────┬──────────────────────┤
│                                               │  Playlist (Revealer) │
│                                               │  ┌────────────────┐  │
│            Gtk.Picture / 空状态               │  │ 当前项高亮     │  │
│            （黑底，ContentFit.CONTAIN）        │  │ 标题/时长      │  │
│                                               │  │ ...            │  │
│                                               │  └────────────────┘  │
│  ┌─────────────────────────────────────────┐  │                      │
│  │ Controls: ⏮ ▶ ⏭  00:00 ─────── 00:00 🔊 │  │                      │
│  │           [列表] [全屏]                  │  │                      │
│  └─────────────────────────────────────────┘  │                      │
└───────────────────────────────────────────────┴──────────────────────┘
```

### 2.1 HeaderBar

- 左侧：打开按钮（`document-open-symbolic`，tooltip“打开文件”，`<Primary>O`）。
- 中间：当前标题（去路径、省略、tooltip 全路径）；空状态显示“MediaL”。
- 右侧：播放列表开关、主菜单（打开、列表、全屏、退出）。
- 全屏时隐藏 HeaderBar；退出全屏恢复。

### 2.2 视频区

- 黑底 `Gtk.Picture`，`ContentFit.CONTAIN`；不添加阴影/圆角/半透明卡片。
鼠标手势（完整实现约束与测量见 [UI_INTERACTION.md](UI_INTERACTION.md)）：

| 操作 | 行为 | 键盘等价 |
| --- | --- | --- |
| 左键单击 | 播放 / 暂停（等待 `min(400, max(120, 系统双击间隔+20))` ms，避免与双击冲突） | `Space` / `K` |
| 左键双击 | 全屏 / 退出全屏；不触发单击动作 | `F` / `F11` / `Esc` |
| 右键单击 | 上下文菜单 | `Menu` / `Shift+F10` |
| 中键单击 | 静音 / 取消静音 | `M` |
| 滚轮上 / 下 | 前进 / 后退 5 s | `Right` / `Left` |
| `Shift+滚轮` | 前进 / 后退 1 s | `Shift+Right/Left` |
| `Ctrl+滚轮` | 音量 +5% / −5% | `Up` / `Down` |

- 空状态、EOS、错误页上的真实按钮优先响应；落在按钮上的点击不再触发视频区单击/双击。
- 黑边（letterbox/pillarbox）区域与画面同样可点击；非交互覆盖层必须输入透明。
- 滚轮 seek 在 80 ms 窗口内累积，一次连续滚动只提交一次 seek；OSD 立即显示目标时间。
- 空状态：图标 + “打开媒体文件开始播放” + “拖放文件到此处，或按 Ctrl+O”。
- 播放中：画面；控件 2.5 s 后自动淡出。
- 暂停：保留最后一帧；中央短暂显示播放图标。
- 错误：错误标题 + 详情折叠 + 重试/软件解码/打开其他/复制诊断。

### 2.3 控制栏

- 顺序：上一项、播放/暂停、下一项、当前位置、进度条、总时长、静音、音量、列表、全屏。
- 进度条使用 `Gtk.Scale`；交互契约与验收阈值：
  1. 按下后进入拖动状态，拖动中**只**更新滑块、当前位置文字和 OSD 预览，不调用后端 seek；
  2. 释放时提交**恰好一次** seek（释放路径无 250 ms 拖动中途去抖）；键盘/滚轮没有释放事件，
     使用 120 ms 去抖后提交一次；
  3. 按住期间位置回调不得改写滑块；提交后 1.2 s 内、与目标偏差 > 750 ms 的陈旧位置不得显示，
     与目标接近（≤ 750 ms）且已过 120 ms 才恢复跟随；
  4. UI 侧“释放 → 提交 seek”≤ 5 ms，“释放 → GstPlay seek 调用返回”≤ 50 ms；拖动期间
     frame p95 ≤ 20 ms、单次最大 ≤ 34 ms、> 25 ms 帧 ≤ 2 次/场景；后端 seek 到首帧
     （GstPlay 调用本身 0.49–3.19 ms，首帧 3/14/119/188 ms，见 language evaluation f8880d6）
     不在 UI 门禁内；
  5. 方向键步进 1 s，PageUp/PageDown 5 s；打开/停止/错误/结束清空 pending 与 hold；
  6. 位置回调按后端节奏到达，但只有显示文本变化才重排；sensitivity 仅在可 seek 性变化时更新。
- 时间使用等宽数字；未知显示 `--:--`；超过 1 小时用 `H:MM:SS`。
- 音量用 `Gtk.Scale`（0–100%），旁设静音按钮并记住原音量。
- 窗口宽度 < 720 px 时，把字幕/音轨/倍速收进“更多”菜单。

### 2.4 播放列表

- 默认隐藏；开关后从右侧滑出，宽 300–360 px。
- `Gtk.ListView` + `Gtk.SingleSelection` + `SignalListItemFactory`。
- 行：标题（去扩展名）、时长/分辨率、当前项图标/强调条；tooltip 全路径。
- 单击选中，双击/Enter 播放；右键/Menu 键打开菜单（播放、移除、上移、下移、在文件管理器中显示、复制路径）。
- 空状态：“播放列表为空” + 打开按钮。

### 2.5 设置窗口

- 独立 `Gtk.Window` + `Stack`/`ListBox`（不使用已不推荐的 `Gtk.PreferencesWindow`）。
- MVP 只放必要项：硬件解码（自动/关闭）、续播开关、字幕字体/大小、快捷键入口、语言说明（跟随系统，重启生效）。
- 硬解覆盖项只显示系统实际可用的解码器；旁边显示当前实际解码器。

---

## 3. 状态规范

| 状态 | 触发 | 视频区 | 控制栏 | 覆盖层 | 可用操作 |
| --- | --- | --- | --- | --- | --- |
| `IDLE` | 启动/停止/关闭 | 黑底空状态 | 隐藏/禁用 | 打开、拖放提示、最近文件 | 打开 |
| `OPENING` | open 到 preroll | 黑底/首帧 | 禁用 seek | spinner + “正在打开…” | 取消、打开其他 |
| `PLAYING` | 开始播放 | 画面 | 2.5 s 后隐藏 | 短 OSD | 全部 |
| `PAUSED` | 用户暂停 | 最后一帧 | 保持可见 | 中央播放图标短暂显示 | 全部 |
| `BUFFERING` | 网络/大文件 | 最后一帧 | 保持可见 | spinner + 百分比 | 暂停、停止、受限 seek |
| `ENDED` | EOS | 最后一帧 | 保持可见 | “播放完毕” + 重播/下一项 | 重播、下一项 |
| `ERROR` | 解码/文件/缺插件 | 黑底或最后一帧 | 禁用 | 错误标题 + 详情 + 操作 | 重试、软件解码、打开其他、复制诊断 |

规则：
- `ERROR` 不销毁窗口；列表/设置保留。
- 缓冲时不禁用暂停。
- EOS 有下一项时“下一项”为主按钮。
- 状态变化通过可见文本 + 焦点/图标表达，不只靠颜色。

---

## 4. OSD、自动隐藏与全屏

- **自动隐藏**：播放中指针静止 2.5 s 后淡出控制栏；鼠标进入/移动（节流 150 ms）、焦点在控制栏、Popover/上下文菜单打开、滚轮 seek 累积、暂停/缓冲/错误时保持可见。
- **OSD**：音量、seek 目标、倍速、轨道切换显示 1.5–2 s；位置更新不触发 OSD。
- **全屏**：`F11`/双击视频区进入，`Esc` 退出；隐藏 HeaderBar；退出恢复原尺寸/最大化；不持久化全屏状态。双击不会同时触发单击的播放/暂停。
- **动画**：尊重 `gtk-enable-animations=false`；不以动画表达唯一状态。
- **字幕安全区**：OSD/控制栏不长期遮挡底部字幕。

---

## 5. 快捷键

使用 `Gtk.ShortcutController` + `Gio.SimpleAction`，不在各控件散落 `key-press-event`。描述同时供 `Gtk.ShortcutsWindow` 与翻译。

| 按键 | 动作 | 按键 | 动作 |
| --- | --- | --- | --- |
| `Space` / `K` | 播放/暂停 | `F` / `F11` | 全屏（`Esc` 退出） |
| `Left` / `Right` | −5 s / +5 s | `Shift+Left/Right` | −1 s / +1 s |
| `Up` / `Down` | 音量 ±5% | `M` | 静音 |
| `Home` / `End` | 开头/结尾 | `L` | 播放列表开关 |
| `PageUp` / `PageDown` | 上一项/下一项 | `S` | 截图 |
| `V` | 字幕开关 | `A` | 音轨菜单 |
| `O` / `Ctrl+O` | 打开文件 | `Ctrl+I` | 媒体信息 |
| `Ctrl+,` | 设置 | `F1` | 快捷键窗口 |
| `Delete` | 移除选中项 | `Ctrl+Q` | 退出 |

鼠标手势与等价按键见 [UI_INTERACTION.md](UI_INTERACTION.md) 第 1 节，`Gtk.ShortcutsWindow` 的
“Mouse” 页同步列出。

约束：
- 快捷键冲突时以 GTK 默认行为为准，并在 ShortcutsWindow 中说明。
- 文本输入框获得焦点时，单字母快捷键不劫持输入。
- RTL 环境下 `Left/Right` 的 seek 方向反转（MVP 只交付 zh_CN/en，但代码不假设 LTR）。

---

## 6. 拖放

- 整个窗口一个 `Gtk.DropTarget`（`Gdk.FileList`，`COPY`）。
- 单文件：立即打开。
- 多文件：首个播放，其余入列；播放中全部追加，OSD “已添加 N 项”。
- 字幕文件：拖到窗口为当前媒体加载外挂字幕（一次一个）；无当前媒体时按非媒体拒绝。
- 文件夹、非 `file://`、非媒体扩展名：拒绝并提示。
- 拖入时加 CSS class + “松开以播放”；MVP 不做拖出或行间排序。

---

## 7. 上下文菜单

使用 `Gio.Menu` + `Gtk.PopoverMenu` + `Gio.SimpleAction`（`win.*`/`app.*`），支持右键与键盘 Menu 键。

- 视频区：播放/暂停、上一项/下一项、停止、后退/前进 5 秒、音轨、字幕（关闭/轨道/加载/清除/开关）、播放列表、全屏、截图、媒体信息、倍速、设置、快捷键。菜单项全部绑定 `win.*` 动作，标签随播放状态和实际轨道动态生成。
- 列表行：播放、移除、上移、下移、在文件管理器中显示、复制路径。
- 空视频区：打开、最近文件、显示列表、快捷键、关于。
- 未实现项隐藏，不放“递归播放文件夹”等范围外功能。

---

## 8. 无障碍

| 要求 | 实现 |
| --- | --- |
| 可访问名称 | 所有图标按钮 `tooltip-text` + accessible label；播放/暂停状态可朗读 |
| 键盘 | 打开/播放/seek/音量/轨道/全屏/关闭均可纯键盘；Tab 可到控制栏 |
| 焦点 | 焦点在控制栏时暂停自动隐藏；焦点环不被 CSS 移除 |
| 状态表达 | 可见文本 + 图标 + `Gtk.Accessible.announce()`（GTK 支持时） |
| 颜色 | 不硬编码颜色；不只用颜色表达当前项；高对比度可用 |
| 缩放 | 100/125/200% 文本缩放不破版；按钮不因中文变长被裁切 |
| 动画 | 尊重 `gtk-enable-animations`；减少动态效果不影响功能 |
| 屏幕阅读器 | 发布前用 Orca 做基本朗读检查（主要按钮、状态、错误） |

---

## 9. 国际化与文案

- 源字符串英文；所有用户可见文本 `_()`；复数 `ngettext()`；不拼接句子。
- 省略号使用 U+2026 `…`；错误文案写“发生了什么 + 怎么办”。
- 文件过滤器、快捷键描述、菜单、错误、About 都要可翻译。
- 日期/时间/数字用 GLib 本地化 API；RTL 方向不写死。
- 详细流程与 `zh_CN` 术语表见 [I18N.md](I18N.md)。

---

## 10. 响应式与窗口状态

- 断点：按**有效宽度**判定（`内容宽度 / 文本缩放`）：≥ 1000 显示侧栏；720–999 侧栏覆盖、控制栏收纳次要按钮；< 720 控制栏两行/收纳、播放列表覆盖。不能只用窗口像素，否则 200% 缩放会把单行控制栏挤坏。
- 窗口默认 960×600；最小 320×240（100%）；恢复时按工作区裁剪，避免跑出屏幕。
- 控制栏收纳、播放列表覆盖/侧栏切换、对话框最大尺寸与滚动、状态页、无障碍与缩放的完整规则、现状差距和实现清单见 [UI_RESPONSIVE.md](UI_RESPONSIVE.md)。
- 持久化：`window-width`、`window-height`、`window-maximized`、`playlist-visible`、`volume`、`mute`、`resume-playback`。
- 不持久化全屏尺寸；播放位置存 `~/.local/share/medial/positions`（KeyFile，按 URI 哈希），不塞 GSettings。
- 尺寸变化 500 ms 防抖后保存。

---

## 11. 主题与 CSS

- 优先使用标准 class：`title-1/2/3/4`、`dim-label`、`caption`、`flat`、`suggested-action`、`toolbar`、`numeric`。
- 自定义 class 仅用于布局/语义（`medial-video-area`、`medial-controls`、`medial-playlist`），不覆盖主题颜色。
- 视频区纯黑可由主题/应用 CSS 提供，但要允许高对比度主题覆盖；不要用纯黑自定义背景遮挡焦点/文本。
- 不在视频上叠加阴影/模糊/大圆角卡片；减少合成开销。
- 全屏可选 `Gtk.GraphicsOffload`（GTK ≥ 4.14），失败时自动退回普通渲染。

---

## 12. 实现映射（v0.1）

| 设计元素 | 当前代码 | 状态 |
| --- | --- | --- |
| 主窗口/HeaderBar | `src/ui/main-window.vala` | 已实现 |
| 空状态/视频画面 | `src/ui/player-view.vala` | 已实现（`Gtk.Stack` + `Gtk.Picture` + 状态页） |
| 控制栏 | `src/ui/controls.vala` | 已实现（真实播放、Compact 两行与收纳） |
| 播放列表 | `src/ui/playlist-panel.vala`、`main-window.vala` | 已实现（`ListView` + `GListModel`，侧栏/覆盖层） |
| 设置窗口 | `src/ui/settings-window.vala` | 已实现 |
| 媒体信息窗口 | `src/ui/media-info-window.vala` | 已实现 |
| 快捷键窗口 | `src/ui/shortcuts-window.vala`（含 Mouse 页） | 已实现 |
| OSD/自动隐藏 | `src/ui/main-window.vala` | 已实现 |
| 拖放 | `src/ui/main-window.vala`（媒体 + 字幕） | 已实现 |
| 真实视频 | `src/backend/gst/` + `Gtk.Picture` | 已实现（GstPlay/playbin3 + `gtk4paintablesink`） |

> 响应式布局的改造前证据、实现规则与剩余验收项见 [UI_RESPONSIVE.md](UI_RESPONSIVE.md)。

---

## English summary

MediaL uses pure GTK4 (`HeaderBar`, `Overlay`, `Picture`, `Revealer`, `ListView`, `Popover`, `ShortcutsWindow`) and defers libadwaita. The main window is video-first: a black `Gtk.Picture` with overlaid controls, an optional right-side playlist revealer and a native header bar. Seven playback states (idle, opening, playing, paused, buffering, ended, error) have defined visuals and available actions. Controls auto-hide after 2.5 seconds but stay visible when focused, paused, buffering or in error; fullscreen hides the header bar. The shortcut table covers playback, seek, volume, tracks, subtitles, playlist, fullscreen, open and quit. Mouse input mirrors every keyboard action: click to play/pause, double-click fullscreen, right-click context menu, middle-click mute, wheel seek (Shift fine, Ctrl volume), drag-and-drop media or subtitles, and playlist single-click select / double-click play. The seek slider previews during drag, emits exactly one seek on release, suppresses stale backend positions that would snap the thumb back, and keeps frame pacing smooth (see UI_INTERACTION.md for before/after measurements). Accessibility requires labels, keyboard reachability, visible focus, non-color-only state, high-contrast support and Orca checks. English source strings plus a complete `zh_CN` catalog, explicit translation coverage and layout checks at 100/125/200% are mandatory.

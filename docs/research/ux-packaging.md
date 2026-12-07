# MediaL：MVP 界面、国际化、打包与测试策略

> 状态：规划/调研完成，供实现、验收与打包使用
> 日期：2026-12-06
> 范围：GTK4 界面与交互、gettext 国际化、系统安装、测试策略、MVP 边界
> 关联：`players.md`（后端、播放器架构、许可证）、`gstreamer.md`（管线、硬解、渲染、性能）
> 说明：不重复上述两文的解码/管线细节；命令仅为文档，未安装软件、未修改代码。
> 时效性：本文为 2026-12-06 规划/调研稿；当前实现与安装状态见根 README、[BUILD.md](../BUILD.md) 与 [TESTING.md](../TESTING.md)。

---

## 0. 结论摘要

| 决策 | 结论 | 理由 |
| --- | --- | --- |
| UI 工具包 | **MVP 纯 GTK4**，不引入 libadwaita | 符合“标准 GTK4 样式”，依赖少 |
| 主窗口 | `ApplicationWindow` + `HeaderBar` + `Overlay` + `Picture` + `Revealer` + `ListView` | 标准控件足够覆盖播放器 MVP |
| 国际化 | gettext 域 `medial` + Meson `i18n`；英文源串，交付 `zh_CN` | 与 GNOME 生态一致 |
| 安装 | Meson 装到 `/usr/local`，App ID `io.github.medial.MediaL` | 开发自测不污染包管理器 |
| 测试 | 单元 + `fakesink` 无头 + 真实素材冒烟 + Wayland/niri 手工 | 硬解/渲染依赖运行环境 |
| MVP 门槛 | 本地播放、列表、轨道/字幕、快捷键、zh_CN/en、可诊断错误、可卸载 | 先保证能装、能播、能回退、能诊断 |

---

## 1. 推荐的 MVP 界面与交互

### 1.1 设计原则

1. **视频优先**：画面占主要面积；HeaderBar、控制栏、列表均可隐藏。
2. **标准控件**：只用 GTK4 自带控件与 CSS class，不自绘、不复制其他播放器实现。
3. **状态唯一且可恢复**：UI 只读 `PlayerState`；缺插件/解码失败都有可操作提示，不崩溃、不静默退出。
4. **键盘完整、不写死中文**：所有鼠标操作有快捷键；布局按中英文较长者留余量，字符串全部可翻译。

### 1.2 纯 GTK4 与 libadwaita

| 维度 | 纯 GTK4（推荐） | libadwaita（后续可选） |
| --- | --- | --- |
| 依赖/外观 | 仅 GTK4；跟随系统主题，符合“标准 GTK4” | 额外依赖；GNOME HIG，非 GNOME 桌面可能突兀 |
| 现成组件 | HeaderBar、Overlay、Revealer、Popover、ListView | `AdwToolbarView`、`AdwOverlaySplitView`、`AdwStatusPage`、`AdwToastOverlay` |
| 自适应/代码量 | 自己处理断点；空状态/Toast 手写 | 内建 breakpoint；这些几乎开箱即用 |

**建议**：MVP 纯 GTK4，并在 `DECISIONS.md` 记录；不要同时链接两套 UI。空状态/Toast 用 `Revealer`，设置页用普通 `Window` + `Stack`（`Gtk.PreferencesWindow` 已不推荐）。若 0.2 需要 GNOME 自适应/移动端，再整体评估 libadwaita。

### 1.3 主窗口布局

```text
Gtk.ApplicationWindow
└─ Box(vertical): HeaderBar + Box(horizontal)
   ├─ Overlay: Picture + Revealer(top OSD) + Revealer(center 状态) + Revealer(bottom 控制栏)
   └─ Revealer: 列表/最近文件（300–360 px）
```

- **HeaderBar/视频区**：HeaderBar 左“打开”、中文件名（省略 + tooltip）、右列表开关/主菜单，全屏隐藏；`Picture` 承载 `GdkPaintable`，纯黑背景，不加阴影/圆角/半透明卡片。
- **控制栏**：播放/暂停、上一项/下一项、进度与时间、音量、字幕、音轨、倍速、列表、全屏；窗口 < 720 px 时把字幕/音轨/倍速收进“更多”。
- **列表/设置**：列表默认隐藏，窄窗口覆盖在视频右侧；设置用独立窗口（`Stack` + `ListBox`），只放硬解、续播、字幕字体/大小、快捷键入口。

### 1.4 播放状态

| 状态 | 触发 | 视频区/控制栏 | 覆盖层 | 可用操作 |
| --- | --- | --- | --- | --- |
| `IDLE` | 启动、停止、关闭 | 黑底；隐藏/禁用 | 图标 + “打开文件” + 拖放提示 + 最近文件 | 打开、拖放 |
| `OPENING` | `set_uri()` 到 preroll | 黑底/首帧；禁用 seek | spinner + “正在打开…” | 取消、打开其他 |
| `PLAYING` | 开始播放 | 画面；2.5 s 后隐藏 | 短暂 OSD | 全部 |
| `PAUSED` | 用户暂停 | 最后一帧；保持可见 | 中央播放图标短暂显示 | 全部 |
| `BUFFERING` | 网络/大文件 | 最后一帧；保持可见 | spinner + 百分比 | 暂停、停止、受限 seek |
| `ENDED` | EOS | 最后一帧；保持可见 | “播放完毕” + 重播/下一项 | 重播、下一项 |
| `ERROR` | 解码/文件/缺插件 | 黑底或最后一帧；禁用 | 错误标题 + 详情折叠 + 重试/软件解码/打开其他/复制诊断 | 恢复操作 |

`ERROR` 不销毁窗口；保留列表与设置。缓冲时不禁用暂停；EOS 有下一项时以“下一项”为主按钮。

### 1.5 控制栏与进度条

- **进度/时间**：`Gtk.Scale` + `Adjustment`；拖动只更新预览时间，释放时再 `seek`，避免连续 seek 卡顿；时间用等宽数字（CSS `font-feature-settings: "tnum"`），未知显示 `--:--`，超过 1 小时用 `H:MM:SS`。
- **音量/轨道/倍速**：音量用 `MenuButton` + `Popover` + `Scale`，旁设静音按钮并记住原音量；轨道用单选 `Gio.Menu`，字幕含“关闭”，`media_info_updated` 后重建；倍速 0.5×–2.0× 至少 5 档，按钮显示当前值。GstPlay 变速可能有短暂音频停顿，UI 不承诺“无感”。
- **按钮状态**：无列表禁用上一项/下一项；未知时长禁用 seek；错误时禁用播放控制。

### 1.6 播放列表 / 最近文件

- **模型/行**：`Gio.ListStore` 存 `MediaItem`（GObject）或自定义 `GListModel`，`ListView` + `SignalListItemFactory` 绑定；行显示标题（去扩展名）、时长、当前播放图标，tooltip 全路径，当前行加左侧强调条/图标而非只靠颜色。
- **交互**：单击选中，双击/Enter 播放；右键/Menu 键打开菜单；`Delete` 移除；排序用“上移/下移”与 `Alt+Up/Down`（`ListView` 无内建拖拽重排，行内 DnD 放 0.2）。
- **空状态**：图标 + “播放列表为空” + “打开”；最近文件最多 10 条（GSettings/`Gtk.RecentManager`）。这里的 library panel 仅指列表/最近文件，**不是**媒体库索引，不扫目录、不读标签、不做封面墙。

### 1.7 上下文菜单

用 `Gio.Menu` + `Gtk.PopoverMenu` + `Gio.SimpleAction`（`win.*`/`app.*`），支持右键与键盘 Menu 键。

- 视频区：播放/暂停、上一项/下一项、音轨、字幕、倍速、截图、媒体信息、全屏。
- 列表行：播放、移除、上移、下移、在文件管理器中显示、复制路径。
- 空视频区：打开、最近文件、显示列表、快捷键、关于；未实现项隐藏，不放“递归播放文件夹”。

### 1.8 OSD、全屏与自动隐藏

- **OSD/自动隐藏**：顶部 `Revealer` + 图标/文本显示音量、seek 目标、倍速、轨道切换，操作后 1.5–2 s 淡出，位置更新不触发；播放中指针静止 2.5 s 后隐藏控制栏，鼠标进入、焦点在控制栏、Popover 打开、暂停/缓冲/错误时保持可见。
- **全屏**：`F11`/双击进入，`Esc` 退出；隐藏 HeaderBar；退出恢复原尺寸/最大化；控件隐藏时可隐藏光标，合成器不支持则保持可见。
- **动画/字幕**：尊重 `gtk-enable-animations=false`；OSD 与控制栏不长期遮挡底部字幕安全区。

### 1.9 键盘快捷键

| 按键 | 动作 | 按键 | 动作 |
| --- | --- | --- | --- |
| `Space`/`K` | 播放/暂停 | `F`/`F11` | 全屏（`Esc` 退出） |
| `Left`/`Right`（`Shift` 细调） | ±5 s / ±1 s | `O`/`Ctrl+O` | 打开文件 |
| `Up`/`Down`、`M` | 音量 ±5% / 静音 | `L`、`PageUp/Down` | 列表开关 / 上一项、下一项 |
| `Home`/`End` | 开头/结尾 | `S`、`V` | 截图 / 字幕开关 |
| `A` | 音轨菜单 | `Ctrl+I`/`Ctrl+,` | 媒体信息 / 设置 |
| `F1` | 快捷键窗口 | `Delete`/`Ctrl+Q` | 移除选中 / 退出 |

用 `Gtk.ShortcutController` + `Gio.SimpleAction`，不在各控件散落 `key-press-event`；描述同时供 `ShortcutsWindow` 与翻译。

### 1.10 拖放与无障碍

- **DnD**：整个窗口一个 `Gtk.DropTarget`（`Gdk.FileList`，`COPY`）；拖入加 CSS class + “松开以播放”；多文件时空闲播第一个、其余入列，播放中全部追加并 OSD “已添加 N 项”；文件夹、非 `file://`、非媒体扩展名拒绝并提示。MVP 不做拖出或行间排序。
- **无障碍**：图标按钮设 `tooltip-text` + `accessible-label`；打开/播放/seek/音量/轨道/全屏/关闭均可纯键盘；`Tab` 能到控制栏；焦点在控制栏时暂停自动隐藏；状态用可见文本 + 焦点变化表达，GTK 支持时用 `Gtk.Accessible.announce()`；不硬编码控件颜色，高对比度/文本缩放可用；发布前用 Orca 做基本朗读检查。

### 1.11 窗口状态持久化

- **已有键**：`window-width`/`window-height`（普通尺寸，恢复时按工作区裁剪）、`last-folder`、`hardware-decoding`（`true`=自动，`false`=强制软件）、`ui-language`（MVP 跟随系统，保留则标注“重启生效”）。
- **新增键**：`window-maximized`、`playlist-visible`、`volume`（0.0–1.0）、`mute`、`resume-playback`。
- 关闭时保存，尺寸变化 500 ms 防抖；恢复先 `set_default_size` 再按需 `maximize()`，不保存全屏尺寸。播放位置不塞 GSettings，启用续播时存 `~/.local/share/medial/positions`（KeyFile/后续 SQLite），按 URI 哈希并定期清理；测试用 `GSETTINGS_BACKEND=memory`。

---

## 2. 国际化（gettext + Meson）

### 2.1 当前状态与差距

| 项目 | 现状 | 需要 |
| --- | --- | --- |
| 源码 | `src/main.vala` 有硬编码中文副标题，未初始化 gettext | 全部 `_()`，启动初始化 `Intl` |
| 翻译/`LINGUAS` | `.pot`/`.po` 存在但只有头部；`en`、`zh_CN` | 生成真实条目并完成 `zh_CN`；建议只装 `zh_CN` |
| `POTFILES.in` | 列出 main/desktop/metainfo/gschema | 新增源文件同步；**不支持 glob** |
| desktop/metainfo/GSettings | 手写 `[zh_CN]`/`xml:lang`；schema 有 `gettext-domain` | 改用 `i18n.merge_file`；验证 ITS 提取 |

### 2.2 Meson 工作流

```meson
i18n = import('i18n')
gettext_package = 'medial'
subdir('po')                      # po: i18n.gettext(gettext_package, preset: 'glib')
```

```sh
meson compile -C build medial-pot          # 重新生成 .pot
meson compile -C build medial-update-po    # 合并到各 .po
msgfmt --check --check-format -o /dev/null po/zh_CN.po
```

- `preset: 'glib'` 带入 UTF-8 与 GNOME 常用关键字/注释规则，额外关键字用 `args:`；`.mo` 装到 `${prefix}/share/locale/<lang>/LC_MESSAGES/medial.mo`。
- desktop 用 `i18n.merge_file(type: 'desktop', po_dir: '../po')`，metainfo 用 `type: 'xml'`；版本号先用 `configure_file` 生成 `.in` 再 merge。发布前冻结字符串，功能提交与翻译更新分开。

### 2.3 字符串约定与提取

| 场景 | 推荐 | 避免 |
| --- | --- | --- |
| 普通/带变量 | `_("Open File")`；`_("Could not open “%s”").printf (name)` | 裸串；`_("...") + name` |
| 复数 | `ngettext ("%d item", "%d items", n).printf (n)` | 用 `if` 拼单复数 |
| 菜单省略号 | `_("Open…")`（U+2026） | `"Open..."` |
| 错误信息 | “发生了什么 + 怎么办” | 只显示 GStreamer 原始错误 |
| 歧义词 | 改写句子；必要时用上下文 API | “Play” 既当动词又当名词 |

- 字符串前一行写 `// TRANSLATORS: ...`，确认 `xgettext` 带进 POT；整句翻译，动态内容用占位符并转义。
- 文件过滤器、快捷键描述、菜单、错误对话框、About 都要可翻译；日期/时间/数字用 GLib 本地化 API；RTL 下 seek 方向反转（MVP 只交付 zh_CN/en，但代码不假设 LTR）。
- `POTFILES.in` 每行一个路径，不能 `src/**/*.vala`；CI 检查“含 `_()` 的源文件是否都在 POTFILES”。GSettings/AppStream 的 summary/description 需 ITS；生成后检查 POT，缺失时在 `i18n.gettext(..., args: [...])` 显式加 `--its`。Vala 提取依赖 gettext 版本，以“POT 中有字符串”为准，不只看退出码。

### 2.4 Vala 启动初始化

```vala
int main (string[] args) {
    Intl.setlocale (LocaleCategory.ALL, "");
    Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Config.LOCALEDIR);
    Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (Config.GETTEXT_PACKAGE);
    Gst.init (ref args);
    return new Gtk.Application (Config.APP_ID, 0).run (args);
}
```

- `Config.GETTEXT_PACKAGE`/`Config.LOCALEDIR` 由 Meson 生成 `config.vapi`（或等价绑定）；不要硬编码 `/usr/share/locale`，否则 `/usr/local` 安装找不到翻译。
- 创建窗口前初始化 gettext；`Gst.init()` 与 GTK 先后按 `gstreamer.md`。`ui-language` 运行时切换需重启并在初始化前设 `LANGUAGE`；MVP 跟随系统，设置项标注“重启后生效”。

### 2.5 本地化测试

```sh
msgfmt --check --check-format -o /dev/null po/zh_CN.po
msgattrib --untranslated po/zh_CN.po; msgattrib --only-fuzzy po/zh_CN.po
LANG=zh_CN.UTF-8 LANGUAGE=zh_CN ./build/src/medial
LANG=en_US.UTF-8 LANGUAGE=en ./build/src/medial
LC_ALL=C ./build/src/medial          # 英文回退，不应崩溃
```

- 缺 `zh_CN.UTF-8` 时用 `localedef` 或 `LOCPATH`；这是测试机准备，不写进安装步骤。
- 检查 HeaderBar、菜单、空状态、错误、设置、快捷键窗口、About、文件过滤器、OSD；100%/125%/200% 缩放截图对比中文截断与按钮挤压。
- 验收：主流程无未翻译串；`msgfmt --check` 通过；两种 locale 无乱码/布局破裂。

### 2.6 desktop / metainfo / schema 字段

| 文件 | 字段 | 方式 |
| --- | --- | --- |
| `.desktop` | `Name`、`GenericName`、`Comment`、`Keywords` | `i18n.merge_file(type: 'desktop')` 或手写 `[zh_CN]` |
| `.metainfo.xml` | `name`、`summary`、`description`、截图 caption、release notes | `xml:lang` + `msgfmt --xml` |
| `.gschema.xml` | `summary`、`description` | `gettext-domain` + ITS |
| SVG 图标 | 无 | 不放文字 |

AppStream `<name>` 通常与品牌一致可不翻译；`<summary>` 必须翻译；关键词整串翻译，不逐词拼接。

---

## 3. 打包与系统安装

### 3.1 现有资产与一致性

- App ID `io.github.medial.MediaL` 与 desktop 文件名、图标名、GSettings schema、GApplication ID 一致；desktop 已有 `Exec=medial %U`、`StartupWMClass=@APP_ID@`、中英文 Name/Comment/Keywords。
- metainfo 已有 id/launchable/许可证/OARS，**缺截图**；图标为 128×128 scalable SVG；schema 路径 `/io/github/medial/MediaL/`；根 `meson.build` **缺** `gnome.post_install`。
- App ID 发布后不要改：它同时是 D-Bus 名、desktop/图标/schema/Flatpak ID 与配置路径的一部分；当前含大写合法，上 Flathub 前确认仓库归属与 ID 规范。

### 3.2 安装布局（`--prefix=/usr/local`）

- `/usr/local/bin/medial`（`src/meson.build`）。
- `/usr/local/share/applications/io.github.medial.MediaL.desktop`、`share/metainfo/io.github.medial.MediaL.metainfo.xml`、`share/icons/hicolor/scalable/apps/io.github.medial.MediaL.svg`、`share/glib-2.0/schemas/io.github.medial.MediaL.gschema.xml`（`data/meson.build`）。
- `/usr/local/share/locale/<lang>/LC_MESSAGES/medial.mo`（`po/meson.build`）。

### 3.3 Meson 安装与 post-install

```meson
gnome.post_install(glib_compile_schemas: true,
  update_desktop_database: true, gtk_update_icon_cache: true)
```

```sh
meson setup build --prefix=/usr/local --buildtype=release && meson compile -C build
sudo meson install -C build
DESTDIR=/tmp/medial-stage meson install -C build   # 先暂存检查
find /tmp/medial-stage -type f | sort
sudo ninja -C build uninstall
```

- `gnome.post_install` 安装时调用 `glib-compile-schemas`、`update-desktop-database`、图标缓存；没有它就必须手工执行 3.4 节。
- `meson install` 写 `build/meson-logs/install-log.txt`；`uninstall` 不可用时按日志逐项删，不删共享目录。开发自测可先 `--prefix=$HOME/.local`，确保 `~/.local/bin` 在 `PATH`、`~/.local/share` 在 `XDG_DATA_DIRS`。

### 3.4 安装后检查

```sh
desktop-file-validate /usr/local/share/applications/io.github.medial.MediaL.desktop
appstreamcli validate --no-net /usr/local/share/metainfo/io.github.medial.MediaL.metainfo.xml
glib-compile-schemas --strict --dry-run /usr/local/share/glib-2.0/schemas
sudo update-desktop-database /usr/local/share/applications
sudo glib-compile-schemas /usr/local/share/glib-2.0/schemas
sudo gtk4-update-icon-cache -f -t /usr/local/share/icons/hicolor
gsettings list-recursively io.github.medial.MediaL
gio launch /usr/local/share/applications/io.github.medial.MediaL.desktop
command -v medial && medial --version
```

- 从桌面菜单、终端、文件管理器“打开方式”各启动一次；检查图标、标题/VM class、GSettings 读写。
- 若 `/usr/local/share` 不在 `XDG_DATA_DIRS`，desktop/schema 可能找不到；这是环境问题，不改应用代码。

### 3.5 依赖（CachyOS / Arch）

| 阶段 | 包 | 用途 |
| --- | --- | --- |
| 构建 | `base-devel`、`meson`、`ninja`、`vala`、`pkgconf`、`gettext` | 编译与翻译工具 |
| 构建/运行 | `gtk4`、`glib2`、`gstreamer`、`gst-plugins-base`、`gst-plugins-bad-libs` | UI、`.pc`/头文件（含 `gstreamer-play-1.0`） |
| 校验 | `desktop-file-utils`、`appstream` | `desktop-file-validate`、`appstreamcli` |
| 运行 | `gst-plugins-good` | 基础播放、Matroska/VP9/音频 |
| 运行 | `gst-plugins-bad` + `-libs` | `subtitleoverlay`、`assrender`、nvcodec、v4l2、GstPlay |
| 运行 | `gst-libav` | `avdec_*` 软件回退 |
| 运行 | `gst-plugin-va` + `intel-media-driver`（Intel）/`mesa`（AMD） | VA-API 硬解 |
| 运行 | **`gst-plugin-gtk4`** | **`gtk4paintablesink`，嵌入必需** |
| 运行 | `pipewire`、`pipewire-pulse`、`wireplumber` | 音频输出 |
| 可选 | `gst-plugins-ugly` | 额外专利格式；注意分发许可 |

- Arch 无独立 `gstreamer-play` 包；`gstreamer-play-1.0.pc` 由 `gst-plugins-bad-libs` 提供，用 `pkg-config --modversion gstreamer-play-1.0` 验证。
- 所有 GStreamer 模块保持同一 1.28.x 版本；`gst-plugin-gtk4` 是运行时插件，不是编译期硬依赖，但打包 `depends` 必须包含。
- NVIDIA 需专有驱动 + `nvcodec`（随 bad）；ARM/V4L2 同理，无需额外 GStreamer 包。

### 3.6 卸载与清理

```sh
sudo ninja -C build uninstall
sudo glib-compile-schemas /usr/local/share/glib-2.0/schemas
sudo update-desktop-database /usr/local/share/applications
sudo gtk4-update-icon-cache -f -t /usr/local/share/icons/hicolor
dconf reset -f /io/github/medial/MediaL/; rm -rf ~/.config/medial ~/.local/share/medial
```

- 只删 `install-log.txt` 中属于 MediaL 的文件；不要 `rm -rf /usr/local/share/icons/hicolor`。
- 卸载后检查 `pgrep -a medial`、`gsettings list-schemas | grep medial`、`command -v medial`；若曾 sudo 安装，修正 `build/` 属主，不日常 `sudo meson compile`。

---

## 4. 测试策略

### 4.1 层次

| 层次 | 内容 | 环境 | 门槛 |
| --- | --- | --- | --- |
| 构建/单元 | 干净目录 setup + compile；列表、时间、URI、设置 | 本机/CI | 无 error，`meson test` 全绿 |
| 无头集成 | GstPlay/playbin3 + `fakesink`、解码回退 | 无显示 | 断言解码器/退出码 |
| 真实播放 | 样例矩阵、seek/轨道/字幕/倍速 | Wayland | 手工/半自动冒烟 |
| UI | niri/Wayland、全屏、快捷键、DnD、无障碍 | 本机 | 检查表全过 |
| 打包 | DESTDIR 安装、desktop/schema/图标、卸载 | 暂存/虚拟机 | 可启动可卸载 |

### 4.2 构建与单元

```sh
rm -rf build && meson setup build --prefix=/usr/local
meson compile -C build
meson test -C build --print-errorlogs
```

用 `GLib.Test`，测试进程设 `GSETTINGS_BACKEND=memory`。覆盖 `PlaylistModel` 增删/重排/当前项、`format_time()` 边界（0、59 s、1 h、未知）、URI/文件名、设置默认值/范围、错误到文案映射。纯函数与模型不依赖 GTK；UI 通过接口注入假播放器，后端用工厂注入 `fakesink` 与“缺失 sink”场景。

### 4.3 无头 GStreamer

```sh
GST_DEBUG=decodebin3:5 gst-launch-1.0 -q filesrc location=sample.mp4 ! decodebin3 ! fakesink sync=false 2>&1 | grep 'created decoder'
GST_PLUGIN_FEATURE_RANK=vah264dec:0 gst-launch-1.0 -q filesrc location=sample.mp4 ! decodebin3 ! fakesink sync=false
LIBVA_DRIVER_NAME=bogus gst-launch-1.0 -q filesrc location=sample.mp4 ! decodebin3 ! fakesink sync=false
```

| 用例 | 断言 |
| --- | --- |
| 默认 H.264 1080p | Intel/AMD 选 `vah264dec`；无硬解环境选 `avdec_h264`，不失败 |
| `vah264dec` 降权 | 选 `avdec_h264`，退出码 0 |
| 无效 `LIBVA_DRIVER_NAME` | 自动回退软件，退出码 0 |
| H.264 High 10 | 不用 VA，落到 `avdec_h264` |
| HEVC 10-bit/VP9/AV1 | 解码到 `fakesink`，记录实际元素 |
| 缺失 `gtk4paintablesink` | 注入工厂测错误路径，不崩溃、不另开窗口 |
| EOS | 收到 EOS，播放列表推进正确 |

无头只验证解码/管线/回退，不验证画面；CI 不用 `autovideosink`，避免 XWayland 另开窗口。素材生成见 `gstreamer.md` 第 14 节；大文件不进仓库，用脚本生成或外部存放。

### 4.4 真实播放冒烟

| 类别 | 样例 | 检查点 |
| --- | --- | --- |
| H.264 8-bit | MP4 1080p | 打开、播放、seek、暂停/继续、全屏 |
| H.264 High 10 | MP4 | 自动软件回退，信息页显示 `avdec_h264` |
| HEVC 10-bit | MKV 1080p/4K | 硬解优先；4K 不严重掉帧 |
| VP9/AV1 | WebM/MP4 1080p | 解码、seek、音画同步；记录硬/软解码器 |
| 音频 | MP3/AAC/FLAC/Opus | 纯音频窗口、标题、音量、下一项 |
| 多音轨 | MKV 双音轨 | 切换后声音变化，菜单状态正确 |
| 内嵌/外挂字幕 | MKV/SRT/ASS | 显示/关闭/切换；ASS 记录已知限制 |
| 异常 | 损坏/空/无权限文件 | 错误页可操作，不崩溃 |

每个样例：打开 → 播放 10 s → seek 中间 → 暂停/继续 → 切字幕/音轨 → 倍速 → 全屏 → 退出；记录解码器、DMABuf、CPU/RSS。

### 4.5 硬件 vs 软件解码

- 信息页遍历 `GstPlay` 管线中的 `GstVideoDecoder` 子类，显示实际元素并标注“硬件/软件”。
- `GST_DEBUG=gtk4*:5` 出现 `DmabufTextureBuilder` 说明 Wayland 零拷贝；X11 接受 GL/拷贝路径。
- 对比同一 1080p H.264 硬/软解 user+sys CPU；硬解应明显更低（参考 `gstreamer.md` 实时约 40% 节省）。
- 设 `hardware-decoding=false`，确认不用 `vah264dec`/`nvh264dec`，UI 不误报硬解；无效驱动/降权模拟运行中失败：只回退一次、保留位置、OSD 提示。
- 无 NVIDIA/AMD/V4L2 的机器不阻塞 MVP，但发布说明写明未验证平台。

### 4.6 UI 冒烟（Wayland / niri）

| 检查项 | 通过标准 |
| --- | --- |
| 启动/空闲 | 3 s 内出窗口；无警告刷屏；空状态、打开、拖放、最近文件可见 |
| 播放/特殊状态 | 控件 2.5 s 自动隐藏且可唤回；暂停/缓冲/EOS/错误符合 1.4 节 |
| 全屏/键盘/DnD | F11/双击进入、Esc 退出并恢复尺寸；1.9 节逐项验证；单/多文件、文件夹、非媒体行为正确 |
| 列表 | 添加、移除、上移/下移、双击播放、当前项高亮 |
| 缩放/多屏 | 1.0/1.5/2.0 不破版；窗口不跑到屏外 |
| 主题/无障碍 | 浅/深/高对比度可读；Orca 读出主要按钮与状态 |

niri/Wayland 为主验收环境；CI 不要求真实合成器。自动 UI 测试可在 `weston --backend=headless` 或嵌套合成器跑冒烟，但 DMABuf/全屏仍以 niri 手工为准。每次 UI 改动至少跑“空闲→播放→暂停→全屏→退出”。

### 4.7 i18n、内存与 CPU

- i18n：`msgfmt --check`、`msgattrib --untranslated`、POT 含 desktop/metainfo/schema 条目；两种 locale 启动检查主流程；`appstreamcli validate --no-net` 通过。
- 稳定性：空闲 60 s RSS < 100 MB；1080p 播放 5 min RSS 增长 < 20 MB；20 次打开/关闭无崩溃、无残留进程、RSS 回落基线 20% 内；20 次切文件无 Gst 对象泄漏（debug 构建 `GST_TRACERS=leaks`）。
- CPU：硬解低于同机软解的 50%（参考约 40% 节省）；4K HEVC 记录丢帧，不要求所有机器。
- 记录环境/分辨率/解码器，用 `ps -o pid,rss,%cpu,cmd -C medial` 或 `/usr/bin/time -v`；退出顺序：停止 → 释放 sink → 释放 player → 销毁窗口；不在主循环同步等待。

### 4.8 MVP 验收标准

1. 干净目录 `meson setup build && meson compile -C build && meson test -C build` 通过；启动 3 s 内出窗口，中英文界面可用。
2. 本地 H.264/HEVC/VP9/AV1 与音频可播放；播放/暂停/停止/seek/音量/静音/倍速/全屏/列表可用。
3. 内嵌/外挂字幕、音轨切换可用；字幕开关有 OSD。
4. 支持环境默认硬解；强制软件可播；硬解失败自动回退一次且不崩溃。
5. 缺 `gtk4paintablesink`/解码插件时给可操作错误，不静默退出、不另开窗口。
6. `LANG=zh_CN` 主流程无未翻译串；`msgfmt --check` 通过。
7. desktop/metainfo/schema/图标安装后生效；DESTDIR 安装与 `ninja uninstall` 成功，卸载后无残留。
8. 20 次打开/关闭、20 次切文件无崩溃/泄漏；RSS/CPU 在门槛内；SPDX 为 GPL-3.0-or-later，无复制上游代码。

### 4.9 系统安装前的硬门槛

- [ ] 依赖表在 CachyOS 干净环境验证；`gst-inspect-1.0 gtk4paintablesink` 成功；`pkg-config` 版本满足要求。
- [ ] `meson test` 全绿；无 blocker/critical 缺陷。
- [ ] DESTDIR 暂存树文件列表正确；安装/卸载各跑一次；desktop/metainfo/schema/图标/翻译被系统识别。
- [ ] 至少一台 Intel VA-API + Wayland 真机通过播放/硬解/全屏/字幕冒烟。
- [ ] README/BUILD 与依赖表同步；已知限制（NVIDIA/AMD/V4L2 未验证、ASS/PGS、HDR）写明。
- [ ] 回滚方案：保留旧二进制或可重装包；卸载不自动删用户数据。

---

## 5. MVP 边界、风险与待决策

### 5.1 功能边界

| 优先级 | 功能 | 验收要点 |
| --- | --- | --- |
| Must | 打开本地文件：对话框、命令行、拖放、最近文件 | 单/多文件，错误文件有提示 |
| Must | 播放/暂停/停止、seek、音量/静音、全屏 | 快捷键与鼠标都可用 |
| Must | 播放列表：添加、移除、重排、上一项/下一项 | `GListModel` + `ListView` |
| Must | 音轨/字幕轨切换、外挂字幕、字幕开关、倍速 0.5×–2.0× | 菜单状态与实际一致，至少 5 档 |
| Must | 错误处理：缺插件、解码失败、文件损坏 | 可重试/软件解码/复制诊断 |
| Must | zh_CN + en、GSettings、desktop/metainfo/图标 | 安装后可用 |
| Should | 续播、截图、媒体信息、OSD、快捷键窗口 | 可关闭/可发现 |
| Could | MPRIS2、章节、A-B 循环、逐帧、随机/重复、M3U | 0.2+ |
| Won't | 媒体库索引、标签编辑、DLNA/投屏、DVD/BD 菜单、滤镜/EQ、插件系统、转码、DRM、捆绑编解码器、libmpv 后端 | 明确不做 |

### 5.2 主要风险

| ID | 风险 | 影响 | 缓解 |
| --- | --- | --- | --- |
| U1 | 纯 GTK4 缺 Toast/StatusPage/自适应 | 代码量增加、界面不统一 | 3–4 个复用小组件；统一 CSS class；MVP 不做复杂自适应 |
| U2 | 自动隐藏影响键盘/无障碍 | 用户迷失 | 焦点在控制栏时禁止隐藏；全操作有快捷键；Orca 检查 |
| U3 | 列表重排/DnD 复杂 | 工期膨胀 | MVP 用菜单上移/下移；行内 DnD 延后 |
| U4/U5 | 漏翻/硬编码；GSettings 键随意迁移 | 英文界面破损、设置丢失 | 字符串冻结、POTFILES/`msgfmt` 检查；键表评审与迁移测试 |
| P1 | `/usr/local` 缓存未刷新 | 菜单无图标、设置读不到 | `gnome.post_install` + 安装后检查 |
| P2 | `gst-plugin-gtk4` 未装 | 视频无法嵌入 | 运行时探测 + 包名提示 + 打包 depends |
| P3/P4 | 翻译不生效；卸载残留/误删共享目录 | 中文菜单英文、系统污染 | `i18n.merge_file` + `LANG=zh_CN` 实测；按 install log 删 |
| T1 | 硬解/驱动差异 | “本机能播、别人不能” | 自动+回退+解码器可见；记录环境 |
| T2/T4 | 大文件进仓库；范围蔓延 | 仓库膨胀、MVP 延期 | 脚本生成/外部素材；5.1 表作门禁 |
| T3 | CI 无 Wayland/GPU | UI 回归漏检 | 无头管线进 CI；UI 手工门槛；可选嵌套合成器 |

### 5.3 待决策问题

| 问题 | 建议 | 影响 |
| --- | --- | --- |
| 是否采用 libadwaita？ | MVP 不采用；0.2 再评估 | UI 代码与依赖 |
| 最低 GTK 版本？ | 从 `>=4.10` 提升到 **`>=4.14`**（DMABuf/GraphicsOffload），目标 4.16 | 旧发行版兼容 vs 零拷贝 |
| `en.po`/`ui-language`？ | 安装列表只留 `zh_CN`；语言跟随系统，标注“重启生效” | 体积/实现复杂度 |
| 是否持久化播放列表？ | MVP 只持久化最近文件；跨会话恢复放 0.2 | 用户预期 |
| 续播存储方式？ | KeyFile 按 URI 存 `~/.local/share/medial/positions` | 隐私/清理 |
| 网络 URL 是否进 MVP？ | 否；0.2 再做 HTTP/HLS 与缓冲 UI | 范围/测试面 |
| 安装前缀/MIME 默认？ | 开发 `/usr/local`，发行版 `/usr`；暂不抢默认打开 | 打包流程/测试面 |
| App ID 是否最终？ | 发布前确认 GitHub 归属，之后不再改 | 配置/桌面集成不可逆 |

---

## 6. English summary

This document defines MediaL's MVP user experience, localization, packaging and testing plan, complementing `players.md` and `gstreamer.md`.

- **UI:** use pure GTK4 (`HeaderBar`, `Overlay`, `Picture`, `Revealer`, `Popover`, `ListView` + `GListModel`) to honor the "standard GTK4 style" requirement; defer libadwaita. Define idle/opening/playing/paused/buffering/ended/error states, auto-hiding controls, a revealer-based playlist, complete shortcuts, windowed drag-and-drop, and persisted window/volume/playlist state via GSettings.
- **i18n:** gettext domain `medial` through Meson `i18n`; English source strings and a complete `zh_CN` catalog. Use `_()`/`ngettext()`, keep `POTFILES.in` explicit, merge desktop/metainfo translations with `i18n.merge_file`, and validate with `msgfmt --check` plus `LANG=zh_CN`/`LANG=en` runs.
- **Packaging:** keep App ID `io.github.medial.MediaL` consistent across desktop file, icon, schema, GApplication and metainfo. Install under `/usr/local` for development, add `gnome.post_install`, validate desktop/AppStream metadata, and declare Arch/CachyOS dependencies including `gtk4`, GStreamer 1.28 modules, `gstreamer-play` (from `gst-plugins-bad-libs`) and `gst-plugin-gtk4`. Document uninstall via the Meson install log.
- **Testing/scope:** unit tests, headless `fakesink` pipelines for decoder selection/fallback, a real-media smoke matrix (H.264/HEVC/VP9/AV1, audio, subtitles), hardware-vs-software verification, Wayland/niri UI checks, i18n checks, and RSS/CPU/leak sanity; installation is gated on a clean build, passing tests, validated metadata, a DESTDIR rehearsal and one real VA-API/Wayland run. Deliver local playback, playlist, tracks/subtitles, speed, fullscreen, diagnostics, zh_CN/en and desktop integration; exclude media-library indexing, streaming, DVD/Blu-ray menus, filters, plugins, transcoding, DRM bypass, bundled codecs and alternative backends.

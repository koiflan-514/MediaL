# MediaL 构建与打包

> 状态：v0.1 MVP（构建、i18n、`meson test`、DESTDIR 与 `/usr/local` 安装验证通过）
> 日期：2026-12-06（2026-12-07 更新安装状态）
> 实测环境：CachyOS / Linux 7.3.7 / GTK 4.24.2 / GStreamer 1.28.9 / Vala 0.56.19 / Meson 1.12.1 / Wayland + niri
> 关联：[TESTING.md](TESTING.md)、[research/gstreamer.md](research/gstreamer.md)、[research/ux-packaging.md](research/ux-packaging.md)

---

## 1. 构建依赖

| 依赖 | 最低版本 | 用途 | pkg-config |
| --- | --- | --- | --- |
| GTK4 | ≥ 4.14（建议 4.16+） | UI、`Gtk.Picture`、`Gtk.FileDialog`、DMABuf 路径 | `gtk4` |
| GLib/Gio | ≥ 2.76 | GObject、GListModel、GSettings、GApplication | `gio-2.0` |
| GStreamer | ≥ 1.26 | 播放/解码/渲染基础 | `gstreamer-1.0` |
| GStreamer Play | ≥ 1.26 | `GstPlay` 播放、轨道与错误事件 | `gstreamer-play-1.0` |
| Vala | 随发行版（实测 0.56.19） | 编译 | `valac` |
| Meson | ≥ 0.61（实测 1.12.1） | 构建 | `meson` |
| Ninja | 任意近期版本 | 构建后端 | `ninja` |
| C 编译器 | GCC/Clang | 编译 Vala 生成的 C | `cc` |
| gettext | 任意近期版本 | `msgfmt`/`xgettext` | `msgfmt` |

Arch/CachyOS 构建包：

```sh
sudo pacman -S --needed base-devel meson ninja vala pkgconf gettext \
  gtk4 glib2 gstreamer gst-plugins-base gst-plugins-bad-libs
```

- `gstreamer-play-1.0.pc` 由 `gst-plugins-bad-libs` 提供；Arch 没有独立的 `gstreamer-play` 包。
- 若使用其他发行版，包名可能为 `gstreamer1-devel`、`gstreamer1-plugins-bad-free-devel`、`libgstreamer-plugins-bad1.0-dev` 等；以 `pkg-config --modversion gstreamer-play-1.0` 为准。

---

## 2. 运行时依赖

| 包（Arch/CachyOS） | 用途 | 是否必需 |
| --- | --- | --- |
| `gstreamer` | core | 必需 |
| `gst-plugins-base` | `playbin3`、视频基础、`subtitleoverlay` 基础 | 必需 |
| `gst-plugins-good` | Matroska/VP9/音频等 | 必需 |
| `gst-plugins-bad` + `-libs` | `subtitleoverlay`、`assrender`、nvcodec、v4l2、GstPlay | 必需 |
| `gst-libav` | `avdec_*` 软件回退 | 必需 |
| `gst-plugin-va` | VA-API 解码器（Intel/AMD） | 硬解必需 |
| `intel-media-driver`（Intel）/ `mesa`（AMD） | VA 驱动 | 硬解必需 |
| **`gst-plugin-gtk4`** | **`gtk4paintablesink`，GTK4 嵌入必需** | **必需（视频）** |
| `pipewire` + `pipewire-pulse` + `wireplumber` | 音频输出 | 必需 |
| `gst-plugins-ugly` | 额外专利格式 | 可选，注意分发许可 |

**关键点**：
- `gtk4paintablesink` 是**运行时 GStreamer 插件**，不是编译期链接库；`meson` 不依赖它，但打包 `depends` 必须包含。
- 缺少它时**不要退回 `autovideosink`**（会另开 XWayland 窗口）；应用应提示安装并允许音频继续。
- 编解码器由系统提供；MediaL 不捆绑，不承诺所有格式开箱即播。
- NVIDIA 需要专有驱动 + `nvcodec`（随 `gst-plugins-bad`）；ARM/V4L2 同理。

---

## 3. 干净构建（硬门禁）

```sh
cd "$(git rev-parse --show-toplevel)"   # MediaL 仓库根目录
rm -rf build
meson setup build --prefix=/usr/local
meson compile -C build
```

预期：
- `meson setup` 找到 `gtk4`、`gstreamer-1.0`、`gstreamer-play-1.0`。
- `meson compile` 生成 `build/src/medial`。
- 无 error；允许 Vala 生成 C 的通用 warning 与 `gstreamer-play-1.0.vapi` 的上游 warning。

构建产物：

```text
build/src/medial
build/data/gschemas.compiled
build/data/io.github.medial.MediaL.desktop    # 已合并 zh_CN 翻译
build/data/io.github.medial.MediaL.metainfo.xml # 已合并 zh_CN 翻译
build/po/*/LC_MESSAGES/medial.mo
```

i18n 更新与检查：

```sh
meson compile -C build medial-pot
meson compile -C build medial-update-po
msgfmt --check --check-format -o /dev/null po/en.po
msgfmt --check --check-format -o /dev/null po/zh_CN.po
```

`data/meson.build` 使用 `i18n.merge_file` 把 `po/` 合并进 desktop/AppStream；模板中不写内联中文翻译。GSettings 通过 `gettext-domain` 在运行时翻译。

---

## 4. 从构建目录运行

GSettings schema 未安装时，应用会安全降级（读取默认值、写入 no-op）。若要在构建目录测试真实设置，指定 schema 目录：

```sh
GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
```

构建目录中的翻译默认按 `LOCALEDIR`（安装前缀）查找；开发时可临时指向构建产物：

```sh
MEDIAL_LOCALEDIR="$PWD/build/po" LANGUAGE=zh_CN \
  GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
```

无显示环境冒烟（只验证进程/初始化，不验证窗口）：

```sh
timeout 3 ./build/src/medial; test $? -eq 124 && echo "process stayed alive"
```

Wayland/X11 会话中应看到主窗口；`niri msg windows` 可确认 app ID 为 `io.github.medial.MediaL`。

性能基准工具由同一 `meson compile` 构建，但不属于安装产物，也不进 `meson test`（需要显示器、`gtk4paintablesink` 与本地素材）：

```sh
./build/tests/medial-bench-seek /path/to/file.mp4 --targets 45,10,50,20 --trials 2 --settle 3000
./build/tests/medial-bench-seek /path/to/file.mp4 --steady-only --settle 3000
./tests/gstplay-seek-probe.py /path/to/file.mp4        # 可选：PyGObject GstPlay 对照
```

方法与阈值见 [PERFORMANCE.md](PERFORMANCE.md) 与 [TESTING.md](TESTING.md) §8.1。Python 对照探针需要系统 PyGObject 与 `GstPlay-1.0` typelib，不影响应用构建/安装。

---

## 5. 插件与能力检测

构建/运行前建议检查：

```sh
pkg-config --modversion gtk4 gstreamer-1.0 gstreamer-play-1.0
gst-inspect-1.0 --version
gst-inspect-1.0 gtk4paintablesink          # 必须成功，否则视频无法嵌入
gst-inspect-1.0 playbin3
gst-inspect-1.0 vah264dec                  # Intel/AMD VA-API
gst-inspect-1.0 nvh264dec                  # NVIDIA（如适用）
gst-inspect-1.0 v4l2h264dec                # ARM/V4L2（如适用）
```

缺少 `gtk4paintablesink` 时：

- Arch/CachyOS：`sudo pacman -S gst-plugin-gtk4`
- Fedora：`gstreamer1-plugin-gtk4`
- Debian/Ubuntu：包名/可用性需按版本核实，可能需自行构建 `gst-plugins-rs`
- Flatpak：确认 runtime 自带；否则随应用打包

> 以上命令只用于准备/诊断系统依赖，不代表仓库执行安装；MediaL 自身的 `/usr/local` 安装见第 6 节（ADR-016）。

---

## 6. 安装（发布/本机更新）

> 门禁通过后已用 `sudo meson install` 安装到 `/usr/local`（MediaL 0.1.0）；以下命令用于发布、暂存验证或更新安装。`DESTDIR` 与真实安装均已实测通过。

```sh
meson setup build --prefix=/usr/local --buildtype=release
meson compile -C build
sudo meson install -C build
```

暂存检查（推荐先做，避免污染系统）：

```sh
rm -rf /tmp/opencode/medial-stage
DESTDIR=/tmp/opencode/medial-stage meson install -C build
find /tmp/opencode/medial-stage -type f | sort
```

`DESTDIR` 下 Meson 会跳过 `gnome.post_install` 的缓存刷新脚本；暂存树校验需手动执行：

```sh
desktop-file-validate /tmp/opencode/medial-stage/usr/local/share/applications/io.github.medial.MediaL.desktop
appstreamcli validate --no-net /tmp/opencode/medial-stage/usr/local/share/metainfo/io.github.medial.MediaL.metainfo.xml
glib-compile-schemas --strict --dry-run /tmp/opencode/medial-stage/usr/local/share/glib-2.0/schemas
LANGUAGE=zh_CN TEXTDOMAINDIR=/tmp/opencode/medial-stage/usr/local/share/locale \
  gettext -d medial -s "Open File"   # 期望：打开文件
```

安装布局：

```text
/usr/local/bin/medial
/usr/local/share/applications/io.github.medial.MediaL.desktop        # 含 zh_CN
/usr/local/share/metainfo/io.github.medial.MediaL.metainfo.xml       # 含 zh-Hans-CN
/usr/local/share/icons/hicolor/scalable/apps/io.github.medial.MediaL.svg
/usr/local/share/glib-2.0/schemas/io.github.medial.MediaL.gschema.xml
/usr/local/share/locale/en/LC_MESSAGES/medial.mo
/usr/local/share/locale/zh_CN/LC_MESSAGES/medial.mo
```

安装后检查：

```sh
desktop-file-validate /usr/local/share/applications/io.github.medial.MediaL.desktop
appstreamcli validate --no-net /usr/local/share/metainfo/io.github.medial.MediaL.metainfo.xml
glib-compile-schemas --strict --dry-run /usr/local/share/glib-2.0/schemas
gsettings list-recursively io.github.medial.MediaL
command -v medial && medial --version
```

根 `meson.build` 已包含：

```meson
gnome.post_install(
  glib_compile_schemas: true,
  update_desktop_database: true,
  gtk_update_icon_cache: true,
)
```

安装时自动刷新 schema/desktop/图标缓存；若安装环境缺少对应工具，按第 6 节手工执行。

卸载：

```sh
sudo ninja -C build uninstall
sudo glib-compile-schemas /usr/local/share/glib-2.0/schemas
sudo update-desktop-database /usr/local/share/applications
sudo gtk4-update-icon-cache -f -t /usr/local/share/icons/hicolor
```

只删除 `build/meson-logs/install-log.txt` 中属于 MediaL 的文件；不要删除共享目录。用户配置/最近文件在 `~/.config`、`~/.local/share/medial`，卸载默认不删。

---

## 7. 打包注意事项

### Arch/CachyOS

- `depends`：`gtk4`、`gstreamer`、`gst-plugins-base`、`gst-plugins-good`、`gst-plugins-bad`、`gst-libav`、`gst-plugin-gtk4`、`gst-plugin-va`（或按平台）。
- `makedepends`：`meson`、`ninja`、`vala`、`gettext`、`gst-plugins-bad-libs`。
- 不把 `gst-plugin-gtk4` 写进 `makedepends` 代替 `depends`；它是运行时插件。

### Flatpak（评估）

- 需要 Wayland socket、音频 socket、`--device=all` 或 VA-API 设备访问。
- GNOME runtime 是否自带 `gtk4paintablesink` 需在打包阶段验证；否则随应用打包 `gst-plugin-gtk4`。
- 编解码器扩展由 runtime/用户决定；不捆绑专利编码器。
- MPL-2.0（gtk4 插件）与 GPL-3.0-or-later 兼容；保留许可证文本。

### 其他发行版

- 用 `pkg-config --modversion` 验证 `gstreamer-play-1.0`；有的发行版把它拆在 `gstreamer-plugins-bad` 开发包里。
- 若包名不同，BUILD/README 同步更新；不要假设 Arch 包名通用。

---

## 8. 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `Dependency "gstreamer-play-1.0" not found` | 缺 `gst-plugins-bad-libs` 开发文件 | 安装对应开发包；确认 `pkg-config` 可查 |
| 启动报 schema 未安装 | 构建目录未设 `GSETTINGS_SCHEMA_DIR` | 设置环境变量或安装 schema |
| 视频区空白/无窗口 | 缺 `gtk4paintablesink` | 安装 `gst-plugin-gtk4`；查看应用提示 |
| 视频另开窗口 | 误用 `autovideosink` | 必须显式 `gtk4paintablesink` |
| 硬解未启用 | 驱动/插件/rank 问题 | `gst-inspect-1.0 vah264dec`；`GST_DEBUG=decodebin3:5` |
| 4K 卡顿 | 系统内存往返拷贝 | 确认 Wayland + DMABuf；避免中间 `videoconvert` |
| 中文界面英文 | 未编译/安装 `.mo` 或 locale 缺失 | `msgfmt --check`；`LANG=zh_CN`；安装翻译 |
| 菜单无图标/设置读不到 | 安装缓存未刷新 | `gnome.post_install` 或手工 `glib-compile-schemas`/`update-desktop-database` |

---

## 9. 可复现性

- 不依赖网络下载（除非显式拉取测试素材）；构建只使用系统依赖。
- 记录 `meson setup` 输出的版本、`pkg-config` 版本、`gst-inspect-1.0 --version`。
- 发布/测试报告附：发行版、内核、GPU、驱动、会话类型、GTK/GStreamer 版本、构建命令、提交哈希。
- 构建日志保存在 `build/meson-logs/meson-log.txt`；CI 上传失败日志。

---

## English summary

MediaL builds with Meson/Ninja and Vala against GTK4 ≥ 4.14, GStreamer ≥ 1.26 and GStreamer Play ≥ 1.26. The clean-build gate is `rm -rf build && meson setup build --prefix=/usr/local && meson compile -C build`. `gtk4paintablesink` from `gst-plugin-gtk4` is a runtime dependency, not a compile-time link; packaging must declare it but Meson must not require it. The same build also produces the non-installed `tests/medial-bench-seek` harness (display, sink and sample required) for the seek/CPU/RSS/dropped-frame procedure in TESTING §8.1; the optional Python GstPlay probe is not part of the app build. Running from the build tree needs `GSETTINGS_SCHEMA_DIR=build/data` only when real GSettings behavior is desired. After the gates, MediaL 0.1.0 was installed to `/usr/local` with `sudo meson install`; the install rules are complete and were first verified with a DESTDIR rehearsal: binary, translated desktop/AppStream files, schema, icon and en/zh_CN catalogs. `gnome.post_install` refreshes schema, desktop and icon caches on a real install. Flatpak must verify or bundle `gst-plugin-gtk4`, provide audio/Wayland/VA-API access, and leave patented codecs to the runtime or user.

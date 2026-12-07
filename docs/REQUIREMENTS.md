# MediaL 需求规格

> 状态：基线（v0.1）
> 日期：2026-12-06（2026-12-07 更新里程碑状态）
> 关联：[PROJECT_PLAN.md](PROJECT_PLAN.md)、[UI_DESIGN.md](UI_DESIGN.md)、[TESTING.md](TESTING.md)
> 编号：`FR-*` 功能、`NFR-*` 非功能、`HD-*` 硬件解码、`I18N-*` 国际化、`TEST-*` 测试门禁

---

## 1. 约定

- 优先级：**Must**（v0.1 必须）、**Should**（v0.1 后段）、**Could**（v0.2+）、**Won't**（明确不做）。
- “必须”表示验收硬条件；无法满足时不得标记完成。
- 所有时间使用微秒（`int64`）作为内部单位，UI 负责格式化。
- 所有 URI 使用 `file://` 或标准 URL；不把本地路径直接泄漏给 GStreamer 之外的对象。
- 需求变更必须同步 PROJECT_PLAN / TESTING，并在 DECISIONS 记录影响架构的变更。

---

## 2. 功能需求

### 2.1 打开与媒体来源

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| FR-OPEN-01 | 通过文件对话框打开单个媒体文件 | Must | 选择文件后进入 `OPENING`，成功后进入 `PAUSED`/`PLAYING`；取消不报错 |
| FR-OPEN-02 | 通过命令行参数打开文件 | Must | `medial file.mp4` 打开并播放/准备；多参数时第一个播放，其余入列 |
| FR-OPEN-03 | 拖放文件到窗口打开 | Must | 单文件立即打开；多文件首个播放、其余入列；文件夹/非媒体文件拒绝并提示 |
| FR-OPEN-04 | 最近文件列表 | Should | 最多 10 条，最新在前；点击可打开；清除后不再出现 |
| FR-OPEN-05 | 记录上次打开目录 | Should | 文件对话框默认定位到上次目录；目录不存在时回退到用户主目录 |
| FR-OPEN-06 | 不接受空/不存在/无权限文件 | Must | 显示可操作错误，不崩溃、不静默退出 |
| FR-OPEN-07 | 网络 URL（HTTP/HTTPS/HLS） | Could | v0.2 实现；需要缓冲、超时、错误与弱网测试 |

### 2.2 播放控制

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| FR-PLAY-01 | 播放/暂停/继续 | Must | 按钮与 `Space`/`K` 一致；状态与图标同步 |
| FR-PLAY-02 | 停止 | Must | 位置归零、状态 `IDLE`；保留当前媒体标题/列表 |
| FR-PLAY-03 | Seek | Must | 拖动中只预览（无 250 ms 中途去抖）、释放时单次 seek；键盘/滚轮 120 ms 去抖；后端使用 flushing accurate seek 并合并 30 ms 内连续请求；按住期间后端位置回调不改写滑块；提交后陈旧位置不回跳；未知时长禁用 |
| FR-PLAY-04 | 音量与静音 | Must | 0–100%；静音保留原音量；重启后恢复（Should） |
| FR-PLAY-05 | 倍速 | Must | 至少 0.5/0.75/1.0/1.25/1.5/2.0；菜单显示当前值 |
| FR-PLAY-06 | 上一项/下一项 | Must | 列表为空时禁用；首尾行为明确（不循环或按设置，MVP 用不循环） |
| FR-PLAY-07 | 全屏 | Must | `F11`/双击进入，`Esc` 退出；恢复原尺寸/最大化状态 |
| FR-PLAY-08 | EOS 行为 | Must | 有下一项时推进；无下一项时显示“播放完毕”与重播 |
| FR-PLAY-09 | 续播 | Should | 开启时按 URI 恢复位置；关闭时不读写位置文件 |
| FR-PLAY-10 | 截图 | Should | 保存当前帧为 PNG/JPEG；失败有提示；不阻塞播放 |

### 2.3 播放列表

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| FR-PL-01 | 播放列表显示 | Must | 使用 `GListModel` + `Gtk.ListView`；空列表有占位说明 |
| FR-PL-02 | 添加/移除 | Must | 添加不重复打开；移除当前项时选择相邻项或清空 |
| FR-PL-03 | 重排 | Must | 上移/下移可用；当前项跟随移动；MVP 不做行内拖拽 |
| FR-PL-04 | 当前项高亮 | Must | 不只用颜色表达；图标/强调条 + tooltip 全路径 |
| FR-PL-05 | 双击/Enter 播放 | Must | 行激活后开始播放；键盘与鼠标一致 |
| FR-PL-06 | 列表持久化 | Could | MVP 只持久化最近文件；跨会话播放列表放 v0.2 |
| FR-PL-07 | M3U 导入/导出 | Could | v0.3；编码/相对路径需测试 |

### 2.4 轨道、字幕与媒体信息

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| FR-TRACK-01 | 音轨列表与切换 | Must | 显示语言/标题；切换后实际声音变化；菜单状态正确 |
| FR-TRACK-02 | 内嵌字幕显示/关闭 | Must | 文本字幕可显示/关闭；不遮挡控制栏 |
| FR-TRACK-03 | 外挂字幕加载 | Must | 支持 SRT；ASS/PGS 作为已知限制记录 |
| FR-TRACK-04 | 字幕轨道切换 | Must | 多字幕轨可选；关闭状态可恢复 |
| FR-TRACK-05 | 媒体信息 | Should | 容器、视频/音频编码、分辨率、帧率、时长、实际解码器 |
| FR-TRACK-06 | 硬/软解标记 | Must | 信息页明确显示“硬件解码/软件解码”，不得误报 |
| FR-TRACK-07 | 字幕样式 | Could | 字体/大小/颜色/偏移；MVP 用系统默认或有限设置 |

### 2.5 错误、诊断与恢复

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| FR-ERR-01 | 统一错误模型 | Must | 文件、插件、解码、sink、网络、内部错误有稳定分类 |
| FR-ERR-02 | 缺插件提示 | Must | 显示缺失插件/包名建议；允许复制诊断信息 |
| FR-ERR-03 | 缺视频 sink 提示 | Must | 提示安装 `gst-plugin-gtk4`；不退回 `autovideosink`；音频可继续 |
| FR-ERR-04 | 硬解失败回退 | Must | 记录失败元素，只回退一次软件解码，保留位置；OSD/提示告知 |
| FR-ERR-05 | 文件损坏/无权限 | Must | 错误页可重试/打开其他/复制诊断；不崩溃 |
| FR-ERR-06 | 诊断信息 | Should | 包含 GStreamer 版本、管线 dump（脱敏）、实际解码器、平台/会话 |
| FR-ERR-07 | 错误不销毁窗口 | Must | 列表、设置、窗口状态保留 |

### 2.6 设置、窗口与桌面集成

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| FR-SET-01 | 硬解偏好 | Must | 自动/关闭；可见时显示当前实际解码器 |
| FR-SET-02 | 窗口状态持久化 | Should | 尺寸/最大化/列表可见性/音量/静音；全屏不持久化 |
| FR-SET-03 | 语言跟随系统 | Must | 默认 `system`；切换语言重启生效（MVP 可只读） |
| FR-SET-04 | 关于/版本 | Should | 显示版本、许可证、项目链接 |
| FR-SET-05 | 快捷键窗口 | Should | `F1` 打开；描述可翻译 |
| FR-SET-06 | 桌面文件/图标/AppStream | Must | 安装后被菜单/文件管理器识别；`desktop-file-validate`、`appstreamcli validate` 通过 |
| FR-SET-07 | 单实例 | Should | 第二个实例把 URI 转交已有窗口（GApplication） |

### 2.7 键盘、拖放与无障碍

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| FR-KBD-01 | 完整快捷键 | Must | 见 UI_DESIGN 快捷键表；不依赖鼠标 |
| FR-KBD-02 | 快捷键可发现 | Should | `F1` 快捷键窗口；菜单显示加速键 |
| FR-DND-01 | 窗口级拖放 | Must | 单/多文件行为正确；拒绝文件夹与非媒体；拖入字幕文件为当前媒体加载字幕 |
| FR-MOUSE-01 | 视频区鼠标手势 | Must | 单击播放/暂停、双击全屏、右键上下文菜单、中键静音；双击不触发单击动作 |
| FR-MOUSE-02 | 滚轮 | Must | 滚轮 ±5 s，`Shift` ±1 s，`Ctrl` ±5% 音量；连续滚动只提交一次 seek |
| FR-MOUSE-03 | 鼠标可发现性 | Should | 快捷键窗口有 Mouse 页；每个手势有等价键盘操作 |
| FR-A11Y-01 | 可访问名称 | Must | 图标按钮有 tooltip + accessible label；状态可朗读 |
| FR-A11Y-02 | 键盘焦点 | Must | Tab 可达控制栏；焦点可见；焦点在控制栏时暂停自动隐藏 |
| FR-A11Y-03 | 主题/缩放 | Must | 浅色/深色/高对比度可读；100/125/200% 不破版 |

---

## 3. 非功能需求

| ID | 需求 | 目标/验收 |
| --- | --- | --- |
| NFR-PERF-01 | 启动时间 | 冷启动到窗口 ≤ 3 s（参考环境） |
| NFR-PERF-02 | 空闲内存 | RSS < 100 MB（空状态） |
| NFR-PERF-03 | 播放 CPU | 硬解明显低于同机软解；记录环境与数值 |
| NFR-PERF-04 | 4K 解码 | 4K HEVC 10-bit 可播；确认 Wayland DMABuf；记录掉帧与 CPU |
| NFR-PERF-05 | 长播内存 | 5 min 增长 < 20 MB；20 次开关后回落到基线 20% 内 |
| NFR-PERF-06 | UI 响应 | 主循环不阻塞；seek/轨道切换有即时反馈 |
| NFR-PERF-07 | Seek 延迟 | 参考 Intel VA-API + Wayland：`seek()` 主线程中位 ≤ 5 ms、最大 ≤ 20 ms；关键帧目标 ≤ 50 ms；1080p GOP 中间目标 ≤ 300 ms；4K ≤ 500 ms；seek 后旧位置回拉 0 次；其他平台记录实际值 |
| NFR-PERF-08 | 播放流畅度 | 5 s 稳定播放掉帧 ≤ 1%（理想 0）；sink caps 记录是否为 DMABuf；CPU/RSS 相对基线不得回退 > 20% |
| NFR-REL-01 | 稳定性 | 冒烟矩阵无崩溃；错误可恢复 |
| NFR-REL-02 | 退出 | 无残留进程/线程；按“停止→释放 sink→释放 player→销毁窗口”顺序 |
| NFR-PORT-01 | 平台 | Wayland 优先；X11 兼容；Intel/AMD/NVIDIA/V4L2 按可用性自动选择 |
| NFR-PORT-02 | 版本 | GTK ≥ 4.14、GStreamer ≥ 1.26、Meson ≥ 0.61、Vala 随发行版 |
| NFR-SEC-01 | 不可信媒体 | 不执行媒体内脚本；保持 GStreamer 更新；后续沙箱/Flatpak |
| NFR-SEC-02 | 路径隐私 | 日志默认不输出完整用户路径；诊断信息可手动复制 |
| NFR-LIC-01 | 许可证 | 全部源文件 SPDX GPL-3.0-or-later；依赖兼容；不复制上游实现 |
| NFR-MAINT-01 | 模块边界 | `core` 不依赖 GTK；UI 不直接使用 `Gst.*` |
| NFR-MAINT-02 | 可测试性 | 模型/格式化/设置可无头测试；后端可注入 fake |
| NFR-I18N-01 | 可翻译 | 所有用户可见字符串通过 gettext；无硬编码中文 |
| NFR-DOC-01 | 文档 | 规划、构建、测试、i18n、决策文档与代码同步 |

> NFR-PERF-07/08 的数值是 Intel VA-API + Wayland 参考环境的验收线，
> 其他平台先记录实际值并注明环境；“到帧”指标包含 GOP 解码时间，
> 与“后端 seek 调用耗时”分开记录。测量方法、基线与数据见
> [PERFORMANCE.md](PERFORMANCE.md)，复测流程与阈值见
> [TESTING.md](TESTING.md) §8.1。

---

## 4. 硬件解码需求与验收

### 4.1 需求

| ID | 需求 | 优先级 | 验收标准 |
| --- | --- | --- | --- |
| HD-01 | 默认自动选择 | Must | `HardwareDecodingMode.AUTO`；不硬编码 `vah264dec` 等元素名 |
| HD-02 | 按 profile/caps 回退 | Must | VA 不支持的 profile 自动落到软件解码器，管线完成 |
| HD-03 | 初始化失败回退 | Must | VA 设备/驱动初始化失败时仍能播放（由 decodebin3 尝试下一候选） |
| HD-04 | 运行中失败回退 | Must | 捕获错误 → 保存位置 → 只降权失败元素 → 软件重试一次 → 恢复位置 |
| HD-05 | 用户覆盖 | Must | 设置“自动/关闭”；关闭后不使用 VA/NVDEC/V4L2 解码器 |
| HD-06 | 解码器可见 | Must | 信息页遍历管线显示实际 `GstVideoDecoder` 子类与硬/软标记 |
| HD-07 | 缺 sink 可诊断 | Must | 探测 `gtk4paintablesink`；缺失时提示包名，不退回 `autovideosink` |
| HD-08 | 零拷贝优先 | Should | Wayland 下 DMABuf；X11/NVIDIA 接受 GL/拷贝并记录 |
| HD-09 | NVDEC/V4L2 | Should | 对应硬件上自动生效；未验证平台写入发布说明 |
| HD-10 | 硬解性能证据 | Must | 记录同机硬/软解 CPU；不承诺所有平台 |

### 4.2 验收矩阵（摘要）

| 场景 | 期望 |
| --- | --- |
| Intel/AMD + VA-API，H.264 8-bit 1080p | 默认 `vah264dec`；信息页显示硬件 |
| H.264 High 10 | 不尝试不支持的 VA profile；落到 `avdec_h264` |
| `LIBVA_DRIVER_NAME=bogus` | 自动回退软件，退出码 0/播放继续 |
| `GST_PLUGIN_FEATURE_RANK=vah264dec:0` | 选择 `avdec_h264` |
| 运行中 VA 解码失败（可模拟） | 只回退一次，保留位置，OSD 提示 |
| 设置“关闭硬解” | 不使用 VA/NVDEC/V4L2；信息页显示软件 |
| 缺 `gtk4paintablesink` | 不崩溃、不另开窗口；提示安装 |
| 4K HEVC 10-bit | 可播放；记录是否 DMABuf/丢帧 |
| NVIDIA NVDEC | 对应硬件回归；未验证则写明 |

> 具体命令与素材生成见 [TESTING.md](TESTING.md) 与 [research/gstreamer.md](research/gstreamer.md)。

---

## 5. 双语与本地化验收

| ID | 需求 | 验收标准 |
| --- | --- | --- |
| I18N-01 | 英文源字符串 | 源码中无硬编码中文；`_()`/`ngettext()` 包裹 |
| I18N-02 | 完整 `zh_CN` | 主流程、菜单、错误、设置、快捷键、About 无未翻译串 |
| I18N-03 | 翻译检查 | `msgfmt --check --check-format` 通过；无 fuzzy 进入发布 |
| I18N-04 | 文件覆盖 | `POTFILES.in` 覆盖所有含 `_()` 的源文件与 desktop/metainfo/schema |
| I18N-05 | 布局 | 中文/英文在 100/125/200% 下不截断、不挤压关键按钮 |
| I18N-06 | locale 回退 | `LC_ALL=C` 显示英文，不崩溃、不乱码 |
| I18N-07 | 桌面集成翻译 | desktop 的 Name/Comment/Keywords，metainfo 的 summary/description 可翻译 |
| I18N-08 | 术语一致 | 使用 I18N 术语表；复数用 `ngettext()` |

---

## 6. 需求追踪与门禁

| 里程碑 | 覆盖需求 | 门禁 |
| --- | --- | --- |
| M0 骨架（已完成） | NFR-MAINT-01/02、NFR-DOC-01、构建门禁 | 干净构建；窗口可启动 |
| M1 播放核心（已完成，v0.1） | FR-OPEN-01/02/06、FR-PLAY-01–08、HD-01–03/05–07、NFR-PERF-06–08 | 真实 1080p 硬解/软解/回退；seek 基准达标 |
| M2 轨道与字幕（已随 v0.1 交付） | FR-TRACK-01–04/06、FR-PLAY-09/10（Should） | 多音轨/MKV/SRT 冒烟 |
| M3 硬解韧性（进行中） | HD-04/08–10、FR-ERR-01–07 | 错误注入与回退测试 |
| M4 体验与网络（计划） | FR-OPEN-07、FR-PL-07、FR-SET-02/05/07 | 网络/列表/设置回归 |
| M5 打包安装（`/usr/local` 已安装；发行版包待 v1.0） | FR-SET-06、NFR-LIC-01、I18N-* | DESTDIR 安装/卸载 + 真机播放 |

---

## 7. 明确不做的需求

- 媒体库扫描、标签编辑、封面下载、智能播放列表。
- DLNA/UPnP、Chromecast、AirPlay、在线视频服务。
- DVD/Blu-ray 导航菜单、DRM 解密。
- 视频滤镜、色彩编辑、均衡器、转码/压制。
- 插件系统与第三方脚本 ABI。
- libmpv/libVLC 后端切换。
- 移动端/触屏优先布局。

---

## English summary

This document turns the product plan into numbered, testable requirements. Functional requirements cover opening media (dialog, command line, drag-and-drop, recents), playback (play/pause/stop/seek/volume/speed/fullscreen/EOS), playlist management, tracks/subtitles/media info, actionable errors and recovery, settings/desktop integration, keyboard, drag-and-drop and accessibility. Seeks are committed once on drag release, use flushing accurate seeks with 30 ms coalescing, and must never snap the progress bar back to a stale position. Non-functional requirements set targets for startup, memory, CPU, 4K playback, stability, portability, security, licensing, module boundaries and i18n; NFR-PERF-07/08 additionally pin seek latency, main-thread blocking, stale-position count and dropped-frame limits for the reference Intel VA-API/Wayland environment, with other platforms required to record measured values. Hardware-decoding requirements define automatic rank-based selection, profile/caps fallback, initialization failure fallback, one runtime software retry, user override, decoder visibility and missing-sink diagnostics. Bilingual acceptance requires English source strings, a complete `zh_CN` catalog, `msgfmt --check`, explicit POTFILES coverage and layout checks at multiple scales.

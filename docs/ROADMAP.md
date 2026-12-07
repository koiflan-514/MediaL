# MediaL 路线图

> 状态：M0 完成；M1（v0.1）完成并安装；M2 已随 v0.1 提前交付；M3 进行中；M4 计划
> 日期：2026-12-06（2026-12-07 更新里程碑状态）
> 关联：[PROJECT_PLAN.md](PROJECT_PLAN.md)、[REQUIREMENTS.md](REQUIREMENTS.md)、[TESTING.md](TESTING.md)

---

## 1. 版本总览

| 版本 | 主题 | 核心结果 | 状态 |
| --- | --- | --- | --- |
| **M0 / v0.0.x** | 规划与骨架 | 调研完成、规范文档、可构建模块骨架 | ✅ 完成 |
| **M1 / v0.1** | 播放核心 | 本地文件、GstPlay + gtk4paintablesink、基本控制、列表、硬解默认 | ✅ 完成（已安装） |
| **M2 / v0.2** | 轨道与体验 | 字幕/音轨、设置、快捷键窗口、OSD、续播、截图 | ✅ 已随 v0.1 交付（Orca 验收待补） |
| **M3 / v0.3** | 硬解韧性 | 运行中失败回退、诊断页、性能回归、平台矩阵 | 🔄 进行中（平台矩阵待补） |
| **M4 / v0.4** | 网络与集成 | HTTP/HLS、缓冲、MPRIS、M3U、后台音频（评估） | 计划 |
| **v1.0** | 发布 | 打包、安装/卸载、翻译完整、真机验收 | 计划 |

> 版本号是计划，不是承诺；功能以 PROJECT_PLAN 的 Must/Should 和 TESTING 门禁为准。

---

## 2. M0：规划与可构建骨架（已完成）

**目标**：在写播放代码前固定范围、架构、接口和验收方式。

交付：
- `docs/research/players.md`、`gstreamer.md`、`ux-packaging.md`。
- 完整规划/规范文档（本目录）。
- `src/core`、`src/ui`、`src/library`、`src/settings` 模块与 Meson 组织。
- `PlayerController` 接口、`PlayerState`、`MediaInfo`、`PlayerErrorInfo`、硬解偏好、sink 探测。
- `MainWindow`/`PlayerView`/`Controls`/`PlaylistPanel` 占位。
- `PlaylistModel`（`GListModel`）、`Recents`、`Settings`。
- 应用启动显示主窗口；干净构建通过。

**退出标准**：
- `rm -rf build && meson setup build --prefix=/usr/local && meson compile -C build` 通过。
- `medial` 在 Wayland 会话启动并显示主窗口（已冒烟）。
- 文档索引/README 同步；无播放实现被误标为完成。

---

## 3. M1：播放核心（v0.1，已完成）

**目标**：第一次真正“能播”。

> 状态：2026-12-07 已在 `main` 完成，并通过干净构建、`meson test` 4/4、真机播放与 DESTDIR/`/usr/local` 安装验证。以下范围保留为交付记录。

范围：
- `src/backend/gst/gst-player-controller.vala`：`GstPlay` + `SignalAdapter`，实现 `PlayerController`。
- `src/backend/gst/video-surface.vala`：创建 `gtk4paintablesink`，把 `paintable` 交给 `PlayerView`。
- 打开本地文件（对话框/命令行/拖放/最近文件）。
- 播放/暂停/停止/seek/音量/静音/倍速/全屏/EOS。
- 播放列表增删/重排/上一项/下一项/双击播放。
- 缺 sink/缺插件/文件错误的可操作提示。
- 默认 `AUTO` 硬解；设置“关闭硬解”；信息页显示实际解码器。
- 基础窗口状态持久化（尺寸/最大化/音量/列表可见性）。

**退出标准**：
- 1080p H.264 MP4 在 Intel VA-API + Wayland 默认硬解；强制软件可播。
- 缺 `gtk4paintablesink` 不崩溃、不另开窗口。
- 20 次打开/关闭/切文件无崩溃；退出无残留。
- `meson test`（新增模型/格式化测试）通过。
- `zh_CN` 主流程字符串完整（至少打开/播放/错误/设置）。

**主要风险**：GstPlay Vala 绑定缺口、sink 线程/初始化顺序、Wayland DMABuf 兼容、窗口尺寸同步。

---

## 4. M2：轨道、字幕与体验（v0.2，已随 v0.1 提前交付）

> 状态：音轨/字幕、媒体信息、设置、快捷键窗口、OSD/自动隐藏、续播与截图已随 v0.1 交付；完整 Orca/AT-SPI 朗读验收与少量体验收尾仍待后续。

范围：
- 音轨/字幕轨道菜单，外挂 SRT，字幕开关。
- 媒体信息页（容器/编码/分辨率/帧率/解码器/硬软标记）。
- 设置窗口（硬解、续播、字幕字体/大小、快捷键入口）。
- `Gtk.ShortcutsWindow`、OSD、自动隐藏、上下文菜单、完整拖放。
- 续播位置存储（KeyFile）、截图。
- 窗口/列表/音量状态完整恢复。
- `zh_CN` 全量翻译与布局检查。

**退出标准**：
- MKV 多音轨切换、内嵌/外挂字幕冒烟通过。
- 快捷键表逐项通过；`F1` 可发现。
- 100/125/200% 缩放不破版；Orca 基本朗读通过。
- `msgfmt --check` 通过；`LANG=zh_CN` 主流程无未翻译串。

---

## 5. M3：硬解韧性与诊断（v0.3，进行中）

> 状态：运行中失败回退、错误页/复制诊断与 seek/CPU/RSS 性能回归已落地（ADR-014、[PERFORMANCE.md](PERFORMANCE.md)）；NVIDIA/AMD/V4L2 平台矩阵与长播泄漏复测仍待补。

范围：
- 运行中解码失败：保存位置、只降权失败元素、软件重试一次、恢复位置。
- 按编码/元素记忆失败偏好（可选、可清除）。
- 诊断页/复制诊断（GStreamer 版本、sink 类型、pipeline dump 脱敏）。
- 性能回归脚本：1080p/4K、硬/软解、CPU/RSS/丢帧。
- NVIDIA/AMD/V4L2 目标硬件回归（可用机器）。
- 长播/泄漏测试（`GST_TRACERS=leaks`）。

**退出标准**：
- 注入 VA 初始化失败/运行中失败，均只回退一次且不崩溃。
- 4K HEVC 10-bit 可播；记录 DMABuf/GL/CPU。
- 5 min 长播 RSS 增长 < 20 MB；20 次切文件无明显泄漏。
- 发布说明写明未验证平台与已知限制。

---

## 6. M4：网络与桌面集成（v0.4）

> 状态：单实例与命令行文件转交已随 v0.1 交付；HTTP/HLS、MPRIS、M3U 与后台音频仍在计划/评估中。

范围（评估后取舍）：
- HTTP/HTTPS/HLS、缓冲 UI、超时/重试、弱网测试。
- MPRIS2（播放状态、元数据、控制）。
- M3U 导入/导出、随机/重复、后台音频（评估）。
- 单实例/命令行完善、系统休眠抑制。
- 可选 libadwaita 外观层评估（不破坏纯 GTK4 基线）。

**退出标准**：
- 网络流可播放/暂停/seek，弱网有可操作错误。
- MPRIS 在 GNOME/KDE 桌面可被识别。
- 回归不破坏 M1–M3 门禁。

---

## 7. v1.0：发布与安装

范围：
- 依赖声明/打包（Arch、Fedora、Flatpak 评估）。
- `DESTDIR` 安装、`ninja uninstall`、desktop/metainfo/schema/图标/翻译验证。
- 真机验收：Intel VA-API + Wayland 至少一台；NVIDIA/AMD 尽量。
- 文档/README/已知限制/许可证清单同步。
- 回滚方案与用户数据保留策略。

**退出标准**（摘要，详见 TESTING）：
- 干净环境构建、测试、安装、卸载全通过。
- 主流程无 blocker/critical 缺陷。
- 中英文界面完整；安装后菜单/图标/设置可用。
- 许可证/依赖清单完整；无复制上游代码。

---

## 8. 并行工作流

多子 Agent 并行时按以下边界拆分，避免共享文件冲突：

| 工作流 | 负责范围 | 主要文件 | 依赖 |
| --- | --- | --- | --- |
| **A 播放后端** | GstPlay/playbin3、sink、硬解、错误映射 | `src/backend/gst/**` | 核心接口稳定 |
| **B UI** | 主窗口、控制栏、列表、设置、快捷键、OSD | `src/ui/**` | `PlayerController`/模型接口 |
| **C 库与设置** | `PlaylistModel`、`Recents`、`Settings`、续播存储 | `src/library/**`、`src/settings/**` | 核心值对象 |
| **D 测试与 i18n** | 单元/无头/真机矩阵、POT/PO、文档同步 | `tests/**`、`po/**`、`docs/**` | A/B/C 的接口 |

集成规则：
- `meson.build`、`po/POTFILES.in`、GSettings schema、README/docs 索引由集成者统一合并，避免并行覆盖。
- 共享接口变更先改 `src/core/` 并通知所有工作流。
- 每个工作流提交必须能独立构建（至少不引入编译错误）。
- 测试素材用脚本生成或外部存放，不进仓库。

---

## 9. 依赖关系与关键路径

```text
M0 规划/骨架
   └─▶ M1 播放核心 ──▶ M2 轨道/体验 ──▶ M3 硬解韧性 ──▶ v1.0 发布
                         └─▶ M4 网络/集成（可与 M3 并行评估）
```

关键路径：M1 的 sink 创建与 GstPlay 封装 → M2 的轨道/字幕 → M3 的运行中回退。UI 与 i18n 可并行，但真实播放验收必须在 M1 后。

---

## 10. 里程碑门禁

每个里程碑结束必须回答：

- [ ] 需求覆盖：本里程碑的 Must 条目全部通过？
- [ ] 构建：干净目录构建通过？
- [ ] 测试：单元/无头/真机矩阵中适用的部分通过？
- [ ] 错误路径：缺插件/缺 sink/解码失败有可操作提示？
- [ ] 双语：新增字符串已进 POT，`zh_CN` 完整，`msgfmt --check` 通过？
- [ ] 性能：记录环境与 CPU/RSS/丢帧，不夸大？
- [ ] 许可：新增文件 SPDX、无复制代码、依赖兼容？
- [ ] 文档：README/docs/BUILD/TESTING 已同步？

---

## English summary

The roadmap starts from the completed M0 planning/skeleton milestone and records M1 playback core (GstPlay + gtk4paintablesink, local files, controls, playlist, automatic hardware decoding) as completed for v0.1. M2 tracks/subtitles/settings/shortcuts/OSD/resume/screenshot shipped early with v0.1, with full Orca acceptance still pending. M3 hardware-decoding resilience and diagnostics is in progress: runtime fallback, diagnostics and performance regression are implemented, while the NVIDIA/AMD/V4L2 platform matrix and long-play leak retest remain. M4 networking/MPRIS/M3U is planned; single-instance and command-line handoff already shipped with v0.1. v1.0 covers packaging/installation. Each milestone lists scope, exit criteria and main risks. Parallel work is split into backend, UI, library/settings and testing/i18n streams; shared Meson, schema, POTFILES and documentation files are integrated centrally. Every milestone gate checks requirements, clean build, applicable test matrices, error paths, bilingual completeness, measured performance, licensing and documentation sync.

# MediaL 文档索引

> 状态：规划与规范基线（v0.1 骨架阶段）
> 日期：2026-12-06
> 适用范围：产品、架构、UI、构建、测试、国际化与决策记录
> 许可证：GPL-3.0-or-later

本目录是 MediaL 的单一规划入口。代码回答“现在怎么做”，这里回答“为什么这样做、做到什么程度、如何验收”。所有实现提交都应以本目录中的需求、架构和测试门槛为依据；如果实现与文档冲突，先更新文档并记录决策，再改代码。

---

## 1. 文档地图

| 文档 | 内容 | 主要读者 |
| --- | --- | --- |
| [PROJECT_PLAN.md](PROJECT_PLAN.md) | 愿景、产品原则、目标、MVP 范围、非目标、成功标准 | 所有人 |
| [REQUIREMENTS.md](REQUIREMENTS.md) | 功能/非功能需求、硬解与双语验收标准、需求编号 | 开发、测试、评审 |
| [ARCHITECTURE.md](ARCHITECTURE.md) | 模块边界、依赖规则、GstPlay + gtk4paintablesink 数据流、seek/位置策略、线程与错误模型 | 开发、评审 |
| [UI_DESIGN.md](UI_DESIGN.md) | 标准 GTK4 布局、状态、快捷键、拖放、无障碍、i18n 约束 | UI、开发、测试 |
| [UI_INTERACTION.md](UI_INTERACTION.md) | 鼠标手势映射、进度条/seek 交互管线、修改前后真机测量数据 | UI、开发、测试 |
| [UI_RESPONSIVE.md](UI_RESPONSIVE.md) | 响应式断点、控制栏收纳、播放列表覆盖/侧栏、对话框/全屏/状态页规则、无障碍与缩放验收、实现清单与截图 | UI、开发、测试 |
| [ROADMAP.md](ROADMAP.md) | 里程碑、并行工作流、退出标准、风险门禁 | 负责人、所有人 |
| [CODING_STYLE.md](CODING_STYLE.md) | Vala/GTK/GStreamer/Meson 风格、提交规范、评审清单 | 开发 |
| [BUILD.md](BUILD.md) | 构建/运行依赖、干净构建、插件检测、安装与打包 | 开发、打包、测试 |
| [TESTING.md](TESTING.md) | 单元、无头 fakesink、真实播放矩阵、安装门禁、性能基准 | 测试、开发 |
| [PERFORMANCE.md](PERFORMANCE.md) | seek/播放性能基准方法、修改前后数据、热路径与语言评估 | 开发、评审、测试 |
| [I18N.md](I18N.md) | gettext 流程、字符串规范、`zh_CN` 术语表、locale 测试 | 开发、翻译 |
| [DECISIONS.md](DECISIONS.md) | 架构决策记录（ADR）及被否决方案 | 所有人 |
| [LANGUAGE_EVALUATION.md](LANGUAGE_EVALUATION.md) | Vala/C23/Rust 评估、微基准、seek 下限、迁移成本与分阶段建议 | 负责人、开发、评审 |

调研材料（只读参考，不是规范）：

| 文档 | 内容 |
| --- | --- |
| [research/players.md](research/players.md) | Clapper、Showtime、Totem、Celluloid、Haruna、Amberol、Parole、mpv、VLC 的架构、硬解、UI、许可证对比 |
| [research/gstreamer.md](research/gstreamer.md) | GstPlay、playbin3、gtk4paintablesink、VA-API、回退、性能实测与 Vala 集成 |
| [research/ux-packaging.md](research/ux-packaging.md) | GTK4 交互、gettext、系统安装、测试策略与 MVP 边界 |

语言评估的原始记录（只读证据，不进入构建）：[benchmarks/lang-eval-2026-12-07](benchmarks/lang-eval-2026-12-07/README.md)。

安全与隐私：[SECURITY.md](../SECURITY.md)（漏洞报告与支持范围）、[PRIVACY.md](../PRIVACY.md)（本机数据存储位置与清除方式）。

> 调研文档记录的是 2026-12-06 的本机实测与上游资料。规范文档可以引用其结论，但不要把调研中的临时路径、临时包解压方式当成产品依赖。

---

## 2. 推荐阅读顺序

1. **第一次接触项目**：PROJECT_PLAN → UI_DESIGN → ROADMAP。
2. **准备写播放后端**：ARCHITECTURE → REQUIREMENTS 的 HD-* 条目 → research/gstreamer.md → TESTING。
3. **准备写 UI**：UI_DESIGN → ARCHITECTURE 的线程约束 → CODING_STYLE。
4. **准备打包/安装**：BUILD → TESTING 的安装门禁 → research/ux-packaging.md。
5. **准备翻译**：I18N → UI_DESIGN 的字符串与无障碍要求。
6. **做架构取舍**：DECISIONS；新增决策必须追加 ADR，不覆盖历史。

---

## 3. 当前仓库状态

- Git `main` 上是 v0.1 MVP，可构建、可真实播放本地音视频：
  - `src/core/`：`PlayerController` 接口、`PlayerState`、`MediaInfo`、`PlayerErrorInfo`、硬解偏好、sink 探测、占位控制器。
  - `src/ui/`：`MainWindow`、`PlayerView`、`Controls`、`PlaylistPanel`、媒体信息/设置/快捷键窗口。
  - `src/backend/gst/`：`GstPlayerController`（GstPlay/playbin3 + `gtk4paintablesink`）、硬解策略、媒体探测与软件回退。
  - `src/library/`：`PlaylistModel`（`GListModel`）、`Recents`。
  - `src/settings/`：`Settings`（GSettings 封装，schema 缺失时安全降级）。
- 构建依赖已声明 GTK4 ≥ 4.14、GStreamer ≥ 1.26、GStreamer Play ≥ 1.26。
- `gtk4paintablesink` 是**运行时**依赖，不进入编译期链接；缺失时由探测结果和错误模型提示安装。
- 2026-12-07 在集成分支（CachyOS/Wayland/Intel VA-API）通过干净构建、`meson test` 4/4（unit、settings schema fallback、ui-widgets、decoder-matrix 13/13）、真机鼠标/seek/播放列表/字幕/音轨/EOS、320–1280 与 100/125/200% 响应式、DESTDIR 与 `/usr/local` 安装验证；已知限制见根 README。

---

## 4. 规范约定

- 需求使用 `FR-*`（功能）、`NFR-*`（非功能）、`HD-*`（硬解）、`I18N-*`（双语/本地化）、`TEST-*`（测试门禁）编号。
- 优先级使用 MoSCoW：Must / Should / Could / Won't。
- 关键词“必须/不得”表示验收硬条件；“应该/建议”表示默认做法，偏离需在 ADR 或提交说明中解释。
- 所有用户可见字符串以英文为源语言，通过 gettext 提供 `zh_CN`；文档中的中文术语与 I18N 术语表保持一致。
- 所有源文件使用 `SPDX-License-Identifier: GPL-3.0-or-later`。
- 不复制上游播放器实现代码；参考架构、交互与公开文档时必须保留来源说明。

---

## 5. 文档维护规则

1. 功能范围变化：先改 PROJECT_PLAN / REQUIREMENTS，再改 ROADMAP。
2. 模块边界或线程模型变化：必须新增 DECISIONS ADR，并同步 ARCHITECTURE。
3. 新增 GSettings 键、依赖、构建选项：同步 BUILD 与相关需求。
4. 新增用户可见字符串：同步 I18N 的 POTFILES/术语表，并跑 `msgfmt --check`。
5. 每个里程碑结束时更新本索引的“当前仓库状态”，并把实测证据写入 TESTING 或发布说明。

---

## English summary

This directory is the single planning entry point for MediaL. It contains the product plan, numbered requirements, architecture and thread model, GTK4 UI specification, roadmap, coding style, build/packaging guide, test strategy, i18n guide and architecture decision records. The `research/` documents are read-only background, not specifications. The repository currently ships a buildable modular skeleton; real playback is intentionally deferred to milestone M1. English source strings plus a complete `zh_CN` catalog are the localization baseline.

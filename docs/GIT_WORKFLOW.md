# MediaL Git 工作流

> 状态：生效（v0.1 基线）
> 日期：2026-12-07
> 适用范围：分支模型、提交信息、评审与合并、标签与发布、仓库元数据
> 许可证：GPL-3.0-or-later

本文是 MediaL 的 Git 单一约定，补充 [CODING_STYLE.md](CODING_STYLE.md) §12 的提交规范。所有贡献者、自动化代理和维护者使用同一套规则；如果本文与旧提交的历史实践不一致，以本文为准，**但不重写已发布历史**。

仓库使用已配置的 `origin`（GitHub）远端，默认分支 `main`。`main` 必须始终可构建、可测试。

---

## 1. 分支模型

采用“主线 + 短期主题分支”的模型：

- `main` 是唯一长期分支，保持线性、可构建、可通过门禁。
- 主题分支从最新的 `origin/main` 创建，生命周期尽量短，合并后删除。
- 分支命名：`<type>/<kebab-topic>`，`type` 与提交类型一致：

  | 前缀 | 用途 | 示例 |
  | --- | --- | --- |
  | `feat/` | 新功能 | `feat/responsive-layout` |
  | `fix/` | 缺陷修复 | `fix/seek-stale-position` |
  | `perf/` | 性能优化 | `perf/backend-seek` |
  | `docs/` | 文档 | `docs/git-workflow` |
  | `build/` | 构建/打包 | `build/flatpak-manifest` |
  | `test/` | 测试 | `test/decoder-matrix` |
  | `refactor/` | 不改变行为的重构 | `refactor/player-controller` |
  | `chore/` | 仓库/工具维护 | `chore/git-hygiene` |
  | `ci/` | 持续集成 | `ci/meson-gate` |
  | `integrate/` | 多分支集成（维护者） | `integrate/v0.2` |

- 不使用 `master`、`develop` 或长期功能分支；需要并行集成时使用 `integrate/<topic>`，完成后仍回到 `main`。
- 主题分支合并前先 rebase 到最新 `main`，解决冲突；不要从陈旧的主线合并。
- 合并后删除本地与远端主题分支；共享 worktree 中的分支由创建者删除。
- 发现他人的 `index.lock` 时等待或重试，不得删除他人锁文件或 worktree。

---

## 2. 提交信息

### 2.1 格式

采用 [Conventional Commits](https://www.conventionalcommits.org/) 结构：

```text
<type>(<scope>): <summary>

<body: why, what changed, verification>

<footer: refs / breaking change>
```

规则：

- 标题使用英文、祈使语气、全小写开头（专有名词除外），结尾不加句号，长度不超过 **72** 字符。
- `type` 与 `scope` 使用小写；`scope` 可选，代码改动应写明模块。
- 标题与正文之间空一行；正文每行建议不超过 72 字符。
- 正文说明“为什么改、改了什么、如何验证”，而不是重复 diff。文档/纯元数据提交可以省略正文，但涉及行为、兼容性或安装的提交必须写验证证据。
- 页脚使用 `Refs: #123`、`Fixes: #123`、`BREAKING CHANGE: ...`、`Co-authored-by: ...`。
- 一个提交只做一件事；不混入无关格式化、重命名或生成文件。
- 提交信息中不得出现密钥、令牌、真实邮箱、真实用户名、内网地址或本机绝对路径。

### 2.2 类型

| 类型 | 用途 |
| --- | --- |
| `feat` | 用户可见的新功能 |
| `fix` | 用户可见的缺陷修复 |
| `perf` | 不改变功能行为的性能优化 |
| `docs` | 文档、注释、ADR、README |
| `build` | Meson、依赖、打包、安装规则 |
| `test` | 测试代码与测试数据 |
| `refactor` | 不改变外部行为的重构 |
| `chore` | 仓库维护、工具、忽略规则 |
| `ci` | CI 配置与自动化 |
| `revert` | 回退既有提交，正文引用被回退的提交 |
| `i18n` | 本仓库扩展：翻译目录与 gettext 流程（等价于 `docs(po)`/`feat(i18n)`） |
| `merge` | 本仓库扩展：真实合并提交，标题为 `merge: <topic>` |

`merge` 只用于 `git merge` 产生的多父提交，正文列出集成范围与验证；普通改动不得使用 `merge`。`i18n` 保留是为了与既有历史一致，新提交也可以使用 `feat(po)` 或 `docs(po)`。

### 2.3 范围

推荐范围：

| 范围 | 对应区域 |
| --- | --- |
| `core` | `src/core/` 接口、模型、错误、硬解策略 |
| `ui` | `src/ui/`、`src/application.vala`、`src/main.vala` |
| `library` | `src/library/` 播放列表与最近文件 |
| `settings` | `src/settings/`、GSettings schema |
| `backend` | `src/backend/` GStreamer/GstPlay |
| `data` | desktop、AppStream、图标、schema 数据 |
| `po` | gettext 目录与 `POTFILES.in` |
| `build` | `meson.build`、安装与打包 |
| `tests` | `tests/**` |
| `docs` | `docs/**`、根 README |
| `repo` | Git 工作流、`.gitattributes`、忽略规则、仓库元数据 |
| `release` | 版本号、CHANGELOG、发布说明 |

新增范围时先更新本表。`feat`、`fix`、`perf` 必须带范围；`docs`、`build`、`test`、`chore`、`repo` 在改动跨模块时可省略范围。

### 2.4 示例

```text
feat(ui): add responsive playlist overlay

Add a dock/overlay playlist for narrow windows and keep the header
toggle in sync with the current breakpoint.

Verified with meson test (4/4) and 320/480/720/960 px captures.
Refs: #42
```

```text
fix(backend): ignore stale positions after a seek

Drop position callbacks older than the last committed seek so the
progress bar cannot jump back during GOP decode.

Verified with tests/medial-bench-seek: 0 stale updates in 12 seeks.
```

```text
docs(repo): document branch, commit and release workflow

Record the conventions that were previously implicit, including the
merge: type used by integration commits and the no-force-push rule.

Docs only; no source or build changes.
```

```text
merge: integrate responsive UI

Includes:
- feat(ui): responsive layout for narrow windows
- fix(ui): reconcile duplicated text_scale

Verified with meson test (4/4) and real-device captures.
```

### 2.5 提交模板

仓库提供 [`.gitmessage`](../.gitmessage)。只为当前克隆启用（不修改全局配置）：

```sh
git config --local commit.template .gitmessage
```

模板中的 `#` 注释在提交时会被 Git 去除。

---

## 3. 评审与合并

- 改动通过 PR 提交；PR 标题使用与目标提交一致的 Conventional Commits 标题，正文写明背景、改动、验证命令/证据、风险与回滚方式。
- 至少一名维护者审阅；维护者自己的改动按 §6 清单自检，并在 PR 或提交正文记录证据。
- 合并前必须通过：
  - 干净构建：`meson setup build --prefix=/usr/local && meson compile -C build`
  - 测试：`meson test -C build --print-errorlogs`
  - 与改动相关的文档、翻译与手工门禁（见 [TESTING.md](TESTING.md)）。
- 默认合并方式：主题分支 rebase 到最新 `main` 后 `git merge --ff-only`，保持线性历史。
- 需要保留多提交上下文时，允许真实合并提交，标题使用 `merge: <topic>`，正文列出包含的提交与验证。
- PR 的 "Squash and merge" 仅用于单一逻辑改动；压缩后的提交仍须符合 §2，不得把多个无关改动塞进一个提交。
- **禁止**对 `main` 执行 `git push --force`、`--force-with-lease`、删除远端分支或改写已发布提交。已推送的错误提交用新的 `revert`/`fix` 提交修正。
- 只有自己的、尚未合并的主题分支可以在通知相关协作方后使用 `--force-with-lease` 更新。
- 不移动、不删除已发布的标签；发布错误用新的补丁版本修正。

---

## 4. 标签与发布

- 版本号遵循 [Semantic Versioning](https://semver.org/)：`MAJOR.MINOR.PATCH`，与 `meson.build` 的 `version` 保持一致。
- 发布标签为 annotated tag：`vMAJOR.MINOR.PATCH`（例如 `v0.1.0`），标签说明写 `MediaL X.Y.Z`。推荐签名，但不强制。
- 发布提交先更新 `meson.build` 版本与 [CHANGELOG.md](../CHANGELOG.md)，提交类型使用 `chore(release): prepare vX.Y.Z`，再在通过门禁的 `main` 提交上打标签。
- 标签只打一次；不得把已发布标签移动到另一个提交。需要修复时发布新的 PATCH 版本。
- 发布前检查：
  1. `main` 干净且与 `origin/main` 一致；
  2. 干净构建与 `meson test` 全绿；
  3. `msgfmt --check` 与 `POTFILES.in` 覆盖通过；
  4. DESTDIR 安装演练通过（见 [BUILD.md](BUILD.md)）；
  5. CHANGELOG、README 状态与已知限制同步；
  6. 标签推送后再发布说明。
- 当前状态：`meson.build` 已是 `0.1.0`，但仓库尚无标签。首次发布时应在通过 v0.1 门禁的 `main` 提交上创建 `v0.1.0`，不要改写该提交。

---

## 5. 仓库配置与本地状态

- 不修改全局 Git 配置。仓库本地身份使用项目占位身份 `MediaL Dev <dev@medial.invalid>`；个人贡献者建议使用 GitHub noreply 邮箱，避免提交真实邮箱。
- [`.gitattributes`](../.gitattributes) 统一 UTF-8/LF、声明二进制文件、标记文档与翻译的语言统计规则。Linux 上无需设置 `core.autocrlf`；Windows 贡献者应保持 `core.autocrlf=false`，由属性文件负责换行。
- `.gitignore` 由隐私与忽略规则维护；本文件不重复其内容。构建目录、日志、截图、测试媒体、`.opencode/` 等本地状态不得提交。
- 仅本机使用、不应共享的忽略项写入 `.git/info/exclude`，不要提交该文件，也不要把它当作团队规则。
- 提交前用 `git status --short` 与 `git diff --cached` 检查暂存区；不要使用 `git add -A` 盲加整个目录。
- 仓库不跟踪构建产物、下载的媒体、QA 日志或本机绝对路径。文档示例使用 `build/`、`/tmp/opencode/...` 等占位路径，不写个人主目录。

---

## 6. 提交前检查清单

- [ ] 分支名符合 §1，基于最新 `main`。
- [ ] 改动只涉及本任务；没有无关格式化、生成文件或构建产物。
- [ ] `git diff --cached` 中没有密钥、令牌、私钥、真实邮箱/用户名、内网地址或本机绝对路径。
- [ ] 干净构建通过，相关测试通过；提交正文写了命令与结果。
- [ ] 新增/修改文档的链接有效，索引与中英文摘要同步。
- [ ] 用户可见字符串已进 `POTFILES.in`，`zh_CN` 完整。
- [ ] 提交标题符合 §2，正文说明动机与验证。
- [ ] 没有对 `main` 或已发布标签做强制更新。

---

## 7. 历史与仓库审计（2026-12-07）

审计范围：`main` @ `9c6d9aa`，共 33 个提交（`723c729..9c6d9aa`）。以下问题**只记录，不重写历史**；新提交按本文执行。

| 项目 | 现状 | 处理 |
| --- | --- | --- |
| 提交类型 | `docs` 11、`merge` 6、`feat` 5、`fix` 4、`test` 2、`perf` 2、`i18n` 1、`chore` 1、无前缀 1 | 新提交使用 §2 类型；`i18n`/`merge` 作为已记录的仓库扩展保留 |
| 非 Conventional 提交 | `723c729 Initial MediaL project skeleton` 无类型前缀 | 仅记录；不 amend |
| 合并提交 | 6 个真实双父合并提交，均使用 `merge: <topic>` | 保留；新合并遵循 §3 |
| 旧类型表 | `CODING_STYLE.md` §12 未列 `perf` | 已在同批文档中补充并链接本文 |
| 正文 | 33 个提交中 14 个正文为空（多为文档改动） | 新提交按 §2 写明 why/what/verification |
| 标题长度 | 3 个标题超过 72 字符（最长 75） | 仅记录；新提交控制在 72 内 |
| 范围 | `ui` 8 次；`backend`、`data`、`decoder`、`skeleton`、`packaging` 各 1 次；其余无范围 | 新代码提交使用 §2.3 范围；历史范围不回改 |
| 标签 | 无任何标签，`meson.build` 版本为 `0.1.0` | 首次发布时创建 `v0.1.0`（§4） |
| 仓库属性 | 本提交前无 `.gitattributes` | 本分支新增 |
| 贡献/变更文档 | 本提交前无 `CONTRIBUTING.md`、`CHANGELOG.md` | 本分支新增 |
| `.gitignore` 缺口 | 未覆盖 `.opencode/`、`builddir/`、`*.log`、`*.pid`、本地测试媒体（如 `*.mp4`） | 已在隐私/worktree 清理提交中补齐；本文件只记录审计结论 |
| 本机路径/隐私 | `docs/BUILD.md`、`docs/TESTING.md`、`docs/LANGUAGE_EVALUATION.md` 与 `docs/benchmarks/lang-eval-2026-12-07/commands.sh` 含 `/home/<user>` 形式的真实主目录路径；未发现密钥、令牌、SSH 私钥或真实邮箱 | 当前树已由隐私提交清理（历史不重写）；新提交禁止引入本机路径 |

---

## English summary

MediaL uses a trunk-based Git workflow: short-lived `<type>/<kebab-topic>` branches from `main`, Conventional Commits with English imperative subjects (72 characters max), and a documented body covering motivation, change and verification. `perf`, `i18n` and `merge` are supported; `merge` is reserved for true integration commits. Feature and fix commits carry a module scope from the table above. Merges are fast-forward after rebasing; a real merge commit uses `merge: <topic>`. Force-pushing or rewriting published `main` history and moving published tags are prohibited. Releases use Semantic Versioning and annotated `vX.Y.Z` tags created on gated `main` commits after updating `meson.build` and `CHANGELOG.md`. `.gitattributes` normalizes text to UTF-8/LF, marks binary assets and applies GitHub Linguist documentation/catalog rules. Never change global Git configuration; use the local `MediaL Dev <dev@medial.invalid>` identity or a noreply address. The 2026-12-07 audit of 33 commits records the one non-conventional initial commit, three over-long subjects and fourteen empty bodies without rewriting them; the `.gitignore` gaps and local paths it found were fixed in a separate privacy commit, and no published history was rewritten.

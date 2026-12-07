# 贡献指南

感谢参与 MediaL。MediaL 是一个使用 GTK4 + Vala 编写、以 GStreamer 为播放内核的 Linux 多媒体播放器，采用 GPL-3.0-or-later 许可证。

## 开始之前

先阅读：

- [docs/README.md](docs/README.md)：文档索引与阅读顺序
- [docs/CODING_STYLE.md](docs/CODING_STYLE.md)：Vala/GTK/GStreamer/Meson 规范
- [docs/GIT_WORKFLOW.md](docs/GIT_WORKFLOW.md)：分支、提交、评审、标签与发布
- [docs/BUILD.md](docs/BUILD.md)：依赖、构建与安装
- [docs/TESTING.md](docs/TESTING.md)：测试分层与验收门禁

## 开发与验证

```sh
meson setup build --prefix=/usr/local
meson compile -C build
meson test -C build --print-errorlogs
```

运行构建目录中的应用：

```sh
GSETTINGS_SCHEMA_DIR="$PWD/build/data" ./build/src/medial
```

视频输出需要系统运行时插件 `gtk4paintablesink`（Arch/CachyOS 包名 `gst-plugin-gtk4`）。完整的依赖、干净构建、性能基准与 DESTDIR 安装演练见 [docs/BUILD.md](docs/BUILD.md) 和 [docs/TESTING.md](docs/TESTING.md)。

提交前至少保证干净构建与 `meson test` 通过；涉及播放、硬解、seek、UI 或安装的改动还需按 TESTING 记录对应的真机证据。

## 分支与提交

- 从最新 `main` 创建短期分支：`<type>/<kebab-topic>`，例如 `fix/seek-stale-position`、`docs/git-workflow`。
- 提交信息遵循 [Conventional Commits](docs/GIT_WORKFLOW.md#2-提交信息)：`<type>(<scope>): <summary>`，英文祈使句，标题不超过 72 字符。
- 一个提交只做一件事；正文写清楚动机、改动与验证命令/结果。
- 通过 PR 合并；`main` 禁止 force push，不得改写已发布历史或移动已发布标签。
- 可选的提交模板：`git config --local commit.template .gitmessage`（只影响当前克隆）。

## 文档与翻译

- 用户可见字符串以英文为源语言，通过 gettext 提供 `zh_CN`；新增含 `_()` 的文件要同步 `po/POTFILES.in`，并跑 `msgfmt --check`。
- 文档改动保持中文正文与 `## English summary` 一致；新增文档要更新 [docs/README.md](docs/README.md) 的索引（由文档维护任务负责）。
- 架构取舍新增 ADR，追加到 [docs/DECISIONS.md](docs/DECISIONS.md)，不覆盖历史决策。

## 隐私与安全

- 不得提交密钥、令牌、SSH 私钥、密码、真实邮箱/用户名、内网地址或本机绝对路径；示例使用 `build/`、`/tmp/opencode/...` 或 `<placeholder>`。
- 不提交构建产物、QA 日志、截图、测试媒体或 `.opencode/` 等本地状态；仅本机使用的忽略项写入 `.git/info/exclude`。
- 发现安全漏洞不要开公开 issue，按仓库根目录 `SECURITY.md` 的流程私下报告；隐私处理规则见 `PRIVACY.md`。
- 个人贡献者建议使用 GitHub noreply 邮箱作为提交身份，避免公开真实邮箱。

## 许可证

MediaL 以 **GPL-3.0-or-later** 发布。源文件使用 SPDX 头：

```text
SPDX-FileCopyrightText: 2026 MediaL contributors
SPDX-License-Identifier: GPL-3.0-or-later
```

提交即表示同意以同一许可证分发你的贡献。不要复制上游播放器的实现代码；参考架构或交互时保留来源说明。

---

## English summary

Contributions are welcome under GPL-3.0-or-later. Read the documentation index, coding style, Git workflow, build and testing guides first. Build with `meson setup build --prefix=/usr/local`, `meson compile -C build` and verify with `meson test -C build --print-errorlogs`. Create short-lived `<type>/<kebab-topic>` branches from `main` and use Conventional Commits with an English imperative subject of at most 72 characters; explain motivation, change and verification in the body. Merge through pull requests; never force-push or rewrite published `main` history, and never move published tags. User-visible strings are English with a complete `zh_CN` gettext catalog; update `po/POTFILES.in` and run `msgfmt --check`. Never commit secrets, tokens, private keys, real email addresses or usernames, internal hosts, machine-specific absolute paths, build outputs, QA logs or local state. Report vulnerabilities privately as described in `SECURITY.md`; privacy rules are in `PRIVACY.md`. Use a noreply address for personal commits. Contributions are accepted under GPL-3.0-or-later with SPDX headers; do not copy upstream player implementations.

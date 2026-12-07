# MediaL 编码规范

> 状态：基线（v0.1）
> 日期：2026-12-06
> 适用：Vala、Meson、GSettings、CSS、文档、提交信息
> 关联：[ARCHITECTURE.md](ARCHITECTURE.md)、[DECISIONS.md](DECISIONS.md)

---

## 1. 文件头与许可证

每个源文件、脚本、数据文件（能放注释的）必须有：

```vala
/*
 * SPDX-FileCopyrightText: 2026 MediaL contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
```

- 不写“All rights reserved”之类与 GPL 冲突的声明。
- 引用第三方片段必须单独审计许可证、保留版权、在提交说明与 `NOTICE`/注释中标注来源；**默认禁止复制上游实现代码**。
- `.desktop.in`、`.metainfo.xml`、GSettings XML 使用 XML/desktop 注释形式的 SPDX（如已有约定则保持一致）。

---

## 2. Vala 格式

| 项目 | 规则 |
| --- | --- |
| 缩进 | 4 空格，不使用 Tab（`.editorconfig` 已配置） |
| 行宽 | 建议 ≤ 100 列；不强制断行，但避免超长链式调用 |
| 空行 | 逻辑块之间 1 行；文件末尾 1 个换行 |
| 括号 | 左括号与语句同行（K&R），如 `if (x) {` |
| 空格 | `if (`、`for (`、`while (`；函数调用 `foo (x)`；类型 `Foo?` |
| 命名 | 类型/枚举值 `PascalCase`；方法/变量/属性 `snake_case`；常量 `UPPER_SNAKE_CASE` |
| 可见性 | 默认 `private`；公开 API 显式 `public`；内部模块用 `internal` 需谨慎 |
| 命名空间 | 公共类型放 `namespace MediaL`；不把实现细节暴露为全局符号 |
| 文件命名 | 小写连字符：`player-controller.vala`、`main-window.vala` |
| 注释 | 公共 API 用 Valadoc `/** ... */`；复杂算法写“为什么”，不复述代码 |

示例：

```vala
public class PlaylistModel : GLib.Object, GLib.ListModel {
    private GLib.ListStore store;

    public PlaylistModel () {
        store = new GLib.ListStore (typeof (MediaInfo));
    }

    public uint get_n_items () {
        return store.get_n_items ();
    }
}
```

---

## 3. 类型与 API 设计

- **接口优先**：UI 依赖 `PlayerController`，不依赖 `GstPlayerController` 具体类型。
- 公开 API 只暴露 MediaL 类型/GLib 基础类型；不把 `Gst.ClockTime`、`Gst.Element`、`Gst.Play.Play` 泄漏到 `ui`。
- 时间统一 `int64` 微秒；布尔用 `bool`；音量/倍率用 `double` 并明确范围。
- 值对象优先不可变/只读；`MediaInfo` 的 `uri` 只读。
- 枚举新增值要考虑向后兼容；UI 的 `switch` 必须有 `default` 或覆盖全部值。
- 信号命名用过去式/事实：`state_changed`、`error_occurred`、`items_changed`；命令用动词：`open`、`play`、`seek`。
- 属性 getter 返回 owned 值时要显式 `owned get`（Vala 0.56 要求），避免所有权警告。

---

## 4. 错误处理

- 使用 `PlayerErrorInfo` + `PlayerErrorCode` 作为 UI 可见错误；`GLib.Error` 只在后端内部传播。
- 不吞掉错误：至少 `GLib.warning`/`GLib.debug`，但不要在正常取消路径刷 warning。
- 错误消息写“发生了什么 + 怎么办”，不直接展示 GStreamer 原始错误。
- 可恢复错误必须提供恢复动作；不可恢复错误提供“复制诊断/打开其他”。
- 不使用 `assert` 处理用户输入/媒体错误；断言只用于编程错误。
- 异步方法用 `async`/`yield`（Vala 0.56），捕获 `GLib.Error` 并区分取消。

---

## 5. 内存与所有权

- 优先使用 GObject 引用计数与 Vala 所有权；不手工 `free` GObject。
- 返回内部对象时明确 `owned`/`unowned`；不要把 `unowned` 引用存到生命周期更长的字段。
- 信号回调捕获 `this` 时注意对象生命周期；退出时断开后端信号。
- 大缓冲区/视频帧不复制；通过 `Gdk.Paintable`/`GstSample` 传递，按后端要求映射。
- 容器/数组返回 owned 时使用 `owned get` 或返回副本，避免悬垂。

---

## 6. 线程与异步

- 所有 GTK 调用主上下文；GStreamer 回调必须编组（`SignalAdapter`/`GLib.Idle`）。
- 不在主循环做同步 I/O、`join`、长时间锁等待。
- 后台任务用 `GLib.Task`/`GTask` 或 GStreamer 自己的线程；结果回主上下文。
- UI 更新节流：位置/缓冲最多 4–10 次/秒；不逐帧刷新标签。
- 退出顺序遵循 ARCHITECTURE 4.2；不在回调中销毁窗口。

---

## 7. GTK4 规范

- 只用标准控件与 CSS class；不自绘播放器皮肤。
- 使用 `Gtk.Builder`/`.ui` 或代码均可；字符串必须可提取（`.ui` 用 translatable，代码用 `_()`）。
- 动作统一 `Gio.SimpleAction` + `Gtk.Actionable`/`Gtk.ShortcutController`；不在控件里散落按键处理。
- 图标按钮必须有 tooltip + accessible label；不用纯图标表达唯一状态。
- 不硬编码颜色/字体大小；使用主题 class（`dim-label`、`title-*`、`numeric`）。
- 列表用 `GListModel` + `ListView` + `SignalListItemFactory`；不在 `bind` 中做重计算。
- 自动隐藏/动画尊重 `gtk-enable-animations`；焦点在控件时不隐藏。
- 窗口状态通过 `Settings` 保存，不直接读写配置文件。

---

## 8. GStreamer 规范

- `Gst.init` 先于 GTK；sink 创建在主线程。
- 默认 `AUTO` 硬解；不硬编码 VA/NVDEC/V4L2 元素名到主管线。
- 不把 `autovideosink` 作为嵌入回退；缺 `gtk4paintablesink` 走错误提示/音频模式。
- 使用 `GstPlay` + `SignalAdapter`；不直接轮询 bus。
- 错误映射到 `PlayerErrorInfo`；保留原始 details 供诊断。
- 运行中硬解失败只降权失败元素，重试一次；不全局禁用 VA。
- 退出前 `stop()`、断开信号、释放 sink/player。
- 调试用 `GST_DEBUG`，默认不输出完整用户路径。

---

## 9. Meson 规范

- 顶层 `meson.build` 负责项目、`conf`/`config_conf`、`app_id`、gettext；子目录只声明本模块源文件。
- 模块源文件变量：`core_sources`、`settings_sources`、`library_sources`、`ui_sources`，由 `src/meson.build` 汇总。
- 依赖在 `src/meson.build` 集中声明：`gio_dep`、`gtk_dep`、`gst_dep`、`gst_play_dep`。
- 新增源文件必须同时更新对应 `meson.build` 与 `po/POTFILES.in`（若含 `_()`）。
- 不把生成文件提交到仓库；`config.vala` 由 `configure_file` 生成。
- 构建选项保持最小；需要新选项时写默认值并更新 BUILD。
- 安装路径使用 `get_option('datadir')`/`get_option('localedir')`，不硬编码 `/usr`。

---

## 10. gettext 规范

- 英文源字符串；用户可见文本 `_()`；复数 `ngettext()`。
- 不拼接句子；动态内容用 `printf` 占位符。
- 省略号用 `…`；错误写“原因 + 动作”。
- 字符串前一行 `// TRANSLATORS: ...` 说明上下文（如需要）。
- 新增含 `_()` 的文件同步 `POTFILES.in`；跑 `msgfmt --check`。
- 不翻译品牌名 `MediaL`；技术名词（VA-API、GStreamer、DMABuf）保留。
- 详细流程见 [I18N.md](I18N.md)。

---

## 11. 测试规范

- 纯函数/模型/设置优先单测；UI 通过接口注入假播放器。
- 无头测试用 `fakesink`，不依赖显示器/GPU。
- 新增硬解逻辑必须有选择/回退测试或手工证据。
- 测试进程设 `GSETTINGS_BACKEND=memory`，不污染用户配置。
- 大文件不进仓库；用脚本生成或外部路径。
- 测试命名 `test_<subject>_<behavior>`；断言失败信息可定位。

---

## 12. 提交规范

采用 Conventional Commits 风格：

```text
<type>(<scope>): <short summary>

<body: why, what changed, verification>

Refs: #issue
```

类型：`feat`、`fix`、`perf`、`docs`、`build`、`test`、`refactor`、`chore`、`ci`、`revert`、`i18n`、`merge`。
范围：`core`、`ui`、`library`、`settings`、`backend`、`data`、`po`、`build`、`tests`、`docs`、`repo`、`release`。

完整的分支命名、评审/合并、标签发布、仓库属性与历史审计规则见 [GIT_WORKFLOW.md](GIT_WORKFLOW.md)。

要求：
- 一个提交只做一件事；不混入无关格式化/重命名。
- 提交前跑干净构建与相关测试；提交说明写验证命令。
- 不 `git add -A` 混入构建产物/临时文件；只添加本任务文件。
- 共享 worktree 遇 `index.lock` 时等待/重试，不删除他人锁。
- 不提交大媒体文件、`build/`、`.opencode/`、临时日志。

---

## 13. 评审清单

- [ ] 是否遵守模块依赖规则（core 无 GTK，ui 无 Gst）？
- [ ] 是否只依赖 `PlayerController`/模型接口，而非具体后端？
- [ ] 线程/主上下文是否正确？退出顺序是否安全？
- [ ] 错误是否分类、可操作、不吞掉？
- [ ] 硬解是否默认 AUTO、可关闭、失败只回退一次？
- [ ] 新字符串是否 `_()` 且进 POTFILES？`zh_CN` 是否完整？
- [ ] 图标按钮是否有 tooltip/accessible label？键盘可达？
- [ ] 是否硬编码颜色/路径/元素名？
- [ ] 是否复制了上游代码？SPDX/许可证是否完整？
- [ ] Meson/POTFILES/schema/README 是否同步？
- [ ] 干净构建与相关测试是否通过？证据是否写入提交/PR？

---

## English summary

MediaL uses 4-space Vala with `snake_case` members and `PascalCase` types, SPDX GPL-3.0-or-later headers, and Valadoc for public APIs. The public contract exposes only MediaL/GLib types; GStreamer and GTK stay behind module boundaries. Errors use the backend-neutral `PlayerErrorInfo` model. Memory follows Vala/GObject ownership with explicit `owned get` where needed. All GTK work stays on the main context and GStreamer callbacks are marshalled. GTK code uses standard widgets/classes, actions and `Gtk.ShortcutController`; GStreamer code defaults to automatic hardware decoding, explicit `gtk4paintablesink`, one demote-and-retry fallback and a safe shutdown order. Meson sources/dependencies are centralized per module. Commits follow Conventional Commits, add only task files, and include verification evidence; the full branch, review, tag and release rules are in GIT_WORKFLOW.md. Copying upstream implementation code is prohibited.

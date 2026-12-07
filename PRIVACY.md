# MediaL 隐私说明

> 状态：v0.1
> 日期：2026-12-07
> 关联：[SECURITY.md](SECURITY.md)、[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)、[docs/UI_DESIGN.md](docs/UI_DESIGN.md)

MediaL 是本地优先的桌面媒体播放器。本说明覆盖 MediaL 0.1.x 应用本身，不覆盖 GitHub、发行版仓库、桌面环境或第三方 GStreamer 插件的行为。

## 1. 数据收集

MediaL **不收集遥测、使用统计、崩溃报告或广告标识符**，不包含分析/追踪 SDK，也不会在后台连接网络或检查更新。应用只在用户明确操作时读取本地媒体、外挂字幕或打开帮助链接。

## 2. 本地存储的数据

MediaL 不建立媒体库索引，不扫描用户目录，不上传媒体，也不下载封面或在线元数据。它只在本地保存以下状态：

| 数据 | 位置 | 用途 | 隐私说明 |
| --- | --- | --- | --- |
| 偏好设置（音量、静音、倍速、硬解开关、语言、窗口尺寸/最大化、播放列表可见性、字幕/音轨选择、续播开关） | GSettings schema `io.github.medial.MediaL`，dconf 路径 `/io/github/medial/MediaL/` | 恢复用户偏好 | 一般为设备偏好，不含账号信息 |
| 最近打开的文件 | GSettings 键 `recent-files`（URI 列表，最多 10 项） | “最近文件”菜单 | 可能包含本地文件名和路径 |
| 上次使用的文件夹 | GSettings 键 `last-folder` | 文件选择器的起始目录 | 可能包含本地路径 |
| 续播位置 | `$XDG_DATA_HOME/medial/positions`（默认 `~/.local/share/medial/positions`） | 按媒体 URI 的 SHA-256 哈希保存位置（微秒） | 文件不含明文 URI；哈希不能直接还原路径 |
| 截图 | 用户图片目录（`XDG_PICTURES_DIR`，通常 `~/Pictures`） | 用户主动截图 | 仅由用户操作生成，内容由用户控制 |
| 播放列表 | 仅当前进程内存（`GListModel`） | 播放队列 | 关闭应用后不保留 |

媒体标签、时长和轨道信息由本地 GStreamer 解码器读取。MediaL 自身不发起网络请求；如果用户显式打开网络 URI（取决于系统安装的 GStreamer 协议插件），播放器会按该 URI 读取媒体，这属于用户主动操作，不是遥测。

## 3. 清除本地数据

```sh
# 清除全部 MediaL 设置与最近文件（dconf 后端）
dconf reset -f /io/github/medial/MediaL/

# 只清除最近文件（保留其他设置）
gsettings reset io.github.medial.MediaL recent-files

# 删除续播位置
rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/medial/positions"

# 删除自己保存的截图（文件名形如 MediaL_2026-12-07_12-00-00.png）
rm -f "$(xdg-user-dir PICTURES)"/MediaL_*.png
```

卸载 MediaL **不会**自动删除上述用户数据；需要时按上面的命令清理。若使用非 dconf 的 GSettings 后端（例如测试用的 `keyfile`），请按该后端的存储位置清理。

## 4. 日志与诊断

MediaL 默认不写日志文件。用户自行设置 `GST_DEBUG`、`MEDIAL_DEBUG_LAYOUT` 等环境变量时，GStreamer 或应用会把诊断信息输出到终端或用户重定向的文件，其中可能包含媒体路径、标题、窗口坐标或设备信息。分享日志前请删除这些内容，只保留复现所需的行。

当前文档中的 `docs/benchmarks/` 只保留通用环境版本和聚合数据；示例使用 `/home/user`、`/tmp` 等占位符，不包含真实用户名、主机名或绝对家目录路径。已发布历史中的旧路径无法在不重写历史的情况下删除，详见提交说明。

## 5. 仓库与文档

- 测试和文档示例使用 `/home/user`、`/tmp` 等占位符，不使用真实账号。
- 构建/测试命令使用 `$(git rev-parse --show-toplevel)` 或仓库相对路径，不写死本机目录。
- 不得提交密钥、令牌、SSH 私钥、真实邮箱/用户名或用户媒体。发现此类内容请按 [SECURITY.md](SECURITY.md) 私下报告，不要在公开 issue 粘贴。
- 截图/录屏、日志、测试产物和本地媒体样本已被 `.gitignore` 排除；需要作为文档证据提交的截图应确认不含个人信息。

## 6. 第三方组件

MediaL 依赖系统提供的 GTK4、GStreamer、PipeWire 和编解码器。这些组件可能读取媒体文件或在用户打开网络 URI 时联网；它们的数据处理受各自项目与发行版策略约束，不属于 MediaL 的遥测。

## 7. 变更

本说明随版本更新；涉及数据收集或存储位置的重大变更会在发布说明中注明。

## English summary

MediaL collects no telemetry, analytics, crash reports or advertising identifiers and makes no background network requests. Preferences, the last folder and up to 10 recent media URIs are stored in GSettings (`/io/github/medial/MediaL/`); resume positions are stored as SHA-256-hashed URIs in `$XDG_DATA_HOME/medial/positions`. Screenshots are written only on user request to the Pictures directory, and the playlist is memory-only. Clear data with `dconf reset -f /io/github/medial/MediaL/`, `gsettings reset io.github.medial.MediaL recent-files`, and by deleting the positions file and `MediaL_*.png` screenshots; uninstalling does not remove user data. Logs are opt-in via environment variables and may contain paths, so redact them before sharing. Report exposed credentials or personal data privately as described in SECURITY.md.

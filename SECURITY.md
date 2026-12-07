# MediaL 安全策略

> 状态：v0.1
> 适用版本：0.1.x
> 关联：[PRIVACY.md](PRIVACY.md)、[docs/TESTING.md](docs/TESTING.md)、[docs/BUILD.md](docs/BUILD.md)

MediaL 是一个本地优先的 GTK4/GStreamer 媒体播放器。本文说明如何私下报告安全问题、哪些问题属于项目范围，以及维护者的处理方式。

## 1. 支持的版本

| 版本 | 安全更新 |
| --- | --- |
| 0.1.x | 是 |
| 更早的预发布提交 | 否 |

未发布的开发分支和提交不承诺安全支持；修复会先进入受支持版本，再按发布流程更新。

## 2. 私下报告漏洞

请优先使用托管仓库的 **Security → Advisories → Report a vulnerability**（GitHub Security Advisory）私下报告。在修复发布前，请勿在公开 issue、讨论区或社交媒体披露细节。

报告建议包含：

- MediaL 版本或提交哈希（`medial --version` 或 `git rev-parse HEAD`）；
- 发行版、桌面会话（Wayland/X11）、GTK 与 GStreamer 版本；
- 复现步骤、最小样例和实际/预期结果；
- 影响评估与已知缓解措施。

**不要在报告中附带**密钥、令牌、SSH 私钥、真实邮箱、用户名、绝对家目录路径或用户媒体文件。如需日志，请先删除本机路径、主机名、媒体标题等个人数据，只保留复现所需的行。

## 3. 范围

范围内：

- MediaL 自身代码（`src/`、`tests/`、`po/`、`data/`）；
- 构建、安装和打包规则；
- desktop/AppStream 元数据、GSettings schema；
- 文档中可能导致不安全配置或泄露隐私的说明。

不在范围内（仍欢迎告知，但请同时报告给对应上游）：

- GStreamer、GTK、GLib、显卡驱动和编解码器漏洞；
- 发行版打包、Flatpak runtime 或第三方插件的问题；
- 缺少 `gtk4paintablesink` 等运行时依赖（这是依赖/安装问题，不是安全漏洞）；
- 物理接触、已 root 的设备或用户自行安装的恶意插件。

## 4. 处理与披露

维护者会尽力在 7 天内确认收到，并在修复可用后与报告者协调披露时间。时间线取决于严重性和上游依赖。修复完成后会在发布说明中注明，必要时分配 CVE。

我们支持合法的安全研究，但请避免隐私侵犯、服务中断、数据破坏和超出必要范围的测试。发现仓库中意外提交的个人信息或凭证时，也请按本文私下报告，不要在公开 issue 粘贴内容。

## English summary

Report vulnerabilities privately through GitHub Security Advisories on the MediaL repository; do not open a public issue before a fix is available. Include the version/commit, environment, reproduction steps and impact, but never attach credentials, tokens, private keys, real email addresses, personal paths or user media. Supported versions: 0.1.x. GStreamer, GTK, driver and codec issues belong upstream (please tell us as well). We aim to acknowledge within 7 days and coordinate disclosure after a fix. Report accidentally committed personal data or credentials privately too.

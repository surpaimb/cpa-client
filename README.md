# CPA Client · AI 编程工具一键配置助手

**一个 Key，配置你的 AI 编程工具。** 先核对网关地址，再填入该站点的客户端 Key，勾选工具并点击「一键配置」。可自动匹配模型、同步列表、单独恢复原配置。

Windows 和 macOS 支持 Codex 桌面端、Codex CLI 和 Claude Code。OpenCode、OpenClaw 和 Pi 为预览功能。

**Key 从哪里来？** 请在你使用的网关控制台创建客户端 Key，或联系该网关管理员。安装包不提供模型额度。使用其他服务时，请先选择对应的服务商或填写自定义地址，再输入该服务商的 Key。

[下载客户端](https://cpa.aishui.ren/) · [使用说明](#首次配置-codex) · [站长接入指南](docs/provider-setup.md)

## 下载

**[下载 CPA 客户端](https://cpa.aishui.ren)**

下载页会自动识别 Windows 和 macOS，标出当前系统。也可以手动选择另一个平台的安装包。

| 平台 | 安装方式 |
| --- | --- |
| Windows x64 | 下载 EXE，运行安装程序。缺少 WebView2 时，安装器会联网自动补装。 |
| macOS 12+ · Apple 芯片和 Intel | 打开 DMG，将 CPA 拖入「应用程序」，推出磁盘映像后再打开。 |

[发行说明](https://github.com/surpaimb/cpa-client/releases/latest) · [SHA-256 校验值](https://cpa.aishui.ren/downloads/SHA256SUMS.txt)

Windows 安装包未签名，macOS 应用使用本地临时签名，未经 Apple 公证。系统可能会提示发布者未知或阻止打开。

## 选择服务商

从 v0.2.9 起，Windows 和 macOS 都可以直接选择服务商。v0.2.8 仍需手动修改地址。

| 服务商 | API 地址 |
| --- | --- |
| CPA（默认） | `https://cpa.aishui.ren/v1` |
| [EtherGate](https://ethergate.cn/) | `https://ethergate.cn/v1` |
| [88API](https://88api.ai/keys) | `https://api.88api.net/v1` |
| [无限星河](https://infistar.cc/keys) | `https://infistar.cc/v1` |

预设只提供地址，不附带 Key 或额度。可用工具和模型取决于服务商支持的协议、账号权限和本机版本。也可以选择「自定义」填写其他兼容网关的地址。添加预设不改变已有配置。切换地址会清空尚未保存的 Key 和本次勾选，仅允许复用同一地址的凭据。每个工具按自己已保存的地址和 Key 同步模型。

**使用 EtherGate（开发版，v0.2.9 安装包尚未包含此修复）**。选择 EtherGate，填入该平台的 Key，勾选 Codex 和 Claude Code。客户端自动处理两个工具的不同接口。即使还没安装 Codex，也可以先同步模型。Claude Code 当前使用 EtherGate 的 DeepSeek Flash，需有对应模型权限。详见[接入说明](docs/provider-setup.md#ethergate)。

**只把 Claude Code 切到 88API，保留 Codex 使用 CPA**。选择 88API，填写该站点的 Key，只勾选 Claude Code，点「一键配置」并核对地址和工具名称。完成后重启 Claude Code。Codex 继续使用原配置。要撤销切换，点击 Claude Code 右侧的恢复图标，核对目标为 CPA 后确认。

服务商切换会加密备份所选工具的配置和凭据。每次恢复退回上一层，最后一层才是接入前的配置。每个工具最多保留 12 次切换记录，达到上限时会提示先恢复。若切换后配置被外部改动，客户端会暂停恢复以免覆盖。更换同一地址的 Key 不会新增服务商切换记录。

## 首次配置 Codex

1. CPA 启动时会检测 Codex。未检测到时，点击「安装 Codex」打开 [OpenAI 官方指南](https://developers.openai.com/codex/quickstart/)，安装支持命令认证和自定义模型目录的新版 Codex 后点击重新检测。也可先勾选 Codex 进行预配置。
2. 默认地址为 `https://cpa.aishui.ren/v1`。先核对所选服务商的地址，再输入该服务的客户端 Key。请勿输入 ChatGPT 登录凭据、上游密钥或管理密钥。
3. 确认勾选 Codex，点击「一键配置」。配置完成后，完全退出并重启 Codex，**新建会话**。
4. 默认优先选择 `gpt-6.3-astra`。如果这把 Key 没有该模型，客户端会选用返回的首个可见模型。点击模型名称可以查看列表。

配置生效后，所选工具的模型请求会发往上述网关。请确认你有权将当前项目的相关内容发送给该服务。安装包和源码均不附带可用 Key。

## 把 Claude Code 加入现有配置

CPA 启动时会检查 Codex 和 Claude Code。未检测到的工具可以从「更多工具」展开。首次使用时输入 Key，配置成功后输入区自动收起。「已保存」表示有本机记录，验证通过后才会显示「已连接 CPA」。点击状态可更换 Key，点击齿轮可打开设置。

1. 已用 CPA 配置过 Codex 时，直接勾选 Claude Code。保持地址不变、留空 Key，点击「一键配置」。即使 Codex 也勾选了，这次操作也只新增 Claude Code。
2. 完全退出并重启 Claude Code。在「查看模型」中可核对每个工具使用的网关和模型。Claude Code 和 Codex 分别保存自己的凭据。新地址需要该服务商的 Key。
3. 如需撤销，点「恢复原配置」，选择 Claude Code 并确认。取消勾选仅改变本次操作范围。更换 Key 时请检查勾选范围，所有勾选的工具都会尝试应用新 Key。

Claude Code 使用 `CLAUDE_CONFIG_DIR/settings.json`，默认目录为 `~/.claude`。CPA 通过 `apiKeyHelper` 提供凭据，保留原有权限等无关设置。检测到已有认证助手、网关、认证变量或接管字段被外部修改时会暂停写入。使用自定义目录时，两个应用需使用同一个 `CLAUDE_CONFIG_DIR`。请检查终端及项目中是否存在覆盖用户设置的环境变量。

## 预览版新增 OpenCode、OpenClaw 和 Pi

如果已经接入 Codex 或 Claude Code，保持原地址和折叠的 Key，勾选新工具并点击「一键配置」。即使原来的工具处于勾选状态，本次也只会添加新工具。未检测到的工具可在「更多工具」中选择。CPA 不代装这些工具。

| 工具 | 配置和认证 | 注意事项 |
| --- | --- | --- |
| OpenCode 1.x | 在 `~/.config/opencode/opencode.json` 写入供应商和默认模型，配套 `plugins/aishui-cpa.js` 在请求时获取凭据。 | 首次启用插件时，OpenCode 可能需要联网安装其官方插件依赖。已有 JSONC、自定义配置路径或 V2 声明时暂停写入。 |
| OpenClaw | 在 `~/.openclaw/openclaw.json` 配置默认模型、供应商和本机 `exec` 凭据助手。 | 已有限制模型的白名单时保留原设置并提示检查。请先在本机验证。远程网关无法直接运行本机的凭据助手。 |
| Pi | 在 `~/.pi/agent/models.json` 合并模型和凭据命令，在同目录的 `settings.json` 设定默认供应商与模型。 | 同步及恢复同时检查两个文件。 |

三个工具分别识别 `XDG_CONFIG_HOME`、`OPENCLAW_STATE_DIR` 和 `PI_CODING_AGENT_DIR`。如有自定义目录，CPA 和对应工具应使用同一设置。配置完成后重启工具并新建会话。工具启动或发送请求时调用已安装的 CPA，退出托盘不影响取用凭据。切换回原服务时在「恢复原配置」中只选要撤销的工具。

### 网关要求

下表列出各工具所需的接口。v0.2.9 增加了服务商快捷链接和部分网关的备用检测方式，详见[协议、测试范围与限制](docs/provider-setup.md)。

| 工具 | 所需接口和选模方式 |
| --- | --- |
| Codex | 使用 Responses、`GET /v1/models` 和带 `client_version` 的 Codex 模型目录。 |
| Claude Code | 从 `GET /v1/models` 选出候选，依次尝试最多四个，优先 Sonnet 及其他 Claude 模型。用固定短文本调用 `POST /v1/messages/count_tokens`，将首个通过检查的模型设为默认及三个模型别名。实际对话需要 `POST /v1/messages`。 |
| OpenCode、OpenClaw、Pi | 从 `GET /v1/models` 同步模型，过滤常见的非聊天模型，优先使用 `gpt-6.3-astra`。对话要求网关支持 `POST /v1/chat/completions` 和流式输出。列表中的每个模型是否可用取决于上游的协议支持。 |

Claude Code 的 API URL 要以 `/v1` 结尾。普通网关写入 Claude Code 时会去掉末尾的 `/v1`，保留自定义路径前缀。EtherGate 使用[独立 Messages 路径](docs/provider-setup.md#ethergate)。配置检查不生成模型回复，实际对话还取决于上游可用性。配置失败时可单独重试该工具。

## 接口地址与自动更新

从 v0.2.8 起，Windows 和 macOS 首页左上角会显示当前安装的版本。点击版本号即可检查更新。发现新版后可以选择「稍后」或「安装并重启」。检查失败时可直接重试。检查更新无需填写 Key。

- 点击服务商旁的齿轮打开设置，v0.2.8 可点击 API Key 旁的地址。可填 HTTPS 地址，HTTP 仅支持本机回环地址。只填域名时自动补上 `/v1`。不要在 URL 中填写账号、密钥、查询参数或片段。
- 更换地址会清空本次输入。确认地址属于可信服务后再使用对应的 Key，验证并点击「一键配置」才会替换现有配置。旧地址和 Key 在此之前仍有效。使用「恢复默认」可切回默认网关。
- 从 v0.2.5 起，默认启动后及每 6 小时检查稳定版。空闲时自动校验、安装并重启 CPA。设置中可以关闭自动安装，手动点击「检查更新」后再选「安装并重启」。正在编辑时会暂缓安装。v0.2.4 及更早版本需先手动安装一次新版。
- 更新只访问官网，不使用用户配置的 API 地址或 Key。客户端校验 Ed25519 签名、版本号和对应平台的 SHA-256，拒绝降级。Windows 需安装到默认目录，Mac 需从可写的应用程序目录启动。更新签名与操作系统的代码签名、公证相互独立。

## 同步与恢复

| 操作 | 结果 |
| --- | --- |
| 关闭已配置的 CPA 窗口 | 留在 Windows 托盘或 Mac 菜单栏，每 30 分钟同步模型。 |
| 退出 CPA | 暂停自动同步，已接入的工具保留当前配置。重新打开 CPA 时会补同步。 |
| 点击「恢复原配置」并确认 | v0.2.9 起优先恢复所选工具的上一家服务商。恢复到接入前时，清除该工具对应的 CPA 凭据和模型目录。完成后重启相应工具。 |

**移动或卸载 CPA 前请先恢复所有工具的原配置。** 已接入的工具会按安装路径调用 CPA 获取凭据。请避免同时用其他配置器修改同一供应商，遇到冲突时 CPA 会暂停写入。

客户端在 `CODEX_HOME`（默认 `~/.codex`）中更新 `config.toml`，不会把 CPA Key 写进该文件，也不会替换用户的 `auth.json`。Windows 使用当前用户的 DPAPI 保护凭据，macOS 使用登录钥匙串保护加密密钥。恢复本地配置不会撤销服务端的 Key。

## 源码与构建

- [Windows 构建与测试](README-Windows.md) · Tauri 2、Rust 和 React，入口在 `src-tauri/` 和 `src/`。
- [macOS 构建与测试](README-macOS.md) · SwiftUI、AppKit 和 C++，入口在 `macos/`。
- [下载页源码与本地预览](site/) · 静态页面位于 `site/downloads/`，无需构建。
- [发布新版与自动同步](site/sync/) · 推送 `vX.Y.Z` 标签后，[GitHub Actions](https://github.com/surpaimb/cpa-client/actions/workflows/release.yml) 自动构建两端安装包、发布 Release 并验证官网同步结果。
- [源码来源和第三方声明](PROVENANCE.md) · [Windows 依赖声明](scripts/windows/THIRD-PARTY.txt) · [toml++](macos/vendor/tomlplusplus-LICENSE) · [CC Switch](third_party/cc-switch/LICENSE) · [配置适配和图标来源](third_party/cc-switch/ADAPTATIONS.md)

本项目从 [CPA Cloud](https://github.com/surpaimb/cpa-cloud) 的员工配置工具独立发布。客户端可以连接兼容的 CLIProxyAPI 网关。用户无需另行部署 CPA Cloud。

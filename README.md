# CPA Client · AI 编程工具一键配置助手

**一个 Key，配置你的 AI 编程工具。** 先核对网关地址，再填入该站点的客户端 Key，勾选工具并点击「一键配置」。可自动匹配模型、同步列表、单独恢复原配置。

Windows 和 macOS 支持 Codex 桌面端、Codex CLI、Claude Code 和 Hermes Agent。OpenCode、OpenClaw 和 Pi 为预览功能。

**v0.2.13 更新**　修复 EtherGate 的 Codex 模型目录同步和 Claude Code 消息地址。查看 [EtherGate 接入说明](docs/provider-setup.md#ethergate)。

**v0.2.12 工具预览**　[20 款工具对照表和 WorkBuddy 操作步骤](docs/tools-preview.md)。新增 14 项默认不勾选，可在「更多工具」里搜索。部分工具在本机配置文件中明文保存 Key，需要确认后才写入。详见[本版验证范围](docs/tools-preview.md#对照表)。

**Key 从哪里来？** 请在你使用的网关控制台创建客户端 Key，或联系该网关管理员。安装包不提供模型额度。使用其他服务时，请先选择对应的服务商或填写自定义地址，再输入该服务商的 Key。

[下载客户端](https://cpa.aishui.ren/) · [图文教程](#图文教程) · [添加 Claude Code](#把-claude-code-加入现有配置) · [接入 Hermes](#接入-hermes-agent) · [恢复原配置](#同步与恢复) · [站长接入指南](docs/provider-setup.md) · [合作生态](https://cpa.aishui.ren/partners/) · [申请合作](https://cpa.aishui.ren/partners/#apply)

## 下载

**[下载 CPA 客户端](https://cpa.aishui.ren)**

官网首页、GitHub 的独立 EXE 和 DMG 以及自动更新均使用通用版，不发送渠道统计。自 v0.2.10 起，通过推广链接下载的渠道版会在安装后首次成功打开窗口时，向 CPA 官网发送一次空请求，路径只含渠道代号、操作系统和版本。无需额外确认，不发送 Key、工具配置或设备编号。可从渠道页直接切换到通用版。

统计按系统用户在本地去重，离线时不重试。已识别的升级和重复启动不会再计数。清除应用数据或在多个系统用户下使用可能影响统计，首次启动次数不等于独立人数。渠道压缩包仅供镜像站分发。

下载页会自动识别 Windows 和 macOS，标出当前系统。也可以手动选择另一个平台的安装包。

| 平台 | 安装方式 |
| --- | --- |
| Windows x64 | 下载 EXE，运行安装程序。缺少 WebView2 时，安装器会联网自动补装。 |
| macOS 12+ · Apple 芯片和 Intel | 打开 DMG，将 CPA 拖入「应用程序」，推出磁盘映像后再打开。 |

[发行说明](https://github.com/surpaimb/cpa-client/releases/latest) · [SHA-256 校验值](https://cpa.aishui.ren/downloads/SHA256SUMS.txt)

Windows 安装包未签名，macOS 应用使用本地临时签名，未经 Apple 公证。系统可能会提示发布者未知或阻止打开。

## 图文教程

下面用 Windows 版 CPA Client v0.2.9 同时配置 Codex 和 Claude Code。只用一款就只勾选那一款。macOS 操作相同。图中使用示例数据。

### 1. 选择服务商，粘贴 Key

点击顶部的服务商名称，选择给你发放 Key 的[服务商](#选择服务商)。使用默认 CPA 时，核对地址为 `https://cpa.aishui.ren/v1`。列表里没有你的服务商？选择「自定义地址」（macOS 为「自定义」），填入对方提供的完整 API 地址。

![Windows 客户端顶部的服务商选择框和 API Key 输入框。默认服务商为 CPA，地址是 https://cpa.aishui.ren/v1。](docs/images/select-provider.png)

核对地址后，在 **API Key** 框粘贴该服务商的客户端 Key。请勿填写 ChatGPT 登录凭据、上游密钥或管理密钥。切换地址会清空尚未保存的 Key 和本次勾选。

### 2. 勾选工具，点击「一键配置」

先检查勾选范围。找不到目标工具时，点「更多工具」。如果还没安装 Codex，可先看[安装与检测说明](#首次配置-codex)。

![勾选 Codex 和 Claude Code，主按钮显示「一键配置 · 2 项」。更多工具在列表右上方。](docs/images/select-tools.png)

客户端会自动匹配模型。确认按钮上的工具数量无误，点击 **一键配置**。如果弹出确认框，核对工具名称和目标地址，再点「确认配置」。配置后，所选工具会将请求和相关项目内容发往该网关，请先确认你有权这样做。

### 3. 看配置状态，重启工具试用

**看工具名称下方的「已配置」和服务商名称。** 配置成功后，Key 输入区会收起，勾选框会自动清空。勾选框只决定下一次操作的范围。

![Codex 和 Claude Code 下方都显示「已配置 · CPA」。勾选框已清空，可点击「查看模型」核对模型列表。](docs/images/check-status.png)

点「查看模型」核对每个工具的地址和模型。完全退出并重新打开刚配置的工具，**新建会话**，试发一句「请只回复 OK」。实际请求可能计费。若只有一个工具显示「需检查」，按提示排查后只勾选它重试。

## 选择服务商

从 v0.2.9 起，Windows 和 macOS 都可以直接选择服务商。v0.2.8 仍需手动修改地址。

| 服务商 | API 地址 |
| --- | --- |
| CPA（默认） | `https://cpa.aishui.ren/v1` |
| [EtherGate](https://ethergate.cn/) | `https://ethergate.cn/v1` |
| [88API](https://88api.ai/keys) | `https://api.88api.net/v1` |
| [无限星河](https://infistar.cc/keys) · [图文配置](https://cpa.aishui.ren/guides/infistar/) · [官方注册](https://infistar.cc/register) | `https://infistar.cc/v1` |

在 Windows 和 macOS 的服务商菜单中，通过图标、名称和域名核对目标，当前选择旁会显示对勾。收起菜单后可查看完整 API 地址。选择服务商不会立即改写工具配置。

预设只提供地址，不附带 Key 或额度。可用工具和模型取决于服务商支持的协议、账号权限和本机版本。也可以选择「自定义」填写其他兼容网关的地址。添加预设不改变已有配置。切换地址会清空尚未保存的 Key 和本次勾选，仅允许复用同一地址的凭据。每个工具按自己已保存的地址和 Key 同步模型。

**使用 EtherGate（v0.2.13 起）**　选择 EtherGate，填写该平台的 Key，勾选 Codex 或 Claude Code。两个工具共用同一个服务商地址，客户端自动区分接口。未安装 Codex 时也能预先同步模型。Claude Code 需要 DeepSeek Flash 权限。详见[接入说明](docs/provider-setup.md#ethergate)。

**只把 Claude Code 切到 88API，保留 Codex 使用 CPA**。选择 88API，填写该站点的 Key，只勾选 Claude Code，点「一键配置」并核对地址和工具名称。完成后重启 Claude Code。Codex 继续使用原配置。要撤销切换，点击 Claude Code 右侧的恢复图标，核对目标为 CPA 后确认。

服务商切换会加密备份所选工具的配置和凭据。每次恢复退回上一层，最后一层才是接入前的配置。每个工具最多保留 12 次切换记录，达到上限时会提示先恢复。若切换后配置被外部改动，客户端会暂停恢复以免覆盖。更换同一地址的 Key 不会新增服务商切换记录。

## 首次配置 Codex

- **未检测到 Codex**。点击「安装 Codex」打开 [OpenAI 官方指南](https://developers.openai.com/codex/quickstart/)，安装支持命令认证和自定义模型目录的新版 Codex，再点工具列表右上角的刷新图标重新检测。也可以先勾选 Codex 预配置。
- **查看默认模型**。Codex 优先使用 `gpt-6.3-astra`。如果这把 Key 没有该模型，客户端会选用返回的首个可见模型。点击模型名称可以查看列表。

## 把 Claude Code 加入现有配置

已经用 CPA Client 配好了 Codex，想让 Claude Code 复用同一把 Key？以下图的 macOS 客户端为例。

1. 保持服务商和地址不变，**让 Key 输入区保持收起**。若显示「已保存」或「Key 已保存」，说明本机有记录。验证通过后才会显示「已连接」。
2. 只勾选 **Claude Code**，确认按钮显示「一键配置 · 1 项」。点一下即可添加，原来的 Codex 配置会保留。
3. 重启 Claude Code，新建会话试用。想撤回时，可以[单独恢复 Claude Code](#同步与恢复)。

<img src="docs/images/add-claude-macos.png" width="440" alt="macOS 客户端中，Codex 已配置，Key 区域已收起，只勾选了 Claude Code。主按钮显示一键配置 1 项。">

同一地址且未输入新 Key 时，即使已经配置的 Codex 也处于勾选状态，本次也只新增 Claude Code。**更换 Key 时请重新检查勾选范围**，所有勾选的工具都会尝试应用新 Key。Codex 和 Claude Code 各自保存凭据。

Claude Code 使用 `CLAUDE_CONFIG_DIR/settings.json`，默认目录为 `~/.claude`。CPA 通过 `apiKeyHelper` 提供凭据，保留原有权限等无关设置。检测到已有认证助手、网关、认证变量或接管字段被外部修改时会暂停写入。使用自定义目录时，两个应用需使用同一个 `CLAUDE_CONFIG_DIR`。请检查终端及项目中是否存在覆盖用户设置的环境变量。

## 接入 Hermes Agent

1. 安装本机 Hermes Agent。点击 CPA「选择工具」右侧的刷新图标，找到 **Hermes Agent**。首次检测到时默认不勾选，未识别时可展开「更多工具」。
2. 保持当前服务商和已保存的 Key，只勾选 Hermes Agent，点击「一键配置」。核对服务商地址和授权范围，确认后新建 Hermes 会话。第一次使用 CPA 需要先填写该服务商的 Key。
3. CPA 从当前网关同步聊天模型。要撤销接入，点击 Hermes Agent 行右侧的恢复按钮，核对范围后确认。切换过服务商时先回到上一家。其他工具保持原样。

**凭据和备份**　Hermes 需要从本机的 `.env` 明文读取 Key。CPA 使用单独的 `AISHUI_CPA_HERMES_API_KEY` 变量，`config.yaml` 只引用变量名。不要分享、上传或提交该目录。CPA 自身的备份使用系统账户保护。若这两个文件被外部改动，自动同步和恢复会暂停，防止覆盖用户修改。

macOS 默认目录为 `~/.hermes`，Windows 原生版为 `%LOCALAPPDATA%\hermes`。使用自定义目录时，两个应用应使用相同的绝对路径 `HERMES_HOME`。本版不管理 WSL、远程主机、多档案切换或带目录后缀的环境。已有同名服务商、同名凭据变量，或 YAML 使用锚点、别名、重复字段等复杂结构时，CPA 会保留原件并提示检查。

[双端实测范围与复测步骤](docs/hermes.md)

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
| Claude Code | 除 [EtherGate](docs/provider-setup.md#ethergate) 外，从 `GET /v1/models` 选出候选，依次尝试最多四个，优先 Sonnet 及其他 Claude 模型。用固定短文本调用 `POST /v1/messages/count_tokens`，将首个通过检查的模型设为默认及三个模型别名。实际对话需要 `POST /v1/messages`。 |
| Hermes Agent、OpenCode、OpenClaw、Pi | 从 `GET /v1/models` 同步模型，过滤常见的非聊天模型，优先使用 `gpt-6.3-astra`。对话要求网关支持 `POST /v1/chat/completions` 和流式输出。列表中的每个模型是否可用取决于上游的协议支持。 |

Claude Code 的 API URL 要以 `/v1` 结尾。普通网关写入 Claude Code 时会去掉末尾的 `/v1`，保留自定义路径前缀。EtherGate 使用[独立 Messages 路径](docs/provider-setup.md#ethergate)。配置检查不生成模型回复，实际对话还取决于上游可用性。配置失败时可单独重试该工具。

## 接口地址与自动更新

从 v0.2.8 起，Windows 和 macOS 首页左上角会显示当前安装的版本。点击版本号即可检查更新。发现新版后可以选择「稍后」或「安装并重启」。检查失败时可直接重试。检查更新无需填写 Key。

- 点击服务商右侧的滑杆图标打开设置，v0.2.8 可点击 API Key 旁的地址。可填 HTTPS 地址，HTTP 仅支持本机回环地址。只填域名时自动补上 `/v1`。不要在 URL 中填写账号、密钥、查询参数或片段。
- 更换地址会清空本次输入。确认地址属于可信服务后再使用对应的 Key，验证并点击「一键配置」才会替换现有配置。旧地址和 Key 在此之前仍有效。使用「恢复默认」可切回默认网关。
- 从 v0.2.5 起，默认启动后及每 6 小时检查稳定版。空闲时自动校验、安装并重启 CPA。设置中可以关闭自动安装，手动点击「检查更新」后再选「安装并重启」。正在编辑时会暂缓安装。v0.2.4 及更早版本需先手动安装一次新版。
- 更新只访问官网，不使用用户配置的 API 地址或 Key。客户端校验 Ed25519 签名、版本号和对应平台的 SHA-256，拒绝降级。Windows 需安装到默认目录，Mac 需从可写的应用程序目录启动。更新签名与操作系统的代码签名、公证相互独立。

## 同步与恢复

**只想恢复 Claude Code，保留 Codex？** 点击 Claude Code 这一行右侧的回转箭头，或点击底部「恢复原配置」再只勾选 Claude Code。核对箭头右侧的恢复目标。下图中只勾选了「Claude Code → 接入前」，Codex 会继续使用 CPA。

![恢复确认框中 Codex 未勾选，只有 Claude Code 被勾选，恢复目标为接入前。](docs/images/restore-claude.png)

点击「确认恢复」，完成后重启 Claude Code。如果切换过服务商，每次会退回上一家。关闭窗口、退出 CPA 或取消勾选都不会撤销已有配置。

| 操作 | 结果 |
| --- | --- |
| 关闭已配置的 CPA 窗口 | 留在 Windows 托盘或 Mac 菜单栏，每 30 分钟同步模型。 |
| 退出 CPA | 暂停自动同步，已接入的工具保留当前配置。重新打开 CPA 时会补同步。 |
| 点击「恢复原配置」并确认 | v0.2.9 起优先恢复所选工具的上一家服务商。恢复到接入前时，清除该工具对应的 CPA 凭据和模型目录。完成后重启相应工具。 |

**移动或卸载 CPA 前请先恢复所有工具的原配置。** 部分工具会按安装路径调用 CPA 获取凭据。Hermes 使用本机 .env，卸载前请先执行恢复。请避免同时用其他配置器修改同一供应商，遇到冲突时 CPA 会暂停写入。

客户端在 `CODEX_HOME`（默认 `~/.codex`）中更新 `config.toml`，不会把 CPA Key 写进该文件，也不会替换用户的 `auth.json`。Windows 使用当前用户的 DPAPI 保护凭据，macOS 使用登录钥匙串保护加密密钥。恢复本地配置不会撤销服务端的 Key。

## 源码与构建

- [Windows 构建与测试](README-Windows.md) · Tauri 2、Rust 和 React，入口在 `src-tauri/` 和 `src/`。
- [macOS 构建与测试](README-macOS.md) · SwiftUI、AppKit 和 C++，入口在 `macos/`。
- [下载页源码与本地预览](site/) · 静态页面位于 `site/downloads/`，无需构建。
- [发布新版与自动同步](site/sync/) · 推送 `vX.Y.Z` 标签后，[GitHub Actions](https://github.com/surpaimb/cpa-client/actions/workflows/release.yml) 自动构建两端安装包、发布 Release 并验证官网同步结果。
- [源码来源和第三方声明](PROVENANCE.md) · [Windows 依赖声明](scripts/windows/THIRD-PARTY.txt) · [toml++](macos/vendor/tomlplusplus-LICENSE) · [libyaml](third_party/libyaml/License) · [CC Switch](third_party/cc-switch/LICENSE) · [配置适配和图标来源](third_party/cc-switch/ADAPTATIONS.md)

本项目从 [CPA Cloud](https://github.com/surpaimb/cpa-cloud) 的员工配置工具独立发布。客户端可以连接兼容的 CLIProxyAPI 网关。用户无需另行部署 CPA Cloud。

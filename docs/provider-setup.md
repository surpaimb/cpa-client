# 在网关控制台接入 CPA Client

**Windows 和 macOS 从 v0.2.9 起支持快捷链接。** v0.2.8 及更早版本需要手动设置地址。站长请先在测试环境验证包含本功能的安装包，再向用户显示按钮。未安装或浏览器拦截时，始终提供[下载和手动配置](https://cpa.aishui.ren/)入口。

用户仍在你的站点领取客户端 Key，模型请求和计费由你的网关处理。用户无需注册 CPA Cloud。请在密钥创建成功页或帮助页提供入口，保留站点原有的配置方式。

## 最小接入示例

将示例域名换成站长发布的 API 地址。用户点击链接后，客户端展示目标地址。只有用户确认、填写 Key 并勾选工具后才开始验证，点击「一键配置」才写入配置。

```html
<a href="cpaclient://setup?url=https%3A%2F%2Fapi.example.com%2Fv1">
  用 CPA Client 配置
</a>
<a href="https://cpa.aishui.ren/" target="_blank" rel="noopener noreferrer">
  下载 CPA Client
</a>
```

动态页面可在构建时从站点公开配置生成链接。

```js
const apiBase = "https://api.example.com/team/v1";
const href = "cpaclient://setup?url=" + encodeURIComponent(apiBase);
```

- 使用由站长管理的固定地址。不要从当前页面的查询参数、用户昵称或剪贴板拼接目标地址。
- 只传一个 `url`。不要传入 Key、账号、用户标识、模型、工具选择、重定向参数或统计参数。用户凭据不能出现在路径里。
- 使用 HTTPS 域名和可选端口，推荐显式写完整的 `/v1`。保留网关的固定路径前缀，例如 `/team/v1`。避免重复追加版本路径。
- 快捷链接仅接受 ASCII 域名、短路径和明确的公开服务地址。拒绝裸 IP、常见本地域名、内嵌账号、查询参数、片段和路径穿越。域名格式检查无法证明站点归属或 DNS 最终指向，请逐字核对实际域名。内网服务请使用手动设置。
- 旧版用户即使能手动设置地址，也需单独核实网关接口兼容性。更新检查和模型请求使用各自的服务地址。

## 接入条件

| 工具 | 网关条件 | 未通过时 |
| --- | --- | --- |
| Codex | 优先使用普通模型列表与带 `client_version` 的原生目录的交集。无法取得版本时，除 [EtherGate](#ethergate) 外，尝试 `format=codex`。必须能调用 Responses。 | 专用目录为空、损坏、无权限或不可访问时，保留现有配置。 |
| Codex 备用方式 | 两次都返回普通列表时，仅对两次都明确声明 `openai-response` 的模型使用本机 `codex debug models --bundled` 中同名的可见条目。 | 需要可检测到的新版 Codex。只提供聊天接口、未声明能力、重名、未在内置目录出现的模型不会凭名称猜测。 |
| Claude Code | 除 [EtherGate](#ethergate) 外，优先验证 `/v1/messages/count_tokens`。计数路由返回 404 或 405 时，可选用列表中明确声明 `anthropic` 的候选。实际会话仍需要 `/v1/messages`。 | 认证、限流或服务故障不会触发替代验证。配置检查不发送付费对话，配置成功后请用真实工具新建会话。 |

### EtherGate

以下修复已合入源码，v0.2.12 安装包尚未包含。适配仅对规范化后的 `https://ethergate.cn/v1` 生效。选择预设后保留这个地址，两个工具共用同一服务商的 Key。不要手动把 `/anthropic` 填入服务商地址。

- **Codex** 先读取授权列表，再取 Codex 目录。检测到 CLI 时使用它的版本号。没有版本号时使用 `client_version=0.0.0` 请求相同结构，仍只展示授权列表和可见目录的交集。其他网关继续使用 `format=codex` 作为无版本时的备用参数。
- **Claude Code** 使用 `https://ethergate.cn/anthropic` 作为工具地址，请求 `POST /anthropic/v1/messages`。该网关没有计数接口，配置时要求授权列表中恰好有一条 `deepseek-official/deepseek-flash`。缺少权限、标识重复或网关报错时保留原配置。凭据助手按同一工具地址校验。

这项修复在 Windows 开发版中用隔离配置和临时 Key 验证过 Codex CLI 与 Claude Code 的短对话、同步和恢复，测试模型为 DeepSeek Flash。macOS 的验证范围为 Apple 芯片和 Intel 双架构本地回归。

### New API

在 [v1.0.0-rc.53](https://github.com/QuantumNous/new-api/releases/tag/v1.0.0-rc.53) 的本地新实例上，用 New API 类型渠道、同一把临时客户端 Key，以及可控的本地上游，验证了 macOS 开发版配置、刷新、两个 CLI 的请求和分开恢复。测试覆盖一个受控渠道配置，未测真实模型推理、不同分组的全部组合或站点的计费准确性。

新建渠道后，如果普通列表带有 `success: true`、`object: "list"`，而所有条目的 `supported_endpoint_types` 都是空数组，客户端会尝试读取一次同站点、同路径前缀下的公开 `/api/pricing`，不携带用户 Key。成功后重新取授权列表，不从价格页授予模型权限。如站点限制此接口，请管理员确认[能力缓存](https://github.com/QuantumNous/new-api/blob/v1.0.0-rc.53/model/pricing.go#L84-L126)已更新，并检查渠道声明和 Key 的模型范围。无需开放管理员接口。

### Sub2API

[v0.2.30](https://github.com/Wei-Shaw/sub2api/releases/tag/v0.2.30) 的本地服务和数据库已启动验证。创建测试分组时需要[管理员电子确认](https://github.com/Wei-Shaw/sub2api/blob/v0.2.30/docs/legal/admin-compliance.zh.md)，本次未进行确认，端到端兼容性待验证。请由已有合规实例的管理员选择允许 Codex 目录的 OpenAI 或 Composite 分组，同时核对 Messages 调度、模型映射和同一把 Key 的权限。不要预先承诺所有分组都能用。

## 试点验收

- [ ] 新装和升级后，浏览器点击按钮能打开桌面客户端。核对完整地址，取消后原配置未变。
- [ ] 使用临时、限额的客户端 Key。更换地址后不带入原 Key，不在链接、截图和反馈中包含任何凭据。
- [ ] Codex 和 Claude Code 分别获得回复，站长确认站内请求归属。模型变更后检查同步。
- [ ] 只恢复 Claude Code，确认原配置恢复，Codex 仍可发送新请求。反向再测一次。
- [ ] 未安装客户端时可找到下载说明。拒绝访问、缺少权限和错误目录时保留已有配置。
- [ ] 站长撤销测试 Key。只统计首次成功人数、用时和需要帮助的人数，区分不同平台及版本。

本项目独立维护。适配说明不表示第三方项目参与推广或为本客户端背书。

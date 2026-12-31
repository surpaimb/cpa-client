# CPA Client 的 20 款工具

本页描述 CPA Client v0.2.12，对照 [CC Switch v4.0.66](https://github.com/farion1231/cc-switch/blob/v4.0.66/README_ZH.md) 的工具列表。CPA 负责配置网关和 Key。账号、订阅、额度及模型权限由各工具和服务商管理。

## 如何配置 WorkBuddy

1. 在 CPA 选择网关。该地址已有 Key 时可以直接复用。第一次接入需要输入该站点的 Key。
2. 展开「更多工具」，搜索 `buddy`。桌面版选 **WorkBuddy**，命令行选 **WorkBuddy Code**。两者分开勾选。
3. 点击「一键配置」，核对目标工具和请求地址。工具会在本机的模型配置文件中**明文保存 Key**。请勿分享、提交到代码仓库或放进公共同步目录。
4. 在 WorkBuddy 的模型菜单中选择带 CPA 标记的模型，开启新对话。网关需允许所选模型调用 Chat Completions。若菜单尚未刷新，关闭并重开应用。
5. 只想取消其中一个时，点对应工具行右侧的恢复按钮。切换过网关时，首次恢复回到上一个网关，再次恢复可继续回退。取消勾选只改变本次操作范围。

若有同名模型，CPA 会保留原文件并报告冲突。请勿为了接入而删除原有配置。工具自行改写受保护的文件后，CPA 会暂停该工具的同步和恢复，其他工具可以继续操作。

## 对照表

“配置测试”表示在 Windows 和 macOS 的隔离目录中验证了初次写入、保留原配置、模型更新、切换地址、检测冲突和独立恢复。“请求测试”还要求工具或其引擎从磁盘读取配置，向本机测试网关发出含预期模型及测试凭据的请求，并收到回复。本机测试不能证明特定网关支持全部协议。

**v0.2.12 在线复测**　macOS 和 Windows 各验证了 WorkBuddy 引擎、WorkBuddy Code 和 Hermes Agent。隔离配置经本机中转访问 CPA 网关，真实 Key 只用于上游 HTTPS 请求。三款工具均使用 `gpt-6.3-astra` 完成流式对话，核对随机回复后独立恢复。Mac 使用 WorkBuddy 桌面版内置引擎，Windows 使用腾讯发布的同名引擎。未覆盖两个桌面端的图形操作。Gemini CLI 仅验证本地协议，其余工具的测试范围见下表。

| 工具 | 写入范围或启用方式 | 本轮验证 |
| --- | --- | --- |
| Codex 桌面版及 CLI | 原有接入，按同一工具计数 | 原有配置回归 |
| Claude Code | 原有 Messages 接入 | 配置回归，Mac CLI 请求测试 |
| OpenCode | 原有 V1 供应商 | 原有预览，配置回归 |
| OpenClaw | 原有供应商与凭据引用 | 原有预览，配置回归 |
| Hermes Agent | 默认档案 | 本版新增，配置回归 |
| Pi | 原有模型和设置文件 | 原有预览，配置回归 |
| WorkBuddy | 中国版的 `.workbuddy/models.json`，选择 CPA 模型 | 配置测试，Mac 内置引擎及 Windows 腾讯包内同名引擎请求测试 |
| WorkBuddy Code | `.codebuddy/models.json`，在模型菜单中选择 | 配置测试，双端 CLI 请求测试 |
| Gemini CLI | `.gemini/settings.json` 和 `.env`，匹配一个 Gemini 模型 | 配置测试，Mac CLI 请求测试 |
| Claude Desktop | Claude-3p 的配置库与当前档案。手动切换第三方模式，需 Claude 模型和 Messages | 配置测试 |
| Grok Build | `.grok/config.toml`，需 Responses，保留已有默认模型 | 配置测试 |
| MiniMax Code | `.minimax/config.yaml` 的自定义供应商 | 配置测试 |
| Kimi Code | `.kimi-code/config.toml`，保留已有默认模型 | 配置测试 |
| DeepSeek Harness | 仅桌面档案和凭据引用。Web、headless 和 ACP 不变 | 配置测试 |
| Antigravity | `.gemini/config/config.json` 的网关和模型列表 | 配置测试 |
| Oh My Pi | 默认档案的 `.omp/agent/models.yml` | 配置测试 |
| GitHub Copilot CLI | `.copilot/providers.json`，在模型菜单选择 | 配置测试 |
| ZCode | `.zcode/v2/provider_config.json`，在 ZCode 里启用。加密的激活指针保持不变 | 配置测试 |
| Qoder CLI | `.qoder` 或 `.qoder-cn` 的 settings.json。两个目录并存时暂停写入 | 配置测试 |
| Step Code | `.stepcode/models.json` 的自定义供应商，保留原有默认项 | 配置测试 |

以上新增的 14 个适配均标为预览。默认不勾选，使用用户级标准目录。部分工具需要手动启用供应商、重启、新建会话或满足工具本身的账号权限。可用模型列表来自所选网关的 `/models`。如果网关声明了 `supported_endpoint_types`，CPA 会过滤不匹配的模型。缺少声明时，模型名称和目录只能用于初筛。Grok Build 和 Kimi Code 的新条目采用 32768 作为保守的上下文设置，实际限制由模型和服务商决定。

## 验证方法

- Windows 使用 `cargo test --locked --release -p cpa-cloud-employee-config --lib`，界面使用 `pnpm exec vitest run`。标为忽略的 CLI 驱动只供隔离测试脚本调用。
- Mac 先运行 `bash script/build_and_run.sh --build`，然后运行 `bash script/test_tools.sh`、`bash script/test.sh` 和 `bash script/test_claude.sh`。
- `script/test_formats.py` 使用独立的解析器检查 14 种配置、拒绝不匹配的协议并逐个恢复。需要 Python 3.11 及 Ruby 的 Psych。
- `script/test_preview.py` 使用本机临时测试端点，可指定实际安装的引擎路径。WorkBuddy 和 WorkBuddy Code 测试通过模型选项选择条目，工具自行读取地址和 Key。

~~~sh
arch=$(uname -m)
xcrun swiftc -D CPA_TESTING -import-objc-header macos/Config.h \
  macos/{Catalog,Storage,Profile,Claude,Tools}.swift macos/Tests/PreviewDriver.swift \
  "build/$arch.o" "build/hermes-$arch.a" -lc++ -o build/preview-test
python3 -B script/test_formats.py build/preview-test
~~~

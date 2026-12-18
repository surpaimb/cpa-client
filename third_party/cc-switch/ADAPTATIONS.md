# CC Switch 配置适配

CPA 的 Windows 配置写入逻辑参考并改编自 [CC Switch 3580f33](https://github.com/farion1231/cc-switch/tree/3580f33c0860df60035ef643aeb44f96ca0c805b/src-tauri/src)，版权及 MIT 许可见 [LICENSE](LICENSE)。安装包也保留该许可。

- `opencode_config.rs` 的 set_provider_with_format 和 set_default_model 用于 V1 格式的供应商节点和默认模型。CPA 对已存在的原生 V2 声明、JSONC 及非对象节点停止写入。
- `openclaw_config.rs` 的 set_provider 和 set_default_model 用于合并供应商和默认模型，保留其他配置。凭据使用 exec 类型的 SecretRef。
- `pi_config/mod.rs` 的 providers_mut 用于合并模型提供商。另将默认模型写入 settings.json，并将两个文件纳入同一份恢复记录。

CPA 自行处理网关模型列表、按目录加密的凭据、配置并发检查、撤销和工具调用时的认证。无需安装或启动 CC Switch。

## 工具图标

图标仅用于标识对应的软件，权利归各自所有者。图标来源与 CC Switch 代码许可分开。

- [Codex](https://openai.com/codex/) 使用官方桌面应用的 `icon-codex-light.png`。
- [Claude Code](https://code.claude.com/docs/en/overview) 使用官方文档的 192 像素站点图标。
- [OpenCode](https://opencode.ai/brand) 使用官方浅色背景标志。
- [OpenClaw](https://openclaw.ai/favicon.svg) 和 [Pi](https://pi.dev/favicon.svg) 使用官方站点的矢量图标。

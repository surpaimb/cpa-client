# Windows 构建与验证

[Hermes Agent 配置与恢复](README.md#接入-hermes-agent)　CPA 自身的加密备份和 Hermes 使用的凭据文件分开保存。Hermes 从本机 `.env` 明文读取 Key，请勿分享此文件。

正式发布请[推送版本标签](site/sync/)。以下步骤用于本地复现。

客户端面向 Windows x64，运行需要 WebView2。打包时联网获取微软 Evergreen 引导程序并验证发布者签名。安装前检查系统和当前用户的 WebView2 注册信息，缺失时自动联网补装并复查。补装失败会停止安装，不会覆盖现有客户端。可先使用[微软官方离线安装包](https://developer.microsoft.com/microsoft-edge/webview2/)安装运行时再重试。构建使用 Node.js 22、pnpm 11.25.0、Rust GNU、WinLibs MinGW 和 NSIS 3。请从仓库根目录在 PowerShell 中执行。包名保留原工作区名称，以便复用锁文件。

```powershell
$env:RUSTUP_TOOLCHAIN = "1.90.0-x86_64-pc-windows-gnu"
$env:CARGO_PROFILE_RELEASE_STRIP = "symbols"
pnpm install --frozen-lockfile
pnpm build
pnpm exec vitest run src --pool=threads --maxWorkers=1 --no-isolate
cargo test --locked --release -p employee-config-core --lib discovery::tests
cargo test --locked --release -p cpa-cloud-employee-config --lib
cargo build --locked --release -p cpa-cloud-employee-config
.\scripts\windows\package.ps1 -Makensis "C:\Program Files (x86)\NSIS\makensis.exe"
```

[Claude Code 配置与恢复](README.md#把-claude-code-加入现有配置)使用独立的 Windows DPAPI 加密记录。自动测试会在临时目录中校验接入、冲突保护、同步、恢复和 Codex 配置隔离。真实 Claude Code 请求还需在装有该 CLI 的 Windows 机器上验收。

GitHub Actions 会在临时注册表项下使用模拟引导程序检查缺失、已安装和补装失败三种情形。构建完成后，在独立的配置目录中实际安装 EXE 并等待 WebView 加载界面、成功读取启动状态并正常关闭，再测试静默升级及重启。

如已安装不同路径的 NSIS，请调整 `-Makensis`。输出位于 `target/windows-package/`。默认使用随本版本安装包发布的第三方声明。可通过 `-NoticesOnly` 单独验证。依赖清单或锁文件发生变化时，请提供经复核的新版声明目录 `-LegalSource`，其中需包含 `manifest.json` 及其引用的许可文件。

`scripts/windows/acceptance.cjs` 是可选的联网验收脚本。它需要专用的临时 `CODEX_HOME` 路径、CPA 可执行文件和 Codex 引擎，会实际调用模型并消耗额度。请用标准输入管道传递专用测试 Key，不要把 Key 放到命令行、提交、截图或 Issue 中。

Windows 客户端在 `%LOCALAPPDATA%\AishuiCPA\profiles` 按配置目录存储数据。密钥和备份通过当前账户的 DPAPI 保护。请在原账户下恢复配置，避免同时运行其他配置工具。

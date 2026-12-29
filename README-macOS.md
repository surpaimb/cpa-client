# CPA for macOS

[Hermes Agent 配置与恢复](README.md#接入-hermes-agent)　CPA 自身的加密备份和 Hermes 使用的凭据文件分开保存。Hermes 从本机 `.env` 明文读取 Key，请勿分享此文件。

正式发布请[推送版本标签](site/sync/)。以下步骤用于本地复现。

该客户端使用 SwiftUI、AppKit、CryptoKit 和 toml++ 原生实现。构建目标为 macOS 12 及以上的 Apple 芯片和 Intel Mac，实际可用范围还取决于本机工具版本。

## 安装与使用

1. 打开 DMG，将 CPA 拖到「应用程序」。推出磁盘映像后，从「应用程序」打开 CPA。
2. 粘贴 CPA 的客户端 API Key，勾选目标工具，点击「一键配置」。[Claude Code 接入和恢复](README.md#把-claude-code-加入现有配置)需要 v0.2.6 或更高版本。
3. 完全退出并重启 Codex，新建会话。默认优先使用 gpt-6.3-astra。该模型不可用时会选用当前 Key 支持的第一个可见模型。
4. 配置后关窗会留在菜单栏，打开时及每 30 分钟自动同步模型。退出应用会暂停后台同步，仍然保留配置。
5. 请保持 CPA.app 的安装位置不变。要切换回原设置或卸载，请先在 CPA 中点「恢复原配置」和「确认恢复」，再重启对应工具。

## 文件与保护

- 默认地址为 `https://cpa.aishui.ren/v1`。点击 API Key 右侧的地址可修改网关和设置自动更新。更换地址后重新输入对应的 Key。应用不会读取或写入 Codex 的 auth.json。
- 在 CODEX_HOME 指定的目录或默认的 ~/.codex/ 内更新 config.toml。通过命令认证提供凭据。密钥、配置备份及回滚记录在 ~/Library/Application Support/AishuiCPA/profiles/ 按配置目录分开并加密存放。随机加密密钥由本机登录钥匙串保护。模型目录是独立的 JSON 文件。
- 恢复操作会移除相应的加密凭据及模型目录。其他配置发生变化时，程序尝试只撤销 CPA 管理的字段。遇到供应商冲突会暂停写入。恢复前请保留原应用与登录钥匙串。
- 默认构建使用本地临时签名，未做 Apple 公证。面向其他电脑公开分发前需使用相应的 Developer ID 和公证流程。

## 复现构建

使用带 macOS SDK、Swift 和 C++17 编译器的 Xcode。无需下载 Rust、Node 或前端依赖。在源码根目录执行以下命令。

```bash
./script/build_and_run.sh --build
./script/build_and_run.sh --test
./script/test_claude.sh --mock-only
./script/build_and_run.sh --verify
./script/build_and_run.sh --package
```

运行 `./script/test_tools.sh` 可在独立临时目录校验五个图标、OpenCode、OpenClaw 和 Pi 的凭据助手、模型同步、冲突保护和恢复。

已安装 Claude Code 时，可运行 `./script/test_claude.sh`，让本机 CLI 读取临时配置并向本机模拟网关发起一次对话。脚本使用随机测试凭据和隔离的配置目录，不使用个人 Key。

产物在 build/ 下。默认 Run 动作会启动本地构建。--verify 用临时 CODEX_HOME 验证启动。--test 读取本机 Codex 自带模型目录并在隔离目录测试，Intel 测试在 Apple 芯片上使用 Rosetta。单独的钥匙串测试使用随机生成的测试条目并在结束时检查清理结果。

```bash
swiftc -D CPA_KEYCHAIN_TEST macos/Storage.swift macos/Tests/Keychain.swift -o build/vault-test
codesign --force --sign - --options runtime build/vault-test
build/vault-test
```

应用图标取自 CPA 0.2.2 的 src-tauri/icons/icon.png。所附 toml++ v3.4.0 为 MIT 许可，详见 macos/vendor/tomlplusplus-LICENSE。保留原项目的 CC Switch 许可文件。

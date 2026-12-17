# CPA Client

把 Codex 桌面端或 CLI 接入 CPA。打开应用，粘贴 CPA 客户端 Key，勾选 Codex，点击「一键配置」。客户端会自动获取当前 Key 可用的模型，无需手填供应商和模型 ID。

## 下载

**[下载 CPA 客户端](https://cpa.aishui.ren)**

下载页会自动识别 Windows 和 macOS，标出当前系统。也可以手动选择另一个平台的安装包。

| 平台 | 安装方式 |
| --- | --- |
| Windows x64 | 下载 EXE，运行安装程序。缺少 WebView2 时，安装器会联网自动补装。 |
| macOS 12+ · Apple 芯片和 Intel | 打开 DMG，将 CPA 拖入「应用程序」，推出磁盘映像后再打开。 |

[发行说明](https://github.com/surpaimb/cpa-client/releases/latest) · [SHA-256 校验值](https://cpa.aishui.ren/downloads/SHA256SUMS.txt)

Windows 安装包未签名，macOS 应用使用本地临时签名，未经 Apple 公证。系统可能会提示发布者未知或阻止打开。

## 首次配置

1. CPA 启动时会检测 Codex。未检测到时，点击「安装 Codex」打开 [OpenAI 官方指南](https://developers.openai.com/codex/quickstart/)，安装支持命令认证和自定义模型目录的新版 Codex 后点击重新检测。也可先勾选 Codex 进行预配置。
2. 在 CPA 输入专用的 **CPA 客户端 Key**。验证和模型同步会访问固定网关 `https://cpa.aishui.ren/v1`。请勿输入 ChatGPT 登录凭据、上游密钥或管理密钥。
3. 确认勾选 Codex，点击「一键配置」。配置完成后，完全退出并重启 Codex，**新建会话**。
4. 默认优先选择 `gpt-6.3-astra`。如果这把 Key 没有该模型，客户端会选用返回的首个可见模型。点击模型名称可以查看列表。

配置生效后，Codex 的模型请求会发往上述网关。请确认你有权将当前项目的相关内容发送给该服务。安装包和源码均不附带可用 Key。

## 同步与恢复

| 操作 | 结果 |
| --- | --- |
| 关闭已配置的 CPA 窗口 | 留在 Windows 托盘或 Mac 菜单栏，每 30 分钟同步模型。 |
| 退出 CPA | 暂停自动同步，Codex 保留当前配置。重新打开 CPA 时会补同步。 |
| 点击「恢复原配置」并确认 | 撤销 CPA 写入的配置，清除对应的本机凭据和模型目录。完成后重启 Codex。 |

**移动或卸载 CPA 前请先恢复原配置。** Codex 会按安装路径调用 CPA 获取凭据。请避免同时用其他配置器修改同一供应商，遇到冲突时 CPA 会暂停写入。

客户端在 `CODEX_HOME`（默认 `~/.codex`）中更新 `config.toml`，不会把 CPA Key 写进该文件，也不会替换用户的 `auth.json`。Windows 使用当前用户的 DPAPI 保护凭据，macOS 使用登录钥匙串保护加密密钥。恢复本地配置不会撤销服务端的 Key。

## 源码与构建

- [Windows 构建与测试](README-Windows.md) · Tauri 2、Rust 和 React，入口在 `src-tauri/` 和 `src/`。
- [macOS 构建与测试](README-macOS.md) · SwiftUI、AppKit 和 C++，入口在 `macos/`。
- [下载页源码与本地预览](site/) · 静态页面位于 `site/downloads/`，无需构建。
- [发布新版与自动同步](site/sync/) · 推送 `vX.Y.Z` 标签后，[GitHub Actions](https://github.com/surpaimb/cpa-client/actions/workflows/release.yml) 自动构建两端安装包、发布 Release 并验证官网同步结果。
- [源码来源和第三方声明](PROVENANCE.md) · [Windows 依赖声明](scripts/windows/THIRD-PARTY.txt) · [toml++](macos/vendor/tomlplusplus-LICENSE) · [CC Switch](third_party/cc-switch/LICENSE)

本项目从 [CPA Cloud](https://github.com/surpaimb/cpa-cloud) 的员工配置工具独立发布。当前版本仅为 Codex 提供接入配置，使用固定的 CLIProxyAPI 网关。用户无需另行部署 CPA Cloud。

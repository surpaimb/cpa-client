# Hermes Agent 接入与复测

CPA Client 0.2.12 采用本机命名服务商 `custom:aishui-cpa`。Windows 和 macOS 共用 YAML 编辑器，按原文位置修改默认模型、请求模式和服务商。配置中保留别的服务商、注释和上下文长度等选项。仅将独立的凭据变量追加到 Hermes 的 `.env`。遇到无法确认归属的配置，先停止写入。

## 已验证的范围

| 系统 | 实际运行的 Hermes CLI | 实测结果 |
| --- | --- | --- |
| macOS，Apple 芯片 | 0.13.0 | 自动检测、复用 Pi 的测试连接、真实请求、切换模型、恢复通过 |
| Windows x64 原生 | 0.21.0 | 同一套测试通过，额外的匿名模型目录探测返回 401，对话请求携带正确凭据 |

使用临时目录和进程内随机测试凭据，网关只监听本机回环地址。两轮都运行真实的 `hermes chat`，不通过命令行指定模型、服务商或密钥。网关校验鉴权、模型 ID 和对话接口后返回随机标识，测试要求 Hermes 打印该标识。验证的是本地接入和协议兼容性，没有调用付费模型。Windows 匿名目录探测只允许出现在 Hermes 进程运行期间。CPA 同步或聊天请求的任何凭据错误均导致测试失败。

## 复测方法

在仓库根目录执行。需要先安装对应平台的 Hermes Agent。测试驱动仅用于隔离测试，不随安装包交付。网关不保留请求体和认证信息。

### macOS

```sh
bash script/build_and_run.sh --build
bash script/test_tools.sh
xcrun swiftc -D CPA_TESTING -import-objc-header macos/Config.h \
  macos/{Catalog,Storage,Profile,Claude,Tools}.swift macos/Tests/HermesCLI.swift \
  "build/$(uname -m).o" "build/hermes-$(uname -m).a" -lc++ -o build/HermesCLI
python3 script/test_hermes.py build/HermesCLI "$(command -v hermes)"
```

### Windows PowerShell

先完成前端构建，使用项目发布流程中的 GNU 工具链。以下命令从 Cargo 返回的测试产物中选择驱动，避免误用桌面主程序。

```powershell
$env:RUSTUP_TOOLCHAIN = '1.90.0-x86_64-pc-windows-gnu'
cargo test --locked --release -p cpa-cloud-employee-config --lib
$events = cargo test --locked --release -p cpa-cloud-employee-config --lib --no-run --message-format=json
$driver = $events | ConvertFrom-Json | Where-Object { $_.profile.test -and $_.target.name -eq 'cpa_cloud_employee_config' -and $_.executable } | Select-Object -First 1 -ExpandProperty executable
if (-not $driver) { throw 'Missing test driver' }
$env:PATH = "$pwd\target\release;$env:PATH"
& "$env:LOCALAPPDATA\hermes\hermes-agent\venv\Scripts\python.exe" script\test_hermes.py $driver "$env:LOCALAPPDATA\hermes\bin\hermes.exe"
```

测试会验证空目录首次接入和撤销、已有 YAML 与环境文件逐字节恢复、服务商重名保护、外部编辑阻止恢复、模型增删和 Pi 配置独立性。模型列表由服务商提供，每个模型的实际对话能力仍取决于服务商。

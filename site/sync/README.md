# 从 GitHub Releases 同步到官网

## 发布新版

在准备发布的提交上推送一个更高的正式版本标签。以下命令以 `v0.2.3` 为例，会直接在远端创建标签并触发正式发布。

```sh
git push origin HEAD:refs/tags/v0.2.3
```

标签格式为 `v主版本.次版本.修订号`，每一段都是 0 到 65535 之间的十进制整数，不带多余前导零。发布提交需包含[工作流](../../.github/workflows/release.yml)。不必手改版本号、手动创建 Release 或上传安装包。

在 [GitHub Actions](https://github.com/surpaimb/cpa-client/actions/workflows/release.yml) 查看进度。

1. 构建机根据标签更新临时副本的版本。Windows 测试 WebView2 安装逻辑，运行前端和 Rust 测试，构建并静默安装 x64 NSIS 包，等待主界面成功读取启动状态。macOS 构建双架构应用，校验签名和磁盘映像，从 DMG 复制应用并推出映像，检查安装副本的主窗口。两个平台均使用隔离的 Codex 目录。
2. 两端都成功后，工作流汇总文件并生成 SHA-256 校验清单。发布任务检查标签仍指向构建的提交，向草稿上传附件，核对 GitHub 摘要，通过后发布为 Latest。
3. 官网定时拉取并校验附件。工作流最多检查 50 次，间隔约 30 秒，确认首页版本、下载链接、校验清单和两个公网安装包的摘要。

只有正式标签推送会发布。使用 **Run workflow** 可以指定不带 `v` 的版本号试打包。修改主分支的工作流或相关构建脚本也会试打包。试打包的产物在对应运行的 Artifacts 中保留 7 天，不会更新官网。

Windows 当前未签名，macOS 使用临时签名，未做 Apple 公证。工作流不需要 CPA 客户端 Key、服务器 SSH 密钥或个人令牌。仅发布任务使用 GitHub 自动提供的仓库写权限。

### 异常处理

- 构建失败时，先查看失败任务的日志。网络等临时问题可以重跑。依赖变化引起的声明校验失败需先复核并更新 Windows 第三方声明和摘要。
- 如果发布中断留下草稿，核对草稿和附件后再处理，工作流不会覆盖已发布的版本。需要修改代码时使用新版本标签。
- 若仅 `verify-site` 失败，Release 已经发布。先检查下方同步日志和官网版本，必要时只重跑官网验证。

## 同步约定

以 `v0.2.3` 为例，附件名区分大小写。文件名中的版本号不带 `v`。

| 文件 | 用途 |
| --- | --- |
| `CPA-0.2.3-windows-x64-setup.exe` | 必需，Windows x64 安装包 |
| `CPA-0.2.3-macos-universal.dmg` | 必需，macOS 通用安装包 |
| `SHA256SUMS.txt` | 工作流自动生成。手动补发时可选，提供时需包含两个安装包的 SHA-256 值，格式与 `shasum -a 256` 一致。 |

同步程序从 [GitHub 最新正式版接口](https://docs.github.com/en/rest/releases/releases#get-the-latest-release) 读取公开元数据，校验[附件摘要](https://docs.github.com/en/rest/releases/assets)、大小和文件格式。官网会生成两个文件的校验清单。程序不编译或运行安装包，不执行 Release 中的脚本，不需要 GitHub 令牌或 SSH 密钥。

- 每次检查结束约 5 分钟后再次检查。实际更新时间还取决于下载耗时。草稿和预发布版不会上线。
- 文件缺失、摘要不符、单包超过 512 MiB 或下载后预计剩余空间不足 1 GiB 时，保留当前版本。失败会在下一轮重试。
- 校验成功后，通过同一文件系统上的符号链接原子切换页面、版本号、下载链接、大小、发行说明链接和校验清单。旧版本保留以支持历史直链。已上线的同名版本不会被覆盖，修订时请发更高版本号。
- `/downloads/SHA256SUMS.txt` 始终对应当前版本。页面上的校验链接包含版本号，切换后已打开的旧页面仍能校验旧包。

## 安装同步服务

以下示例适用于 Linux、systemd、Python 3.11+ 和 Nginx，站点根目录为 `/srv/cpa-client`。使用其他路径时请同时调整服务中的 `WorkingDirectory` 和 `ReadWritePaths`。先按[站点文档](../)放置静态资源并引入路由配置，确保 Nginx 可以读取 `releases/` 并跟随其中的相对符号链接。只对外提供配置里列出的下载路由。

自动更新使用 OpenSSL 3 的 Ed25519 签名。发布机通过 systemd LoadCredential 仅向同步服务提供专用私钥。首次自建需在站点目录之外创建仅 root 可读的密钥，维护受保护的离线备份，将匹配的 32 字节公钥固定在两个客户端并替换签名测试样本。现有部署必须保留原密钥。更新公钥需先通过旧密钥签发过渡版。不要将私钥放进 Git、网页、日志或构建产物。

同步服务先验证 GitHub 正式版和两个安装包的摘要，再签发 `/downloads/update.json`。签名内容为 ASCII 编码的 `CPA Client update v1`、无 v 前缀的版本、Windows SHA-256 和 macOS SHA-256，每行以 LF 结束。客户端只拼接固定的官网下载路径。同步失败时仍提供上一版的清单。

在仓库根目录执行。专用账户只需创建一次。

```sh
sudo useradd --system --user-group --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin cpa-release
sudo install -d -m 0755 /usr/local/lib/cpa-release-sync
sudo install -d -o cpa-release -g cpa-release -m 0755 /srv/cpa-client/releases
sudo install -m 0644 site/sync/sync_release.py site/downloads/index.html /usr/local/lib/cpa-release-sync/
sudo install -m 0644 site/sync/cpa-release-sync.service site/sync/cpa-release-sync.timer /etc/systemd/system/
sudo install -d -m 0700 /etc/cpa-release-sync
sudo sh -c 'umask 077; set -C; test -e /etc/cpa-release-sync/update-ed25519.pem || openssl genpkey -algorithm ED25519 > /etc/cpa-release-sync/update-ed25519.pem'
sudo systemctl daemon-reload
sudo systemctl start cpa-release-sync.service
sudo systemctl enable --now cpa-release-sync.timer
```

静态预览页同时用作可信的渲染模板。修改布局时，运行下列测试并更新服务器上的模板副本。已生成的版本目录不会被定时任务重写。

```sh
python3 -B -m unittest discover -s site/sync -v
systemctl list-timers cpa-release-sync.timer
journalctl -u cpa-release-sync.service -n 20 --no-pager
```

需要暂停发布时，停止定时器和正在执行的同步服务。回退前先确认旧版本目录完整，再将 `releases/current` 原子切换到该目录。恢复定时器前确认 GitHub Latest 已指向预期版本。留意可用磁盘空间，删除历史版本会使对应的旧链接失效。

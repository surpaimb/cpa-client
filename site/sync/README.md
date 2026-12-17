# 从 GitHub Releases 同步到官网

## 发布新版

1. 在 [surpaimb/cpa-client 的 Releases](https://github.com/surpaimb/cpa-client/releases) 创建正式版，使用 `v主版本.次版本.修订号` 标签。版本号应高于当前官网版本。
2. 上传已经打包好的 Windows x64 和 macOS 通用版安装包。建议先在草稿里放齐文件，再发布为 **Latest**。
3. 等待服务器完成同步。在[官网](https://cpa.aishui.ren)检查页脚版本和两个下载链接。

以 `v0.2.3` 为例，附件名区分大小写。文件名中的版本号不带 `v`。

| 文件 | 用途 |
| --- | --- |
| `CPA-0.2.3-windows-x64-setup.exe` | 必需，Windows x64 安装包 |
| `CPA-0.2.3-macos-universal.dmg` | 必需，macOS 通用安装包 |
| `SHA256SUMS.txt` | 可选。提供时需包含两个安装包的 SHA-256 值，格式与 `shasum -a 256` 一致。 |

同步程序从 [GitHub 最新正式版接口](https://docs.github.com/en/rest/releases/releases#get-the-latest-release) 读取公开元数据，校验[附件摘要](https://docs.github.com/en/rest/releases/assets)、大小和文件格式。官网会生成两个文件的校验清单。程序不编译或运行安装包，不执行 Release 中的脚本，不需要 GitHub 令牌或 SSH 密钥。

- 每次检查结束约 5 分钟后再次检查。实际更新时间还取决于下载耗时。草稿和预发布版不会上线。
- 文件缺失、摘要不符、单包超过 512 MiB 或下载后预计剩余空间不足 1 GiB 时，保留当前版本。失败会在下一轮重试。
- 校验成功后，通过同一文件系统上的符号链接原子切换页面、版本号、下载链接、大小、发行说明链接和校验清单。旧版本保留以支持历史直链。已上线的同名版本不会被覆盖，修订时请发更高版本号。
- `/downloads/SHA256SUMS.txt` 始终对应当前版本。页面上的校验链接包含版本号，切换后已打开的旧页面仍能校验旧包。

## 安装同步服务

以下示例适用于 Linux、systemd、Python 3.11+ 和 Nginx，站点根目录为 `/srv/cpa-client`。使用其他路径时请同时调整服务中的 `WorkingDirectory` 和 `ReadWritePaths`。先按[站点文档](../)放置静态资源并引入路由配置，确保 Nginx 可以读取 `releases/` 并跟随其中的相对符号链接。只对外提供配置里列出的下载路由。

在仓库根目录执行。专用账户只需创建一次。

```sh
sudo useradd --system --user-group --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin cpa-release
sudo install -d -m 0755 /usr/local/lib/cpa-release-sync
sudo install -d -o cpa-release -g cpa-release -m 0755 /srv/cpa-client/releases
sudo install -m 0644 site/sync/sync_release.py site/downloads/index.html /usr/local/lib/cpa-release-sync/
sudo install -m 0644 site/sync/cpa-release-sync.service site/sync/cpa-release-sync.timer /etc/systemd/system/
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

# CPA 客户端下载页

[线上下载页](https://cpa.aishui.ren) 的静态文件位于 [downloads/](downloads/)。页面在浏览器本地识别系统。无法识别或禁用 JavaScript 时，两个下载链接仍可用。

## 本地预览

在仓库根目录运行以下命令，然后打开 [本地下载页](http://127.0.0.1:8080/downloads/)。

```sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory site
```

预览页面无需安装包。要测试实际下载，请将 [v0.2.2 的发行附件](https://github.com/surpaimb/cpa-client/releases/tag/v0.2.2) 中的 EXE 和 DMG 原名放入 `site/downloads/`。在该目录执行 `shasum -a 256 -c SHA256SUMS.txt` 验证文件。

## 首页路由

[nginx/](nginx/) 提供可选的 Nginx 配置示例。只需将 `downloads/` 目录及安装包放到站点根目录下，两个配置片段放在站点根目录之外。

- 在 `http` 块中引入 [home-map.inc](nginx/home-map.inc)。
- 在已有的 HTTPS `server` 块中引入 [downloads.inc](nginx/downloads.inc)。该示例沿用 `server` 的 `root`，保留原有的 API 和管理后台代理。已有同名下载路由时先合并配置。

普通浏览器访问 `/` 时会直接显示下载页。明确请求 `application/json` 的根路径请求继续交给原服务。`/downloads/` 也可独立访问。

更新版本时，同步修改 [页面](downloads/index.html) 中的版本号、文件名、大小及发行说明链接，以及 [下载路由](nginx/downloads.inc) 和 [SHA-256 校验值](downloads/SHA256SUMS.txt)。

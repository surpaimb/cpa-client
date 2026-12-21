# CPA 客户端下载页

[线上下载页](https://cpa.aishui.ren) 的静态文件位于 [downloads/](downloads/)。页面在浏览器本地识别系统。无法识别或禁用 JavaScript 时，两个下载链接仍可用。

## 本地预览

在仓库根目录运行以下命令，然后打开 [本地下载页](http://127.0.0.1:8080/downloads/)。

```sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory site
```

本地静态页面使用 v0.2.2 作为预览数据，线上版本由[同步程序](sync/)生成。预览页面无需安装包。要测试实际下载，请将 [v0.2.2 的发行附件](https://github.com/surpaimb/cpa-client/releases/tag/v0.2.2) 中的 EXE 和 DMG 原名放入 `site/downloads/`。在该目录执行 `shasum -a 256 -c SHA256SUMS.txt` 验证文件。

## 首页路由

[nginx/](nginx/) 提供可选的 Nginx 配置示例。只需将 `downloads/` 目录及安装包放到站点根目录下，两个配置片段放在站点根目录之外。

- 在 `http` 块中引入 [home-map.inc](nginx/home-map.inc)。
- 在已有的 HTTPS `server` 块中引入 [downloads.inc](nginx/downloads.inc)。该示例沿用 `server` 的 `root`，保留原有的 API 和管理后台代理。已有同名下载路由时先合并配置。

普通浏览器访问 `/` 时会直接显示下载页。明确请求 `application/json` 的根路径请求继续交给原服务。`/downloads/` 也可独立访问。

## 发布新版

按[发布约定](sync/)推送版本标签，GitHub Actions 会构建并发布两个安装包。服务器校验通过后会在 `releases/` 下生成版本目录并切换 `current` 链接。首页和 `/downloads/` 优先读取 `releases/current/index.html`，首次同步前使用静态预览页。旧版的带版本号下载链接保持可用。

发布安装包无需修改 HTML 或 Nginx。页面布局、系统要求、签名提示等文本有变动时，仍需单独更新页面模板和静态资源。

## 友情链接

首页在版本说明与备案信息之间展示六个项目。图标从本站 [downloads/links/](downloads/links/) 加载，只有点击链接才会打开外部网站。展示链接不代表项目方已达成合作或通过兼容性验证。

图标来源为 [Modelflare](https://modelflare.dev/favicon.svg)、[New API](https://github.com/QuantumNous/new-api/blob/main/web/public/logo.png)、[Sub2API](https://github.com/Wei-Shaw/sub2api/blob/main/assets/logo.svg)、[CC Switch](https://github.com/farion1231/cc-switch/blob/main/src-tauri/icons/icon.png)、[OpenCode](../public/tools/opencode.svg) 和 [Cherry Studio](https://github.com/CherryHQ/cherry-studio/blob/main/build/icon.png)。各品牌标识归相应权利人所有。

更新链接时请同步部署图标、样式、静态首页和发布模板，并用当前安装包信息重新渲染线上首页。增减图标文件时还需更新 [Nginx 静态文件白名单](nginx/downloads.inc)，检查配置后再重载。

## 无限星河接入教程

[图文教程](https://cpa.aishui.ren/guides/infistar/)使用独立的[静态目录](guides/infistar/)，可在本地预览服务的 `/guides/infistar/` 检查。部署时把该目录放到站点根目录下的相同路径，在 HTTPS server 引入 [infistar-guide.inc](nginx/infistar-guide.inc)，沿用站点 root。教程和截图不属于安装包版本目录。

配置按钮只传固定的 `https://infistar.cc/v1`，不拼接访问参数。检查按钮时，在客户端核对目标地址后取消即可。注册按钮使用官方直达链接。更新配图请使用隔离配置和示例数据。

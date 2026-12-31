<p align="center">
  <img src="ImageHarvester/App/Assets.xcassets/AppIcon.appiconset/AppIcon-256.png" width="112" alt="ImageHarvester">
</p>

<h1 align="center">ImageHarvester</h1>

<p align="center">把网页图库保存为 ZIP，在 Mac、iPhone 和 iPad 上离线阅读。</p>

<p align="center">
  <a href="https://github.com/hinextxx/ImageHarvester/releases/latest"><strong>下载 Mac 版</strong></a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="docs/development_guide.md">开发指南</a> ·
  <a href="README.md">English</a> ·
  <a href="LICENSE">MIT 许可证</a>
</p>

![macOS 图库展示八本归档、收藏标记和阅读进度](docs/images/library.webp)

## 功能亮点

- **多页采集**　一次粘贴多个网址，将不同网页中的图片汇总到同一组预览。
- **按需筛选**　设置最小宽高和文件格式。单张图片可以手动勾选或排除，手动选择优先。
- **本地图库**　导入 ZIP 和 CBZ，按标题搜索、标记收藏、调整封面大小。清空下载记录后仍保留归档。
- **离线阅读**　支持单页、双页和连续滚动，可切换阅读方向、添加书签并从上次阅读的位置继续。

| 图片采集 | 归档阅读 |
| :--- | :--- |
| [![按尺寸筛选网页图片](docs/images/capture.webp)](docs/images/capture.webp) | [![阅读葛饰北斋的神奈川冲浪里](docs/images/reader.webp)](docs/images/reader.webp) |
| 将最小尺寸设为 800 × 600，16 张图片中保留 14 张。 | 直接跳转到指定页，也可以在 Mac 上另开窗口对照阅读。 |

截图来自 macOS 应用，使用示例归档和本地测试网页。画作取自[芝加哥艺术博物馆开放馆藏](https://www.artic.edu/open-access/open-access-images)，包括[葛饰北斋的《神奈川冲浪里》](https://www.artic.edu/artworks/24645/under-the-wave-off-kanagawa-kanagawa-oki-nami-ura-also-known-as-the-great-wave-from-the-series-thirty-six-views-of-mount-fuji-fugaku-sanjurokkei)。

## 安装

**macOS 14 及以上**　支持 Apple 芯片和 Intel 处理器

1. 点开 **苹果菜单 → 关于本机**，从 [Releases](https://github.com/hinextxx/ImageHarvester/releases/latest) 选择一个安装包。Apple 芯片（M 系列）下载 **`arm64.dmg`**，Intel 处理器下载 **`amd64.dmg`**（`x86_64`）。
2. 双击打开，将左侧的 **ImageHarvester** 拖到右侧的 **Applications（应用程序）** 文件夹。
3. 拷贝完成后，推出磁盘映像，从“应用程序”打开 **ImageHarvester**。

如需校验下载文件，请先把 `SHA256SUMS` 与 DMG 放在同一目录，在该目录运行 `shasum -a 256 --ignore-missing -c SHA256SUMS`。

> [!IMPORTANT]
> Mac 版使用临时签名，未经 Apple 公证。首次启动可能受到 macOS 限制。请参阅 [Apple 的应用打开说明](https://support.apple.com/zh-cn/102445)，也可以从源码构建。

**Mac 更新**　使用 0.1.2 或更早版本的用户，需要在 0.1.3 或更高版本发布后手动安装一次 DMG。之后可以从应用菜单选择 **Check for Updates…**。在 **Settings → Updates** 可以开启每日检查，以及自动下载并在退出时安装，两项默认关闭。[Sparkle](https://sparkle-project.org/) 会优先使用经过签名的增量补丁，必要时可回退到对应架构的完整安装包。

**iPhone 和 iPad**　此版本提供 iOS 源码。用 Xcode 打开[项目](ImageHarvester/ImageHarvester.xcodeproj)，选择 ImageHarvester 方案和 iOS 17 及以上目标。真机运行需要配置自己的签名团队。

## 快速开始

1. 进入 **Capture**，粘贴一个或多个网页地址，点击 **Scan**。
2. 查看缩略图，通过 **Filters** 筛选，点击 **Save**。在 **Downloads** 查看进度。
3. 在 **Library** 中打开归档，Mac 上双击，iOS 上轻点。如果已有 ZIP 或 CBZ 文件，也可以直接点击 **+** 导入。

| Mac 快捷键 | 操作 |
| --- | --- |
| ⌘N / ⌘O | 新建采集 / 导入归档 |
| ⌘1 / ⌘2 / ⌘3 | 切换图库、采集、下载 |
| ⌘L | 聚焦网址栏，或在阅读时跳页 |
| ⌘[ | 返回图库 |

## 存储与限制

归档、阅读记录和设置均保存在本机，暂不支持 iCloud 同步。导入会生成副本，从图库中删除副本不影响原文件。

采集时会请求对应网站的网页和图片。应用解析 HTML，不执行网页脚本，也不使用浏览器的登录状态。需要脚本或登录的页面可能缺图。请只保存有权使用的内容。iOS 后台恢复仍需真机验证。

## 从源码构建

Mac 需安装 Xcode 26 或更高版本。在仓库根目录执行以下命令，构建产物和开发版图库会写入指定的外部工作目录。

```sh
git config --local imageharvester.workRoot "$HOME/Developer/ImageHarvesterWork"
./scripts/dev.sh test
./scripts/dev.sh run
```

[开发指南](docs/development_guide.md)介绍了 iOS 构建、打包流程和文件位置。项目使用 [SwiftSoup](https://github.com/scinfu/SwiftSoup) 解析 HTML，使用 [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) 读写归档。

## 许可证

ImageHarvester 采用 [MIT 许可证](LICENSE)。第三方依赖保留各自的许可证。

## Star History

<a href="https://www.star-history.com/?repos=hinextxx%2FImageHarvester&amp;type=date&amp;legend=top-left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=hinextxx/ImageHarvester&amp;type=date&amp;theme=dark&amp;legend=top-left" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=hinextxx/ImageHarvester&amp;type=date&amp;legend=top-left" />
    <img alt="hinextxx/ImageHarvester 的 Star 历史趋势图" src="https://api.star-history.com/chart?repos=hinextxx/ImageHarvester&amp;type=date&amp;legend=top-left" />
  </picture>
</a>

[在 GitHub 查看 Star 列表](https://github.com/hinextxx/ImageHarvester/stargazers)

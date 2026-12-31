<p align="center">
  <img src="ImageHarvester/App/Assets.xcassets/AppIcon.appiconset/AppIcon-256.png" width="112" alt="ImageHarvester">
</p>

<h1 align="center">ImageHarvester</h1>

<p align="center">
  Turn web galleries into ZIP archives. Read them offline on your Mac, iPhone or iPad.
</p>

<p align="center">
  <a href="https://github.com/hinextxx/ImageHarvester/releases/latest"><strong>Download for Mac</strong></a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="docs/development_guide.md">Developer guide</a> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/hinextxx/ImageHarvester/actions/workflows/ci.yml"><img alt="View GitHub Actions" src="https://img.shields.io/badge/GitHub_Actions-Build_%26_test-2464ad?logo=githubactions&amp;logoColor=white"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-22272e?logo=apple">
  <img alt="iOS 17 or later, from source" src="https://img.shields.io/badge/iOS-17%2B-3675ba?logo=apple">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-f05138?logo=swift&amp;logoColor=white">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-2ea44f"></a>
</p>

![The macOS library with eight illustrated archives, favorites and reading progress](docs/images/library.webp)

## Highlights

- **Scan several pages at once.** Paste a list of URLs. ImageHarvester finds images in the HTML and groups the results in a single gallery.
- **Choose what goes into the ZIP.** Filter by pixel dimensions and file type. Click any thumbnail’s checkmark to override the filters for that image.
- **Keep your own library.** Import ZIP and CBZ files, adjust the cover size, search titles and mark favorites. Clearing a download record leaves the archive in your library.
- **Read at your own pace.** Switch between single pages, two-page spreads and continuous scrolling. Read right-to-left, add bookmarks and resume where you left off.

| Capture | Reader |
| :--- | :--- |
| [![Capture preview with 14 of 16 images selected and dimension filters open](docs/images/capture.webp)](docs/images/capture.webp) | [![Reading Hokusai’s Under the Wave off Kanagawa with a bookmark on page three](docs/images/reader.webp)](docs/images/reader.webp) |
| Set an 800 × 600 minimum to leave out two smaller images. | Jump to a page or open a second collection in its own Mac window. |

*Screenshots show the macOS app with sample archives and a local test page. Artwork comes from the [Art Institute of Chicago’s open-access collection](https://www.artic.edu/open-access/open-access-images), including [Hokusai’s print](https://www.artic.edu/artworks/24645/under-the-wave-off-kanagawa-kanagawa-oki-nami-ura-also-known-as-the-great-wave-from-the-series-thirty-six-views-of-mount-fuji-fugaku-sanjurokkei).*

## Install

**macOS 14 or later** · Apple silicon and Intel

1. Check **Apple menu → About This Mac** and download one DMG from [Releases](https://github.com/hinextxx/ImageHarvester/releases/latest). Choose **`arm64.dmg`** for Apple silicon (M series) or **`amd64.dmg`** for an Intel processor (`x86_64`).
2. Open the disk image and drag **ImageHarvester** onto the **Applications** folder on the right.
3. Eject the disk image and open **ImageHarvester** from Applications.

To verify the download, save `SHA256SUMS` alongside the DMG and run `shasum -a 256 --ignore-missing -c SHA256SUMS` in that folder before opening it.

> [!IMPORTANT]
> The Mac build uses an ad hoc signature and has no Apple notarization. macOS may block the first launch. See [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445) or build from source.

**Mac updates** · If you have 0.1.2 or earlier, install a 0.1.3 or later DMG once when available. Then choose **Check for Updates…** in the app menu. In **Settings → Updates**, you can enable daily checks and automatic downloads for installation on quit. Both are off by default. [Sparkle](https://sparkle-project.org/) uses a signed patch when available and can fall back to the full download for your Mac.

**iPhone and iPad** · Open [the Xcode project](ImageHarvester/ImageHarvester.xcodeproj), select the ImageHarvester scheme and choose an iOS 17+ destination. Running on a physical device requires your own signing team. This release ships the iOS source only.

## Quick start

1. Open **Capture**, paste one or more page URLs and choose **Scan**.
2. Check the previews, adjust **Filters** and choose **Save**. Follow progress in **Downloads**.
3. Open **Library** and double-click the archive on Mac or tap it on iOS. Already have a ZIP or CBZ? Import it directly with **+**.

| Mac shortcut | Action |
| --- | --- |
| ⌘N / ⌘O | Start a capture / import an archive |
| ⌘1 / ⌘2 / ⌘3 | Switch to Library / Capture / Downloads |
| ⌘L | Focus the URL field or jump to a page in the reader |
| ⌘[ | Return to the collection |

## Storage and limits

Archives, history and preferences stay on the device. Importing creates a copy. Deleting it leaves your original file intact. There is no iCloud sync.

Scanning requests pages and images from their hosts. It reads HTML without running page scripts or using browser sign-ins. Galleries that require JavaScript or authentication may be incomplete. Only save content you have permission to keep. iOS background recovery still needs device testing.

## Build from source

Use Xcode 26 or later on a Mac. From the repository root, choose a persistent work directory outside the checkout for build products and the development library.

```sh
git config --local imageharvester.workRoot "$HOME/Developer/ImageHarvesterWork"
./scripts/dev.sh test
./scripts/dev.sh run
```

See the [developer guide](docs/development_guide.md) for iOS builds, packaging and data locations. [SwiftSoup](https://github.com/scinfu/SwiftSoup) parses HTML and [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) handles archives.

## License

ImageHarvester is available under the [MIT License](LICENSE). Third-party dependencies retain their own licenses.

## Star History

<a href="https://www.star-history.com/?repos=hinextxx%2FImageHarvester&amp;type=date&amp;legend=top-left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=hinextxx/ImageHarvester&amp;type=date&amp;theme=dark&amp;legend=top-left" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=hinextxx/ImageHarvester&amp;type=date&amp;legend=top-left" />
    <img alt="Star History chart for hinextxx/ImageHarvester" src="https://api.star-history.com/chart?repos=hinextxx/ImageHarvester&amp;type=date&amp;legend=top-left" />
  </picture>
</a>

[View stargazers on GitHub](https://github.com/hinextxx/ImageHarvester/stargazers)

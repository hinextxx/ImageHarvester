# ImageHarvester

Image Harvester is a native SwiftUI app for macOS, iPhone and iPad. Collect images from a web page, choose which ones to keep and save them as a ZIP you can read offline. You can also open an existing ZIP or CBZ collection.

## From a page to an archive

1. Open **Capture**, paste one or more page URLs and choose **Scan**.
2. Review the previews. Filter by dimensions or format, then select or exclude individual images. Your manual choices take priority.
3. Choose **Save**. Follow progress in **Downloads** and open the resulting archive in **Library**.

The scanner reads HTML without running page scripts or using your browser's login session. Images that appear only after a sign-in or JavaScript interaction may be missing.

## Reading your collection

Import a ZIP or CBZ, search by title, mark favorites and choose a cover size. Open a collection in **Single**, **Double** or **Roll** mode. You can change reading direction, jump to a page, add bookmarks and resume where you left off.

On macOS, press **⌘O** to import an archive, **⌘N** to start a capture, **⌘L** to jump to a page while reading and **⌘[** to return to the collection. To keep two books open, choose **Open in New Window** from Library Options.

The app stores archives and reading history locally. Importing copies the archive into the library. Removing a download record keeps its archive, and deleting an imported library copy leaves the original file in place. Cross-device iCloud sync is not available.

## Building from source

The app targets macOS 14 and iOS 17 or later. Use Xcode 26 or newer on a Mac. Swift Package Manager resolves [SwiftSoup](https://github.com/scinfu/SwiftSoup) for HTML parsing and [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) for archive access.

From the repository root, choose a persistent working directory outside the checkout. The development app uses this directory for its library as well as build output.

```sh
git config --local imageharvester.workRoot "$HOME/Developer/ImageHarvesterWork"
./scripts/dev.sh run
```

See the [development guide](docs/development_guide.md) for platform builds, tests and storage locations.

## Development status

This is a development build. The iOS target has compile checks, but background download recovery and device behavior still need runtime testing. The build scripts do not create signed distribution packages.

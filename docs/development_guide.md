# Development guide

## Configure the workspace

Set a dedicated absolute path outside the source tree once per checkout. Choose a persistent location because the development library lives there.

```sh
git config --local imageharvester.workRoot "$HOME/Developer/ImageHarvesterWork"
./scripts/dev.sh paths
```

For a single invocation, `IMAGE_HARVESTER_WORK_ROOT` takes precedence over the Git setting. This also works in a source tree without Git metadata. The script stops if the path is missing, relative or on an unmounted volume. It creates the working directories when needed.

## Build and test

Run these commands from the repository root with Xcode 26 or later selected.

| Command | Purpose |
| --- | --- |
| `./scripts/dev.sh run` | Restart the macOS development app with its local library |
| `./scripts/dev.sh build` | Build the macOS target |
| `./scripts/dev.sh ios` | Compile for a generic iOS Simulator destination without booting a device |
| `./scripts/dev.sh test` | Run the HarvesterCore suite with Swift Testing |
| `./scripts/dev.sh lint` | Check Swift formatting |
| `./scripts/dev.sh format` | Format Swift sources in place |
| `./scripts/dev.sh exec bash "$PWD/scripts/test_dev.sh"` | Check command routing and directory isolation with mock tools |

The shared Xcode scheme is `ImageHarvester`. The scripts use one DerivedData directory for both destinations. The macOS run command uses ad hoc signing. Physical iOS devices require a signing team and provisioning.

## Working directory layout

| Relative path | Contents |
| --- | --- |
| `native/runtime/` | Development library, archives, preferences and download history |
| `native/DerivedData/` | Xcode build products and intermediates |
| `native/swift-build/` | Swift Package Manager test products |
| `native/packages/` and `native/cache/` | Dependencies and compiler caches |
| `tmp/` and `qa/` | Temporary files and generated test fixtures |

The `exec` command starts in `native/runtime/work`. Pass absolute paths to scripts. To generate a separate sample library with mixed cover sizes, run the following command from the repository root.

```sh
./scripts/dev.sh exec python3 "$PWD/ImageHarvester/script/make_library_fixture.py"
```

The generator prints a new directory suitable for the app's `--data-directory` argument. It does not import anything into the development library.

## Source layout

- [App](../ImageHarvester/App) contains SwiftUI scenes, views, stores and services. AppKit and UIKit handle desktop collection selection and the reading canvases.
- [HarvesterCore](../ImageHarvester/Sources/HarvesterCore) handles parsing, image validation, archive sessions, library queries and reader navigation.
- [HarvesterCoreTests](../ImageHarvester/Tests/HarvesterCoreTests) covers these behaviors with deterministic fixtures.

CI checks scripts and formatting, runs the core suite, then compiles both destinations. Device behavior, gestures and background transfers require separate runtime checks.

## Package a macOS release

Run **Build and test** from the Actions tab on `main` with **Build arm64 and amd64 macOS DMGs after all checks pass** enabled. The workflow checks both destinations before packaging and retains both DMGs and `SHA256SUMS` for five days. It has read-only repository permissions and cannot publish a release.

To package locally, install Python 3.11 or later and use the same work root as the development build. The script installs the pinned DMG tools in a virtual environment under `native/cache/dmgbuild/` in that work root.

```sh
./scripts/dev.sh exec bash "$PWD/scripts/package_macos.sh"
```

The script builds one Xcode target with both architectures in the existing DerivedData directory. It stages and signs one architecture at a time. It writes `arm64` (Apple silicon) and `amd64` (Intel x86_64) DMGs plus `SHA256SUMS` to `release/macos/<version>/` under the configured work root. The app includes the [ImageHarvester MIT license](../LICENSE) and the licenses for both dependencies. It uses ad hoc signing without Apple notarization. Debug and Release have separate bundle identifiers.

The packaging step mounts each DMG read-only and checks that the executable contains only the specified architecture. It verifies the app and volume icons, the Finder layout, the link to `/Applications` and the app signature. Both images must pass before the script writes the checksums.

Before publishing, download the workflow artifact, extract it, and run `shasum -a 256 -c SHA256SUMS` in the folder containing both DMGs. Open each DMG and confirm that the app appears on the left and Applications on the right. Publish both DMGs and the checksum file as separate release assets.

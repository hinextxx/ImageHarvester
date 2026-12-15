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

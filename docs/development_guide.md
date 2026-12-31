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
| `./scripts/dev.sh exec python3 -B "$PWD/scripts/updates/test_publish.py"` | Exercise architecture selection, delta validation and feed generation offline |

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

Increase both `MARKETING_VERSION` and the integer `CURRENT_PROJECT_VERSION` in [Configuration.xcconfig](../ImageHarvester/Configuration.xcconfig). Use the same version and build number on both architectures. Keep the exact DMGs from each published release. Deltas require the original files.

Run **Build and test** from the Actions tab on `main` with **Build arm64 and amd64 macOS DMGs after all checks pass** enabled. The workflow checks both destinations before packaging and retains both DMGs, any verified deltas and `SHA256SUMS` for five days. It runs `prepare_updates.sh` with `--prepare-only`. CI has no update signing key. It has read-only repository permissions and cannot publish a release.

To package locally, install Python 3.11 or later and use the same work root as the development build. The script installs the pinned DMG tools in a virtual environment under `native/cache/dmgbuild/` in that work root.

```sh
./scripts/dev.sh exec bash "$PWD/scripts/package_macos.sh"
```

The script builds one Xcode target with both architectures in the existing DerivedData directory. It stages and signs one architecture at a time. It writes `arm64` (Apple silicon) and `amd64` (Intel x86_64) DMGs plus `SHA256SUMS` to `release/macos/<version>/` under the configured work root. The app includes the [ImageHarvester MIT license](../LICENSE) and the SwiftSoup, ZIPFoundation and Sparkle licenses. It uses ad hoc signing without Apple notarization. Debug and Release have separate bundle identifiers.

The packaging step mounts each DMG read-only and checks that the executable contains only the specified architecture. It verifies the app and volume icons, the Finder layout, the link to `/Applications` and the app signature. Both images must pass before the script writes the checksums.

## Sign and publish macOS updates

Version 0.1.3 (build 4) is the first release with an updater. Earlier versions need a manual DMG install. Only packaged Mac builds have a feed. Debug builds never poll GitHub and the iOS app does not embed Sparkle. The [Swift package](../ImageHarvester/SparkleDistribution/Package.swift) pins the Sparkle 2.11.2 framework and its matching command-line tools by checksum.

The packaged app and nested helpers use ad hoc code signatures. To load the embedded framework without a shared Apple Team ID, the main app has a [library validation exception](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.disable-library-validation). This weakens restrictions on libraries the app can load. The sandbox stays enabled. Remove this exception when signing the app and nested components with the same Developer ID.

Sparkle authenticates the feed, DMGs and deltas separately using Ed25519. The public key is in [Updates.plist](../ImageHarvester/Updates.plist). The private key for the `ImageHarvester` account stays in the signing Mac’s Keychain. Keep a secure backup of the key. Never commit it, log it or upload it to CI. This app requires signed feeds with its bundle ID, verifies updates before extraction and disables expiration of signature failures. Losing the key would require a manual reinstall for users to trust a new key. See [Sparkle’s signing settings](https://sparkle-project.org/documentation/customization/).

Before packaging a release, add `scripts/updates/notes/<version>.json` using [0.1.4](../scripts/updates/notes/0.1.4.json) as a template. Write one change per entry in English (`en`) and Simplified Chinese (`zh-Hans`). Use plain text without numbering. The signing script embeds a numbered list in each feed and links to the matching GitHub release. Each item shows both languages so users of older English-only builds can read the Chinese text too. Missing notes or blank translations stop update preparation, including CI's `--prepare-only` step.

1. Use the locally packaged files or extract the artifact from a trusted workflow run for the exact release commit to a dedicated directory in your work root. Run `./scripts/dev.sh build` on the signing Mac if the Sparkle tools are missing.
2. Verify the filenames, checksums and Finder layout before signing. From the project root, replace the example path below with the absolute directory containing the two final DMGs and `SHA256SUMS`.

```sh
release="/absolute/path/to/release/macos/0.1.3"
(cd "$release" && shasum -a 256 -c SHA256SUMS)
./scripts/dev.sh exec bash "$PWD/scripts/prepare_updates.sh" "$release"
```

3. Check the output for both architectures. The script verifies earlier public DMGs against the SHA-256 digests from GitHub, then prepares [Sparkle deltas](https://sparkle-project.org/documentation/delta-updates/) from up to three earlier stable versions per CPU starting at 0.1.3. It applies every patch, including those from CI, and compares the restored bundle with the target. Each signed feed always offers the full DMG. The first release has no deltas.
4. Create a draft GitHub release tagged `v<version>` at the verified commit. Attach the two DMGs, all generated `.delta` files, `SHA256SUMS`, `appcast-arm64.xml` and `appcast-amd64.xml` as individual assets. The checksum list covers the versioned downloads. The XML files have embedded signatures. Keep all files byte-for-byte unchanged after signing.
5. Publish the complete release as **Latest**. Verify that both `releases/latest/download/appcast-<arch>.xml` URLs work without authentication. Test **Check for Updates…** from the previous release installed in Applications. Check the version and library after restart, then test the full download from an older build without a matching patch.

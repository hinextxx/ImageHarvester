#!/usr/bin/env bash
# Run via scripts/dev.sh exec bash "$PWD/scripts/package_macos.sh".
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../ImageHarvester" && pwd)"
work="${IMAGE_HARVESTER_WORK_ROOT:?Use scripts/dev.sh exec}/native"
tools="$root/../scripts/dmg"
cache="$work/cache/dmgbuild"
export PIP_CACHE_DIR="$cache/pip"
export PYTHONPYCACHEPREFIX="$cache/pycache"
export CLANG_MODULE_CACHE_PATH="$work/cache/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$work/cache/swift"
mkdir -p "$work/DerivedData" "$work/packages" "$cache"

if [[ ! -x "$cache/venv/bin/python3" ]]; then
  for python in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3; do
    if "$python" -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
      "$python" -m venv "$cache/venv"
      break
    fi
  done
fi
python="$cache/venv/bin/python3"
[[ -x "$python" ]] || { echo 'Python 3.11 or newer is required to make the DMGs.' >&2; exit 1; }
"$python" -m pip install --disable-pip-version-check --only-binary=:all: --require-hashes \
  -r "$tools/requirements.txt"

# Use the shared scheme and package cache. Keep Debug's bundle ID separate.
xcodebuild -project "$root/ImageHarvester.xcodeproj" -scheme ImageHarvester \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$work/DerivedData" -packageCachePath "$work/cache/spm" -clonedSourcePackagesDirPath "$work/packages" \
  -onlyUsePackageVersionsFromResolvedFile \
  ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' SWIFT_OPTIMIZATION_LEVEL=-O \
  CODE_SIGNING_ALLOWED=NO DEBUG_INFORMATION_FORMAT= \
  'OTHER_SWIFT_FLAGS=$(inherited) -file-prefix-map "$(SRCROOT)=." -file-prefix-map "$(BUILD_DIR)=./build"' build

products="$work/DerivedData/Build/Products/Release"
app="$products/ImageHarvesterNative.app"
info="$app/Contents/Info.plist"
executable="$app/Contents/MacOS/ImageHarvesterNative"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.imageharvester.native ]]
[[ "$(plutil -extract LSMinimumSystemVersion raw "$info")" == 14.0 ]]
archs="$(lipo -archs "$executable")"
echo "Mach-O architectures: $archs"
for arch in arm64 x86_64; do
  [[ " $archs " == *" $arch "* ]] || { echo "Missing $arch" >&2; exit 1; }
done
out="$IMAGE_HARVESTER_WORK_ROOT/release/macos/$version"
mkdir -p "$out"
if compgen -G "$out/appcast-*.xml" >/dev/null || compgen -G "$out/*.delta" >/dev/null; then
  echo 'The output directory already contains update assets. Keep them with their original DMGs.' >&2
  echo "Use a new version or move the complete release directory before repackaging: $out" >&2
  exit 1
fi
test -s "$app/Contents/Resources/AppIcon.icns"
xcrun swift -module-cache-path "$work/cache/swift" "$tools/background.swift" "$cache"

# Keep the single incremental Xcode product intact. Stage only one slice at a time.
package_slice() (
  set -euo pipefail
  local arch="$1" label="$2" stage bundle binary resources image mount
  stage="$(mktemp -d "$cache/stage.XXXXXXXX")"
  trap 'rm -rf -- "$stage"' EXIT
  bundle="$stage/ImageHarvester.app"
  ditto --arch "$arch" --norsrc --noextattr --noacl "$app" "$bundle"
  binary="$bundle/Contents/MacOS/ImageHarvesterNative"
  [[ "$(lipo -archs "$binary")" == "$arch" ]]
  # Drop linker debug symbols that include absolute Swift module paths.
  xcrun strip -S "$binary"
  if LC_ALL=C grep -aEq '/Users/|/Volumes/|/private/var/folders/|/home/runner/' "$binary"; then
    echo 'Unexpected machine-local path in release executable.' >&2
    exit 1
  fi

  resources="$bundle/Contents/Resources"
  install -m 644 "$root/../LICENSE" "$resources/ImageHarvester-LICENSE.txt"
  for package in SwiftSoup ZIPFoundation; do
    install -m 644 "$work/packages/checkouts/$package/LICENSE" "$resources/$package-LICENSE.txt"
  done

  # Configure the staged copy only. Local builds must not poll the release feed.
  install -m 644 "$work/packages/artifacts/sparkledistribution/Sparkle/LICENSE" "$resources/Sparkle-LICENSE.txt"
  (cd "$root" && /usr/libexec/PlistBuddy -c "Merge Updates.plist" "$bundle/Contents/Info.plist")
  plutil -insert SUFeedURL -string \
    "https://github.com/hinextxx/ImageHarvester/releases/latest/download/appcast-$label.xml" \
    "$bundle/Contents/Info.plist"

  # Re-sign thinned nested code inside out, without assigning the host's entitlements to helpers.
  local framework nested
  framework="$bundle/Contents/Frameworks/Sparkle.framework"
  nested="$framework/Versions/B"
  for component in "$nested"/XPCServices/{Installer,Downloader}.xpc \
    "$nested/Autoupdate" "$nested/Updater.app" "$framework"; do
    codesign --force --sign - --options runtime --timestamp=none "$component"
  done
  codesign --force --sign - --options runtime --timestamp=none \
    --entitlements "$root/Release.entitlements" "$bundle"
  codesign --verify --deep --strict --verbose=2 "$bundle"
  codesign --display --xml --entitlements - "$bundle" | "$python" -c '
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    if plistlib.load(f) != plistlib.loads(sys.stdin.buffer.read()):
        raise SystemExit("Unexpected signed entitlements")
' "$root/Release.entitlements"

  image="$out/ImageHarvester-$version-macOS-$label.dmg"
  "$python" -m dmgbuild -s "$tools/layout.py" -D "app=$bundle" \
    -D "background=$cache/background.png" ImageHarvester "$image"

  hdiutil verify "$image"
  mount="$(hdiutil attach -readonly -nobrowse -noautoopen -plist "$image" | \
    "$python" -c 'import plistlib,sys
entries = plistlib.loads(sys.stdin.buffer.read())["system-entities"]
print(next(e["mount-point"] for e in entries if "mount-point" in e))')"
  trap 'hdiutil detach "$mount"; rm -rf -- "$stage"' EXIT
  "$python" "$tools/verify.py" "$mount" "$version" "$label"
  cmp "$root/../LICENSE" "$mount/ImageHarvester.app/Contents/Resources/ImageHarvester-LICENSE.txt"
  [[ "$(lipo -archs "$mount/ImageHarvester.app/Contents/MacOS/ImageHarvesterNative")" == "$arch" ]]
  codesign --verify --deep --strict --verbose=2 "$mount/ImageHarvester.app"
  hdiutil detach "$mount"
  trap 'rm -rf -- "$stage"' EXIT
  echo "Verified $label DMG ($arch)"
)

package_slice arm64 arm64
package_slice x86_64 amd64
cd "$out"
shasum -a 256 "ImageHarvester-$version-macOS-"{arm64,amd64}.dmg > SHA256SUMS
shasum -a 256 -c SHA256SUMS
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  printf 'directory=%s\n' "$out" >> "$GITHUB_OUTPUT"
fi

#!/usr/bin/env bash
# Run via scripts/dev.sh exec bash "$PWD/scripts/package_macos.sh".
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../ImageHarvester" && pwd)"
work="${IMAGE_HARVESTER_WORK_ROOT:?Use scripts/dev.sh exec}/native"
out="$IMAGE_HARVESTER_WORK_ROOT/release"
export CLANG_MODULE_CACHE_PATH="$work/cache/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$work/cache/swift"
mkdir -p "$work/DerivedData" "$work/packages" "$out"

# Use the shared scheme and package cache. Keep Debug's bundle ID separate.
xcodebuild -project "$root/ImageHarvester.xcodeproj" -scheme ImageHarvester \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$work/DerivedData" -clonedSourcePackagesDirPath "$work/packages" \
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
# Drop linker debug symbols that include absolute Swift module paths before signing.
xcrun strip -S "$executable"
if LC_ALL=C grep -aEq '/Users/|/Volumes/|/private/var/folders/|/home/runner/' "$executable"; then
  echo 'Unexpected machine-local path in release executable.' >&2
  exit 1
fi

resources="$app/Contents/Resources"
for package in SwiftSoup ZIPFoundation; do
  install -m 644 "$work/packages/checkouts/$package/LICENSE" "$resources/$package-LICENSE.txt"
done

# The bundle contains no nested executable code. Preserve sandboxing without
# embedding a developer identity, profile or debugging entitlements.
codesign --force --sign - --options runtime --timestamp=none \
  --entitlements "$root/Release.entitlements" "$app"
codesign --verify --deep --strict --all-architectures --verbose=2 "$app"
codesign --display --xml --entitlements - "$app" | python3 -c '
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    if plistlib.load(f) != plistlib.loads(sys.stdin.buffer.read()):
        raise SystemExit("Unexpected signed entitlements")
' "$root/Release.entitlements"

# Rename only the outer folder for Finder. The executable keeps its build name.
cd "$products"
archive="ImageHarvester-$version-macOS-universal.zip"
export COPYFILE_DISABLE=1
python3 - "$app" "$out/$archive" <<'PY'
from pathlib import Path
import sys, zipfile

app = Path(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], 'w', zipfile.ZIP_DEFLATED) as z:
    for file in sorted(app.rglob('*')):
        if file.is_symlink() or file.name.startswith('.') or file.suffix in ('.dylib', '.dSYM'):
            raise SystemExit(f'Unexpected bundle entry: {file.name}')
        if file.is_file():
            z.write(file, Path('ImageHarvester.app') / file.relative_to(app))
PY
cd "$out"
unzip -tq "$archive"
shasum -a 256 "$archive" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
printf 'Packaged %s\n' "$archive"

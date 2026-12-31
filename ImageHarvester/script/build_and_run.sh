#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "${IMAGE_HARVESTER_NATIVE_MANAGED:-}" != 1 ]]; then
  exec "$root/../scripts/dev.sh" exec env IMAGE_HARVESTER_NATIVE_MANAGED=1 "$root/script/build_and_run.sh" "$@"
fi
work="${IMAGE_HARVESTER_WORK_ROOT:?Run through scripts/dev.sh}/native"
mode="${1:-run}"
mkdir -p "$work"/{DerivedData,packages,cache,runtime,logs}
export CLANG_MODULE_CACHE_PATH="$work/cache/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$work/cache/swift"
cd "$root"
case "$mode" in
  format)
    exec xcrun swift-format format --in-place --recursive App Sources Tests Package.swift ;;
  lint)
    exec xcrun swift-format lint --strict --recursive App Sources Tests Package.swift ;;
  test)
    exec swift test --package-path "$root" --scratch-path "$work/swift-build" \
      --cache-path "$work/cache/spm" --config-path "$work/cache/config" --security-path "$work/cache/security"
    ;;
  build|ios|run|--debug|--logs|--telemetry|--verify) ;;
  *) echo 'Usage: build_and_run.sh [build|ios|test|format|lint|run|--debug|--logs|--telemetry|--verify]' >&2; exit 2 ;;
esac
destination='platform=macOS'
if [[ "$mode" == ios ]]; then destination='generic/platform=iOS Simulator'; fi
bundle="$work/DerivedData/Build/Products/Debug/ImageHarvester.app"
if [[ "$mode" != build && "$mode" != ios ]]; then
  # Debug and installed releases share a process name. Match only this workspace's executable.
  executable="$bundle/Contents/MacOS/ImageHarvester"
  escaped="$(printf '%s\n' "$executable" | sed 's/[][\\.^$*+?(){}|]/\\&/g')"
  debug_process="^$escaped([[:space:]]|$)"
  pkill -f "$debug_process" 2>/dev/null || true
fi
xcodebuild -project "$root/ImageHarvester.xcodeproj" -scheme ImageHarvester \
  -configuration Debug -destination "$destination" -derivedDataPath "$work/DerivedData" \
  -packageCachePath "$work/cache/spm" -clonedSourcePackagesDirPath "$work/packages" CODE_SIGNING_ALLOWED=NO build
if [[ "$mode" == build || "$mode" == ios ]]; then exit 0; fi
codesign --force --deep --sign - "$bundle"
open -n "$bundle" --args --data-directory "$work/runtime"
case "$mode" in
  --debug) sleep 1; exec lldb -p "$(pgrep -nf "$debug_process")" ;;
  --logs|--telemetry)
    exec /usr/bin/log stream --info --style compact --predicate "processImagePath == \"$executable\"" ;;
  --verify) sleep 2; pgrep -f "$debug_process" ;;
esac

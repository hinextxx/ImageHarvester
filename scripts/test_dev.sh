#!/usr/bin/env bash
set -euo pipefail

readonly project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly dev="$project_root/scripts/dev.sh"
if [[ "${IMAGE_HARVESTER_SCRIPT_TEST_MANAGED:-}" != 1 ]]; then
  exec "$dev" exec env IMAGE_HARVESTER_SCRIPT_TEST_MANAGED=1 "$project_root/scripts/test_dev.sh"
fi

test_root="$(mktemp -d "$TMPDIR/native-dev-test.XXXXXX")"
readonly test_root
trap 'rm -rf "$test_root"' EXIT
export IMAGE_HARVESTER_WORK_ROOT="$test_root/work with spaces"
export EXPECTED_HOME="$HOME"
export MOCK_CALLS="$test_root/tool-calls"
mkdir -p "$test_root/bin"
export PATH="$test_root/bin:$PATH"

# No real builds, process termination, signing or app launches in these smoke tests.
cat > "$test_root/bin/mock" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
test "$HOME" = "$EXPECTED_HOME"
test "$IMAGE_HARVESTER_DATA_DIR" = "$IMAGE_HARVESTER_WORK_ROOT/native/runtime"
test "$TMPDIR" = "$IMAGE_HARVESTER_WORK_ROOT/tmp"
test "$CLANG_MODULE_CACHE_PATH" = "$IMAGE_HARVESTER_WORK_ROOT/native/cache/clang"
printf '%s\n' "$(basename "$0")" "$@" >> "$MOCK_CALLS"
exit "${MOCK_EXIT:-0}"
MOCK
chmod +x "$test_root/bin/mock"
for name in swift xcrun xcodebuild pkill codesign open; do
  ln -s mock "$test_root/bin/$name"
done

"$dev" exec bash -c '
  set -euo pipefail
  test "$TMPDIR" = "$IMAGE_HARVESTER_WORK_ROOT/tmp"
  test "$TEMP" = "$TMPDIR" && test "$TMP" = "$TMPDIR"
  test "$IMAGE_HARVESTER_DATA_DIR" = "$IMAGE_HARVESTER_WORK_ROOT/native/runtime"
  test "$PWD" = "$IMAGE_HARVESTER_DATA_DIR/work"
  test "$HOME" = "$EXPECTED_HOME"
  test -d "$IMAGE_HARVESTER_WORK_ROOT/qa"
  printf "%s\n" "$@"
' bash 'argument with spaces' --flag > "$test_root/exec-args"
diff -u <(printf '%s\n' 'argument with spaces' --flag) "$test_root/exec-args"

for entry in "$dev" "$project_root/ImageHarvester/script/build_and_run.sh"; do
  : > "$MOCK_CALLS"
  "$entry" test
  grep -qx swift "$MOCK_CALLS"
  grep -qx "$IMAGE_HARVESTER_WORK_ROOT/native/swift-build" "$MOCK_CALLS"
  : > "$MOCK_CALLS"
  "$entry" build
  grep -qx xcodebuild "$MOCK_CALLS"
  grep -qx 'platform=macOS' "$MOCK_CALLS"
  grep -qx "$IMAGE_HARVESTER_WORK_ROOT/native/DerivedData" "$MOCK_CALLS"
done

: > "$MOCK_CALLS"
"$dev" ios
grep -qx 'generic/platform=iOS Simulator' "$MOCK_CALLS"
: > "$MOCK_CALLS"
"$dev" lint
grep -qx -- '--strict' "$MOCK_CALLS"
: > "$MOCK_CALLS"
"$dev" fmt
grep -qx -- '--in-place' "$MOCK_CALLS"
: > "$MOCK_CALLS"
"$dev" check
grep -qx xcodebuild "$MOCK_CALLS"
: > "$MOCK_CALLS"
"$dev" run
debug_bundle="$IMAGE_HARVESTER_WORK_ROOT/native/DerivedData/Build/Products/Debug/ImageHarvester.app"
grep -Fqx "$debug_bundle" "$MOCK_CALLS"
grep -Fq '/Debug/ImageHarvester\.app/Contents/MacOS/ImageHarvester([[:space:]]|$)' "$MOCK_CALLS"
grep -qx "$IMAGE_HARVESTER_WORK_ROOT/native/runtime" "$MOCK_CALLS"
test ! -e "$IMAGE_HARVESTER_WORK_ROOT/target"
test ! -e "$IMAGE_HARVESTER_WORK_ROOT/runtime"

if IMAGE_HARVESTER_WORK_ROOT=relative "$dev" paths 2>/dev/null; then
  echo 'Relative work roots must be rejected.' >&2; exit 1
fi
touch "$test_root/not-a-directory"
if IMAGE_HARVESTER_WORK_ROOT="$test_root/not-a-directory" "$dev" paths 2>/dev/null; then
  echo 'Unavailable work roots must fail, not fall back.' >&2; exit 1
fi
if "$dev" exec false; then
  echo 'Child command failures must be propagated.' >&2; exit 1
fi
if MOCK_EXIT=17 "$dev" build; then
  echo 'Build failures must be propagated.' >&2; exit 1
else
  test "$?" -eq 17
fi
if "$dev" exec 2>/dev/null || "$dev" unsupported 2>/dev/null || "$dev" build unexpected 2>/dev/null; then
  echo 'Invalid commands/arguments must be rejected.' >&2; exit 1
fi
printf 'Native development path and command smoke tests passed.\n'

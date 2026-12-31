#!/usr/bin/env bash
# Run via scripts/dev.sh exec with an absolute path to the release assets.
set -euo pipefail
work="${IMAGE_HARVESTER_WORK_ROOT:?Use scripts/dev.sh exec}"
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")/updates" && pwd)"
tools="$work/native/packages/artifacts/sparkledistribution/Sparkle/bin"
release="${1:?Supply the directory containing the two verified DMGs}"
[[ "$release" == /* && -d "$release" && -x "$tools/BinaryDelta" ]]
shift
if [[ "${GITHUB_ACTIONS:-}" == true && "${1:-}" != --prepare-only ]]; then
  echo 'Sign release assets on the local Mac.' >&2
  exit 1
fi
(cd "$release" && shasum -a 256 -c SHA256SUMS)
history="$(mktemp -d "$work/tmp/update-history.XXXXXXXX")"
trap 'rm -rf -- "$history"' EXIT
python3 -B "$scripts/history.py" "$release" "$history"
python3 -B "$scripts/publish.py" --tools "$tools" --release "$release" --previous "$history" "$@"
(cd "$release" && shasum -a 256 -c SHA256SUMS)

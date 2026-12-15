#!/usr/bin/env bash
set -euo pipefail

readonly project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_root="${IMAGE_HARVESTER_WORK_ROOT:-}"
if [[ -z "$work_root" ]]; then
  work_root="$(git -C "$project_root" config --local --get imageharvester.workRoot 2>/dev/null || true)"
fi
readonly work_root

usage() {
  printf 'Usage: %s {paths|build|check|ios|test|lint|format|fmt|run|--debug|--logs|--telemetry|--verify|exec}\n' "$0"
  printf 'Native SwiftUI macOS/iOS development. check aliases build; fmt aliases format.\n'
  printf 'exec <command> [args...] runs a debugger or QA tool in the managed environment.\n'
}

command_name="${1:-paths}"
if [[ "$command_name" == "--help" || "$command_name" == "-h" ]]; then
  usage
  exit 0
fi
case "$command_name" in
  paths|build|check|ios|test|lint|format|fmt|run|--debug|--logs|--telemetry|--verify|exec) ;;
  *) usage >&2; exit 2 ;;
esac
if [[ "$#" -gt 0 ]]; then shift; fi
if [[ "$command_name" == exec ]]; then
  if [[ "$#" -eq 0 ]]; then usage >&2; exit 2; fi
elif [[ "$#" -ne 0 ]]; then
  usage >&2
  exit 2
fi

if [[ "$work_root" != /* ]]; then
  printf 'Set IMAGE_HARVESTER_WORK_ROOT or git config --local imageharvester.workRoot to an absolute path.\n' >&2
  exit 2
fi
if [[ "$work_root" == /Volumes/* ]]; then
  volume_path="${work_root#/Volumes/}"
  if [[ ! -d "/Volumes/${volume_path%%/*}" ]]; then
    printf 'The configured work volume is not mounted.\n' >&2
    exit 1
  fi
fi
if [[ "$work_root" == / ]]; then
  printf 'Choose a dedicated work directory.\n' >&2
  exit 1
fi

# Keep native output and temporary files off the source disk without changing HOME.
export IMAGE_HARVESTER_WORK_ROOT="$work_root"
export TMPDIR="$work_root/tmp"
export TMP="$TMPDIR"
export TEMP="$TMPDIR"
export IMAGE_HARVESTER_DATA_DIR="$work_root/native/runtime"
mkdir -p "$TMPDIR" "$work_root/qa" "$IMAGE_HARVESTER_DATA_DIR/work"

case "$command_name" in
  paths)
    printf 'Source: %s\nBuilds/caches: %s\nTemporary files: %s\nRuntime data: %s\nQA: %s\n' \
      "$project_root/ImageHarvester" "$work_root/native" "$TMPDIR" \
      "$IMAGE_HARVESTER_DATA_DIR" "$work_root/qa"
    ;;
  exec)
    cd "$IMAGE_HARVESTER_DATA_DIR/work"
    exec "$@"
    ;;
  *)
    case "$command_name" in
      check) command_name=build ;;
      fmt) command_name=format ;;
    esac
    exec env IMAGE_HARVESTER_NATIVE_MANAGED=1 \
      "$project_root/ImageHarvester/script/build_and_run.sh" "$command_name"
    ;;
esac

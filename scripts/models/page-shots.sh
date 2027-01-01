#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat <<'HELP'
Usage: scripts/models/page-shots.sh [--appearance light|dark] [output folder]

Holds the Debug app lock, builds the Debug app and walks the Models page through its states: the
page, the languages of a model, what the speeds mean, a download, a failed download, a model that
loads, one that won't load, one just installed, and the narrowest window. Captures only its windows,
in light and dark or in the one of --appearance, to .build/models-page, and prints what each click and
key did. The models are stand-ins in a scratch folder: nothing is downloaded, loaded or deleted, and
the stored active model stays as it is. The app makes its clicks and keys for its own windows and
never takes focus.
Exits 1 when a check fails. Needs Screen Recording for the terminal.
HELP
  exit 0
fi

cd "$(dirname "$0")/../.."
if [[ "${DEBUG_APP_LOCK_HELD:-}" != 1 ]]; then
  exec scripts/with-debug-app.sh scripts/models/page-shots.sh "$@"
fi
appearance=()
if [[ "${1:-}" == --appearance ]]; then
  [[ "${2:-}" == light || "${2:-}" == dark ]] || {
    echo "page-shots: --appearance takes light or dark." >&2
    exit 2
  }
  # VocabularyHarness, which takes the captures, reads the first. The theme lets the window open in it.
  appearance=(-vocabularyAppearance "$2" -appTheme "$2")
  shift 2
fi
out="${1:-$PWD/.build/models-page}"
mkdir -p "$out"
executable="$PWD/.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app/Contents/MacOS/OpenVocally"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/models-page.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
capture="$PWD/.build/capture-windows"
swiftc -O scripts/lib/capture-windows.swift -o "$capture"

running() {
  ps -axo pid=,comm= | awk -v exe="$executable" '{ pid = $1; sub(/^[ \t]*[0-9]+[ \t]+/, ""); if ($0 == exe) print pid }'
}

RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh -modelsHarness "$scratch" -dataFolder "$scratch/data" \
  -windowBackground solid -ApplePersistenceIgnoreState YES ${appearance[@]+"${appearance[@]}"}
for _ in $(seq 1 1200); do
  if [[ -f "$scratch/state.txt" ]]; then
    read -r name windows <"$scratch/state.txt"
    if [[ "$windows" == *" "* ]]; then
      # shellcheck disable=SC2086
      "$capture" "$out/$name.png" $windows
    else
      screencapture -x -o -l "$windows" "$out/$name.png"
    fi
    echo "$out/$name.png"
    rm "$scratch/state.txt"
  fi
  [[ -f "$scratch/checks.txt" ]] && break
  sleep 0.1
done
[[ -f "$scratch/checks.txt" ]] || {
  echo "page-shots: the app did not finish." >&2
  for pid in $(running); do kill "$pid"; done
  exit 1
}
for _ in $(seq 1 40); do
  [[ -z "$(running)" ]] && break
  sleep 0.25
done
cat "$scratch/checks.txt"
! grep -q '^FAIL' "$scratch/checks.txt"

#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat <<'HELP'
Usage: scripts/vocabulary/page-shots.sh [output folder]

Holds the Debug app lock, builds the Debug app and walks the Vocabulary page through its states:
empty, twelve words, an ordinary wrong spelling, a word that always replaces, a word open, search,
after a relaunch, with a file that cannot be read or renamed, with 500 words, and with a file that
cannot be written. Captures only its window, in light and dark, to .build/vocabulary-page, and
prints what each click and key did. The app makes those events for its own window, never takes
focus, and keeps its words in a scratch folder.
Exits 1 when a check fails. Needs Screen Recording for the terminal.
HELP
  exit 0
fi

cd "$(dirname "$0")/../.."
if [[ "${DEBUG_APP_LOCK_HELD:-}" != 1 ]]; then
  exec scripts/with-debug-app.sh scripts/vocabulary/page-shots.sh "$@"
fi
out="${1:-$PWD/.build/vocabulary-page}"
mkdir -p "$out"
executable="$PWD/.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app/Contents/MacOS/OpenVocally"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/vocabulary-page.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/broken" "$scratch/crowd"
python3 -I -c '
import json
entries = [{"term": "Term %d" % n, "soundsLike": ["term numer %d" % n], "always": False} for n in range(500)]
entries[495]["soundsLike"] = ["wrong spelling %d" % n for n in range(12)]
print(json.dumps({"version": 1, "vocabulary": {"entries": entries}}))
' >"$scratch/crowd/vocabulary.json"
echo 'not json' >"$scratch/broken/vocabulary.json"

running() {
  ps -axo pid=,comm= | awk -v exe="$executable" '{ pid = $1; sub(/^[ \t]*[0-9]+[ \t]+/, ""); if ($0 == exe) print pid }'
}

# Runs the app once on a data folder and captures each state it names.
walk() {
  local data="$1" run="$scratch/run" name window
  rm -rf "$run"
  mkdir -p "$run"
  RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh -vocabularyHarness "$run" -dataFolder "$data" \
    -windowBackground solid -ApplePersistenceIgnoreState YES
  for _ in $(seq 1 1200); do
    if [[ -f "$run/state.txt" ]]; then
      read -r name window <"$run/state.txt"
      screencapture -x -o -l "$window" "$out/$name.png"
      echo "$out/$name.png"
      rm "$run/state.txt"
    fi
    [[ -f "$run/checks.txt" ]] && break
    sleep 0.1
  done
  [[ -f "$run/checks.txt" ]] || {
    echo "page-shots: the app did not finish." >&2
    for pid in $(running); do kill "$pid"; done
    exit 1
  }
  tee -a "$scratch/checks.txt" <"$run/checks.txt"
  for _ in $(seq 1 40); do
    [[ -z "$(running)" ]] && break
    sleep 0.25
  done
}

walk "$scratch/data"
walk "$scratch/data"
walk "$scratch/broken"
walk "$scratch/crowd"
echo "kept: $(ls "$scratch/broken" | tr '\n' ' ')"
! grep -q '^FAIL' "$scratch/checks.txt"

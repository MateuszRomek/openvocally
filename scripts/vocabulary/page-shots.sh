#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat <<'HELP'
Usage: scripts/vocabulary/page-shots.sh [--fix] [--appearance light|dark] [output folder]

Holds the Debug app lock, builds the Debug app and walks the Vocabulary page through its states:
empty, a word being added, twelve words, a wide window with and without the pointer on a row, each
side of a row being edited, a wrong spelling that is too short, the pointer on a row, search, after a
relaunch, with a file that cannot be read or renamed, with 500 words, with a file that cannot be
written, and in the narrowest window. Then it fixes misheard words in the detail of a transcript: Fix
at a selected word, the field, an ordinary word, a long selection, the menu, and what closes the
popover. --fix does only that. Captures only its windows, in light and dark or in the one of
--appearance, to .build/vocabulary-page, copies the fixed words there as fixed-vocabulary.json, and
prints what each click and key did. It also measures the field, the card, the dividers, the wash and
the fields of a row, in a wide window and in the narrowest one. The app makes those events for its
own windows, never takes focus, and keeps its words and transcripts in a scratch folder.
Exits 1 when a check fails. Needs Screen Recording for the terminal.
HELP
  exit 0
fi

cd "$(dirname "$0")/../.."
if [[ "${DEBUG_APP_LOCK_HELD:-}" != 1 ]]; then
  exec scripts/with-debug-app.sh scripts/vocabulary/page-shots.sh "$@"
fi
only=
appearance=()
while [[ "${1:-}" == --* ]]; do
  case "$1" in
    --fix) only=fix ;;
    --appearance)
      [[ "${2:-}" == light || "${2:-}" == dark ]] || {
        echo "page-shots: --appearance takes light or dark." >&2
        exit 2
      }
      # The theme too, so the window opens in it.
      appearance=(-vocabularyAppearance "$2" -appTheme "$2")
      shift
      ;;
    *)
      echo "page-shots: unknown option $1" >&2
      exit 2
      ;;
  esac
  shift
done
out="${1:-$PWD/.build/vocabulary-page}"
mkdir -p "$out"
executable="$PWD/.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app/Contents/MacOS/OpenVocally"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/vocabulary-page.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/broken" "$scratch/crowd"
python3 -I -c '
import json
entries = [{"term": "Term %d" % n, "soundsLike": ["trenn %d" % n]} for n in range(500)]
entries[495]["soundsLike"] = ["wrong spelling %d" % n for n in range(12)]
print(json.dumps({"version": 1, "vocabulary": {"entries": entries}}))
' >"$scratch/crowd/vocabulary.json"
echo 'not json' >"$scratch/broken/vocabulary.json"

capture="$PWD/.build/capture-windows"
swiftc -O scripts/lib/capture-windows.swift -o "$capture"

running() {
  ps -axo pid=,comm= | awk -v exe="$executable" '{ pid = $1; sub(/^[ \t]*[0-9]+[ \t]+/, ""); if ($0 == exe) print pid }'
}

# Runs the app once on a data folder and captures each state it names.
walk() {
  local data="$1" run="$scratch/run" name windows
  shift
  rm -rf "$run"
  mkdir -p "$run"
  RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh -vocabularyHarness "$run" -dataFolder "$data" \
    -windowBackground solid -ApplePersistenceIgnoreState YES ${appearance[@]+"${appearance[@]}"} "$@"
  for _ in $(seq 1 1200); do
    if [[ -f "$run/state.txt" ]]; then
      read -r name windows <"$run/state.txt"
      if [[ "$windows" == *" "* ]]; then
        # shellcheck disable=SC2086
        "$capture" "$out/$name.png" $windows
      else
        screencapture -x -o -l "$windows" "$out/$name.png"
      fi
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

if [[ -z "$only" ]]; then
  walk "$scratch/data"
  walk "$scratch/data"
  walk "$scratch/broken"
  walk "$scratch/crowd"
  echo "kept: $(ls "$scratch/broken" | tr '\n' ' ')"
fi
walk "$scratch/fix" -vocabularyFix YES
cp "$scratch/fix/vocabulary.json" "$out/fixed-vocabulary.json"
! grep -q '^FAIL' "$scratch/checks.txt"

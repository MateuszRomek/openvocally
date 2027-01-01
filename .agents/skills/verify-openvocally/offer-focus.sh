#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat <<'HELP'
Usage: .agents/skills/verify-openvocally/offer-focus.sh [--try]

Checks that an offered word never takes the focus from the app in front. Holds the Debug app
lock, builds the Debug app, opens it in the background and opens a small window of a second
app. For the offer at the word and in the pill it then clicks the word or Add, types, and
answers with Return, Escape and Add. Each time the second app must stay active, keep its caret
and its text, and get the next key. Prints PASS or FAIL with what failed. The check itself
takes under 20 seconds after the build.

It TAKES FOCUS for the second app. Don't type or click while it runs. Its clicks go straight to
the offer's own panels and its keys only to the two apps. The Dev app needs Accessibility.

--try shows the offers one after another for a person to click, until Control-C.
HELP
  exit 0
fi

cd "$(dirname "$0")/../../.."
if [[ "${DEBUG_APP_LOCK_HELD:-}" != 1 ]]; then
  exec scripts/with-debug-app.sh .agents/skills/verify-openvocally/offer-focus.sh "$@"
fi

out="$PWD/.build/offer-focus"
rm -rf "$out"
mkdir -p "$out"
swiftc -O scripts/lib/offer-stage.swift -o "$out/stage"
app="$PWD/.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app"
executable="$app/Contents/MacOS/OpenVocally"
stage=""

finish() {
  [[ -z "$stage" ]] || kill "$stage" 2>/dev/null || true
  for pid in $(ps -axo pid=,comm= | awk -v exe="$executable" '{ pid = $1; sub(/^[ \t]*[0-9]+[ \t]+/, ""); if ($0 == exe) print pid }'); do
    kill "$pid" 2>/dev/null || true
  done
}
trap finish EXIT
trap 'exit 130' INT TERM

arguments=(-overlayDemo YES -overlayDemoScenario offer -offerStage "$out/stage.json" -ApplePersistenceIgnoreState YES)
[[ "${1:-}" == "--try" ]] || arguments+=(-offerResult "$out/result.txt")
RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh "${arguments[@]}"
"$out/stage" "$out/stage.json" &
stage=$!

if [[ "${1:-}" == "--try" ]]; then
  wait "$stage"
  exit 0
fi
for _ in $(seq 1 95); do
  if [[ -s "$out/result.txt" ]]; then
    cat "$out/result.txt"
    [[ "$(tail -n 1 "$out/result.txt")" == PASS ]]
    exit
  fi
  sleep 0.2
done
echo "No answer from the Dev app in 19 seconds."
echo FAIL
exit 1

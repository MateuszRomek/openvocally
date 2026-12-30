#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" || $# -lt 2 ]]; then
  cat <<'USAGE'
Usage: scripts/vocabulary/apple-texts.sh MODEL LANGUAGE [CORPUS] >texts.jsonl

Transcribes the clips of one language of a vocabulary corpus with an Apple model and prints one
line of JSON per clip for scripts/vocabulary/report.py. macOS keeps speech languages per app, so
the Debug app plays the clips through its dictation harness, in real time and with the overlay
showing. Nothing is pasted. model-bench covers every other model without the app.

  MODEL     apple-dictation-transcriber or apple-speech-transcriber (no Polish), printed as
            appleDictation and appleSpeech, the names in baseline/texts.jsonl
  LANGUAGE  en, pl or mixed (Polish with English terms, in the Polish locale)
  CORPUS    corpus folder (default: scripts/vocabulary/corpus)
USAGE
  [[ "${1:-}" == "--help" ]] && exit 0 || exit 64
fi

model="$1"
language="$2"
here="$(cd "$(dirname "$0")" && pwd)"
corpus="$(cd "${3:-$here/corpus}" && pwd)"
cd "$here/../.."
case "$language" in
  en) locale=en_US ;;
  pl | mixed) locale=pl_PL ;;
  *) echo "LANGUAGE must be en, pl or mixed." >&2 && exit 64 ;;
esac
case "$model" in
  apple-dictation-transcriber) name=appleDictation ;;
  apple-speech-transcriber) name=appleSpeech ;;
  *) echo "MODEL must be apple-dictation-transcriber or apple-speech-transcriber." >&2 && exit 64 ;;
esac
if [[ "${DEBUG_APP_LOCK_HELD:-}" != 1 ]]; then
  exec scripts/with-debug-app.sh scripts/vocabulary/apple-texts.sh "$model" "$language" "$corpus"
fi

# The app may not read the repo in a privacy-protected folder such as Desktop.
scratch="$(mktemp -d "${TMPDIR:-/tmp}/apple-texts.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/audio" "$scratch/data"
python3 -I -c '
import json, shutil, sys
corpus, scratch, language, model = sys.argv[1:]
runs = []
for clip in json.load(open(f"{corpus}/corpus.json", encoding="utf-8"))["clips"]:
    if clip["language"] == language:
        fixture = shutil.copy(f"{corpus}/audio/{clip['"'id'"']}.flac", f"{scratch}/audio/")
        runs.append({"fixture": fixture, "mode": "pushToTalk"})
json.dump({"model": model, "runs": runs}, open(f"{scratch}/scenario.json", "w"))
' "$corpus" "$scratch" "$language" "$model"

results="$scratch/results.jsonl"
RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh -dictationHarness "$scratch/scenario.json" \
  -harnessOutput "$results" -dataFolder "$scratch/data" -ApplePersistenceIgnoreState YES \
  "-transcription.locale.$model" "$locale" >&2
stopped=$((SECONDS + ${TIMEOUT:-1200}))
until grep -q '"summary":true' "$results" 2>/dev/null; do
  if ((SECONDS >= stopped)); then
    echo "The Debug app did not finish. Quit it with make dev-clean." >&2
    exit 1
  fi
  sleep 1
done
python3 -I -c '
import json, sys
*runs, summary = [json.loads(line) for line in open(sys.argv[1], encoding="utf-8")]
problem = summary.get("skipped") or summary.get("failure")
if problem:
    sys.exit(problem)
for run in runs:
    clip = run["fixture"].removesuffix(".flac")
    if run.get("failure") not in (None, "noSpeech"):
        sys.exit(clip + ": " + run["failure"])
    print(json.dumps({"model": sys.argv[2], "fixture": clip, "text": run["text"]}, ensure_ascii=False))
' "$results" "$name"

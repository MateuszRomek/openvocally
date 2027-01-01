#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/latency/dictation-harness.sh [--runs N] [--fixture ID] [--mode ptt|toggle] [--model ID|all]
                                           [--paste recorder|receiver] [--screenshots N]
                                           [--paste-last all|drop-one|drop-all]
                                           [--video CAP] [--videos N] [--whole-display]
                                           [--cancel recording|transcribing] [--vocabulary FILE]
                                           [--learn]

Proves the real dictation pipeline, overlay and speech model without a human, a microphone,
Accessibility or a real paste. Builds the Debug app and launches it with -dictationHarness:
each run plays a WAV fixture from scripts/fixtures/ as the microphone, holds the shortcut for
the fixture's length, records the paste instead of posting Cmd+V, and checks the text against
the fixture's reference. The overlay shows briefly on screen; no key event is posted.

  --runs     runs to play (default 5, max 10)
  --fixture  fixture id from scripts/fixtures/fixtures.tsv (default en-short)
  --mode     ptt (hold) or toggle (default ptt)
  --model    model id from ModelID in OpenVocallyKit/Sources/Models/ModelCatalog.swift, or all
             for every model one after another (default: the active model). The app loads the
             model for the runs and keeps its active model. A model that isn't installed is
             reported as skipped.
  --paste    recorder (default) records the text in place of the paste. receiver runs the
             real paste: the app writes the clipboard, posts Cmd+V to a windowless helper
             (scripts/latency/paste-receiver.swift) with CGEvent.postToPid and restores the
             clipboard 420 ms later. The helper records what arrived per pasteboard type, and
             the run fails unless each run's text arrived and the frontmost app never changed.
             With --screenshots, each run's screenshots must arrive first, one paste each
             with the PNG and the file URL, and LB-02 ends at the text's Cmd+V.
             The real paste briefly replaces your clipboard; don't copy during the runs.
  --screenshots  Debug, toggle only: during each run, pick an area of the main
             display N times (1 to 5) in the capture overlay's Screenshot mode. Each pick is
             flashed in the overlay, taken and saved with the run's transcript. Needs Screen
             Recording for the Dev app. captures.txt in the evidence lists the files in the
             scratch Captures folder and the captures rows with their transcript id, and the
             latency table adds CAP-01, the simulated key press to the overlay drawn
             (no event tap), and CAP-02, pick to saved file. CAP-02 adds the Screen Recording
             check and ScreenCaptureKit setup to each pick. CAPTURE_SHAREABLE=1 saves
             the main display with the overlay into flash-N.png right after each pick and
             after-N.png once the flash is over.
  --whole-display  with --screenshots: drag over the whole main display instead of its middle, so
             the PNGs in the evidence cover the place of the pill. They show the whole screen.
  --paste-last  Debug, with --paste receiver, --screenshots N and --runs 1:
             after the run, send paste-last (the command the paste-last shortcut sends) and
             check what arrived. all keeps every capture file, drop-one deletes one first and
             expects the other captures then the text, drop-all deletes every one first and
             expects the text alone.
  --video    Debug, toggle only: at the start of each run, drag over the
             whole main display in Video mode and record it until the run stops or CAP seconds pass (1 to
             300; 300 is the app's cap). Videos are kept in the evidence with captures.txt, and
             the latency table adds CAP-03 (pick to first frame) and CAP-04 (stop to sealed).
  --videos   with --video: record N videos (1 to 5, default 1) one after another in each run;
             each but the last stops after two seconds. Without --fixture, more than one
             video, or a video with screenshots, plays en-long: en-short ends before them.
  --cancel   before the runs, play one more dictation and send it the command the cancel shortcut
             sends, halfway through the fixture or once it transcribes. It must paste nothing, end
             as aborted, which shows no error, and go back to idle; the runs after it prove the
             next dictation works. It is not one of --runs and has no latency numbers.
  --vocabulary  a vocabulary.json for the text step (default: none, so it changes nothing).
             correct-texts --write-vocabulary makes one from a corpus (scripts/vocabulary/README.md).
  --learn    with learning from edits on, as the app has it by default. At each press it wakes the app
             in front when that is built on Chromium, and puts it back at the end. Needs Accessibility
             for the Dev app.
  TIMEOUT    seconds to wait for the app to finish (default 300)

The app writes history to a scratch data folder under TMPDIR, never the real one, and reads
the installed models. Evidence (scenario, results.jsonl, latency.txt) stays in
.build/dictation-harness/<timestamp>/, in one folder per model with --model. The summary prints
one row per model: the median and max of LB-01, LB-02, LB-11 and the word error rate. LB-11 is the
text step, the TextProcessor call between transcription and paste.

LB-01 and LB-02 come from results.jsonl, where the app writes them for each run. The unified log
adds only the stages and the CAP marks. It keeps signposts in memory for a few minutes, so a long
launch loses the first ones; latency.txt then says how many runs its stages cover. LB-11 is the
process stage, so the summary prints LB-11_runs, the runs it covers out of the runs played.

Exits non-zero when a run is missing, has no text or no LB-01 or LB-02, pasted other than once, or
its word error rate is over 0.1 (one wrong word in ten; the 17-word en-short sentence allows one
substitution).
EOF
}

runs=5
fixture_id="en-short"
mode="ptt"
model=""
paste="recorder"
screenshots=0
video=""
videos=1
paste_last=""
whole_display=""
cancel=""
vocabulary=""
learn=""
while (($# > 0)); do
  case "$1" in
    --help | -h)
      usage
      exit 0
      ;;
    --whole-display)
      whole_display=1
      shift
      ;;
    --learn)
      learn=1
      shift
      ;;
    --runs | --fixture | --mode | --model | --paste | --screenshots | --video | --videos | --paste-last | --cancel | --vocabulary)
      (($# >= 2)) || {
        echo "Missing value for $1" >&2
        exit 64
      }
      case "$1" in
        --runs) runs="$2" ;;
        --fixture) fixture_id="$2" fixture_set=1 ;;
        --mode) mode="$2" ;;
        --model) model="$2" ;;
        --paste) paste="$2" ;;
        --screenshots) screenshots="$2" ;;
        --paste-last) paste_last="$2" ;;
        --video) video="$2" ;;
        --videos) videos="$2" ;;
        --cancel) cancel="$2" ;;
        --vocabulary) vocabulary="$2" ;;
      esac
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

[[ "$runs" =~ ^[0-9]+$ ]] && ((runs >= 1 && runs <= 10)) || {
  echo "--runs must be 1 to 10." >&2
  exit 64
}
[[ "$screenshots" =~ ^[0-5]$ ]] || {
  echo "--screenshots must be 0 to 5." >&2
  exit 64
}
[[ -z "$video" || ("$video" =~ ^[0-9]+$ && video -ge 1 && video -le 300) ]] || {
  echo "--video must be 1 to 300 seconds." >&2
  exit 64
}
[[ "$videos" =~ ^[1-5]$ ]] || {
  echo "--videos must be 1 to 5." >&2
  exit 64
}
if [[ -n "$video" && -z "${fixture_set:-}" ]] && ((videos > 1 || screenshots > 0)); then
  fixture_id=en-long
  echo "Playing en-long: en-short ends before these captures do." >&2
fi
if [[ -n "$video" && "$mode" != toggle ]]; then
  echo "--video needs --mode toggle: the Capture key works only in a toggle dictation." >&2
  exit 64
fi
if ((screenshots > 0)) && [[ "$mode" != toggle ]]; then
  echo "--screenshots needs --mode toggle: the Capture key works only in a toggle dictation." >&2
  exit 64
fi
if [[ -n "$paste_last" ]]; then
  [[ "$paste_last" =~ ^(all|drop-one|drop-all)$ ]] || {
    echo "--paste-last must be all, drop-one or drop-all." >&2
    exit 64
  }
  if [[ "$paste" != receiver || "$runs" != 1 ]] || ((screenshots == 0)); then
    echo "--paste-last needs --paste receiver, --screenshots N and --runs 1." >&2
    exit 64
  fi
  if [[ -n "$video" ]]; then
    echo "--paste-last does not combine with --video: its check counts only screenshots." >&2
    exit 64
  fi
fi
if [[ -n "$cancel" ]]; then
  [[ "$cancel" =~ ^(recording|transcribing)$ ]] || {
    echo "--cancel must be recording or transcribing." >&2
    exit 64
  }
  if ((screenshots > 0)) || [[ -n "$video" ]]; then
    echo "--cancel does not combine with --screenshots or --video: their checks count every dictation." >&2
    exit 64
  fi
fi
if [[ -n "$vocabulary" ]]; then
  [[ -f "$vocabulary" ]] || {
    echo "No such vocabulary: $vocabulary" >&2
    exit 64
  }
  vocabulary="$(cd "$(dirname "$vocabulary")" && pwd)/$(basename "$vocabulary")"
fi
case "$paste" in
  recorder | receiver) ;;
  *)
    echo "--paste must be recorder or receiver." >&2
    exit 64
    ;;
esac
case "$mode" in
  ptt) app_mode="pushToTalk" ;;
  toggle) app_mode="toggle" ;;
  *)
    echo "--mode must be ptt or toggle." >&2
    exit 64
    ;;
esac

cd "$(dirname "$0")/../.."
catalog="$(sed -n '/^public enum ModelID/,/^}/s/^ *case [A-Za-z0-9]* = "\(.*\)"$/\1/p' OpenVocallyKit/Sources/Models/ModelCatalog.swift)"
[[ -n "$catalog" ]] || {
  echo "No model ids found in ModelCatalog.swift." >&2
  exit 1
}
models=()
case "$model" in
  "") models=("") ;;
  all) while IFS= read -r id; do models+=("$id"); done <<<"$catalog" ;;
  *)
    grep -qxF -- "$model" <<<"$catalog" || {
      echo "Unknown model: $model. Known models: all $(tr '\n' ' ' <<<"$catalog")" >&2
      exit 64
    }
    models=("$model")
    ;;
esac

if [[ "${DEBUG_APP_LOCK_HELD:-}" != 1 ]]; then
  exec scripts/with-debug-app.sh scripts/latency/dictation-harness.sh --runs "$runs" --fixture "$fixture_id" \
    --mode "$mode" --paste "$paste" --screenshots "$screenshots" ${video:+--video "$video" --videos "$videos"} ${model:+--model "$model"} \
    ${paste_last:+--paste-last "$paste_last"} ${whole_display:+--whole-display} ${cancel:+--cancel "$cancel"} \
    ${vocabulary:+--vocabulary "$vocabulary"}
fi

row="$(awk -F'\t' -v id="$fixture_id" 'NR > 1 && $1 == id' scripts/fixtures/fixtures.tsv)"
[[ -n "$row" ]] || {
  echo "Unknown fixture: $fixture_id (see scripts/fixtures/fixtures.tsv)" >&2
  exit 64
}
fixture="$PWD/scripts/fixtures/$fixture_id.wav"
expected="$(printf '%s' "$row" | cut -f4)"
# The Apple models dictate in the language stored for them, which a hand-run session may have
# changed. Launch arguments override it for this run only, in the fixture voice's language.
voice="$(printf '%s' "$row" | cut -f2)"
language=()
locale="$(say -v '?' | awk -v voice="$voice" '$1 == voice { for (i = 2; i <= NF; i++) if ($i ~ /^[a-z]+_[A-Z]+$/) { print $i; exit } }')"
if [[ -n "$locale" ]]; then
  for model in apple-dictation-transcriber apple-speech-transcriber; do
    language+=("-transcription.locale.$model" "$locale")
  done
fi

root="$PWD/.build/dictation-harness/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$root"
# The app may not read the repo when it sits in a privacy-protected folder such as Desktop, so
# everything it opens lives in a scratch folder, and the evidence is copied back.
scratch_root="$(mktemp -d "${TMPDIR:-/tmp}/dictation-harness.XXXXXX")"
trap 'rm -rf "$scratch_root"' EXIT
cp "$fixture" "$scratch_root/"
fixture="$scratch_root/$(basename "$fixture")"
executable="$PWD/.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app/Contents/MacOS/OpenVocally"
rows="$scratch_root/rows.tsv"
receiver_pid=""
if [[ "$paste" == receiver ]]; then
  swiftc -O scripts/latency/paste-receiver.swift -o .build/paste-receiver
  received="$scratch_root/received.jsonl"
  .build/paste-receiver "$received" &
  receiver_pid=$!
  disown "$receiver_pid"
  trap 'kill "$receiver_pid" 2>/dev/null || true; rm -rf "$scratch_root"' EXIT
fi
front() {
  local asn
  asn="$(lsappinfo front 2>/dev/null || true)"
  printf '%s %s\n' "$asn" "$(lsappinfo info -only bundleid "$asn" 2>/dev/null | sed -n 's/.*bundleID="\([^"]*\)".*/\1/p')"
}
: >"$rows"

app_pid() {
  ps -axo pid=,comm= | awk -v exe="$executable" '{ pid = $1; sub(/^[ \t]*[0-9]+[ \t]+/, ""); if ($0 == exe) print pid }' | head -1
}

# Plays the scenario on one model ("" for the active one) and appends its row to $rows.
# Returns 1 when a run or a latency check failed.
play() {
  local id="$1" evidence scratch scenario results latency pid start end deadline status=0
  evidence="$root${id:+/$id}"
  scratch="$scratch_root/${id:-active}"
  mkdir -p "$evidence" "$scratch/data"
  [[ -z "$vocabulary" ]] || cp "$vocabulary" "$scratch/data/vocabulary.json"
  scenario="$scratch/scenario.json"
  results="$scratch/results.jsonl"
  latency="$evidence/latency.txt"
  echo "== ${id:-active model}"
  python3 -I -c '
import json, sys
runs, fixture, mode, expected, model, cancel = int(sys.argv[1]), *sys.argv[2:]
run = {"fixture": fixture, "mode": mode, "expected": expected}
cancelled = [{"fixture": fixture, "mode": mode, "cancel": cancel}] if cancel else []
scenario = {"maxWordErrorRate": 0.1, "runs": cancelled + [run] * runs}
if model:
    scenario["model"] = model
json.dump(scenario, sys.stdout, ensure_ascii=False)
' "$runs" "$fixture" "$app_mode" "$expected" "$id" "$cancel" >"$scenario"
  cp "$scenario" "$evidence/"

  start="$(date '+%Y-%m-%d %H:%M:%S')"
  local front_before="" receiver_args=()
  if [[ -n "$receiver_pid" ]]; then
    : >"$received"
    front_before="$(front)"
    receiver_args=(-pasteReceiver "$receiver_pid")
  fi
  if ((screenshots > 0)); then
    receiver_args+=(-harnessScreenshots "$screenshots")
    [[ -z "$whole_display" ]] || receiver_args+=(-harnessWholeDisplay YES)
    # CAPTURE_SHAREABLE=1 saves the display with the overlay on it after each pick.
    if [[ "${CAPTURE_SHAREABLE:-}" == 1 ]]; then
      mkdir -p "$scratch/overlay"
      receiver_args+=(-harnessOverlayShots "$scratch/overlay")
    fi
  fi
  if [[ -n "$video" ]]; then
    receiver_args+=(-harnessVideo YES -harnessVideos "$videos" -captureVideoCap "$video")
  fi
  if [[ -n "$paste_last" ]]; then
    receiver_args+=(-harnessPasteLast "$paste_last")
  fi
  [[ -z "$learn" ]] || receiver_args+=(-harnessLearns YES)
  RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh ${receiver_args[@]+"${receiver_args[@]}"} \
    -dictationHarness "$scenario" -harnessOutput "$results" \
    -dataFolder "$scratch/data" -ApplePersistenceIgnoreState YES ${language[@]+"${language[@]}"} || {
    echo "scripts/run-debug.sh failed." >&2
    printf '%s\tfailed\n' "${id:-active}" >>"$rows"
    return 1
  }

  pid=""
  for _ in $(seq 1 50); do
    pid="$(app_pid)"
    [[ -n "$pid" ]] && break
    sleep 0.2
  done
  if [[ -z "$pid" ]]; then
    echo "The Debug app did not start." >&2
    printf '%s\tfailed\n' "${id:-active}" >>"$rows"
    return 1
  fi

  deadline=$((SECONDS + ${TIMEOUT:-300}))
  until grep -q '"summary":true' "$results" 2>/dev/null; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "The Debug app quit without a summary line." >&2
      printf '%s\tfailed\n' "${id:-active}" >>"$rows"
      return 1
    fi
    if ((SECONDS >= deadline)); then
      echo "No summary line after ${TIMEOUT:-300} s; stopping pid $pid." >&2
      kill "$pid" 2>/dev/null || true
      for _ in $(seq 1 30); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.5
      done
      printf '%s\tfailed\n' "${id:-active}" >>"$rows"
      return 1
    fi
    sleep 1
  done
  for _ in $(seq 1 30); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
  done
  sleep 1
  end="$(date '+%Y-%m-%d %H:%M:%S')"

  if grep -q '"skipped":' "$results"; then
    echo "Skipped: $(python3 -I -c 'import json, sys; print(json.loads(open(sys.argv[1]).read().splitlines()[-1])["skipped"])' "$results")"
    printf '%s\tskipped\n' "$id" >>"$rows"
    return 0
  fi

  echo "Results: $evidence/results.jsonl"
  scripts/latency/dictation-results.py "$results" "$runs" ${cancel:+"$cancel"} || status=1

  if [[ -n "$receiver_pid" ]]; then
    cp "$received" "$evidence/received.jsonl"
    python3 -I -c '
import json, sys
results = [json.loads(line) for line in open(sys.argv[1], encoding="utf-8") if line.strip()]
received = [json.loads(line) for line in open(sys.argv[2], encoding="utf-8") if line.strip()]
runs = [line for line in results if "run" in line]
summary = results[-1]
print("receiver: %d pastes arrived for %d runs; app Accessibility granted: %s" % (
    len(received), len(runs), summary.get("accessibilityTrusted")))
shots = int(sys.argv[3])
paste_last = sys.argv[4]
videos = int(sys.argv[5])
if paste_last:
    received, again = received[:shots + 1], received[shots + 1:]
    kept = {"all": shots, "drop-one": shots - 1, "drop-all": 0}[paste_last]
    for paste in again:
        print("  paste-last arrived: %s%s" % (", ".join(paste.get("types", [])),
            " text=%r" % paste["text"] if "text" in paste else ""))
    last_ok = len(again) == kept + 1 and "text" in again[-1] and again[-1]["text"] == runs[0]["text"] and all(
        paste.get("imageBytes") and paste.get("fileURLs") for paste in again[:-1])
    print("paste-last %s: %d captures then the text expected, %d items arrived: %s" % (
        paste_last, kept, len(again), "ok" if last_ok else "MISMATCH"))
texts = [paste for paste in received if "text" in paste]
ok = len(texts) == len(runs) and all(paste.get("text") == run["text"] for paste, run in zip(texts, runs))
captures = shots + videos
if captures > 0:
    files = [paste for paste in received if "text" not in paste]
    images = [paste for paste in files if paste.get("imageBytes")]
    ok = ok and len(received) == len(runs) * (captures + 1) and all(
        "text" in paste for paste in received[captures::captures + 1]) and all(
        paste.get("fileURLs") for paste in files) and len(images) == len(runs) * shots
    print("receiver: %d screenshot and %d video pastes, each before the text of its run" % (
        len(images), len(files) - len(images)))
for paste in received:
    print("  arrived types: %s" % ", ".join(paste.get("types", [])))
if not ok:
    print("receiver: the text that arrived differs from the text of the runs, or a paste is missing")
sys.exit(0 if ok and (not paste_last or last_ok) else 1)
' "$results" "$received" "$screenshots" "$paste_last" "$([[ -n "$video" ]] && echo "$videos" || echo 0)" || status=1
    if [[ "$(front)" != "$front_before" ]]; then
      echo "receiver: the frontmost app changed from $front_before to $(front)." >&2
      status=1
    else
      echo "receiver: frontmost app unchanged ($front_before)"
    fi
  fi

  if ((screenshots > 0)) || [[ -n "$video" ]]; then
    {
      echo "files:"
      ls "$scratch/data/Captures"
      echo "rows (transcript_id|ordinal|kind|file_name):"
      sqlite3 "$scratch/data/openvocally.sqlite" \
        'SELECT transcript_id, ordinal, kind, file_name FROM captures ORDER BY transcript_id, ordinal'
    } | tee "$evidence/captures.txt"
    cp "$scratch/data/Captures/"*.png "$scratch/data/Captures/"*.mp4 "$evidence/" 2>/dev/null || true
    cp "$scratch/overlay/"*.png "$evidence/" 2>/dev/null || true
  fi
  scripts/latency/dictation-latency.sh --start "$start" --end "$end" --runs "$runs" --pid "$pid" \
    --results "$results" | tee "$latency" || status=1
  python3 -I -c '
import json, statistics, sys
marks = {}
for line in open(sys.argv[2], encoding="utf-8"):
    cols = line.split()
    if len(cols) == 5 and cols[0] in ("LB-01", "LB-02", "process"):
        marks.setdefault(cols[0], (cols[2], cols[4], cols[1]))
rates = [json.loads(line).get("wordErrorRate") for line in open(sys.argv[3], encoding="utf-8") if "\"run\"" in line]
rates = [rate for rate in rates if rate is not None]
wer = ("%.3f" % statistics.median(rates), "%.3f" % max(rates)) if rates else ("-", "-")
lb01, lb02, lb11 = (marks.get(mark, ("-", "-", "0")) for mark in ("LB-01", "LB-02", "process"))
covered = "%s/%s" % (lb11[2], sys.argv[5])
print("\t".join([sys.argv[1], "failed" if sys.argv[4] != "0" else "ok", *lb01[:2], *lb02[:2], *lb11[:2], covered, *wer]))
' "$(python3 -I -c 'import json, sys; print(json.loads(open(sys.argv[1]).read().splitlines()[-1]).get("model") or "active")' "$results")" \
    "$latency" "$results" "$status" "$runs" >>"$rows"
  return "$status"
}

status=0
for id in "${models[@]}"; do
  play "$id" || status=1
  cp -f "$scratch_root/${id:-active}/results.jsonl" "$root${id:+/$id}/" 2>/dev/null || true
done
if ! grep -qv $'\tskipped$' "$rows"; then
  echo "No model played: every model asked for is skipped." >&2
  status=1
fi

echo
format='%-28s %-8s %12s %10s %12s %10s %12s %10s %10s %10s %8s\n'
printf "$format" model result LB-01_median LB-01_max LB-02_median LB-02_max LB-11_median LB-11_max LB-11_runs \
  WER_median WER_max
while IFS=$'\t' read -r id result lb01_median lb01_max lb02_median lb02_max lb11_median lb11_max lb11_runs \
  wer_median wer_max; do
  printf "$format" "$id" "$result" "${lb01_median:--}" "${lb01_max:--}" "${lb02_median:--}" "${lb02_max:--}" \
    "${lb11_median:--}" "${lb11_max:--}" "${lb11_runs:--}" "${wer_median:--}" "${wer_max:--}"
done <"$rows"
echo "Evidence: $root"
exit "$status"

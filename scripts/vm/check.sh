#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/vm/check.sh <scenario>

Proves a real paste inside a throwaway macOS VM, so nothing touches this Mac's screen,
keyboard, focus or clipboard. Clones the golden image (make vm-golden) copy on write, boots
it with no window, shares the model folder read-only, copies the Debug build and the
fixture into the guest over SSH, and runs the scenario. The app runs
the dictation harness on the en-short WAV fixture (the guest has no microphone and no human
to hold the shortcut) with the parakeet v3 model, and pastes with the shipping paste path:
the Accessibility and focus checks, then a Cmd+V posted to the guest's session event tap,
which lands in the scenario's target app, brought frontmost first. The clone is stopped and
deleted at the end, on failure too.

Scenarios (scripts/vm/scenarios/<name>.sh):
  terminal-paste  pastes into a Terminal.app window and reads what the shell received
  safari-paste    pastes into a textarea on a local page in Safari

Evidence goes to .build/vm-check/<timestamp>-<scenario>/: pasted.txt, results.jsonl,
screen.png (the guest screen after the paste), app.log (the app's unified log in the guest) and verdict.txt.
Exits 0 when the pasted text matches the fixture's reference.

Never use it for latency: the guest has no Neural Engine and a paravirtual GPU.

  WAIT     seconds to wait for another VM run to finish (default 0: refuse at once)
  TIMEOUT  seconds to wait for the harness to finish in the guest (default 300)
  MODEL    model id for the harness (default parakeet-tdt-0.6b-v3-coreml)
EOF
}

case "${1:-}" in
  --help | -h | "")
    usage
    [[ -n "${1:-}" ]]
    exit $?
    ;;
esac
scenario="$1"

cd "$(dirname "$0")/../.."
source scripts/vm/lib.sh
scenario_file="scripts/vm/scenarios/$scenario.sh"
[[ -f "$scenario_file" ]] || vm_die "Unknown scenario: $scenario. Known: $(cd scripts/vm/scenarios && ls | sed 's/\.sh$//' | tr '\n' ' ')"
source "$scenario_file"

app="$PWD/.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app"
[[ -d "$app" ]] || vm_die "No Debug build at $app. Run make build first."
models="$HOME/Library/Application Support/com.openvocally.app.debug/local-models"
model="${MODEL:-parakeet-tdt-0.6b-v3-coreml}"
[[ -d "$models" ]] || vm_die "No models at $models. Install $model in the Dev app first."
vm_exists "$VM_GOLDEN" || vm_die "No golden image $VM_GOLDEN. Run make vm-golden first."
row="$(awk -F'\t' 'NR > 1 && $1 == "en-short"' scripts/fixtures/fixtures.tsv)"
expected="$(printf '%s' "$row" | cut -f4)"

evidence="$PWD/.build/vm-check/$(date +%Y%m%d-%H%M%S)-$scenario"
mkdir -p "$evidence"
clone="openvocally-check-$$"
started=$SECONDS

cleanup() {
  local status=$?
  set +e
  vm_ssh_close
  vm_stop "$clone"
  vm_exists "$clone" && tart delete "$clone"
  vm_unlock
  echo >&2 "VM $clone stopped and deleted after $((SECONDS - started)) s."
  exit "$status"
}
vm_lock "vm-check $scenario ($PWD)"
trap cleanup EXIT
trap 'exit 130' INT TERM

front() { lsappinfo info -only bundleid "$(lsappinfo front)" 2>/dev/null | sed -n 's/.*="\(.*\)"/\1/p'; }
front_before="$(front)"
tart clone "$VM_GOLDEN" "$clone"
vm_start "$clone" "$evidence/tart.log" --dir="models:$models:ro"
vm_ssh_setup "$clone"
echo "Guest $VM_IP is up after $((SECONDS - started)) s."

# A tar stream keeps the frameworks' symlinks, which the virtiofs share does not serve.
vm_ssh "rm -rf /tmp/ov '/Applications/OpenVocally Dev.app' && mkdir -p /tmp/ov/data"
tar -C "$(dirname "$app")" -cf - "OpenVocally Dev.app" | vm_ssh_in "tar -C /Applications -xf -"
vm_ssh_in "cat >/tmp/ov/en-short.wav" <scripts/fixtures/en-short.wav
python3 -I -c '
import json, sys
run = {"fixture": "/tmp/ov/en-short.wav", "mode": "pushToTalk", "expected": sys.argv[1]}
json.dump({"maxWordErrorRate": 0.1, "model": sys.argv[2], "runs": [run]}, sys.stdout)
' "$expected" "$model" | vm_ssh_in "cat >/tmp/ov/scenario.json"

target_pid="$(scenario_open)"
[[ "$target_pid" =~ ^[0-9]+$ ]] || vm_die "The scenario's target app did not start: $target_pid"
# The paste lands in the target's key window only while it is the active app, as when a user
# dictates into it. Windows the guest restored at login may sit in front, so it is brought
# forward, inside the guest, and checked. The clipboard holds a known sentinel first: a target
# that reads the clipboard after the app restored it pastes the sentinel, which names the race.
vm_ssh "printf 'clipboard before the paste' | pbcopy && open -a $scenario_app && sleep 2"
guest_front="$(vm_ssh 'lsappinfo info -only bundleid "$(lsappinfo front)"' | sed -n 's/.*="\(.*\)"/\1/p')"
[[ "$guest_front" == "$scenario_bundle" ]] ||
  vm_die "$scenario_app is not frontmost in the guest ($guest_front is)."

vm_ssh "open -n -g '/Applications/OpenVocally Dev.app' --args -dictationHarness /tmp/ov/scenario.json \
  -harnessOutput /tmp/ov/results.jsonl -dataFolder /tmp/ov/data -modelFolder '/Volumes/My Shared Files/models' \
  -pasteMode session -ApplePersistenceIgnoreState YES"
deadline=$((SECONDS + ${TIMEOUT:-300}))
until vm_ssh "grep -q '\"summary\":true' /tmp/ov/results.jsonl 2>/dev/null"; do
  ((SECONDS < deadline)) || vm_die "No harness summary in the guest after ${TIMEOUT:-300} s."
  sleep 3
done
sleep 2

vm_screenshot "$evidence/screen.png"
scenario_read >"$evidence/pasted.txt" || true
vm_ssh cat /tmp/ov/results.jsonl >"$evidence/results.jsonl"
vm_ssh "/usr/bin/log show --last 10m --style compact --predicate 'subsystem == \"com.openvocally.app\"'" >"$evidence/app.log" || true

verdict="$(python3 -I -c '
import json, sys
results = [json.loads(line) for line in open(sys.argv[1], encoding="utf-8") if line.strip()]
pasted = open(sys.argv[2], encoding="utf-8").read().strip()
runs = [r for r in results if "run" in r]
summary = results[-1]
text = runs[0]["text"].strip() if runs else ""
ok = bool(runs) and runs[0]["match"] and pasted == text and not summary.get("failure")
print("PASS" if ok else "FAIL")
print("expected: %s" % sys.argv[3])
print("transcribed: %s" % text)
print("pasted: %s" % pasted)
print("word error rate: %s" % (runs[0].get("wordErrorRate") if runs else None))
print("harness failure: %s" % summary.get("failure"))
print("app Accessibility granted: %s" % summary.get("accessibilityTrusted"))
' "$evidence/results.jsonl" "$evidence/pasted.txt" "$expected")"
front_after="$(front)"
if [[ "$front_after" != "$front_before" ]]; then
  verdict="FAIL${verdict:4}"
fi
printf '%s\nhost frontmost app before and after: %s, %s\nscenario: %s\nseconds: %s\n' "$verdict" \
  "$front_before" "$front_after" "$scenario" "$((SECONDS - started))" | tee "$evidence/verdict.txt"
echo "Evidence: $evidence"
[[ "$verdict" == PASS* ]]

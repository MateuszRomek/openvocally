#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  cat <<'USAGE'
Usage: scripts/latency/check-dictation-latency.sh

Runs dictation-latency.sh --from on the sample log and compares it with
fixtures/dictation-latency-sample.expected. Then checks that harness results prove a run whose
first signposts the log dropped, that a stage of 0.00 ms prints as <0.01, and that
dictation-results.py rejects results with a run that is missing, has no text or was not measured,
or with a cancelled dictation that pasted.
USAGE
  exit 0
fi

cd "$(dirname "$0")"
log=fixtures/dictation-latency-sample.ndjson
results=fixtures/dictation-results-sample.jsonl
status=0
if ! diff -u fixtures/dictation-latency-sample.expected <(./dictation-latency.sh --from "$log" --runs 2); then
  echo "dictation-latency.sh output changed for the sample fixture." >&2
  status=1
fi

if ! table="$(./dictation-latency.sh --from <(tail -n +5 "$log" | sed '/process/s/ms=2.00/ms=0.00/') --results "$results" --runs 2)" ||
  ! grep -qE '^LB-01 +2 +41\.00 +51\.00 +51\.00$' <<<"$table" ||
  ! grep -qE '^LB-02 +2 +151\.01 +251\.01 +251\.01$' <<<"$table" ||
  ! grep -qE '^process +1 +<0\.01 +<0\.01 +<0\.01$' <<<"$table" ||
  ! grep -qE '^other +1 ' <<<"$table" || ! grep -q 'still holds 1 of 2 runs' <<<"$table"; then
  printf '%s\n' "${table:-}" "dictation-latency.sh --results must take LB-01 and LB-02 from the results, say what the log lost, and print 0.00 as <0.01." >&2
  status=1
fi

if ! ./dictation-results.py "$results" 2 transcribing >/dev/null; then
  echo "dictation-results.py rejects the complete sample results." >&2
  status=1
fi
rejects() {
  local output
  if output="$(./dictation-results.py <(sed -E "$1" "$results") 2 transcribing 2>&1 >/dev/null)" ||
    ! grep -qF "$2" <<<"$output"; then
    echo "dictation-results.py must fail with \"$2\" after sed '$1'; it said: ${output:-nothing}" >&2
    status=1
  fi
}
rejects '/"run":2/d' '1 runs reported, 2 expected'
rejects '/"run":2/s/"text":"Two."/"text":""/' 'run 2: no text'
rejects '/"run":2/s/"lb01Ms":[0-9.]+,//' 'run 2: LB-01 not measured'
rejects '/"run":2/s/"lb02Ms":[0-9.]+,//' 'run 2: LB-02 not measured'
rejects '/"run":1/s/"pastes":1/"pastes":2/' 'run 1: 2 pastes, 1 expected'
rejects '/"cancelled"/s/"pastes":0/"pastes":1/' 'cancelled dictation: 1 pastes, none expected'
rejects '/"cancelled"/s/,"idle"//' 'cancelled dictation: expected transcribing, failed, idle'
rejects '/"cancelled"/s/"aborted"/"transcriptionError"/' 'ended as transcriptionError, not aborted'
rejects '/"cancelled"/d' '0 cancelled dictations reported, 1 expected'
rejects '/"summary"/d' 'no summary line'
exit "$status"

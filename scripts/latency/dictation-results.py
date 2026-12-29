#!/usr/bin/env python3
"""Fail unless the dictation harness results prove every run it was asked to play.

Prints one line per dictation. A normal run needs its text, a word error rate within the
scenario's limit, exactly one paste, no failure and both latency numbers. A cancelled one must
have been in the stage it was cancelled in, then end as aborted, go back to idle and paste
nothing.

Usage: scripts/latency/dictation-results.py RESULTS.jsonl RUNS [recording|transcribing]
"""

import json
import sys


def run_problems(run):
    problems = []
    if not run["text"]:
        problems.append("no text")
    elif not run["match"]:
        problems.append("the text differs from the reference")
    if run["pastes"] != 1:
        problems.append("%d pastes, 1 expected" % run["pastes"])
    if run.get("failure"):
        problems.append("failure: %s" % run["failure"])
    problems += ["%s not measured" % name for name, key in (("LB-01", "lb01Ms"), ("LB-02", "lb02Ms"))
                 if run.get(key) is None]
    return problems


def cancel_problems(line, stage):
    problems = []
    if line["cancelled"] != stage or line["phases"][-3:] != [stage, "failed", "idle"]:
        problems.append("expected %s, failed, idle" % stage)
    if line.get("failure") != "aborted":
        problems.append("ended as %s, not aborted" % line.get("failure"))
    if line["pastes"] != 0:
        problems.append("%d pastes, none expected" % line["pastes"])
    return problems


def main():
    if len(sys.argv) not in (3, 4) or "--help" in sys.argv:
        print(__doc__.strip())
        return 0 if "--help" in sys.argv else 64
    expected = int(sys.argv[2])
    stage = sys.argv[3] if len(sys.argv) == 4 else None
    with open(sys.argv[1], encoding="utf-8") as file:
        lines = [json.loads(line) for line in file if line.strip()]
    runs = [line for line in lines if "run" in line]
    cancelled = [line for line in lines if "cancelled" in line]
    problems = []
    for line in cancelled:
        print("cancelled while %s: %s, pastes=%d failure=%s" % (
            line["cancelled"], " > ".join(line["phases"]), line["pastes"], line.get("failure")))
        problems += ["cancelled dictation: " + problem for problem in cancel_problems(line, stage)]
    for run in runs:
        rate = run.get("wordErrorRate")
        print("run %s: match=%s wer=%s lb01=%s lb02=%s pastes=%d failure=%s text=%r" % (
            run["run"], run["match"], rate if rate is None else round(rate, 3), run.get("lb01Ms"),
            run.get("lb02Ms"), run["pastes"], run.get("failure"), run["text"]))
        problems += ["run %s: %s" % (run["run"], problem) for problem in run_problems(run)]
    if len(runs) != expected:
        problems.append("%d runs reported, %d expected" % (len(runs), expected))
    if len(cancelled) != (1 if stage else 0):
        problems.append("%d cancelled dictations reported, %d expected" % (len(cancelled), 1 if stage else 0))
    if not lines or not lines[-1].get("summary"):
        problems.append("no summary line")
    elif lines[-1].get("failure"):
        problems.append("harness failure: %s" % lines[-1]["failure"])
    for problem in problems:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

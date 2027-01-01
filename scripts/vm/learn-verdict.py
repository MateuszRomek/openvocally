#!/usr/bin/env python3
"""Judges one run of scripts/vm/scenarios/learn-edits.sh.

Usage: scripts/vm/learn-verdict.py EVIDENCE_DIR

Reads events.jsonl, page.jsonl, counts.txt, woken.txt and app.log there. Prints PASS or FAIL
first, then one line per check.
"""

import json
import sys
from pathlib import Path

# Safari rounds its window to whole points, and a line box is a little higher than its letters.
SLACK = 3


def lines(path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def main(argv):
    if len(argv) != 2 or argv[1] == "--help":
        print(__doc__.strip())
        return 0 if argv[1:] == ["--help"] else 64
    folder = Path(argv[1])
    steps = {}
    for event in lines(folder / "events.jsonl"):
        if event["event"].startswith("step "):
            events = steps.setdefault(event["event"][5:], [])
        elif steps:
            events.append(event)
    pages = lines(folder / "page.jsonl")
    counts = {}
    for line in (folder / "counts.txt").read_text().splitlines():
        name, _, observers, _, threads, _, heap = line.split()
        counts[name] = (int(observers), int(threads), int(heap))
    woken = (folder / "woken.txt").read_text().split()
    checks = []

    def check(name, ok, found):
        checks.append((bool(ok), f"{'ok  ' if ok else 'FAIL'} {name}: {found}"))

    def shows(step):
        return [f"{e['heard']} > {e['word']}" for e in steps.get(step, []) if e["event"] == "show"]

    def saved(step):
        return [e.get("word", "") for e in steps.get(step, []) if e["event"] == "end"]

    fix = ["wersel > Vercel"]
    check("fix is offered", shows("fix") == fix, shows("fix"))
    rect = next((e.get("rect") for e in steps.get("fix", []) if e["event"] == "show"), None)
    page = next((p["places"]["Vercel"] for p in pages if p["places"].get("Vercel")), None)
    off = [round(abs(a - b), 1) for a, b in zip(rect, page)] if rect and page else None
    check("fix is placed", off and max(off) <= SLACK, f"app {rect}, page {page}, off by {off}")
    check("Add saves the word", saved("fix") == ["Vercel"], saved("fix"))
    several = shows("several")
    names = ["strajp > Stripe", "githab > GitHub", "wersel > Vercel"]
    # Each pause offers the word just fixed. Those that the next fix cut off come back.
    first = [show for i, show in enumerate(several) if show not in several[:i]]
    check("several fixes are all offered", first == names, several)
    pill = [e["word"] for s, es in steps.items() for e in es if e["event"] == "show" and not e.get("rect")]
    check("every offer has its place", not pill, pill)
    check("fix before a send is offered", shows("sent") == fix, shows("sent"))
    sent = [p["text"] for p in pages if p["isSent"]]
    check("the field was emptied", sent == [""], sent)
    check("fix in a text input is offered", shows("control") == fix, shows("control"))
    fixed = [p for p in pages if p["kind"] == "password" and "Vercel" in p["text"]]
    check("password field had the same fix", fixed, len(fixed))
    check("password field gives nothing", shows("password") == [], shows("password"))
    check("another app ends the watch", shows("left") == [], shows("left"))
    check("watching has observers and a thread", counts["watching"][0] and counts["watching"][1], counts["watching"])
    for name in ["left", "killed"]:
        check(f"no observer after {name}", counts[name][0] == 0 and counts[name][2] > 50, counts[name])
    stopped = counts["stopped"]
    check("no observer and no thread after stop", stopped[:2] == (0, 0) and stopped[2] > 50, stopped)
    check("nothing after stop", shows("stopped") == [], shows("stopped"))
    times = {s: round(e["milliseconds"]) for s, es in steps.items() for e in es if e["event"] == "stopped"}
    check("stop returns from a hung app", times.get("hung", 9_999) < 3_000, f"{times} ms")
    check("a sleeping app is woken and read", shows("woken") == fix, shows("woken"))
    check("it is put back by stop and by quit", woken == ["on", "off", "stopped", "on", "off", "quit"], woken)
    log = (folder / "app.log").read_text(encoding="utf-8")
    leaked = [word for word in ["wersel", "Vercel", "strajp", "githab"] if word in log]
    check("no word in the app's log", not leaked, leaked or f"{len(log.splitlines())} lines")
    print("PASS" if all(ok for ok, _ in checks) else "FAIL")
    print("\n".join(line for _, line in checks))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

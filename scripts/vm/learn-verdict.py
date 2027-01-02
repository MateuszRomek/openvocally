#!/usr/bin/env python3
"""Judges one run of scripts/vm/scenarios/learn-edits.sh.

Usage: scripts/vm/learn-verdict.py EVIDENCE_DIR

Reads events.jsonl, page.jsonl, counts.txt, woken.txt, vocabulary.txt, quit.txt and app.log there. Prints PASS or FAIL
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

    def dictated(step):
        return [e["event"] for e in steps.get(step, [])].count("dictated")

    def typed(step):
        return any(p["step"] == step and "Vercel" in p["text"] for p in pages)

    def gives_nothing(name, step):
        ok = dictated(step) and typed(step) and not shows(step)
        check(name, ok, f"dictated {dictated(step)}, typed {typed(step)}, offers {shows(step)}")

    fix = ["wersel > Vercel"]
    check("fix is offered on a new install", shows("fix") == fix, shows("fix"))
    rect = next((e.get("rect") for e in steps.get("fix", []) if e["event"] == "show"), None)
    page = next((p["places"]["Vercel"] for p in pages if p["step"] == "fix" and p["places"].get("Vercel")), None)
    off = [round(abs(a - b), 1) for a, b in zip(rect, page)] if rect and page else None
    check("fix is placed", off and max(off) <= SLACK, f"app {rect}, page {page}, off by {off}")
    order = [e["event"] for e in steps.get("again", []) if e["event"] in ("show", "hide", "dictated")]
    hidden = order[:5] == ["dictated", "show", "hide", "dictated", "show"]
    hidden = hidden or order[:5] == ["dictated", "show", "hide", "show", "dictated"]
    check("the offer hides for a dictation and comes back", hidden and shows("again") == fix * 2, order)
    several = shows("several")
    names = ["strajp > Stripe", "githab > GitHub", "wersel > Vercel"]
    # Each pause offers the word just fixed. Those that the next fix cut off come back.
    first = [show for i, show in enumerate(several) if show not in several[:i]]
    check("several fixes are all offered", first == names, several)
    pill = [s for s, es in steps.items() for e in es if e["event"] == "show" and not e.get("rect") and s != "again"]
    check("only the offer of a sent message is in the pill", pill == ["sent"], pill)
    check("fix before a send is offered", shows("sent") == fix, shows("sent"))
    sent = [p["text"] for p in pages if p["isSent"]]
    check("the field was emptied", sent == [""], sent)
    check("fix in a text input is offered", shows("control") == fix, shows("control"))
    gives_nothing("password field gives nothing", "password")
    front = [e["event"] for e in steps.get("front", [])]
    gone = "TextEdit is in front" in front and "hide" in front[:front.index("TextEdit is in front")]
    check("another app takes the offer away", shows("front") == fix and gone, front)
    gives_nothing("another app ends the watch", "left")
    check("watching has observers and a thread", counts["watching"][0] and counts["watching"][1], counts["watching"])
    for name in ["left", "killed"]:
        check(f"no observer after {name}", counts[name][0] == 0 and counts[name][2] > 50, counts[name])
    times = {s: round(e["milliseconds"]) for s, es in steps.items() for e in es if e["event"] == "stopped"}
    check("it goes off beside a hung app", dictated("hung") and times.get("hung", 9_999) < 3_000, f"{times} ms")
    check("a sleeping app is woken and read", shows("woken") == fix, shows("woken"))
    check("it is put back by off and by quit", woken == ["on", "off", "stopped", "on", "off", "quit"], woken)
    own = [e["event"] for e in steps.get("own", [])]
    gone = own[:6] == ["dictated", "show", "shown", "the pointer is on it", "hide", "our window is in front"]
    check("our own window takes the offer away", gone, own)
    off = [e["event"] for e in steps.get("off", [])]
    gone = "stopped" in off and "hide" in off[:off.index("stopped")]
    check("turned off it takes the offer away", shows("off") == fix and gone, off)
    check("no observer and no thread once it is off", counts["off"][:2] == (0, 0) and counts["off"][2] > 50, counts["off"])
    words = (folder / "vocabulary.txt").read_text(encoding="utf-8")
    check("nothing is saved without Add", "Vercel" not in words, words)
    check("a fix once it is off gives nothing", dictated("off") == 2 and typed("after") and shows("off") == fix, off)
    last = {p["step"]: p["text"] for p in pages}
    check("the word of a WAV file is offered", shows("whole") in (["wersela > Vercel"], ["wersela > Vercela"]), shows("whole"))
    whole = [e["event"] for e in steps.get("whole", [])]
    stays = whole[:5] == ["dictated", "show", "shown", "typed", "check"]
    check("the offer stays while its word is typed, and Add saves it", stays, whole)
    right = last.get("right", "")
    check("the same WAV file comes out right", "Vercela" in right and right == last.get("whole"), right)
    kept = (folder / "quit.txt").read_text(encoding="utf-8")
    check("the word saved is the one typed in the offer", '"Vercel"' in kept and '"Vercela"' not in kept, kept.split())
    check("a word added right before the quit is on disk", "GitHub" in kept and "quit" in woken, kept.split())
    log = (folder / "app.log").read_text(encoding="utf-8")
    leaked = [word for word in ["wersel", "Vercel", "strajp", "githab"] if word in log]
    phases = log.count("Phase ")
    check("no word in the app's log", phases > 20 and not leaked, leaked or f"{phases} phases logged")
    print("PASS" if all(ok for ok, _ in checks) else "FAIL")
    print("\n".join(line for _, line in checks))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

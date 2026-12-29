#!/usr/bin/env python3
"""Scores transcripts of a vocabulary corpus, per model and language, as Markdown.

Input is JSONL with "model", "fixture" (the clip id) and "text" on each line, such as the
results.jsonl of model-bench. A text corrector is scored by writing its output in the same form:

  scripts/vocabulary/report.py --before results.jsonl corrected.jsonl

Exits 1 when a model has only part of a language's clips.
"""

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

import corpus as corpora

EXACT, SPELLING, MISSED = "exact", "spelling", "missed"


def key(text):
    return "".join(character for character in text.lower() if character.isalnum())


def tokens(text):
    """The words of a text as written, without the ones that are only punctuation."""
    return [word for word in text.split() if key(word)]


def alignment(reference, heard):
    """For each reference word, the index of the heard word it lines up with, or None. Second, the
    number of substitutions, insertions and deletions."""
    rows, columns = len(reference) + 1, len(heard) + 1
    cost = [[row + column if 0 in (row, column) else 0 for column in range(columns)] for row in range(rows)]
    for row in range(1, rows):
        for column in range(1, columns):
            cost[row][column] = min(
                cost[row - 1][column - 1] + (reference[row - 1] != heard[column - 1]),
                cost[row - 1][column] + 1,
                cost[row][column - 1] + 1)
    lined_up = [None] * len(reference)
    row, column = rows - 1, columns - 1
    while row > 0 and column > 0:
        if cost[row][column] == cost[row - 1][column - 1] + (reference[row - 1] != heard[column - 1]):
            row, column = row - 1, column - 1
            lined_up[row] = column
        elif cost[row][column] == cost[row - 1][column] + 1:
            row -= 1
        else:
            column -= 1
    return lined_up, cost[-1][-1]


def words(text):
    """The words the app's own word error rate compares: no case, no punctuation."""
    return [key(word) for word in tokens(text)]


def right_words(reference, text):
    """Which reference words the text has, one flag per word."""
    expected, heard = words(reference), words(text)
    lined_up, _ = alignment(expected, heard)
    return [at is not None and heard[at] == word for word, at in zip(expected, lined_up)]


def straight(text):
    return text.replace("\u2019", "'")


def has_exact(text, form):
    return any(
        corpora.contains(straight(text), straight(spelled)) for spelled in {form, form[0].upper() + form[1:]})


def has_letters(text, form):
    """True when neighbouring words spell the form, whatever their case, spaces and punctuation."""
    heard, wanted = words(text), key(form)
    return any(
        "".join(heard[start:end]) == wanted
        for start in range(len(heard)) for end in range(start + 1, len(heard) + 1))


def written_as(reference, form, text):
    """What the text has between the nearest right words on each side of `form`."""
    expected, heard = words(reference), tokens(text)
    lined_up = [
        at if at is not None and key(heard[at]) == word else None
        for word, at in zip(expected, alignment(expected, words(text))[0])
    ]
    wanted = words(form)
    start = next(at for at in range(len(expected)) if expected[at:at + len(wanted)] == wanted)
    end = start + len(wanted)
    first = next((lined_up[at] + 1 for at in reversed(range(start)) if lined_up[at] is not None), 0)
    last = next((lined_up[at] for at in range(end, len(expected)) if lined_up[at] is not None), len(heard))
    return " ".join(heard[first:last]).strip(".,?!") or "(nothing)"


def term_result(clip, term, text):
    form = clip["terms"][term]
    forms = [form, *clip.get("accept", {}).get(term, [])]
    if any(has_exact(text, spelled) for spelled in forms):
        return EXACT
    return SPELLING if any(has_letters(text, spelled) for spelled in forms) else MISSED


def term_patterns(corpus):
    """Per term, a pattern for every form the corpus writes it in."""
    forms = {term: {term} for term in corpus["vocabulary"]}
    for clip in corpus["clips"]:
        for term, form in clip.get("terms", {}).items():
            forms[term] |= {form, *clip.get("accept", {}).get(term, [])}
    return {
        term: re.compile(r"(?<!\w)(?:" + "|".join(
            re.escape(straight(form)) for form in sorted(spelled, key=len, reverse=True)) + r")(?!\w)")
        for term, spelled in forms.items()
    }


def false_terms(patterns, clip, text):
    """Vocabulary terms the text has more often than the reference does."""
    return [
        term for term, pattern in patterns.items()
        if len(pattern.findall(straight(text))) > len(pattern.findall(straight(clip["text"])))
    ]


def read_results(path, clips):
    """Texts by model and clip. A clip played more than once counts its first run."""
    texts, strategies = defaultdict(dict), defaultdict(set)
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        row = json.loads(line)
        if row["fixture"] not in clips:
            sys.exit(f"{path}: {row['fixture']} is not a clip of this corpus")
        strategies[row["model"]].add(row.get("strategy"))
        texts[row["model"]].setdefault(row["fixture"], row["text"])
    mixed = [model for model, used in strategies.items() if len(used) > 1]
    if mixed:
        sys.exit(f"{path}: more than one strategy for {', '.join(mixed)}; score them one at a time")
    return texts


def table(header, rows):
    lines = [header, ["---"] * len(header), *rows]
    return "\n".join("| " + " | ".join(str(cell).replace("|", "\\|") for cell in line) + " |" for line in lines)


def percent(part, whole):
    return f"{100 * part / whole:.1f}%" if whole else "-"


def score(corpus, texts, before=None):
    """The report, and the models that miss some clips of a language they have others of."""
    patterns = term_patterns(corpus)
    languages = sorted({clip["language"] for clip in corpus["clips"]})
    rows, incomplete, false_rows, broken_rows = [], [], [], []
    per_term = defaultdict(lambda: defaultdict(list))
    for model, by_clip in texts.items():
        for language in languages:
            clips = [clip for clip in corpus["clips"] if clip["language"] == language]
            played = [clip for clip in clips if clip["id"] in by_clip]
            if not played:
                continue
            if len(played) < len(clips):
                incomplete.append(f"{model}: {len(played)} of {len(clips)} {language} clips")
            errors = total = broken = kept = distractors = 0
            hits = Counter()
            false = []
            for clip in played:
                text = by_clip[clip["id"]]
                errors += alignment(words(clip["text"]), words(text))[1]
                total += len(words(clip["text"]))
                for term, form in clip.get("terms", {}).items():
                    result = term_result(clip, term, text)
                    hits[result] += 1
                    heard = form if result == EXACT else written_as(clip["text"], form, text)
                    per_term[(language, term)][model].append((result, form, heard))
                for word in clip.get("distractors", {}).values():
                    distractors += 1
                    kept += has_letters(text, word)
                for term in false_terms(patterns, clip, text):
                    false.append(term)
                    false_rows.append([model, clip["id"], term, text])
                if before is not None:
                    earlier = before[model].get(clip["id"])
                    if earlier is None:
                        sys.exit(f"--before has no {clip['id']} for {model}")
                    lost = [
                        word for word, was, now in zip(
                            tokens(clip["text"]), right_words(clip["text"], earlier),
                            right_words(clip["text"], text)) if was and not now
                    ]
                    broken += len(lost)
                    if lost:
                        broken_rows.append([model, clip["id"], " ".join(lost), text])
            terms = sum(hits.values())
            rows.append([
                model, language, len(played), percent(errors, total), f"{hits[EXACT]}/{terms}",
                percent(hits[EXACT], terms), hits[SPELLING], hits[MISSED], f"{kept}/{distractors}", len(false),
                *([broken] if before is not None else [])
            ])

    header = [
        "Model", "Language", "Clips", "WER", "Terms right", "Terms right %", "Only spelling wrong", "Missed",
        "Distractors right", "False terms", *(["Words broken"] if before is not None else [])
    ]
    parts = ["## Models", table(header, rows), "## Terms"]
    models = list(texts)
    term_rows = []
    for (language, term), by_model in sorted(per_term.items(), key=lambda item: (item[0][0], item[0][1].lower())):
        cells = []
        for model in models:
            results = by_model.get(model)
            if not results:
                cells.append("-")
                continue
            wrong = [f"{form} → {heard}" for result, form, heard in results if result != EXACT]
            cells.append("; ".join(wrong) or "ok")
        term_rows.append([language, term, *cells])
    parts.append(table(["Language", "Term", *models], term_rows))
    if false_rows:
        parts += ["## False terms", table(["Model", "Clip", "Term", "Text"], false_rows)]
    if broken_rows:
        parts += ["## Broken words", table(["Model", "Clip", "Lost", "Text"], broken_rows)]
    return "\n\n".join(parts) + "\n", incomplete


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("results", type=Path, nargs="+", help="JSONL files; together they hold each model once")
    parser.add_argument("--before", type=Path, nargs="+", help="the texts a corrector was given")
    parser.add_argument("--corpus", type=Path, default=corpora.DEFAULT, help="corpus folder (default: the shared one)")
    args = parser.parse_args()

    corpus = corpora.load(args.corpus)
    clips = {clip["id"] for clip in corpus["clips"]}

    def gather(paths):
        texts = defaultdict(dict)
        for path in paths:
            for model, by_clip in read_results(path, clips).items():
                if texts[model].keys() & by_clip.keys():
                    sys.exit(f"{path}: {model} is in more than one file")
                texts[model].update(by_clip)
        return texts

    report, incomplete = score(corpus, gather(args.results), gather(args.before) if args.before else None)
    print(report)
    if incomplete:
        sys.exit("Incomplete: " + "; ".join(incomplete))


if __name__ == "__main__":
    main()

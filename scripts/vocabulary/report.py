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
from difflib import SequenceMatcher
from pathlib import Path

import corpus as corpora
from corpus import words

EXACT, SPELLING, MISSED = "exact", "spelling", "missed"
TABLES = "## Models\n"


def key(text):
    return "".join(character for character in text.lower() if character.isalnum())


def tokens(text):
    """The words of a text as written, without the ones that are only punctuation."""
    return [word for word in text.split() if key(word)]


def alignment(reference, heard):
    """For each reference word, the index of the heard word it lines up with, or None. Second, the
    number of substitutions, insertions and deletions. Of the alignments with the fewest, it takes
    one with the most right words."""
    rows, columns = len(reference) + 1, len(heard) + 1

    def paired(row, column):
        edits, wrong = best[row - 1][column - 1]
        differs = reference[row - 1] != heard[column - 1]
        return edits + differs, wrong + differs

    def skipped(cell, word):
        edits, wrong = cell
        return edits + 1, wrong + word

    # Per cell the edits, then the reference words that are not right.
    best = [[(row + column, row) for column in range(columns)] for row in range(rows)]
    for row in range(1, rows):
        for column in range(1, columns):
            best[row][column] = min(
                paired(row, column), skipped(best[row - 1][column], 1), skipped(best[row][column - 1], 0))
    lined_up = [None] * len(reference)
    row, column = rows - 1, columns - 1
    while row > 0 and column > 0:
        if best[row][column] == paired(row, column):
            row, column = row - 1, column - 1
            lined_up[row] = column
        elif best[row][column] == skipped(best[row - 1][column], 1):
            row -= 1
        else:
            column -= 1
    return lined_up, best[-1][-1][0]


def right_words(reference, text):
    """For each reference word, the index of the same word in the text, or None."""
    expected, heard = words(reference), words(text)
    lined_up, _ = alignment(expected, heard)
    return [at if at is not None and heard[at] == word else None for word, at in zip(expected, lined_up)]


def straight(text):
    return text.replace("\u2019", "'")


def bare(word):
    return straight(word).strip(".,;:?!\"\u201e\u201d\u201c()")


def place(clip, term, text):
    """Where the text writes the term: the words between the nearest right words on each side of it.
    Second and third, how many words the reference has there before and after the term."""
    form = clip["terms"][term]
    found = right_words(clip["text"], text)
    start = corpora.position(clip["text"], form)
    end = start + len(words(form))
    left = next((at for at in reversed(range(start)) if found[at] is not None), None)
    right = next((at for at in range(end, len(found)) if found[at] is not None), None)
    first = 0 if left is None else found[left] + 1
    last = len(tokens(text)) if right is None else found[right]
    return (range(first, last), start if left is None else start - left - 1,
            (len(found) if right is None else right) - end)


def spellings(clip, term):
    form = clip["terms"][term]
    forms = [form, *clip.get("accept", {}).get(term, [])]
    if corpora.position(clip["text"], form) == 0:
        forms += [spelled[0].upper() + spelled[1:] for spelled in forms]
    return [straight(spelled) for spelled in forms]


def term_span(clip, term, text, form=bare):
    """The indexes of the words that write the term in its place, compared by `form`. Empty when none
    do, when more words are left beside them than the reference has there, or when two spans do."""
    heard = tokens(text)
    where, before, after = place(clip, term, text)
    wanted = {form(spelled) for spelled in spellings(clip, term)}
    found = [
        range(start, end)
        for start in where[:before + 1] for end in range(max(start + 1, where.stop - after), where.stop + 1)
        if form(" ".join(heard[start:end])) in wanted
    ]
    return found[0] if len(found) == 1 else range(0)


def written_as(clip, term, text):
    where = place(clip, term, text)[0]
    return bare(" ".join(tokens(text)[where.start:where.stop])) or "(nothing)"


def term_result(clip, term, text):
    if term_span(clip, term, text):
        return EXACT
    return SPELLING if term_span(clip, term, text, form=key) else MISSED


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
    """Every vocabulary term the text has anywhere but in that term's place, once per occurrence."""
    found = []
    for term, pattern in patterns.items():
        count = len(pattern.findall(straight(text)))
        if count and term in clip.get("terms", {}):
            count -= bool(pattern.search(straight(written_as(clip, term, text))))
        found += [term] * count
    return found


def false_edits(clip, before, after):
    """Every change from before to after that does not write a term exactly in its place. Added words
    must also fill the place: beside a leftover word, the misheard term may still be there."""
    old, new = [bare(word) for word in tokens(before)], [bare(word) for word in tokens(after)]
    fixed, filled = set(), set()
    for term in clip.get("terms", {}):
        span = term_span(clip, term, after)
        fixed.update(span)
        if span == place(clip, term, after)[0]:
            filled.update(span)
    changes = SequenceMatcher(None, old, new, autojunk=False).get_opcodes()
    return [
        f"{' '.join(old[a:b]) or '(nothing)'} \u2192 {' '.join(new[c:d]) or '(nothing)'}"
        for kind, a, b, c, d in changes
        if kind != "equal" and (c == d or not (filled if kind == "insert" else fixed).issuperset(range(c, d)))
    ]


def lost_words(clip, before, after):
    """Reference words that were right before and are not after."""
    pairs = zip(tokens(clip["text"]), right_words(clip["text"], before), right_words(clip["text"], after))
    return [word for word, was, now in pairs if was is not None and now is None]


def read_results(path, clips):
    """Texts by model and clip. Repeated runs of a clip must agree."""
    texts, strategies = defaultdict(dict), defaultdict(set)
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        row = json.loads(line)
        model, clip, text = row["model"], row["fixture"], row["text"]
        if clip not in clips:
            sys.exit(f"{path}: {clip} is not a clip of this corpus")
        if row.get("error"):
            sys.exit(f"{path}: {model} failed on {clip}: {row['error']}")
        strategies[model].add(row.get("strategy"))
        if texts[model].setdefault(clip, text) != text:
            sys.exit(f"{path}: {model} has two texts for {clip}; keep one run")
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
            errors = total = broken = edited = kept = distractors = 0
            hits = Counter()
            false = []
            for clip in played:
                text = by_clip[clip["id"]]
                errors += alignment(words(clip["text"]), words(text))[1]
                total += len(words(clip["text"]))
                for term, form in clip.get("terms", {}).items():
                    result = term_result(clip, term, text)
                    hits[result] += 1
                    heard = form if result == EXACT else written_as(clip, term, text)
                    per_term[(language, term)][model].append((result, form, heard))
                for word in clip.get("distractors", {}).values():
                    distractors += 1
                    kept += corpora.position(text, word) is not None
                for term in false_terms(patterns, clip, text):
                    false.append(term)
                    false_rows.append([model, clip["id"], term, text])
                if before is not None:
                    earlier = before[model][clip["id"]]
                    edits, lost = false_edits(clip, earlier, text), lost_words(clip, earlier, text)
                    edited += len(edits)
                    broken += len(lost)
                    if edits or lost:
                        broken_rows.append([model, clip["id"], "; ".join(edits), " ".join(lost), text])
            terms = sum(hits.values())
            rows.append([
                model, language, len(played), percent(errors, total), f"{hits[EXACT]}/{terms}",
                percent(hits[EXACT], terms), hits[SPELLING], hits[MISSED], f"{kept}/{distractors}", len(false),
                *([edited, broken] if before is not None else [])
            ])

    header = [
        "Model", "Language", "Clips", "WER", "Terms right", "Terms right %", "Only spelling wrong", "Missed",
        "Distractors right", "False terms", *(["False edits", "Words broken"] if before is not None else [])
    ]
    parts = [TABLES.strip(), table(header, rows), "## Terms"]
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
        parts += ["## False replacements", table(["Model", "Clip", "Edits", "Words broken", "Text"], broken_rows)]
    return "\n\n".join(parts) + "\n", incomplete


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("results", type=Path, nargs="+", help="JSONL files; together they hold each model once")
    parser.add_argument("--before", type=Path, action="append",
                        help="the texts a corrector was given; repeat it for more files")
    parser.add_argument("--update", type=Path, metavar="REPORT",
                        help="replace the tables in this Markdown file and keep the text above them, instead of printing")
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

    texts, before = gather(args.results), gather(args.before) if args.before else None
    if before is not None and {m: t.keys() for m, t in texts.items()} != {m: t.keys() for m, t in before.items()}:
        sys.exit("--before and the corrected texts must have the same models and clips")
    report, incomplete = score(corpus, texts, before)
    if args.update:
        above, _, _ = args.update.read_text(encoding="utf-8").partition(TABLES)
        args.update.write_text(above + report, encoding="utf-8")
    else:
        print(report, end="")
    if incomplete:
        sys.exit("Incomplete: " + "; ".join(incomplete))


if __name__ == "__main__":
    main()

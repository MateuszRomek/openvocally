#!/usr/bin/env python3
"""Tests report.py and corpus.py on a small made-up corpus, and that the baseline report is current."""

import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import corpus as corpora
import report

CORPUS = {
    "synthetic": True,
    "vocabulary": {"OpenCode": "name", "Vercel": "company", "Kit": "person", "Supabase": "company"},
    "clips": [
        {"id": "a", "language": "en", "voice": "Samantha", "text": "Send it to OpenCode for review.",
         "terms": {"OpenCode": "OpenCode"}},
        {"id": "b", "language": "en", "voice": "Samantha", "text": "We packed a first aid kit.",
         "distractors": {"Kit": "kit"}},
        {"id": "c", "language": "pl", "voice": "Zosia", "text": "Wrzuć to na Vercela.",
         "terms": {"Vercel": "Vercela"}},
        {"id": "d", "language": "pl", "voice": "Zosia", "text": "Pobierz listę z Supabase'a.",
         "terms": {"Supabase": "Supabase'a"}},
    ],
}
CLIPS = {clip["id"]: clip for clip in CORPUS["clips"]}
MISHEARD = {
    "claude": {"text": "Ask Claude to explain the failing test.", "terms": {"Claude": "Claude"}},
    "codex": {"text": "I use Codex to review my code.", "terms": {"Codex": "Codex"}},
    "openvocally": {"text": "I dictated this message with OpenVocally.", "terms": {"OpenVocally": "OpenVocally"}},
    "commit": {"text": "Cofnij ostatni commit, bo psuje testy.", "terms": {"commit": "commit"}},
    "pull-request": {"text": "Zrób pull requesta i poproś o przegląd.", "terms": {"pull request": "pull requesta"}},
}
PERFECT = {clip["id"]: clip["text"] for clip in CORPUS["clips"]}
BASELINE = Path(__file__).resolve().parent / "baseline"


def run_report(*arguments):
    with mock.patch("sys.argv", ["report.py", *map(str, arguments)]), \
            contextlib.redirect_stdout(io.StringIO()) as printed:
        report.main()
    return printed.getvalue()


def model_row(texts, language, before=None):
    markdown, _ = report.score(CORPUS, {"m": texts}, before and {"m": before})
    lines = [line.strip("| ").split(" | ") for line in markdown.splitlines() if line.startswith("|")]
    return dict(zip(lines[0], next(line for line in lines if line[:2] == ["m", language])))


class ReportTests(unittest.TestCase):
    def result(self, clip, text):
        return report.term_result(CLIPS[clip], next(iter(CLIPS[clip]["terms"])), text)

    def test_perfect_text_has_no_errors(self):
        for language in ("en", "pl"):
            row = model_row(PERFECT, language, before=PERFECT)
            self.assertEqual((row["WER"], row["Terms right %"], row["False terms"], row["False edits"], row["Words broken"]),
                             ("0.0%", "100.0%", "0", "0", "0"))

    def test_term_results(self):
        self.assertEqual(self.result("a", "Send it to OpenCode for review"), report.EXACT)
        self.assertEqual(self.result("a", "Send it to Open Code for review."), report.SPELLING)
        self.assertEqual(self.result("a", "Send it to open codes for review."), report.MISSED)

    def test_a_curly_apostrophe_is_right_and_a_missing_one_is_spelling(self):
        self.assertEqual(self.result("d", "Pobierz listę z Supabase\u2019a."), report.EXACT)
        self.assertEqual(self.result("d", "Pobierz listę z Supabasea."), report.SPELLING)

    def test_a_wrong_inflection_is_a_miss_but_not_a_false_term(self):
        text = "Wrzuć to na Vercel."
        self.assertEqual(self.result("c", text), report.MISSED)
        self.assertEqual(report.false_terms(report.term_patterns(CORPUS), CLIPS["c"], text), [])

    def test_written_as_shows_what_replaced_the_term(self):
        for text, heard in [
            ("Send it to open coat for review.", "open coat"), ("Send it to for review.", "(nothing)"),
            ("Send it to Cody.", "Cody"),
        ]:
            self.assertEqual(report.written_as(CLIPS["a"], "OpenCode", text), heard)

    def test_word_error_rate_counts_every_edit(self):
        self.assertEqual(model_row({"a": "Send to open code for review", "b": PERFECT["b"]}, "en")["WER"], "25.0%")

    def test_a_corrector_that_capitalizes_an_ordinary_word_made_a_false_term(self):
        row = model_row({**PERFECT, "b": "We packed a first aid Kit."}, "en", before=PERFECT)
        self.assertEqual((row["False terms"], row["Words broken"]), ("1", "0"))

    def test_a_corrector_that_replaces_a_right_word_broke_it(self):
        row = model_row({**PERFECT, "b": "We packed a first aid Vercel."}, "en", before=PERFECT)
        self.assertEqual((row["False terms"], row["Words broken"]), ("1", "1"))

    def test_a_corrector_that_fixes_a_term_breaks_nothing(self):
        heard = {**PERFECT, "a": "Send it to Open Code for review."}
        row = model_row(PERFECT, "en", before=heard)
        self.assertEqual((row["Terms right"], row["Words broken"]), ("1/1", "0"))

    def test_a_false_edit_is_found_whatever_the_model_wrote_before(self):
        for before, after in [
            ("We packed a first aid kid.", "We packed a first aid Kit."),
            ("We packed a Kit aid kid.", "We packed a Kit aid Kit."),
            ("We packed a first aid kid.", "We packed a first aid Vercelem."),
            ("We packed a first aid kit.", "We packed a first aid KIT."),
            ("We packed a first aid kit.", "We packed a first kit."),
        ]:
            row = model_row({**PERFECT, "b": after}, "en", before={**PERFECT, "b": before})
            self.assertEqual(row["False edits"], "1", after)

    def test_a_term_in_the_wrong_place_is_a_miss_and_a_false_term(self):
        text = "Send it to Cody for OpenCode."
        self.assertEqual(self.result("a", text), report.MISSED)
        self.assertEqual(report.false_terms(report.term_patterns(CORPUS), CLIPS["a"], text), ["OpenCode"])

    def test_a_term_that_swallows_a_right_word_broke_it(self):
        row = model_row({**PERFECT, "a": "Send it to OpenCode review."}, "en",
                        before={**PERFECT, "a": "Send it to open coat for review."})
        self.assertEqual((row["False edits"], row["Words broken"]), ("0", "1"))

    def test_a_term_beside_what_it_should_replace_is_a_miss_and_a_false_edit(self):
        for clip, before, after in [
            ("openvocally", "I dictated this message with open vocally.",
             "I dictated this message with open OpenVocally."),
            ("claude", "Ask Clyde too explain the failing test.",
             "Ask Clyde Claude explain the failing test."),
            ("codex", "I used codecs to review my code.", "I Codex codecs to review my code."),
            ("pull-request", "Zrób pull rik łesta i poproś o przegląd.",
             "Zrób pull pull requesta i poproś o przegląd."),
        ]:
            with self.subTest(after):
                term = next(iter(MISHEARD[clip]["terms"]))
                self.assertEqual(report.term_result(MISHEARD[clip], term, after), report.MISSED)
                self.assertEqual(len(report.false_edits(MISHEARD[clip], before, after)), 1)

    def test_a_second_term_in_the_place_of_a_misheard_neighbor_is_a_false_edit(self):
        for clip, before, after in [
            ("claude", "Axe Claude to explain the failing test.",
             "Claude Claude to explain the failing test."),
            ("claude", "Axe Claude explain the failing test.",
             "Claude Claude explain the failing test."),
        ]:
            with self.subTest(after):
                self.assertEqual(report.false_edits(MISHEARD[clip], before, after), ["Axe → Claude"])

    def test_a_term_added_beside_the_misheard_one_is_a_false_edit(self):
        self.assertEqual(
            report.false_edits(MISHEARD["codex"], "I codecs to review my code.",
                               "I codecs Codex to review my code."),
            ["(nothing) → Codex"])

    def test_a_fixed_term_is_right_beside_misheard_neighbors(self):
        for clip, before, after in [
            ("commit", "Cofnij ostatni komit, boksuje testy.", "Cofnij ostatni commit, boksuje testy."),
            ("openvocally", "I dictated this message with open vocally.",
             "I dictated this message with OpenVocally."),
            ("claude", "Ask Clyde too explain the failing test.",
             "Ask Claude too explain the failing test."),
            ("pull-request", "Zrób pull i poproś o przegląd.", "Zrób pull requesta i poproś o przegląd."),
        ]:
            with self.subTest(after):
                term = next(iter(MISHEARD[clip]["terms"]))
                self.assertEqual(report.term_result(MISHEARD[clip], term, after), report.EXACT)
                self.assertEqual(report.false_edits(MISHEARD[clip], before, after), [])

    def test_a_fix_is_judged_by_the_alignment_with_the_most_right_words(self):
        clip = {"text": "Open Raycast and then ask Codex for help.", "terms": {"Codex": "Codex"}}
        before = "Open ray cast and ask code ex for help."
        for after, edits in [
            ("Open ray cast and ask Codex for help.", []),
            ("Open ray cast and ask code Codex for help.", ["ex → Codex"]),
        ]:
            with self.subTest(after):
                self.assertEqual(report.false_edits(clip, before, after), edits)
                self.assertEqual(report.lost_words(clip, before, after), [])

    def test_failed_and_conflicting_runs_are_refused(self):
        row = {"model": "m", "fixture": "a", "text": "One."}
        for rows in ([{**row, "error": "engineFailed"}], [row, {**row, "text": "Two."}]):
            with tempfile.NamedTemporaryFile("w", suffix=".jsonl") as file:
                file.write("\n".join(map(json.dumps, rows)))
                file.flush()
                with self.assertRaises(SystemExit):
                    report.read_results(Path(file.name), CLIPS)

    def test_part_of_a_language_is_incomplete_and_a_whole_missing_language_is_not(self):
        _, incomplete = report.score(CORPUS, {"m": {"a": PERFECT["a"]}})
        self.assertEqual(incomplete, ["m: 1 of 2 en clips"])
        _, incomplete = report.score(CORPUS, {"m": {"a": PERFECT["a"], "b": PERFECT["b"]}})
        self.assertEqual(incomplete, [])

    def test_a_file_after_before_is_the_corrected_one(self):
        texts = BASELINE / "texts.jsonl"
        self.assertIn("| False edits | Words broken |", run_report("--before", texts, texts))

    def test_update_replaces_the_tables_and_keeps_the_text_above(self):
        texts = BASELINE / "texts.jsonl"
        with tempfile.TemporaryDirectory() as folder:
            file = Path(folder) / "report.md"
            file.write_text("# Mine\n\n## Models\n\nold\n")
            self.assertEqual(run_report(texts, "--update", file), "")
            self.assertEqual(file.read_text(encoding="utf-8"), "# Mine\n\n" + run_report(texts))

    def test_the_baseline_report_matches_its_texts(self):
        fix = ("baseline/report.md is out of date. If a clip is new, removed or reworded, first update its texts in "
               "baseline/texts.jsonl from a new run of every model. Then run: scripts/vocabulary/report.py "
               "scripts/vocabulary/baseline/texts.jsonl --update scripts/vocabulary/baseline/report.md")
        try:
            scored = run_report(BASELINE / "texts.jsonl")
        except SystemExit as problem:
            self.fail(f"{problem}. {fix}")
        self.assertTrue((BASELINE / "report.md").read_text(encoding="utf-8").endswith("\n\n" + scored), fix)


class CorpusTests(unittest.TestCase):
    def problems(self, **changes):
        return corpora.problems({**CORPUS, "clips": [{**CLIPS["a"], **changes}]})

    def test_a_good_corpus_has_no_problems(self):
        self.assertEqual(corpora.problems(CORPUS), [])

    def test_faults(self):
        self.assertIn("the text has no 'OpenCode'", self.problems(text="Nothing here.")[0])
        self.assertIn("'Kit', which its terms don't list", self.problems(text="OpenCode and Kit.")[0])
        self.assertIn("is not in the vocabulary", self.problems(distractors={"Rune": "review"})[0])
        self.assertIn("the text has no 'OpenCode'", self.problems(text="An OpenCode-based flow.")[0])
        self.assertIn("holds no recordings", self.problems(voice="recorded")[0])

    def test_a_private_corpus_inside_a_checkout_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            private = Path(folder) / "mine"
            private.mkdir()
            (private / "corpus.json").write_text(json.dumps({**CORPUS, "synthetic": False}))
            self.assertFalse(corpora.load(private)["synthetic"])
            (Path(folder) / ".git").mkdir()
            with self.assertRaises(SystemExit):
                corpora.load(private)

    def test_audio_follows_the_recording_and_not_its_text(self):
        def convert(command, check):
            source, out = Path(command[command.index("-i") + 1]), Path(command[-1])
            out.write_bytes(source.read_bytes())
            converted.append(out.stem)

        def run(text, *options):
            (folder / "corpus.json").write_text(json.dumps(
                {**CORPUS, "synthetic": False, "clips": [{**CLIPS["a"], "voice": "recorded", "text": text}]}))
            converted.clear()
            with mock.patch("sys.argv", ["corpus.py", "--corpus", str(folder), *options]), \
                    mock.patch.object(corpora.subprocess, "run", convert), mock.patch("builtins.print"):
                corpora.main()
            return converted

        converted = []
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            (folder / "recordings").mkdir()
            recording = folder / "recordings" / "a.m4a"
            recording.write_bytes(b"one")
            self.assertEqual(run("Send it to OpenCode."), ["a"])
            self.assertEqual(run("Send this to OpenCode."), [])
            recording.write_bytes(b"two")
            with self.assertRaises(SystemExit):
                run("Send this to OpenCode.", "--check")
            self.assertEqual(run("Send this to OpenCode."), ["a"])
            self.assertEqual((folder / "audio" / "a.flac").read_bytes(), b"two")
            (folder / "recordings" / "a.wav").write_bytes(b"three")
            with self.assertRaises(SystemExit):
                run("Send this to OpenCode.")


if __name__ == "__main__":
    unittest.main()

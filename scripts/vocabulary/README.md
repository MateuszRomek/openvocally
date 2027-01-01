# Measure how models write terms

This folder measures which terms (names, companies, code, acronyms) each speech model writes
right, and whether a text corrector fixes the rest without touching ordinary words.

- `corpus/` holds the shared corpus: `corpus.json` and one FLAC file per clip. All of the audio is
  synthetic, from macOS voices.
- `corpus/sounds-like.json` holds how a Polish developer would say each term, for the app's corrector. The
  app always replaces these, so a term is not in its own list: `linear` there would change every
  "linear". `kursor` and `kodeks` are ordinary Polish words, and the corrector breaks them on purpose.
- `corpus.py` checks a corpus and writes the audio it is missing.
- `report.py` scores texts against a corpus.
- `apple-texts.sh` gets texts from the Apple models. `model-bench` covers all the others.
- `edits/` holds labelled edits of pasted texts, for the words that the app offers to learn from them.
- `baseline/` holds the texts of every model (`texts.jsonl`) and the report made from them
  (`report.md`), so a corrector can be scored without running a model.

## Score the models

```sh
swift run -c release --package-path scripts/latency/model-bench model-bench \
  --corpus scripts/vocabulary/corpus --strategies shipping --pace settled --runs 1 --no-warmup \
  --gap-ms 1
scripts/vocabulary/report.py scripts/latency/model-bench/results/<timestamp>/results.jsonl
```

This gives text, not latency: the pace is not real time. `report.py` takes several files, so add the
output of `apple-texts.sh` for the Apple models:

```sh
scripts/vocabulary/apple-texts.sh apple-dictation-transcriber en >apple.jsonl
```

## Update the baseline

`make lint` fails when `baseline/report.md` no longer matches the texts, the corpus or the scorer.

1. If you added, removed or reworded a clip, run it on every model and update its lines in
   `baseline/texts.jsonl`. Keep only `model`, `fixture` and `text`.
2. Rewrite the tables:

   ```sh
   scripts/vocabulary/report.py scripts/vocabulary/baseline/texts.jsonl \
     --update scripts/vocabulary/baseline/report.md
   ```
3. If you measured again, correct the setup at the top of `baseline/report.md`.

## Score a corrector

Correct the texts with the app's own text step and the corpus's vocabulary, then score them:

```sh
swift run -c release --package-path scripts/latency/model-bench correct-texts \
  --corpus scripts/vocabulary/corpus --in scripts/vocabulary/baseline/texts.jsonl --out corrected.jsonl
scripts/vocabulary/report.py --before scripts/vocabulary/baseline/texts.jsonl corrected.jsonl
```

`correct-texts` reads the wrong spellings from `sounds-like.json` in the corpus folder, or from
`--sounds-like FILE`. To score another corrector, write its texts as JSONL with the same `model` and
`fixture` and the new `text`.

To run the app with a corpus's vocabulary, write it as the app's `vocabulary.json` and give that to the
harness:

```sh
swift run -c release --package-path scripts/latency/model-bench correct-texts \
  --corpus scripts/vocabulary/corpus --write-vocabulary /tmp/vocabulary
scripts/latency/dictation-harness.sh --vocabulary /tmp/vocabulary/vocabulary.json
```

The corrected file must have the same models and clips as the texts before it. If those are in
several files, repeat `--before` for each.

## Score the words learned from edits

Run the rule on the labelled edits:

```sh
swift run -c release -Xswiftc -DFEATURE_LEARN_FROM_EDITS --package-path scripts/latency/model-bench \
  score-edits --ordinary scripts/vocabulary/edits/ordinary.txt scripts/vocabulary/edits/*.jsonl
```

Without `-DFEATURE_LEARN_FROM_EDITS` a release build has no rule, and `score-edits` only says so.

It fails when a line that must stay silent gets an offer. For each file it lists the offers with the right base
form, those with the word as the person wrote it, the wrong ones and the missed ones. It saves every offer and
dictates the same text again, which must come out as the person wrote it. `ordinary.txt` has sentences that must
not change with all the saved words in one vocabulary. The last line is the rule's time on a text of 2,000 words.

| File | Edits |
| --- | --- |
| `dev.jsonl`, `held.jsonl`, `fresh.jsonl` | Polish, English and both in one sentence. |
| `european.jsonl` | German, French, Spanish, Italian, Portuguese, Dutch, Czech, Swedish, Romanian and Hungarian, 21 each. |
| `other-scripts.jsonl` | Ukrainian, Bulgarian, Greek and Serbian, and silent lines in Japanese, Chinese, Korean and Arabic. |

Which languages have a dictionary depends on the Mac, so the results of the last two files do too. Four lines of
`european.jsonl` are known misses: `eut-025`, `eut-027`, `eut-068` and `eut-069` have a name after an article, such as
"dell'Enel", which the corrector reads as one word.

Each line of a `.jsonl` file is one edit:

| Field | Meaning |
| --- | --- |
| `id`, `lang`, `kind` | The edit's name, the language of the sentence and the class of the edit. |
| `vocabulary` | The words that the user has already. |
| `before`, `pasted`, `after` | The field right after the paste. |
| `edited` | The whole field when the person finished. |
| `offers` | What the app should offer, in field order: `heard` as in `pasted`, and the base form as `term`. Empty when it must stay silent. |
| `why` | The reason, in one sentence. |

A missed offer is not always a fault: the rule stays silent when the words heard are ordinary ones, and when the
vocabulary already writes them right.

## Read the report

| Column | Meaning |
| --- | --- |
| WER | Word error rate, without case and punctuation, as in the app. |
| Terms right | Terms written exactly as expected, with case and inflection, in the right place. |
| Only spelling wrong | The right letters with the wrong case, spaces or punctuation, such as `Open code`. |
| Missed | Other letters, such as `Superbase`. The Terms table shows what was written. |
| Distractors right | Ordinary words that sound like a term and came out right. |
| False terms | A vocabulary term, in its own case, anywhere but in its place. |
| False edits | With `--before`: changes that do not write a term exactly in its place. |
| Words broken | With `--before`: words that were right before the corrector and wrong after it. |

A term's place is the text between the nearest right words on each side of it. The term is right there
only if it stands once, with no more other words before or after it than the expected text has there.
So `in open OpenVocally` is a miss, and the edit that made it from `in open vocally` is false.

Every false edit and every broken word is a false replacement. Two kinds are not counted, because the
text alone does not show which words were the misheard term:

- The term swallows a neighbor that the model already had wrong. The misheard term may span both words.
- The term replaces only one of several wrong words, and the ones left may be misheard neighbors. For
  `dyktuję w OpenVocally`, the edit from `dyktuję wołpen wokali` to `dyktuję wołpen OpenVocally`
  counts as right.

Zero in n clips shows only that the true rate is probably under 3/n, so the 84 clips with a distractor
show under 4%.

## The corpus

The shared corpus has 204 clips. All sentences are written for it, as things a developer dictates to an
agent, to a colleague or to a friend.

| Language | Clips | Terms | Term places | Clips with a distractor |
| --- | --- | --- | --- | --- |
| en | 83 | 45 | 51 | 40 |
| pl | 73 | 36 | 43 | 30 |
| mixed | 48 | 40 | 90 | 14 |

`corpus.json` has a `vocabulary` (term to kind) and `clips`:

| Field | Meaning |
| --- | --- |
| `id`, `language` | The clip's name and the language of its sentence: `en`, `pl` or `mixed`, which is Polish IT dictation with English terms, and ordinary Polish sentences with only a distractor for those terms. |
| `voice` | A macOS voice, or `recorded` for a person. |
| `text` | The exact text expected. |
| `spoken` | What the voice reads when `text` would be read wrong, such as `githabie` for `GitHubie`. |
| `terms` | Term to the form the text has, so inflected forms count: `{"Vercel": "Vercelu"}`. |
| `accept` | Other correct spellings of a term. |
| `distractors` | Term to the ordinary word in the text that sounds like it. |

After an edit, run `scripts/vocabulary/corpus.py`. It writes the audio of new and changed sentences and
records in `audio.json` what each file was made from. Then update the baseline.

Synthetic speech is clean and evenly paced, and there is one Polish voice. Compare models and
correctors with it, and check conclusions on recordings of people.

## Private recordings

Keep your own terms and voice in a folder outside the repository, with the same `corpus.json` but
`"synthetic": false`. Give each recorded clip `"voice": "recorded"`, put the audio in
`recordings/<clip id>.m4a` (any type ffmpeg reads) and run
`scripts/vocabulary/corpus.py --corpus <dir>`. Run it again after you replace a recording. Keep one
file per clip there. A new `text` alone does not change the audio. Pass the folder to `model-bench --corpus`, with
`--out` outside the repository too, and to `report.py --corpus`. The scripts refuse a private corpus inside a
git checkout, and recordings in a corpus marked synthetic, which the shared one is.

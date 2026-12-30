# Vocabulary

The Vocabulary page holds the words that dictation must write the user's way. **Fix** at misheard words in the detail of a transcript adds to them. A word takes effect in the next dictation. Both exist only in a Debug build (`FEATURE_VOCABULARY`).

## Sub-features

- `vocabulary-words` add, rename, find, delete and undo with the mouse and the keyboard. A word that exists opens instead of a second one.
- `vocabulary-spellings` an open word takes wrong spellings. Each form that is ordinary words, a wrong spelling or the word itself, has its own **Always change** switch. A form that has it on keeps the switch. A closed row names only the wrong spellings that a dictation really fixes.
- `vocabulary-fix` one to four selected words in a transcript's detail show **Fix**. A click opens a field with the words in it, Return adds the word, Escape closes it. Ordinary words also show a checkbox, on. A second Escape closes the transcript. A long selection shows nothing, and the text's menu has **Fix…** too.
- `vocabulary-file` words survive a relaunch. A file that can't be read is kept, and a failed save shows with a retry.
- `vocabulary-dictation` a word added through the store corrects the next dictation.

## How to get to it (user POV)

- Open the main window from the menu bar and choose **Vocabulary** in the sidebar.
- For **Fix**, choose **Transcripts**, select a transcript and select a word in its detail.

## Driving it with the scripts

Preconditions:

- Screen Recording for the screenshots. `vocabulary-dictation` also needs an installed speech model.

- **The page.** Run `scripts/vocabulary/page-shots.sh`. It walks the page four times: from an empty list, after a relaunch, with a damaged file, and with 500 words and a file that can't be written. Then it fixes words in Transcripts, which `--fix` does alone. It prints a `PASS` or `FAIL` line per check and exits 1 on a `FAIL`.
- **A real dictation.** Write a scenario for `-dictationHarness` with two runs of one WAV file, the second with `"addWord": {"term": "Vercel", "soundsLike": ["wersel"]}`. Launch it as `scripts/latency/dictation-harness.sh` does, with a scratch `-dataFolder`. The two texts in the results must differ in that word only.
- **A fixed word in a dictation.** Give `.build/vocabulary-page/fixed-vocabulary.json`, which the walk leaves, to `scripts/latency/dictation-harness.sh --vocabulary`, or put it as `vocabulary.json` in the scratch `-dataFolder` of a scenario with a WAV file in which the model hears "wersel".
- **Latency.** Run `scripts/latency/dictation-harness.sh --vocabulary FILE` and read LB-11.
- **Proof.** `.build/vocabulary-page/<state>-<light|dark>.png`.

## Gotchas

- The app makes the clicks and keys inside its own process, for its own window. The user's mouse and keyboard stay free.
- The harness makes the window draw as the active one, so a screenshot does not prove how the page looks in the background.
- For the same reason the walk can't prove who has the keyboard. To check that Command-C still copies while **Fix** shows, run the app in the VM (`vm-paste.md`) and click and type through its VNC server, where `alt` is Command.
- SwiftUI builds no accessibility tree without an accessibility client, so the walk does not check VoiceOver.

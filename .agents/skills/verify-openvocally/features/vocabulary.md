# Vocabulary

The Vocabulary page holds the words that dictation must write the user's way. A word takes effect in the next dictation. The page exists only in a Debug build (`FEATURE_VOCABULARY`).

## Sub-features

- `vocabulary-words` add, edit, find, delete and undo with the mouse and the keyboard.
- `vocabulary-teach` pick a wrong word in the last dictation and teach the right form, with the warning for an ordinary word.
- `vocabulary-marks` words that the vocabulary changed are marked, and a click shows what was heard.
- `vocabulary-switch` off leaves a dictation as it was heard.
- `vocabulary-file` words survive a relaunch. A file that can't be read is kept, and a failed save shows with a retry.
- `vocabulary-dictation` a word added through the store corrects the next dictation.

## How to get to it (user POV)

- Open the main window from the menu bar and choose **Vocabulary** in the sidebar.

## Driving it with the scripts

Preconditions:

- Screen Recording for the screenshots. `vocabulary-dictation` also needs an installed speech model.

- **The page.** Run `scripts/vocabulary/page-shots.sh`. It walks the page four times: from an empty list, after a relaunch, with a damaged file, and with 500 words, a long dictation and a file that can't be written. It prints a `PASS` or `FAIL` line per check and exits 1 on a `FAIL`.
- **A real dictation.** Write a scenario for `-dictationHarness` with two runs of one WAV file, the second with `"addWord": {"term": "Vercel", "soundsLike": ["wersel"]}`. Launch it as `scripts/latency/dictation-harness.sh` does, with a scratch `-dataFolder`. The two texts in the results must differ in that word only.
- **Latency.** Run `scripts/latency/dictation-harness.sh --vocabulary FILE` and read LB-11.
- **Proof.** `.build/vocabulary-page/<state>-<light|dark>.png`.

## Gotchas

- The app makes the clicks and keys inside its own process, for its own window. The user's mouse and keyboard stay free.
- The harness makes the window draw as the active one, so a screenshot does not prove how the page looks in the background.
- SwiftUI builds no accessibility tree without an accessibility client, so the walk does not check VoiceOver.

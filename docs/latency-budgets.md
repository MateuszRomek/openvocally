# Latency budgets

Local dictation must feel instant. These budgets set what "instant" means in milliseconds. They are absolute targets.

## Budgets

| ID | Measurement | Budget | Why this number |
| --- | --- | --- | --- |
| LB-01 | Push-to-talk press to visible recording feedback (overlay shows recording) | p95 under 100 ms | About 100 ms is where a response reads as instant. |
| LB-02 | Push-to-talk release to pasted text, for the 5 s `en-short` fixture | p95 under 250 ms | In-process Parakeet transcribes `en-short` in about 157 ms median, which leaves about 90 ms for stop, paste and focus. |
| LB-03 | Speech that starts at the press | The first word is in the transcript | A clipped first word is the failure users notice most. |
| LB-11 | Transcript ready to processed text, the `TextProcessor` call | p95 under 20 ms for `en-short` and `pl-short` | The vocabulary takes about 4 ms in a Debug build. The slowest `pl-short` paste leaves about 40 ms of the 250 ms tier limit, and the text step gets at most half of it. |
| CAP-01 | Capture key-down to the selection overlay drawn on every display | Under 100 ms | The same instant-response limit as LB-01. |
| CAP-02 | Screenshot-mode pick to the screenshot saved under its final name and its source named | Under 250 ms | The paste waits for a pick still being saved, up to 1 s, so a pick just before the release adds up to its CAP-02 to the paste. |
| CAP-03 | Video-mode pick to the first recorded frame | Under 250 ms | The pill's elapsed time starts at the first frame; motion in the gap is not recorded. |
| CAP-04 | Video stop request to the MP4 sealed under its final name | Under 500 ms | The paste waits for the sealed video from the text being ready, so it starts max(0, CAP-04 − (release to processed)) later than without a video. The wait is bounded at 5 s (`DictationMachine.videoWait`, 1 s for screenshots); a video sealed after it is deleted and the text pastes without it. |
| CAP-05 | Release to the text's Cmd+V for a dictation with screenshots (LB-02 with captures) | LB-02 plus 150 ms per screenshot into targets that read the PNG; LB-02 plus 450 ms per capture into targets that read only the file URL (Safari) and for every video | Each capture is its own paste and stays on the clipboard until the target reads it, then 100 ms with no further read, or 400 ms when the target read only the file URL, because Safari reads the file after it reads the URL. A target that never reads costs 1.5 s per capture, and one that keeps reading is cut off 1.5 s after its first read. On the M1 Pro into the paste receiver: 198 ms median and 217 ms max with 1 screenshot, 451 ms median and 480 ms max with 3 (10 runs each, Apple dictation model, host load 13 to 21). |

LB-11 is the `LB-02-process` signpost in category `latency`, and it is part of LB-02. `scripts/latency/dictation-harness.sh` prints its median and max per model beside LB-01 and LB-02. The baseline is under 0.01 ms, median and max, for `en-short` and for `pl-short`. It was measured on 2026-12-29 on an M1 Pro with macOS 27.2.1 and Parakeet v3, in a Debug build without `-O`, with 10 runs per fixture and a host load of 3 to 5. The signpost has two decimals, so the scripts print a value of 0.00 as `<0.01`.

With the vocabulary, measured on 2026-12-30 on the same Mac with Parakeet v3, a Debug build without `-O`, 10 runs per fixture and a host load of 7 to 12. "Before" has no `vocabulary.json`; "after" has the 76 terms of `scripts/vocabulary/corpus` (`dictation-harness.sh --vocabulary`). Median and max in ms:

| Fixture | LB-11 before | LB-11 after | LB-02 before | LB-02 after |
| --- | --- | --- | --- | --- |
| `en-short` | 0.06 / 0.07 | 4.01 / 6.15 | 146 / 190 | 153 / 207 |
| `pl-short` | 0.06 / 0.07 | 3.72 / 3.97 | 179 / 205 | 185 / 200 |

With `-O`, `correct-texts` takes this long for a text, median and max of 10 runs in ms at a host load of 5 to 7. The first run asks the spelling dictionaries about every word:

| Words | 76 terms | 500 terms |
| --- | --- | --- |
| 15 | 0.2 / 0.4 | 0.4 / 0.6 |
| 150 | 4.9 / 14.6 | 9.6 / 20.0 |
| 2,000 | 34 / 75 | 78 / 140 |

A word that the spelling dictionaries have not seen since launch adds up to 1 ms, and the wait for them ends after 60 ms. The whole step ends after 150 ms, and then the text is pasted as it was heard. A Debug build without `-O` takes 37 ms median for 150 words with 76 terms, but it reaches the limit, and leaves the text as it was, for 2,000 words with 76 terms and for 150 words with 500.

CAP-01 is the `CAP-01` signpost in category `latency`, emitted after the panels are presented. It starts at the key-down timestamp that the `Hotkeys` event tap receives. The Debug capture probe stamps the press at the probe instead, so it leaves out the event tap; take the real number from a real key press. `scripts/latency/dictation-harness.sh --mode toggle --screenshots 2` reports it the same way, from the simulated press: on the M1 Pro, 12 ms median and 43 ms max over 6 opens (3 runs into the paste receiver).

CAP-02 is the `CAP-02` signpost in category `latency`, emitted once `CaptureStore` returns the saved file and the source lookup that runs alongside it is done. It ends after the capture's source is named, so it covers the capture (the ScreenCaptureKit content query runs once when the overlay opens), the PNG encode, the flushed write and the source lookup. `scripts/latency/dictation-harness.sh --mode toggle --screenshots 2` measures it during real dictations.

CAP-03 and CAP-04 are the `CAP-03` and `CAP-04` signposts in category `latency`, emitted by the video recorder. CAP-03 ends when ScreenCaptureKit reports the recording started. CAP-04 starts when the app asks the recorder to stop, one main-actor hop after the release, and ends when `CaptureStore` returns the sealed file. A video stopped from the macOS menu bar has no stop request, so it emits no CAP-04. `scripts/latency/dictation-harness.sh --mode toggle --video 300` measures both.

CAP-05 is the LB-02 number of `scripts/latency/dictation-harness.sh --mode toggle --paste receiver --screenshots N`: with captures, LB-02 ends at the text's Cmd+V, after every screenshot's paste was read. The `paste` log category says when each paste was read and which types the target took.

LB-02 without screenshots, interleaved before and after the capture paste changes (2 blocks of 5 runs each, `--mode toggle --paste receiver`, host load 18 to 31): 78 ms median and 131 ms max before, 72 ms median and 89 ms max after. Block medians: before 82 and 78 ms, after 71 and 74 ms.

### Model tiers

Each local model gets a tier from its release-to-text p95 over the whole flow on the reference M1 Pro. The whole flow includes the text step between transcription and paste (`TextProcessor`). Measure a tier with every text feature turned on, such as the vocabulary, replacements, and cleanup. A model's tier then shows the speed the user gets, not the speed of the model alone. The tier does not change LB-02, which every default model must meet.

| Tier | Release-to-text p95 | Meaning |
| --- | --- | --- |
| 1 | under 250 ms | Instant. Meets LB-02. |
| 2 | under 500 ms | Usable, but noticeably slower. |
| 3 | 500 ms or more | Slow. |

`ModelID.speed` holds the tier of each model, and the Models screen shows it as Instant, Fast or Slow.

Release to paste on an M1 Pro with 32 GB and macOS 27.2.1, measured with `dictation-harness.sh` and synthetic speech. Median and max in ms, 10 runs for the short fixtures and 3 for the long ones:

| Model | Tier | `en-short` | `pl-short` | `en-long`, 70 s | `pl-long`, 57 s |
| --- | --- | --- | --- | --- | --- |
| Parakeet v3 | 1 | 150 / 177 (c) | 179 / 198 (c) | 546 / 625 (a) | 451 / 470 (a) |
| Parakeet Ultra | 1 | 148 / 172 (b) | 160 / 206 (b) | 659 / 720 (b) | 646 / 649 (b) |
| Whisper Turbo | 2 | 317 / 738 (a) | 372 / 374 (a) | not run | not run |
| Cohere Transcribe 2.0 Nano | 2 | 221 / 261 | 392 / 462 | 328 / 356 (a) | 284 / 287 (a) |
| Cohere Transcribe 2.0 | 3 | 956 / 1835 | 1156 / 1435 | 1439 / 1560 | 1000 / 1029 |
| Apple Dictation | 1 | 64 / 80 (d) | 48 / 71 (d) | not run | not run |
| Apple Speech | 1 | 141 / 197 (d) | no Polish | not run | not run |

`en-short` and `pl-short` set the tier, 10 runs each, and the slower of the two decides. With 10 runs, the p95 is the slowest run. In the table that is `pl-short`, except for the Apple models and for the first runs after a launch of Whisper Turbo and Cohere Transcribe 2.0. Whisper Turbo has only 5 runs of each. The long fixtures show what a long dictation costs and don't set the tier.

- Numbers without a letter are from the afternoon of 2026-12-29, with the app compiled with `-O`. The host load was 2 to 7 for `en-short`, 7 to 20 for `pl-short` and 9 to 37 for the long fixtures.
- (a) Earlier on 2026-12-29, also with `-O`, with a host load of 3 to 22 and 5 runs of each Whisper Turbo fixture. The code that keeps the Cohere models in memory changed after these runs.
- (b) On 2026-12-28 with FluidAudio 0.18.8, in a Debug build without `-O`, with a host load of 16 to 50.
- (c) In the evening of 2026-12-29, in a Debug build without `-O`, with a host load of 4 to 6.
- (d) In the evening of 2027-01-01, in a Debug build without `-O` and with no vocabulary, with a host load of 4 to 18. 20 runs per fixture, in two blocks of 10 interleaved with Parakeet v3, which took 134 / 169 for `en-short` and 167 / 193 for `pl-short`. The Apple models transcribe while the user speaks, so only the final pass is left after the release.

Runs over the limit of the tier that `ModelID.speed` gives the model: the first Whisper Turbo run of `en-short` after a launch took 738 ms, against 500 ms. One of 10 earlier Parakeet v3 runs of `pl-short` took 274 ms, against 250 ms, at a host load of 7 to 20. It did not come back in the 10 runs of (c). The slowest Cohere Transcribe 2.0 runs of `en-short`, 1305 and 1835 ms, were also the first ones after a launch.

`scripts/latency/model-bench` reports a tier from engine time only. `make dictation-harness MODEL=all HARNESS_RUNS=10` measures the whole flow for every installed model. Add the text drawn in the target app before assigning a model its tier. A text feature that adds time can move a model to a slower tier, so measure the tiers again when a text feature ships.

### Transcripts and Home

Measured with `make transcripts-latency` (`scripts/latency/transcripts-latency.sh --help`) on a seeded database. The budget applies at 50,000 transcripts, the default size; `--rows all` also runs 1,000 and 10,000, and `--scenario` runs one part in seconds.

| ID | Measurement | Budget | Why this number |
| --- | --- | --- | --- |
| LB-04 | Opening Home or Transcripts, or switching between them, to its content shown | p95 under 100 ms, and the first Transcripts open after launch under 150 ms | The same instant-response limit as LB-01. The first open builds the list once, so it gets more time. |
| LB-05 | Load more: the next 30 transcripts shown after the list reaches its end | p95 under 50 ms | Rows must arrive before the user scrolls into the empty end. |
| LB-06 | A saved dictation shown as the top Transcripts row, and Home updated after a save | p95 under 50 ms, flat with the number of transcripts | The user sees the result next to the paste. |
| LB-07 | Sidebar collapse and expand, on Home and Transcripts | No frame over 60 ms, and no one-frame layout step over 90 pt | A step of the whole width in one frame is the jump users notice. The SwiftUI split view can't hold the stricter LB-08 budget. |
| LB-08 | Transcript detail open and close at 10 pages loaded | No frame over 33 ms, and no one-frame layout step over 80 pt | It is the same kind of split-view motion, and it meets the first LB-07 budget. |
| LB-09 | Scrolling the Transcripts list at 1 to 20 pages | No frame over 33 ms | Scrolling must stay smooth. |
| LB-10 | Memory footprint with 20 pages loaded | Under 150 MB | A long history must not grow memory without limit. |

LB-04 to LB-10 at 50000 rows, interleaved before and after the captures-in-Transcripts change (`scripts/latency/transcripts-latency.sh --rows 50000 --runs 5 --data-folder DIR`, 2 blocks of 5 launches per build, host load 5 to 24): every metric is within noise. Block medians (before, after), in ms: Transcripts open from Home 113 and 101 before, 110 and 107 after; first Transcripts open 137 and 130 before, 119 and 136 after; Home open 96 and 96 before, 90 and 96 after; Transcripts save to row at 20 pages 158 and 150 before, 148 and 147 after; load more to 20 pages 269 and 279 before, 284 and 280 after; memory at 20 pages 69.6 and 67.2 MB before, 66.7 and 68.9 MB after. Frame gaps keep the same shape on both builds: sidebar frames up to 53 to 86 ms, detail frames 40 to 114 ms, scroll frames 13 to 63 ms. The budgets LB-04 to LB-09 are missed on both builds by about the same amount, so the change neither causes nor fixes those misses.

LB-08 with the transcript in an `NSTextView`, on 2026-12-30 at 50000 rows, a host load of 6 to 38, 5 launches with the plain `Text` and 5 with the text view in turn (`--scenario width`, 25 opens each): the longest open frame took 37.2 ms with either. Frames over 33 ms were 1 of 1188 before and 4 of 1192 after, all in the first open after a launch. A profile of that open shows 92 ms of main thread work with the text view and 94 ms with the `Text`.

The app closes the microphone after every recording, so LB-01 is measured with the input device closed at the press.

Change a budget in a pull request that says why.

## Where the numbers come from

- Under 100 ms, people feel that their own action caused the result. Under 1 s, their train of thought holds. These are Nielsen's response-time limits, which go back to Miller (1968).
- LB-02 ends at the paste key post, so it stops before the target app draws the text. Add that last step before comparing LB-02 with a measurement taken on screen.

Sources: [Nielsen, the three response-time limits](https://www.nngroup.com/videos/3-response-time-limits-interaction-design/), [Nielsen, time scales of UX](https://www.uxtigers.com/post/time-scales-ux).

## How to measure

The app measures its own instants in process. No UI automation is needed.

- Press and release are the timestamps of the key events that the `Hotkeys` event tap receives (`CGEventGetTimestamp`).
- Visible recording feedback is the moment the overlay has laid out and drawn the recording phase into its window. The compositor's next frame, up to one display refresh, is not included.
- Pasted text is the moment the paste key-down event is posted.
- Emit each instant as an `os_signpost` so Instruments and a test can read them.
- Report the median and max of 10 runs on one machine, with the chip and macOS version. At 10 runs the p95 is the slowest run.
- Compare frame counts only on the same display. A frame that misses one refresh counts over 16.7 ms at 120 Hz but not at 144 Hz. Launch times on a loaded machine vary up to two times, so judge a change on interleaved launches.

A PR that touches the hot path reports these numbers before and after.


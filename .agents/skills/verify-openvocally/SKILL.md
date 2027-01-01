---
name: verify-openvocally
description: Drive the real OpenVocally macOS Debug app and capture proof without a human. Covers dictation (WAV fixture as the microphone, real model, overlay, LB-01 and LB-02), the overlay, Transcripts, onboarding, the Design Gallery and idle CPU. Use it to prove a change works on the running app, before saying a UI or dictation change is done, or when a PR asks for latency numbers or screenshots.
---

# Verify OpenVocally

OpenVocally is a SwiftUI menu bar and window app for macOS 26 on Apple Silicon. Every check here runs the Debug build at `.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app` (bundle ID `com.openvocally.app.debug`). The scripts post no clicks or keys and never take focus. The user may be working on the same Mac, so never drive the app with synthetic input.

There is one Debug app per checkout. All its builds share the bundle ID, preferences and Application Support folder, so two scripts cannot drive it at once. Every launch script holds `.build/debug-app.lock` through `scripts/with-debug-app.sh` and waits up to 900 s for the previous holder. Don't launch the app outside these scripts while another one runs.

Checkouts and worktrees build and test in parallel, but only one Dev app runs on the Mac at a time: every Debug build shares one bundle id. Each launch script refuses to start while another checkout's Dev app runs and names its checkout and pid; free it with `make dev-clean` in that checkout, or `make dev-prune` when its worktree was removed. `make dev-status` lists every running Dev app with its checkout and lock holder. With two or more displays attached, `make run` and every script here except `overlay-fullscreen.sh` pass `-devDisplay secondary` and open the app in the background, so its windows land on the secondary display and the main display keeps its focus. Set `DEV_DISPLAY=main`, `secondary` or a display id to choose; one display behaves as before. `overlay-fullscreen.sh` brings full-screen helper apps to the front in the main display's Spaces, so it takes over the main display; run it only after the user says go.

## Doctor

Run this first, and again whenever a script fails in a way you don't understand:

```
.agents/skills/verify-openvocally/doctor.sh
```

It is read-only. It prints whether the build exists and is current, the version, running Debug copies, the lock holder, the signing identity, the installed speech models and whether this terminal has Screen Recording. It exits 1 when the app is not built or another script holds the lock.

- `signing: -` means the app is ad-hoc signed. macOS may then ask for Microphone and Accessibility again after each build. The harnesses below need neither, so they still run.
- Build the Debug app only through `make build`, `scripts/build-debug.sh` or the launch scripts. They sign it with the local identity at build time. A plain `xcodebuild` leaves it ad hoc, and an ad hoc build under a running Debug app can make macOS revoke that app's right to post events. The app then removes its shortcut tap and Settings shows that Accessibility is needed.
- `models: none` blocks the dictation harness. Ask the user to install a model in the app; don't download one yourself.
- `screen recording: not granted` makes the screenshot scripts capture blank windows. Only the user can grant it.

## Launch

Each script builds the app, launches it in the background with the arguments its scenario needs, waits for it, and quits it at the end. You don't start the app separately.

| Goal | Command | Ready when |
| --- | --- | --- |
| Dictation end to end | `make dictation-harness` or `scripts/latency/dictation-harness.sh --runs 3` | `results.jsonl` ends with a `"summary":true` line |
| Screens of one feature | `make gallery-shots`, `make onboarding-shots`, `scripts/latency/transcripts-latency.sh --screenshots`, `scripts/vocabulary/page-shots.sh` | the script prints each PNG path |
| Idle health | `make smoke-idle` | the script prints the settle time and the CPU percentage |
| Pill on every display | `.agents/skills/verify-openvocally/pill-panel-shots.sh` | the script prints each contact sheet path |
| Overlay over full-screen apps | `.agents/skills/verify-openvocally/overlay-fullscreen.sh` | the script prints `PASS`, `FAIL` or `NOT REPRODUCED` |
| Diagnostics export | `make diagnostics-export` | the script prints `PASS`, the log scope line and the build time |
| Real paste into another app, in a VM | `make vm-check SCENARIO=terminal-paste` (after `make vm-golden`) | the script prints `PASS` or `FAIL` and the evidence path |
| The word offer keeps the focus where it was (takes focus for under 20 s) | `.agents/skills/verify-openvocally/offer-focus.sh`; `--try` shows the offers for a person to click | the script prints `PASS`, or `FAIL` with what failed |
| A manual look | `RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh <app arguments>` | `scripts/show-logs.sh app 2m` shows the launch |

`scripts/run-debug.sh` alone does not hold the lock after it returns. Wrap a manual session in `scripts/with-debug-app.sh <command>` when other agents may run checks.

## Drive

The app has no automation API. It is driven by launch arguments, read in the Debug build only:

- `-dictationHarness <scenario.json> -harnessOutput <path> -dataFolder <dir>` runs the dictation pipeline on WAV fixtures. `scripts/latency/dictation-harness.sh` writes the scenario. `-pasteReceiver <pid>` runs the real paste into that process instead of the recorder.
- `-devDisplay main|secondary|<display id>` opens every window on that display.
- `-designGallery YES -designGallerySection <section>` opens the Design Gallery on one section.
- `-onboarding YES -onboardingStep <step>` opens onboarding on one step. `-modelFolder <dir>` swaps in an empty model folder.
- `-overlayDemo YES` loops the pill through every state. Add `-overlayDemoScenario paste` to loop only a pasted dictation (starting, recording with the meter, transcribing, pasting, complete, hidden), `manualPaste` to loop only a manual paste whose countdown runs out on screen, `pasteThenManualPaste` to alternate the two, `recording` to keep recording with the meter, for a CPU measurement, or `captures` and `capturesUnderOverlay` to keep captures and a video on the pill for a pointer to try (`features/pill.md`). `offer` offers a corrected word; start it with `offer-focus.sh`.
- `-overlayProbe <file>` drives the overlay from a file a script rewrites, `<x> <y> <shown>`: the pointer in global screen points and 1 or 0. The overlay follows that pointer instead of the real cursor, so a script can aim at another display without moving the user's cursor. The log category is overlay-demo, and it logs `probe ready` once it reads the file.
- `-pillProbe <file>` shows one pill scene at a time from `<x> <y> <scene>` and logs `pill probe shown <scene> display <id> window <n>`. `-pillAppearance aqua|darkAqua|highContrastAqua|highContrastDarkAqua` forces the pill's appearance and `-pillReduceMotion YES` its Reduce Motion variant.
- `-diagnosticsExport <path>` writes the diagnostics file and quits. `-diagnosticsSecret <text>` first logs the text with default privacy, so the script can check the file leaves it out. `-diagnosticsSettings YES` shows Settings scrolled to the Support section without activating the app.
- `-vocabularyHarness <dir> -dataFolder <dir>` walks the Vocabulary page, or **Fix** in Transcripts with `-vocabularyFix YES`, with clicks and keys that the app makes for its own windows, and names each state for `scripts/vocabulary/page-shots.sh` to capture.
- `-transcriptsHarness YES -seedTranscripts <rows> -harnessOutput <path>` seeds and times Transcripts. `scripts/latency/transcripts-latency.sh` builds it optimized and passes the rest.

Each feature file under `features/` gives the exact commands. `features/README.md` is the index.

## Evidence

Every script writes its proof under `.build`, and the proof outlives cleanup:

| Script | Evidence |
| --- | --- |
| `dictation-harness.sh` | `.build/dictation-harness/<timestamp>/` (one folder per model with `--model`) with `scenario.json`, `results.jsonl` (text, word error rate, LB-01 and LB-02 per run) and `latency.txt` (their median, p95 and max, and the stages from the unified log) |
| `gallery-shots.sh` | `.build/design-gallery/<section>.png` |
| `onboarding/shots.sh` | `.build/onboarding-shots/<step>.png` |
| `transcripts-latency.sh` | `.build/transcripts-latency/` |
| `vocabulary/page-shots.sh` | `.build/vocabulary-page/<state>-<light\|dark>.png` and its `PASS` and `FAIL` lines |
| `diagnostics-export.sh` | `.build/diagnostics-export/diagnostics.txt` |
| `smoke-idle.sh` | its output only, so copy the last lines into your report |
| `pill-panel-shots.sh` | `.build/pill-panel-shots/<display>-<variant>.png` contact sheets and `<display>-<variant>/<scene>.png` |
| `scripts/vm/check.sh` | `.build/vm-check/<timestamp>-<scenario>/` with `verdict.txt`, `pasted.txt`, `results.jsonl`, `screen.png` (the guest screen) and `app.log` |
| `overlay-fullscreen.sh` | `.build/overlay-fullscreen/log.txt` (the overlay log for the last press) and `shot.png` |

Read the app's own log with `scripts/show-logs.sh <category> [duration]`. Categories are app, capture, dictation-harness, hotkeys, latency, models, overlay, overlay-demo, paste, pipeline, screens, sound, storage, transcription, transcripts and transcripts-harness. In zsh, a bare `log` is a builtin, so always use the script.

Proof standards:

- Exercise the real path. The dictation harness replaces only the three boundaries a script cannot reach: the microphone (a WAV fixture), the key press (a scripted press and release) and the paste (recorded, never posted). The pipeline, the model, the overlay and the history save are the real ones.
- Open every PNG you cite and say what it shows. A blank or wrong window passes a lazy check.
- Check side effects, not only the screen. For dictation, read `results.jsonl` for the text and `latency.txt` for LB-01 and LB-02.
- The harness writes history to a scratch `-dataFolder` under `TMPDIR`. The real database at `~/Library/Application Support/com.openvocally.app.debug/openvocally.sqlite` must not change. If your change touches storage, compare its modification time before and after.
- Never log or paste transcript text from the user's own data. Fixture text is fine.

## Cleanup

```
.agents/skills/verify-openvocally/cleanup.sh
```

It waits for the lock, quits only the Debug builds of this checkout and leaves every evidence folder in place. The scripts already quit what they launch, so you need it after an interrupted run or a manual session. Never stop the app by process name. `OpenVocally` also matches the installed Release app the user may be running.

## Helpers

- `.agents/skills/verify-openvocally/doctor.sh` checks the instance. Its `--help` lists what it reads.
- `.agents/skills/verify-openvocally/cleanup.sh` quits the Debug builds. `make dev-clean` runs it.
- `scripts/dev-instances.sh status|clean|prune` manages the Dev apps of every checkout (`make dev-status`, `make dev-clean`, `make dev-prune`).
- `.agents/skills/verify-openvocally/overlay-fullscreen.sh` checks the overlay over full-screen apps. It builds two helper apps from `fullscreen-window.swift` into `.build/overlay-fullscreen/helpers`.
- `scripts/with-debug-app.sh <command>` runs any command under the Debug app lock.
- `scripts/lib/window-id.swift` prints a process's window number, so `screencapture -l` captures that window even when others cover it. The screenshot scripts compile it to `.build/window-id`.
- `scripts/lib/signing-identity.sh` prints the signing identity the build scripts use.

Keep `features/` current with `/maintain-verification-skill` when a feature or script changes.

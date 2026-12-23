# Dictation pill

Dictation shows one small black pill on the display under the pointer. It flows out of the notch, out of the Dynamic Island or out of the top edge, and rests 8 points below it. The pill holds what happens now: the voice, "Connecting", a running video, the checkmark, or one line for a manual paste or a failure. A drop beside it counts the captures, and opens into their list. The scripts and launch arguments still say `notch`.

## Sub-features

- `notch-scenes` each scene has its own look: hidden, connecting, starting, recording, stopping, transcribing, pasting, complete, a video's voice, silence, controls and trash question, one and six captures with the drop closed and open, manual paste and one line per failure reason.
- `notch-appearance` light, dark and both Increase Contrast appearances. The pill stays black; Increase Contrast makes its rim stronger.
- `notch-reduce-motion` the Reduce Motion variant crossfades instead of moving and freezes the voice.
- `notch-displays` the pill follows the pointer to any display. Hidden draws nothing on any of them.
- `notch-capture-pill` during a toggle dictation with captures, the captures and the Stop wing still show in a panel of their own, 4 points under the pill, which takes clicks only on its shape. Its panel sits one level above the capture overlay. While a video records it is the Stop wing: red square and timer, on hover "Stop recording", the Capture key and a trash that asks before it discards. Still look: `scripts/design/gallery-shots.sh capture-pill capture-stop-wing`. The pill's own video and drop scenes show only from the probe.

## How to get to it (user POV)

- Dictate. The pill comes out on the press, on the display under the pointer.

## Driving it with the scripts

Preconditions:

- Screen Recording for the screenshots.

- **Every scene, still.** Run `scripts/design/gallery-shots.sh pill pill-video pill-captures pill-notices pill-reduce-motion`. See `design-gallery.md`.
- **The real panel on every display.** Run `.agents/skills/verify-openvocally/notch-shots.sh [variant ...]`. It opens the app once per variant (`default`, `light`, `dark`, `increase-contrast-light`, `increase-contrast-dark`, `reduce-motion`), walks every scene on every display and captures only the pill's panel. `SCENES="six-listed video-hovered"` limits the scenes. Open each contact sheet it prints, `.build/notch-shots/<display>-<variant>.png`; the per-scene PNGs sit in `.build/notch-shots/<display>-<variant>/`. A display with a hardware notch is named `display<id>-notch`.
- **Launch arguments.** `-notchProbe <file>` shows one scene at a time from a file holding `<x> <y> <scene>`, with the pointer in global points. Scene names are the ones in `notch-shots.sh --help`, with failures as `failed-<reason>`, such as `failed-noSpeech`. It logs `notch probe shown <scene> display <id> window <n>` in category overlay-demo once the scene settles. `-notchAppearance aqua|darkAqua|highContrastAqua|highContrastDarkAqua` forces the panels' appearance. `-notchReduceMotion YES` forces the Reduce Motion variant.
- **Live loop.** Run `scripts/with-debug-app.sh env RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh -overlayDemo YES`, then `scripts/show-logs.sh overlay-demo 2m` and `.agents/skills/verify-openvocally/cleanup.sh`. To record one transition, add `-overlayDemoScenario paste` (starting 150 ms, shorter than the 300 ms connecting deadline, recording with the meter 2.5 s, transcribing 700 ms, pasting 200 ms, complete 650 ms, hidden 1.5 s) or `-overlayDemoScenario manualPaste` (starting, recording with the meter, transcribing 500 ms, manual paste for its full 10 s countdown, hidden 1.5 s), or `-overlayDemoScenario pasteThenManualPaste` (one `paste` loop, then one `manualPaste` loop, repeated). `-overlayDemoScenario recording` keeps recording with the meter, to measure its CPU. Without it the loop walks every state.
- **Offscreen.** `swift test --package-path OpenVocallyKit --filter NotchHostTests` runs the real host and panels on displays far outside the desktop, so nothing shows on screen.

## Gotchas

- Hidden draws nothing, so the `hidden` row of a contact sheet has no capture.
- A built-in display has a notch only while the lid is open. With the lid closed, only the gallery shows the hardware case.
- `starting` turns into `connecting` after 300 ms, so the probe captures it early, and it can still be on its way out of the edge.
- The panel ignores the pointer, so the probe opens a list or a video's controls itself, and a real hover does nothing yet.
- Probe captures have no files, so their rows show a placeholder instead of a thumbnail.
- Stills prove each scene's look only. Judging motion needs a recording or the user's eye.

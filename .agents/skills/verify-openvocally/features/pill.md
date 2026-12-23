# Dictation pill

Dictation shows one small black pill on the display under the pointer. It flows out of the notch, out of the Dynamic Island or out of the top edge, and rests 8 points below it. The pill holds what happens now: the voice, "Connecting", a running video, the checkmark, or one line for a manual paste or a failure. A drop beside it counts the captures, and opens into their list.

## Sub-features

- `pill-panel-scenes` each scene has its own look: hidden, connecting, starting, recording, stopping, transcribing, pasting, complete, a video's voice, silence, controls and trash question, one and six captures with the drop closed and open, manual paste and one line per failure reason.
- `pill-panel-appearance` light, dark and both Increase Contrast appearances. The pill stays black; Increase Contrast makes its rim stronger.
- `pill-panel-reduce-motion` the Reduce Motion variant crossfades instead of moving and freezes the voice.
- `pill-panel-displays` the pill follows the pointer to any display. Hidden draws nothing on any of them.
- `pill-panel-captures` during a toggle dictation the first capture sends a drop out of the pill, further ones change only its number, and it flows back when the last one is removed. The pointer on the drop opens the list of captures, each with a trash that takes the file out of the paste. A running video shows a red dot and the voice, or the clock after 0.8 s of silence. The pointer on it shows Stop, the clock and a trash that asks Discard or Keep. After Stop the red leaves at once and the video joins as one more. Clicks, hovers and scrolls land only on the drawn shapes. A double click on Stop, Discard or a row's trash acts once and never reaches the app below. From the release to the paste the pill and the drop stand still and take no pointer.

## How to get to it (user POV)

- Dictate. The pill comes out on the press, on the display under the pointer.

## Driving it with the scripts

Preconditions:

- Screen Recording for the screenshots.

- **Every scene, still.** Run `scripts/design/gallery-shots.sh pill pill-video pill-captures pill-notices pill-reduce-motion`. See `design-gallery.md`.
- **The real panel on every display.** Run `.agents/skills/verify-openvocally/pill-panel-shots.sh [variant ...]`. It opens the app once per variant (`default`, `light`, `dark`, `increase-contrast-light`, `increase-contrast-dark`, `reduce-motion`), walks every scene on every display and captures only the pill's panel. `SCENES="six-listed video-hovered"` limits the scenes. Open each contact sheet it prints, `.build/pill-panel-shots/<display>-<variant>.png`; the per-scene PNGs sit in `.build/pill-panel-shots/<display>-<variant>/`. A display with a hardware notch is named `display<id>-notch`.
- **Launch arguments.** `-pillProbe <file>` shows one scene at a time from a file holding `<x> <y> <scene>`, with the pointer in global points. Scene names are the ones in `pill-panel-shots.sh --help`, with failures as `failed-<reason>`, such as `failed-noSpeech`. It logs `pill probe shown <scene> display <id> window <n>` in category overlay-demo once the scene settles. `-pillAppearance aqua|darkAqua|highContrastAqua|highContrastDarkAqua` forces the panels' appearance. `-pillReduceMotion YES` forces the Reduce Motion variant.
- **Live loop.** Run `scripts/with-debug-app.sh env RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh -overlayDemo YES`, then `scripts/show-logs.sh overlay-demo 2m` and `.agents/skills/verify-openvocally/cleanup.sh`. To record one transition, add `-overlayDemoScenario paste` (starting 150 ms, shorter than the 300 ms connecting deadline, recording with the meter 2.5 s, transcribing 700 ms, pasting 200 ms, complete 650 ms, hidden 1.5 s) or `-overlayDemoScenario manualPaste` (starting, recording with the meter, transcribing 500 ms, manual paste for its full 10 s countdown, hidden 1.5 s), or `-overlayDemoScenario pasteThenManualPaste` (one `paste` loop, then one `manualPaste` loop, repeated). `-overlayDemoScenario recording` keeps recording with the meter, to measure its CPU. Without it the loop walks every state.
- **Captures to try by hand.** `-overlayDemoScenario captures` keeps a dictation with three captures and a running video on the real pill. Stop, Discard and each row's trash act as in the app, and the next video or captures come 3 s after the last ones went. `capturesUnderOverlay` does it with the real capture overlay up. Category overlay-demo logs each request (`playground video stopped`, `playground removed row 2, 1 left`) and `playground shapes pill x,y,w,h drop x,y,w,h` in global top-left points, so a script knows where to aim. Nothing is recorded or pasted.
- **Offscreen.** `swift test --package-path OpenVocallyKit --filter PillWindowTests` runs the real host and panels on displays far outside the desktop, so nothing shows on screen. `PillPointerTests` moves a pointer of its own over them and clicks, `LiveCapturesTests` checks what the pill hears of a screenshot, a video, Stop, the cap, Esc and the switch.

## Gotchas

- Hidden draws nothing, so the `hidden` row of a contact sheet has no capture.
- A built-in display has a notch only while the lid is open. With the lid closed, only the gallery shows the hardware case.
- `starting` turns into `connecting` after 300 ms, so the probe captures it early, and it can still be on its way out of the edge.
- The probe opens a list or a video's controls itself and keeps its own pointer, so a real hover does nothing there. Use the `captures` demo for a real pointer.
- Probe captures have no files, so their rows show a placeholder instead of a thumbnail.
- Stills prove each scene's look only. Judging motion needs a recording or the user's eye.

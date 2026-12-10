# Overlay

While the user dictates, the dictation notch shows at the top edge of the display under the pointer. `notch.md` covers its scenes, appearances and live loop. This file covers what is about the panel rather than the scenes: showing over full-screen apps.

## Sub-features

- `overlay-full-screen` the notch shows over full-screen apps, also after another full-screen Space opened and closed while it was hidden.
- `capture-overlay` (Debug, `FEATURE_CAPTURE`) the Capture key (default ⌥S) during a toggle dictation with the Settings screen capture switch on opens the capture bar (bottom centre of the display under the pointer, or where it was dragged on that display) armed with the last mode and target, plus one dimming panel per display. While the bar is up the hotkey tap takes plain S/V (mode), A/W/D (Area, Window, Display), ↩ (take the highlight) and Esc (close the bar; the dictation goes on); ⌘ held shows keycap badges. Area: drag; Window: hover rings, click takes; Display: click takes. One pick per press: the bar closes. A Video pick records; the Capture key or the pill's Stop wing stops it. A stop or a failure hides everything. Push-to-talk never shows it. Still look: `scripts/design/gallery-shots.sh capture-bar`.
- `capture-screenshot` (Debug, `FEATURE_CAPTURE`) each Screenshot-mode pick is taken with ScreenCaptureKit at native pixels, without the cursor or the app's windows, and saved to `Captures/` with the dictation's transcript in pick order. The paste waits for picks still being saved, up to 1 s; a file saved after that is deleted. At the click the picked window, display or area flashes white for about 150 ms (a still 100 ms highlight under Reduce Motion, never in a capture), then the ring follows the pointer again and the pill count goes up. Esc before the paste deletes the files.
- `capture-video` (Debug, `FEATURE_CAPTURE`) a Video-mode pick records the window, display or area with ScreenCaptureKit into an H.264 MP4 with no audio, cursor shown, every window of this app left out (overlay, pill and notch, also ones shown later). The overlay hides at the pick and the pill shows a red dot with the elapsed time from the first frame. A dictation can record several videos, one at a time: after one ends the Capture key opens the bar again, still in the mode and target the user last chose. Each recording stops when the dictation leaves recording or at 5 minutes, whichever comes first; the dictation goes on after the cap, and the pill then stops counting and shows the screenshot count, or hides with none. A failure ends it the same way. Output is native pixels scaled to fit 3840 by 2160 at 60 fps. The paste waits up to 5 s for the sealed file (screenshots 1 s); a later file is deleted. Esc before the paste starts deletes it; Esc after keeps it.

## How to get to it (user POV)

- Dictate. The notch appears on the press.

## Driving it with the scripts

Preconditions:

- Screen Recording for the screenshots.

- **Every scene.** See `notch.md`.
- **During real dictation.** The dictation harness shows the real notch for each run, and LB-01 is measured when it first shows recording.
- **Full screen.** Run `.agents/skills/verify-openvocally/overlay-fullscreen.sh`. It closes a full-screen app while the notch is hidden, then shows the notch on another full-screen app's Space. It prints `PASS` (exit 0) when the log's check reads `unoccluded true` and `on active Space true`, `FAIL` (exit 1) when it doesn't, and `NOT REPRODUCED` (exit 2) when the full-screen sequence or the app didn't get ready, so the run proved nothing. Open `.build/overlay-fullscreen/shot.png`; it shows the notch over an empty full-screen window. Run it after any change to how `NotchHost` shows or hides its panels.
- **Capture overlay.** Launch `RUN_DEBUG_BACKGROUND=1 scripts/run-debug.sh -captureProbe <file>` and append lines to the file: `key` presses the Capture key (opens or closes the bar), `bar s|v|a|w|d|return|esc|cmd|nocmd` sends a bar key as the tap would, `move x y`, `down x y` and `up x y` act as the pointer in global top-left points without moving the real cursor, `hide` dismisses. `scripts/show-logs.sh capture-probe` logs each `key` with the bar's mode and target, its displays and panel window numbers, and each pick as `CaptureSelection(...)`. The `CAP-01` signpost in category `latency` (`log show --signpost`) is key to drawn, budget 100 ms (CAP-01 in `docs/latency-budgets.md`; the probe stamps the press itself, so confirm with a real key press); CAP-01 is stamped once the bar and overlay are ordered front. The bar, pill and overlay panels are visible to other recorders (QuickTime, ⌘⇧5, `screencapture -l <panel window>`); OpenVocally's own screenshots and videos leave every window of the app out through their `SCContentFilter`.
- **Screenshots during dictation.** Run `scripts/latency/dictation-harness.sh --runs 5 --mode toggle --screenshots 2`. Each run picks an area of the main display twice through the Capture key's path, in a scratch data folder. `captures.txt` in the evidence lists the files and the `captures` rows with their transcript id; expect two rows per run. The latency table adds `CAP-02` (budget 250 ms). With `CAPTURE_SHAREABLE=1` the evidence adds `flash-N.png`, the display with the overlay right after each pick, and `after-N.png` once the flash is over. Crop them to the overlay region before keeping them. The first ScreenCaptureKit call can show the system prompt to bypass the private window picker; leave it to the user.
- **Video during dictation.** Run `scripts/latency/dictation-harness.sh --runs 5 --mode toggle --video 300`. Each run opens the bar in Video and Display and clicks the main display and records until the run stops; `--video S` caps it at S seconds, so `--fixture en-long --video 10` proves the cap stops a 10 s video while the 70 s dictation completes. `captures.txt` lists one `video` row per run, the MP4s are copied into the evidence, and the latency table adds `CAP-03` and `CAP-04`. Check a file with `ffprobe` (one `h264` stream, no audio) and grab a frame with `ffmpeg -ss 5 -frames:v 1`; crop it to the notch region to show no notch, pill or dimming. Don't keep full-display frames.
- **Motion.** Run `scripts/design/gallery-shots.sh motion` for the list of named animations. Judging motion needs a recording or the user's eye; a still proves only that the entries exist.

## Gotchas

- A real ⌥S press, the bar keys and the hotkey gate need real key events; the probe calls the toolbar directly. The gate and the bar keys are covered by `CaptureKeyTests` and `CaptureBarKeyTests`.

- `run-debug.sh` returns once the app is open, and the lock goes with it. Keep a live loop inside `scripts/with-debug-app.sh` and quit the app with the cleanup script before the next check.
- The full-screen check takes over the main display for about 25 s. Warn the user before running it.
- The notch panels stay ordered in and hide at alpha 0. A panel ordered out while a full-screen Space closes loses every other full-screen Space until the app quits. On a full-screen Space, a check line with `unoccluded false` and `on active Space false` means a panel was ordered out somewhere.

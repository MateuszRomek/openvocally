# Paste in a VM

The text a dictation produces lands in the app the user is typing in. This file checks the real paste, a Cmd+V posted to another app, inside a throwaway macOS VM, so the check never touches this Mac's screen, keyboard, focus or clipboard.

## Sub-features

- `vm-terminal-paste` the dictated text arrives in a Terminal.app window.
- `vm-safari-paste` the dictated text arrives in a textarea of a web page in Safari.
- `vm-composer-paste` (Debug) screenshots and text arrive in a chat composer that takes images, like an AI agent's input.
- `vm-learn-edits` (Debug) a word fixed in a dictation is offered at its place and saved by Add, and nothing else is read or left behind.
- `vm-capture-paste` (Debug) with `SHOTS=N`, each screenshot arrives before the text: as an image file in the composer, as its escaped path in Terminal.

## How to get to it (user POV)

- Click into a Terminal window or a text field in Safari, hold the push-to-talk shortcut, speak and release. The text appears where the cursor was.

## Driving it with the scripts

Preconditions:

- Tart is installed and the base image is pulled: `tart pull ghcr.io/cirruslabs/macos-golden-gate-vanilla:27.2` (about 30 GB download, 35 GB on disk).
- `make build` ran in this checkout, signed with the "OpenVocally Local Signing" identity.
- `parakeet-tdt-0.6b-v3-coreml` is installed in the Dev app. The guest reads the host's model folder read-only.
- No other VM runs. The scripts hold one lock for every checkout and refuse while it is taken. Set `WAIT=<seconds>` to queue instead.

- **Golden image.** Run `make vm-golden` once, and again after the signing identity changes. Exit code 0 and `Golden image openvocally-base is ready`. It turns SIP off in the guest and writes the Debug app's TCC grants. Its screenshots are in `.build/vm-golden/`.
- **Terminal.** Run `make vm-check SCENARIO=terminal-paste`. Exit code 0, and `verdict.txt` starts with `PASS` and shows the same text on its `expected`, `transcribed` and `pasted` lines.
- **Safari.** Run `make vm-check SCENARIO=safari-paste`. Same result.
- **Composer.** Run `make vm-check SCENARIO=composer-paste`. The page is `.agents/skills/verify-openvocally/composer.html`: a contenteditable composer whose paste handler logs one JSON line per paste with every clipboard type, each file's name, type and size, and the text, and shows image thumbnails. `pasted.txt` holds those lines.
- **Screenshots.** Add `SHOTS=3` to any scenario. The run becomes a toggle dictation that saves 3 generated PNGs through the capture pipeline, because ScreenCaptureKit in the guest asks for a picker bypass no one can allow. `verdict.txt` starts with `PASS` when each screenshot arrived in order before the text: 4 lines in the composer's `pasted.txt`, the first 3 with one `image/png` file each; the 3 escaped paths, then the text, in Terminal's. `app.log` has one `Paste N read after X ms: <types>` line per paste.
- **Learn from edits.** Run `make vm-check SCENARIO=learn-edits`, about 5 minutes. Exit code 0, and every line of `verdict.txt` starts with `ok`. `--help` of `scripts/vm/scenarios/learn-edits.sh` lists the steps. `offer.png` shows the capsule under the word, `typed.png` the word typed in the capsule, `settings.png` that the offer is gone once OpenVocally is in front, `events.jsonl` every offer, `page.jsonl` what the page saw with the word's own `getBoundingClientRect`, and `counts.txt` the `AXObserver` objects and the threads that `heap` and `sample` found in the app. This is the only check that `FieldObservation` in `SystemApps.swift` removes its observers: a unit test would need the Accessibility permission, so run it after a change there.
- **Cleanup.** The check deletes its clone, on failure too. After an interrupted run, `make vm-clean` deletes the leftovers. `tart list` then shows no `openvocally-check-*` VM.

Evidence is in `.build/vm-check/<timestamp>-<scenario>/`: `verdict.txt`, `pasted.txt` (what the target app received), `results.jsonl`, `screen.png` (the guest screen after the paste) and `app.log`.

## Gotchas

- The app runs the dictation harness with `-pasteMode session`: the WAV fixture stands in for the microphone and a scripted press for the shortcut. The paste is the shipping `Paster()`: the Accessibility and focus checks, the clipboard write, a Cmd+V posted to the guest's session event tap and the clipboard restore 420 ms later, the `PasteKind.dictation` delay. The target app is brought frontmost in the guest first. The real hotkey and microphone are not exercised. On the host, `make dictation-harness` keeps `-pasteReceiver <pid>`, which posts to one process instead.
- Transcription runs in the guest on the paravirtual GPU without a Neural Engine. Never quote latency from a VM run.
- The guest's screenshot comes from the VM's own VNC server, not `screencapture`, so this Mac's Screen Recording is not needed.
- The grants name the signing certificate. An ad hoc build loses them; rebuild the golden image after `scripts/setup-signing.sh` makes a new identity.
- With screenshots, a plain Safari textarea inserts each screenshot's path with no separator. That is Safari's own insertion of a file URL into a plain text field, the expected behaviour of the category: the item carries no plain text, so there is nothing to put a separator in. A textarea cannot hold an image, so the composer is the check for images in a browser.
- Safari reads a screenshot's `public.file-url` and inserts the file afterwards. With a 100 ms settle it dropped a path it had read when the next Cmd+V came about 150 ms after the read. A read of the file URL alone now settles for `Paster.fileReadSettle` (400 ms) before the next paste.
- Paths for Claude Code: terminals and the editors that host terminals (VS Code, Cursor, Windsurf, Zed) get each capture as an escaped path. The default data folder has a space (`Application\ Support`), so the path starts a word with a backslash-escaped space inside it. Unit tests pin the escaping to the Finder-drag form; the owner checks by hand in real Claude Code that it attaches the image from that form.
- Measured first reads after Cmd+V in the guest: Safari 736 to 828 ms for the first paste of a run, then 20 to 340 ms; Terminal 187 ms, then about 10 ms. Safari reads only `public.file-url` of a screenshot item and pastes it as an image file.
- Text-only `safari-paste` fails through the session tap (3 of 3 runs): the textarea gets the sentinel the check put on the clipboard (`clipboard before the paste`), so Safari reads the clipboard after the app restored it. This is a finding about the app's restore delay, not a broken check. Terminal reads it in time. A dictation with screenshots does not race: each paste, the text included, waits for Safari's read before the clipboard moves on.
- `learn-edits` launches the app as a person does, with `-learnHarness` in place of the voice and the shortcut. In most steps a given text stands in for what the model heard. The step `whole` plays a WAV file through the model. No app in the guest is built on Chromium, so `scripts/vm/guest/sleeping-app.swift` stands in for one. The app ignores `-learnHarness` outside a VM, because it reads the field in front.
- The VNC server of the guest takes `{alt+…}` as Command. Move the caret with plain arrows.
- After a check is killed (SIGKILL, a closed terminal), its clone keeps running and `make vm-check` refuses. `make vm-clean` stops and deletes it.
- The guest has no repository, no git and no credentials. Scenarios use only apps macOS ships.

# Paste in a VM

The text a dictation produces lands in the app the user is typing in. This file checks the real paste, a Cmd+V posted to another app, inside a throwaway macOS VM, so the check never touches this Mac's screen, keyboard, focus or clipboard.

## Sub-features

- `vm-terminal-paste` the dictated text arrives in a Terminal.app window.
- `vm-safari-paste` the dictated text arrives in a textarea of a web page in Safari.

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
- **Cleanup.** The check deletes its clone, on failure too. After an interrupted run, `make vm-clean` deletes the leftovers. `tart list` then shows no `openvocally-check-*` VM.

Evidence is in `.build/vm-check/<timestamp>-<scenario>/`: `verdict.txt`, `pasted.txt` (what the target app received), `results.jsonl`, `screen.png` (the guest screen after the paste) and `app.log`.

## Gotchas

- The app runs the dictation harness with `-pasteReceiver <target pid>`: the WAV fixture stands in for the microphone and a scripted press for the shortcut. The paste itself is the app's real one. The real hotkey and microphone are not exercised.
- Transcription runs in the guest on the paravirtual GPU without a Neural Engine. Never quote latency from a VM run.
- The guest's screenshot comes from the VM's own VNC server, not `screencapture`, so this Mac's Screen Recording is not needed.
- The grants name the signing certificate. An ad hoc build loses them; rebuild the golden image after `scripts/setup-signing.sh` makes a new identity.
- `safari-paste` fails on a Safari that launched for the check: Safari reads the clipboard after the app has already restored it, so the textarea gets the sentinel the check put on the clipboard (`clipboard before the paste`). Terminal reads it in time. Treat that failure as a finding about the restore delay, not as a broken check.
- The guest has no repository, no git and no credentials. Scenarios use only apps macOS ships.

# Capture polish lab

Throwaway SwiftPM lab for two capture polish questions: option groups on the capture bar instead of thin dividers, and the notch capture pill that springs open into a removable list. Not part of the app.

```sh
swift run CapturePolishLab                  # bar A and B plus a live pill; hover the pill, click a trash
swift run CapturePolishLab --scene hover-7  # one scene
./snapshots.sh OUTDIR                       # window-only PNG of every scene
```

Flags: `--scene NAME` (bar-A, bar-B, bar-hints, pill-1, pill-3-video, pill-recording, hover-3, hover-trash, hover-2, hover-7) and `--snapshot PATH` (captures the window with `screencapture -l`, then quits).

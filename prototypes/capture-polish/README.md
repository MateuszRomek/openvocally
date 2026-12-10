# Capture polish lab

Throwaway SwiftPM lab for two capture polish questions: how the capture bar groups its options, and the notch capture pill that springs open into a removable list. Not part of the app.

Bar variants:

- A: solid #161618 bar, filled option groups, hover fill per item (round 1; neighbouring fills touch).
- C: Liquid Glass bar (Surface `.control` logic, regular material before macOS 26, solid under Reduce Transparency), groups split by 16 pt, 2 pt between items, one white 15 % lozenge per group that slides with matchedGeometryEffect on click (Motion.hoverExpand) and jumps on S/V/A/W/D. Hover only brightens the label. 42 pt tall.
- D: as C, but the selected item is interactive glass with a glassEffectID inside a GlassEffectContainer.
- E35, E50: as C, on `.regular.tint(.black.opacity(0.35 or 0.5))` glass; solid #161618 under Reduce Transparency. On the light page the tint barely darkens the glass: E35 and E50 look almost like C.
- E50U: as E50, plus a 50 % black fill under the glass. The only one of the three that stays dark on the light page; SwiftUI's `Glass` offers `.regular`, `.clear` and `.identity`, no stronger blur.

```sh
swift run CapturePolishLab                     # A, C, D over dark, light and colour backdrops, plus a live pill
swift run CapturePolishLab --scene bar-C-light # one scene
./snapshots.sh OUTDIR                          # window-only PNG of every scene
```

Flags: `--scene NAME`, `--snapshot PATH` (captures the window with `screencapture -l`, then quits), `--inactive` (orders the window front without activating the app). Bar scenes: `bar-<A|C|D|E35|E50|E50U>[-dark|-light|-color][-hover|-hints]`; `-hover` forces hover on Video. Pill scenes: pill-1, pill-3-video, pill-recording, hover-3, hover-trash, hover-2, hover-7.

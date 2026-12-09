# Capture toolbar lab

Throwaway prototype for the capture toolbar (`.orchestrate/capture/design/capture-toolbar.md`). It does not depend on OpenVocallyKit and needs no Accessibility or Screen Recording permission. Delete it once the decision is recorded.

## Run

```sh
cd prototypes/capture-toolbar
swift run
```

If macOS asks for access to the Desktop folder, deny it. The lab does not need it.

## Use

1. Switch to another app, for example a text editor.
2. Press **⌃⌥⌘C** (a Carbon hotkey, no permission needed). The bar opens armed with the last mode and target.
3. Area: drag. Window: hover and click. Display: click. Or press ↩ to take the current highlight.
4. Keys while the bar is up: S screenshot, V video, A area, W window, D display, ↩ capture or record, Esc close.
5. Video: the edge and the action turn red. Record collapses the bar to a red-dot timer pill. Press ⌃⌥⌘C or click the pill to stop.

The control window's log shows the frontmost app before and after the bar opens. It must not change.

## Variants

- Position: bottom centre of the pointer's display, or under the notch (clears the dictation pill).
- After capture: close the bar, or keep it open.
- Window hover: white 2 pt edge with a 1 pt dark hairline, or a tinted fill.
- Bar style: icons with labels, or icons with key hints.

Mode and target persist across launches. No enter animation; the exit is a 120 ms opacity fade; the flash is 140 ms. Reduce Motion drops the fades. Increase Contrast raises the dim, edge and hairline.

## What is faked

No screenshot or recording is taken. A capture flashes the selection and shows "✓ Added". Window bounds come from `CGWindowListCopyWindowInfo` (bounds and owner names need no permission). If that list is empty, two fake windows stand in.

## Keys and focus

The bar is a non-activating `NSPanel` that becomes key only while it is up, so a local key monitor consumes S/V/A/W/D/↩/Esc and they never reach the target app. The target app stays frontmost (active), but loses key-window status to the panel until the bar closes. The app must then restore key focus to its own window when the panel orders out. A CGEvent tap would keep key status in the target app but needs Accessibility permission.

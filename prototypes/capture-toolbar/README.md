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
5. Video: the edge and the action turn red. Record closes the bar and shows the Stop control: a red square and red timer in a black wing that hangs from the notch (top centre without a notch). Click the wing or press ⌃⌥⌘C to stop. Hover the wing to see "Stop recording", the key, and a trash button that asks before discarding.

The control window's log shows the frontmost app before and after the bar opens. It must not change.

## Bar

Order: close, Screenshot and Video, Area, Window and Display, then the primary action. Solid #161618 card, radius 14, padding 5, inner border white 14 %, outer black hairline and shadow; about 585 pt wide with icon and word. Separators sit only between the groups. Every button shares one ghost style (32 pt, radius 8, 10 pt horizontal padding, 6 % white hover). The primary is plain text in that ghost style, like the ⌘⇧5 toolbar: Capture in white medium, Record in red #FF4766 medium. Shortcut hints appear while ⌘ is held: a 45 % white monospaced letter after each label, ↩ after the primary, none on ×. The spec is `.orchestrate/capture/design/toolbar-research.md`.

## Moving the bar

Drag the bar by its background (not its buttons) anywhere on any display. The bar stays inside the display's visible frame, so it never sits under the menu bar or notch or goes off-screen. The position is stored per display ID as an offset from that display's visible frame (`barPositions` in the lab's defaults) and is used on the next opening and launch. Double-click the background to reset to bottom centre. The drag runs in a tracking loop on the bar panel, so the panel stays non-activating and the overlay does not react while you drag.

## Highlight

The highlight follows the pointer: over a window, that window; over empty desktop, nothing; in Display mode, the display under the pointer. The window list is read again on each pointer move and ignores fully transparent windows. A click with no window under the pointer captures nothing and leaves the bar open. A mode or target change from a key or a bar button re-evaluates at the current pointer location at once.

## Variants

- Bar surface: solid #161618, or the old material (for comparison).
- Labels: icon and word, or icon only (modes and targets).
- Stop placement: notch wing, or a Cap-style bar at bottom centre.
- After capture: close the bar, or keep it open.
- Window hover: white 2 pt edge with a 1 pt dark hairline, or a tinted fill.
- Shortcut hints: only while ⌘ is held (default), always (same box-less glyphs), or tooltips only.
- Primary button: ⌘⇧5 plain text (default), native prominent (`.glassProminent` on macOS 26, else `.borderedProminent`, large, accent for Capture and red for Record), or the old custom capsule with a ↩ keycap. The native button draws grey, not tinted, because the lab app is never active (the panel is non-activating); `appearsActive`, `controlActiveState` and a forced `isKeyWindow` do not change that.

## Demo flags

For screenshots without driving input: `--demo-bar` (add `--demo-video`), `--demo-recording` (add `--demo-hover`, `--demo-stop-bar`), plus `--demo-material`, `--demo-icons`, `--demo-primary-native`, `--demo-primary-custom`, `--demo-hints-always`, `--demo-hints-tooltips` and `--demo-command-held` (shows the ⌘ hints). `--demo-bar --demo-offset X,Y` places the bar at that offset from the visible frame origin and prints the clamped `BAR frame`, to check clamping without dragging. Demo mode skips the overlay and the key monitor, does not persist mode or target, and prints `WINDOW <name> <id>` for `screencapture -l`. Pass the flags last.

Mode and target persist across launches. No enter animation; the exit is a 120 ms opacity fade; the flash is 140 ms. Reduce Motion drops the fades. Increase Contrast raises the dim, edge and hairline.

## What is faked

No screenshot or recording is taken. A capture flashes the selection and shows "✓ Added". Window bounds come from `CGWindowListCopyWindowInfo` (bounds and owner names need no permission). If that list is empty, two fake windows stand in.

## Keys and focus

The bar is a non-activating `NSPanel` that becomes key only while it is up, so a local key monitor consumes S/V/A/W/D/↩/Esc and they never reach the target app. The target app stays frontmost (active), but loses key-window status to the panel until the bar closes. The app must then restore key focus to its own window when the panel orders out. A CGEvent tap would keep key status in the target app but needs Accessibility permission.

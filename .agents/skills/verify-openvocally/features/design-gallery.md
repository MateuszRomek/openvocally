# Design Gallery

A Debug-only window that shows every design token and DesignSystem component in four columns: light, dark, and both Increase Contrast variants. It is the reference for checking a UI change against the design system.

## Sub-features

- `gallery-tokens` type, spacing, radius, color and surface sections.
- `gallery-overlay` every overlay state.
- `gallery-pill` the dictation pill in every state on a notch, a Dynamic Island and a display with neither, the four appearances in a grid per section: `pill` (hidden, recording, connecting, transcribing, pasted), `pill-video`, `pill-captures`, `pill-notices` (manual paste and every failure) and `pill-reduce-motion`.
- `gallery-components` buttons, status, tags, copy button, icon buttons and key caps.
- `gallery-panels` panel layouts.
- `gallery-motion` the named animations with Play buttons.
- `gallery-capture-pill` Debug only: the capture pill closed (a video poster included), hovered open into its list, with a trash hovered, and with seven captures scrolling. Shoot it with `scripts/design/gallery-shots.sh capture-pill`; it is not in the default section list.
- `gallery-language` the speech language control and picker: current language, search and the list in each state.

## How to get to it (user POV)

- Debug builds only. Launch with `-designGallery YES`, or choose **Design Gallery** in the **Window** menu while the main window is open. Release builds don't contain it.

## Driving it with the scripts

Preconditions:

- Screen Recording for the screenshots.

- **All sections.** Run `make gallery-shots`. It prints 17 PNG paths, one per section: type, spacing, radius, color, surface, notch, notch-reduce-motion, pill, pill-video, pill-captures, pill-notices, pill-reduce-motion, components, sidebar, panels, motion and language.
- **Some sections.** Run `scripts/design/gallery-shots.sh components panels`.
- **The pill without a window.** Run `PILL_SHOTS="$PWD/.build/pill-shots" swift test --package-path OpenVocallyKit --filter PillShots`. It takes about a minute, shows nothing on screen and writes `states-*.png` (every state in light, dark, both Increase Contrast appearances and Reduce Motion) and `motion-*.png` (the running view about every 30 ms through each change). Stills don't prove smoothness, and the shadow falls the wrong way in them.
- **Proof.** Open each `.build/design-gallery/<section>.png`. The window title reads `Design Gallery` and each column header names its appearance.

## Gotchas

- Reduce Transparency comes from System Settings, so no column can force it. The header line states the current system settings.
- A new DesignSystem component needs a gallery entry; if it is missing from the shot, the change is incomplete.
- Judge the long capture list from the `PILL_SHOTS` images, not from the gallery. AppKit shifts a scrolling list a few points inside the gallery's scaled view.

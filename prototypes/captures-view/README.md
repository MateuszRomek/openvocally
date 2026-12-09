# Captures view lab

Throwaway prototype for how a transcript shows its captures under the text. It reproduces the transcript detail pane (360 pt inspector, header, body text with 4 pt reading line spacing, facts line) with generated fake screenshots and one fake 0:42 recording. It does not depend on OpenVocallyKit. Delete it once the decision is recorded.

## Run

```sh
cd prototypes/captures-view
swift run
```

A Controls window picks the variant, the state, dark or light, Increase Contrast and Expanded. In the preview, Tab to a tile, press Space for the faked Quick Look and Esc to close it. Click opens the file; drag a tile to Finder to get the PNG (from `$TMPDIR/CapturesViewLab`).

## Variants

- **A · Current**: the shipping strip. Each video is a 16:10 player, then the screenshots at 72 pt in a row that clips at the pane edge.
- **B · Single row**: "Captures · N", then every capture in capture order at 72 pt high, aspect kept between 48 and 200 pt wide (cover crop from the top-left past that). The video is a tile with a play badge and duration. The row bleeds to the pane edges and fades the side with more content. Hover lifts 1 pt with a shadow and a light wash, 120 ms ease-out, with no layout change. The keyboard focus ring has no animation.
- **C · Grid**: an adaptive grid of 4:3 tiles (3 columns at 360 pt), cover crop from the top-left, with "Show N more" after 6.
- **D · Chips**: one row of chips (icon, name, size or duration). A click expands into B.

A missing file shows a quiet "File deleted" tile in B and C, and a struck-through chip in D.

## Screenshots

`./snapshots.sh <dir>` writes window-only screenshots (`screencapture -l`) of the preview for each case and quits. One case:

```sh
.build/debug/CapturesViewLab --variant B --state nine --snapshot /tmp/B-9.png
```

Options: `--variant A|B|C|D`, `--state one|three|nine|video|missing`, `--hover N`, `--focus N`, `--quicklook N`, `--snapshot PATH`, then the switches `--light`, `--contrast`, `--expanded`.

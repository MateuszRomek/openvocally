# Captures view lab

Throwaway prototype for how a transcript shows its captures under the text. It reproduces the transcript detail pane (360 pt inspector, header, body text with 4 pt reading line spacing, facts line) with generated fake screenshots and one fake 0:42 recording. It does not depend on OpenVocallyKit. Delete it once the decision is recorded.

## Run

```sh
cd prototypes/captures-view
swift run
```

It prints one line to stderr when it starts and one when it quits. A Controls window picks the variant, the state, dark or light and Increase Contrast. In the preview, Tab to a tile, press Space for the faked Quick Look and Esc to close it. Click opens the file; drag a tile to Finder to get the PNG (from `$TMPDIR/CapturesViewLab`). Right-click a tile for Open, Show in Finder, Copy and Paste again (Paste again prints to stdout in the lab); a deleted file shows only a disabled "File deleted" line.

## Design

**B · Single row** is the chosen design and the default. **A · Current** stays selectable as the baseline: each video as a 16:10 player, then the screenshots at 72 pt in a row that clips at the pane edge.

B shows "Captures · N", then every capture in capture order:

- Tiles are 96 pt high, aspect kept between 64 and 267 pt wide (cover crop from the top-left past that), so code and text in a screenshot stay recognisable.
- Tiles are 14 pt apart with 16 pt insets. The row bleeds to the pane edges and fades 40 pt on the side with more content. At 360 pt with 9 items the third tile is cut near its middle.
- A badge in the top-leading corner numbers each tile in paste order. A video has a "▶ 0:42" badge in the bottom-leading corner. Both badges are white on a 55 % black capsule, 6 pt from the edges.
- Hover lifts 1 pt with a shadow and a light wash, 120 ms ease-out, with no layout change. The keyboard focus ring has no animation.
- A missing file shows a quiet "File deleted" tile.

## Screenshots

`./snapshots.sh <dir>` writes window-only screenshots (`screencapture -l`) of the preview for each case and quits. One case:

```sh
.build/debug/CapturesViewLab --variant B --state nine --snapshot /tmp/B2-9.png
```

Options: `--variant A|B`, `--state one|three|nine|video|missing`, `--hover N`, `--focus N`, `--quicklook N`, `--snapshot PATH`, then the switches `--light` and `--contrast`.

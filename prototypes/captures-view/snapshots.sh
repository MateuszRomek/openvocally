#!/bin/sh
# Window-only screenshots of the preview window for each case.
set -e
out=${1:?usage: snapshots.sh OUTPUT_DIR}
mkdir -p "$out"
swift build
bin=$(swift build --show-bin-path)/CapturesViewLab
shot() { name=$1; shift; "$bin" --snapshot "$out/$name.png" "$@"; }
for s in three nine video missing; do shot "A-$s" --variant A --state $s; done
shot B2-1 --state one
shot B2-3 --state three
shot B2-9 --state nine
shot B2-video --state video
shot B2-missing --state missing
shot B2-hover --state three --hover 1
shot B2-focus --state three --focus 2
shot B2-quicklook --state three --quicklook 0
shot B2-light-3 --state three --light
shot B2-contrast-3 --state three --contrast

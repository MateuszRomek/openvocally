#!/bin/sh
# Window-only screenshots of the preview window for each case.
set -e
out=${1:?usage: snapshots.sh OUTPUT_DIR}
mkdir -p "$out"
swift build
bin=$(swift build --show-bin-path)/CapturesViewLab
shot() { name=$1; shift; "$bin" --snapshot "$out/$name.png" "$@"; }
for s in three nine video missing; do shot "A-$s" --variant A --state $s; done
shot B3-3 --state three
shot B3-9 --state nine
shot B3-light-3 --state three --light
shot B3-video --state video
shot B3-missing --state missing

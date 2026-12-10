#!/bin/bash
# Usage: ./snapshots.sh OUTDIR — builds the lab and writes one window-only PNG per state.
set -euo pipefail
out=${1:?OUTDIR}
cd "$(dirname "$0")"
swift build
bin=.build/debug/CapturePolishLab
while read -r scene name; do
  "$bin" --scene "$scene" --snapshot "$out/$name.png"
done <<'L'
bar-A bar-groups-A
bar-B bar-groups-B
bar-hints bar-groups-hints
pill-1 pill-1
pill-3-video pill-3-video
pill-recording pill-recording
hover-3 pill-hover-3
hover-trash pill-hover-trash
hover-2 pill-hover-2
hover-7 pill-hover-7
L

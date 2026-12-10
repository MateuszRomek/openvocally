#!/bin/bash
# Usage: ./snapshots.sh OUTDIR — builds the lab and writes one window-only PNG per state.
set -euo pipefail
out=${1:?OUTDIR}
cd "$(dirname "$0")"
swift build
bin=.build/debug/CapturePolishLab
while read -r scene name flag; do
  "$bin" --scene "$scene" --snapshot "$out/$name.png" $flag
done <<'L'
bar-A-hover bar-A-hover
bar-C-dark bar-C-dark
bar-C-light bar-C-light
bar-C-color bar-C-color
bar-C-hover bar-C-hover
bar-C-hints bar-C-hints
bar-C-dark bar-C-inactive --inactive
bar-D-dark bar-D-dark
bar-D-light bar-D-light
bar-D-color bar-D-color
bar-E35-light bar-E35-light
bar-E35-dark bar-E35-dark
bar-E35-color bar-E35-color
bar-E50-light bar-E50-light
bar-E50-dark bar-E50-dark
bar-E50-color bar-E50-color
bar-E50U-light bar-E50U-light
bar-E50U-dark bar-E50U-dark
bar-E50U-color bar-E50U-color
bar-E50U-light-hover bar-E-hover-light
bar-F-dark bar-F-dark
bar-F-light bar-F-light
bar-F-color bar-F-color
bar-F-light-ic bar-F-light-ic
bar-F-light-rt bar-F-light-rt
bar-F-light-hover bar-F-hover-light
bar-F-dark-hints bar-F-hints
lab lab-F
pill-1 pill-1
pill-3-video pill-3-video
pill-recording pill-recording
hover-3 pill-hover-3
hover-trash pill-hover-trash
hover-2 pill-hover-2
hover-7 pill-hover-7
L

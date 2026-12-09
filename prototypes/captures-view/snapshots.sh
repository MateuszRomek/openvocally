#!/bin/sh
# Window-only screenshots of the preview window for every variant and state.
set -e
out=${1:?usage: snapshots.sh OUTPUT_DIR}
mkdir -p "$out"
swift build
bin=$(swift build --show-bin-path)/CapturesViewLab
shot() { name=$1; shift; "$bin" --snapshot "$out/$name.png" "$@"; }
for v in A B C D; do
  shot "$v-3" --variant $v --state three
  shot "$v-9" --variant $v --state nine
  shot "$v-video" --variant $v --state video
  shot "$v-missing" --variant $v --state missing
done
shot B-1 --variant B --state one
shot B-light-3 --variant B --state three --light
shot B-light-9 --variant B --state nine --light
shot C-light-3 --variant C --state three --light
shot C-light-9 --variant C --state nine --light
shot C-9-expanded --variant C --state nine --expanded
shot D-9-expanded --variant D --state nine --expanded
shot B-hover --variant B --state three --hover 1
shot B-focus --variant B --state three --focus 2
shot B-quicklook --variant B --state three --quicklook 0
shot B-contrast-3 --variant B --state three --contrast
shot B-light-contrast-3 --variant B --state three --light --contrast

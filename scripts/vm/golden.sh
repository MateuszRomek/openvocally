#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" ]]; then
  cat <<'EOF'
Usage: scripts/vm/golden.sh

Builds the golden VM image openvocally-base that make vm-check clones, from the Cirrus
macOS 27.2 vanilla image (tart pull it first). Replaces an existing golden image only when
the new one is complete. Takes about 5 minutes, all with no window on this Mac:

  1. Clones the image and sets 4 cores, 6 GB of RAM and a 1280x800 display.
  2. Boots it into recovery and turns SIP off with clicks and keys sent to the guest's own
     VNC server, never to this Mac. Screenshots go to .build/vm-golden/.
  3. Boots it, and over SSH grants the Debug app Accessibility, Post Event, Listen Event and
     Screen Recording by writing the guest's TCC database, keyed to the designated
     requirement of this checkout's Debug build (make build). Builds signed with the same
     "OpenVocally Local Signing" identity keep the grants; an ad hoc build does not.
  4. Turns off automatic updates and window restore, and shuts the guest down.

The guest gets no repository, no git and no credentials. Its only account is the image's
local admin account.

  WAIT  seconds to wait for another VM run to finish (default 0: refuse at once)
EOF
  exit 0
fi

cd "$(dirname "$0")/../.."
source scripts/vm/lib.sh
app="$PWD/.build/DerivedData/Build/Products/Debug/OpenVocally Dev.app"
[[ -d "$app" ]] || vm_die "No Debug build at $app. Run make build first: the grants name its signature."
requirement="$(codesign -dr - "$app" 2>/dev/null | sed -n 's/^designated => //p')"
[[ "$requirement" == *"certificate leaf"* ]] ||
  vm_die "The Debug build is not signed with the local identity, so a grant would not survive a rebuild. Run scripts/setup-signing.sh, then make build."
tart list --format json | python3 -I -c '
import json, sys
sys.exit(0 if any(vm["Name"] == sys.argv[1] for vm in json.load(sys.stdin)) else 1)' "$VM_IMAGE" ||
  vm_die "The base image is not pulled. Run: tart pull $VM_IMAGE (about 30 GB)."

build="$VM_GOLDEN-build"
evidence="$PWD/.build/vm-golden"
mkdir -p "$evidence"
started=$SECONDS
cleanup() {
  local status=$?
  set +e
  vm_ssh_close
  vm_stop "$build"
  if ((status != 0)) && vm_exists "$build"; then
    tart delete "$build"
  fi
  vm_unlock
  exit "$status"
}
vm_lock "vm-golden ($PWD)"
trap cleanup EXIT
trap 'exit 130' INT TERM

vm_exists "$build" && tart delete "$build"
tart clone "$VM_IMAGE" "$build"
tart set "$build" --cpu 4 --memory 6144 --display 1280x800

echo "Turning SIP off in recovery."
vm_start "$build" "$evidence/recovery.log" --recovery
sleep 40
vm_screenshot "$evidence/1-picker.png"
# Points are on the 1280x800 recovery screen: the Options icon, its Continue button, the
# Utilities menu and its Terminal item.
vm_keys '{click:751,352}' '{wait:2}' '{click:751,481}' '{wait:60}'
vm_screenshot "$evidence/2-recovery.png"
vm_keys '{click:240,14}' '{wait:2}' '{click:243,96}' '{wait:8}' 'csrutil disable' '{return}' '{wait:5}' \
  'y' '{return}' '{wait:5}' "$VM_PASSWORD" '{return}' '{wait:10}'
vm_screenshot "$evidence/3-csrutil.png"
vm_keys 'halt' '{return}'
for _ in $(seq 1 60); do
  kill -0 "$VM_PID" 2>/dev/null || break
  sleep 2
done
vm_stop "$build"

echo "Granting the Debug app's permissions."
vm_start "$build" "$evidence/boot.log"
vm_ssh_setup "$build"
vm_ssh "csrutil status" | grep -q disabled ||
  vm_die "SIP is still on in the guest. See the screenshots in $evidence."
vm_ssh_in "sudo bash -s -- com.openvocally.app.debug '$requirement'" <scripts/vm/guest/tcc-grant.sh
vm_ssh "sudo softwareupdate --schedule off >/dev/null 2>&1 || true
  sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload -bool false
  defaults write -g NSQuitAlwaysKeepsWindows -bool false
  defaults write com.apple.Terminal NSQuitAlwaysKeepsWindows -bool false
  defaults write com.apple.Safari NSQuitAlwaysKeepsWindows -bool false"
vm_screenshot "$evidence/4-desktop.png"
vm_ssh "sudo shutdown -h now" || true
for _ in $(seq 1 60); do
  kill -0 "$VM_PID" 2>/dev/null || break
  sleep 2
done
vm_stop "$build"

vm_exists "$VM_GOLDEN" && tart delete "$VM_GOLDEN"
tart rename "$build" "$VM_GOLDEN"
echo "Golden image $VM_GOLDEN is ready after $((SECONDS - started)) s. Screenshots: $evidence"

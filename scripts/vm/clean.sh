#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" ]]; then
  cat <<'EOF'
Usage: scripts/vm/clean.sh [--golden]

Stops and deletes the VMs the scripts in scripts/vm/ left behind after an interrupted run:
openvocally-check-* clones and an unfinished openvocally-base-build. With --golden it also
deletes the golden image openvocally-base. The pulled base image stays in Tart's cache;
tart prune --entries=caches removes it. Takes the VM lock like the other scripts. A lock
whose check was killed is taken over, and a clone that check left running is stopped, so
clean works after a SIGKILL. Any other running VM still makes it refuse.

  WAIT  seconds to wait for a running VM check to finish (default 0: refuse at once)
EOF
  exit 0
fi

cd "$(dirname "$0")/../.."
source scripts/vm/lib.sh
vm_lock "vm-clean ($PWD)" "openvocally-check-*"
trap vm_unlock EXIT
names="$(tart list --format json | python3 -I -c '
import json, sys
golden, all_of_it = sys.argv[1], sys.argv[2] == "--golden"
for vm in json.load(sys.stdin):
    name = vm["Name"]
    ours = name.startswith("openvocally-check-") or name == golden + "-build"
    if vm.get("Source") == "local" and (ours or (all_of_it and name == golden)):
        print(name)' "$VM_GOLDEN" "${1:-}")"
if [[ -z "$names" ]]; then
  echo "No VM to delete."
  exit 0
fi
while IFS= read -r name; do
  tart stop --timeout 30 "$name" >/dev/null 2>&1 || true
  # A killed check leaves its tart run orphaned; end it if tart stop did not.
  pkill -f "tart run .* $name\$" 2>/dev/null || true # allowed: the clone name is unique to one killed check
  tart delete "$name"
  echo "Deleted $name."
done <<<"$names"

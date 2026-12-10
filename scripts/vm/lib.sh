#!/usr/bin/env bash
# Shared by the scripts in scripts/vm/. Source it; it defines functions and changes nothing.

if [[ "${1:-}" == "--help" ]]; then
  cat <<'EOF'
Usage: source scripts/vm/lib.sh

Helpers for the scripts in scripts/vm/: the one-VM lock, starting a VM with no window,
SSH into the guest and the guest's VNC screen.
EOF
  exit 0
fi

VM_IMAGE="ghcr.io/cirruslabs/macos-golden-gate-vanilla:27.2"
VM_GOLDEN="openvocally-base"
# The image's own default account. It is a local throwaway VM reachable only from this Mac,
# and the guest holds no other credentials.
VM_USER="admin"
VM_PASSWORD="admin"
VM_LOCK="$HOME/.tart/openvocally-vm.lock"
VM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

vm_die() {
  echo "$*" >&2
  exit 1
}

# One VM at a time on this Mac, across every checkout: a VM takes 6 GB of RAM and 4 cores.
# Waits up to WAIT seconds (default 0, refuse at once). A lock whose holder is gone is taken
# over. The caller must call vm_unlock on exit. With a second argument, running VMs whose
# names match that glob do not count, so vm-clean can stop the clones a killed check left.
vm_lock() {
  local holder deadline=$((SECONDS + ${WAIT:-0}))
  mkdir -p "$(dirname "$VM_LOCK")"
  until mkdir "$VM_LOCK" 2>/dev/null; do
    holder="$(cat "$VM_LOCK/pid" 2>/dev/null || true)"
    if [[ -n "$holder" ]] && ! kill -0 "$holder" 2>/dev/null; then
      rm -rf "$VM_LOCK"
      continue
    fi
    if ((SECONDS >= deadline)); then
      echo "Another VM run holds the lock (pid ${holder:-unknown}: $(cat "$VM_LOCK/what" 2>/dev/null || echo unknown))." >&2
      vm_die "Only one VM runs at a time. Wait for it, or set WAIT=<seconds> to queue behind it."
    fi
    sleep 5
  done
  echo $$ >"$VM_LOCK/pid"
  echo "$1" >"$VM_LOCK/what"
  VM_LOCK_HELD=1
  local running
  running="$(vm_running "${2:-}")"
  if [[ -n "$running" ]]; then
    vm_unlock
    vm_die "A Tart VM is already running outside this lock: $running. Stop it with tart stop <name>."
  fi
}

vm_unlock() {
  if [[ "${VM_LOCK_HELD:-}" == 1 && "$(cat "$VM_LOCK/pid" 2>/dev/null)" == "$$" ]]; then
    rm -rf "$VM_LOCK"
  fi
  VM_LOCK_HELD=""
}

# Names of the running VMs, except local ones matching the optional glob.
vm_running() {
  tart list --format json | python3 -I -c '
import fnmatch, json, sys
ignore = sys.argv[1]
print(" ".join(vm["Name"] for vm in json.load(sys.stdin)
  if (vm.get("Running") or vm.get("State") == "running")
  and not (ignore and vm.get("Source") == "local" and fnmatch.fnmatchcase(vm["Name"], ignore))))' "${1:-}"
}

vm_exists() {
  tart list --format json | python3 -I -c '
import json, sys
sys.exit(0 if any(vm["Name"] == sys.argv[1] and vm.get("Source") == "local" for vm in json.load(sys.stdin)) else 1)' "$1"
}

# Starts the VM in the background with no window on the host and the guest's VNC server on
# localhost, which takes keys and screenshots without touching the host's keyboard or screen.
# Sets VM_PID and VM_VNC. Extra arguments go to tart run (shares, --recovery).
vm_start() {
  local name="$1" log="$2"
  shift 2
  tart run --no-graphics --no-audio --no-clipboard --vnc-experimental "$@" "$name" >"$log" 2>&1 &
  VM_PID=$!
  VM_VNC=""
  for _ in $(seq 1 120); do
    VM_VNC="$(grep -o 'vnc://[^ ]*' "$log" | head -1 || true)"
    VM_VNC="${VM_VNC%...}"
    [[ -n "$VM_VNC" ]] && return 0
    kill -0 "$VM_PID" 2>/dev/null || vm_die "tart run exited: $(cat "$log")"
    sleep 1
  done
  vm_die "tart run printed no VNC address in 120 s: $(cat "$log")"
}

# Stops the VM started by vm_start and waits for tart run to exit.
vm_stop() {
  local name="$1"
  [[ -n "${VM_PID:-}" ]] || return 0
  tart stop --timeout 30 "$name" >/dev/null 2>&1 || true
  for _ in $(seq 1 60); do
    kill -0 "$VM_PID" 2>/dev/null || break
    sleep 1
  done
  kill "$VM_PID" 2>/dev/null || true
  wait "$VM_PID" 2>/dev/null || true
  VM_PID=""
}

vm_screenshot() {
  python3 -I "$VM_DIR/vnc.py" "$VM_VNC" screenshot "$1"
}

vm_keys() {
  python3 -I "$VM_DIR/vnc.py" "$VM_VNC" keys "$@"
}

# SSH with the image's password through SSH_ASKPASS, so no key or password file is written.
# One control connection per VM serves every later command.
vm_ssh_setup() {
  VM_IP="$(tart ip --wait 180 "$1")" || vm_die "The guest got no IP address in 180 s."
  VM_SSH_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vm-ssh.XXXXXX")"
  printf '#!/bin/sh\necho %s\n' "$VM_PASSWORD" >"$VM_SSH_DIR/askpass"
  chmod 700 "$VM_SSH_DIR/askpass"
  VM_SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
    -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive
    -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 -o ControlMaster=auto -o "ControlPath=$VM_SSH_DIR/control"
    -o ControlPersist=600)
  for _ in $(seq 1 60); do
    vm_ssh true 2>/dev/null && return 0
    sleep 3
  done
  vm_die "SSH to $VM_USER@$VM_IP did not answer in 180 s."
}

vm_ssh() {
  SSH_ASKPASS="$VM_SSH_DIR/askpass" SSH_ASKPASS_REQUIRE=force \
    ssh "${VM_SSH_OPTS[@]}" "$VM_USER@$VM_IP" "$@" </dev/null
}

# Like vm_ssh, with the caller's stdin passed to the guest command.
vm_ssh_in() {
  SSH_ASKPASS="$VM_SSH_DIR/askpass" SSH_ASKPASS_REQUIRE=force \
    ssh "${VM_SSH_OPTS[@]}" "$VM_USER@$VM_IP" "$@"
}

vm_ssh_close() {
  [[ -n "${VM_SSH_DIR:-}" ]] || return 0
  ssh -o "ControlPath=$VM_SSH_DIR/control" -O exit "$VM_USER@$VM_IP" >/dev/null 2>&1 || true
  rm -rf "$VM_SSH_DIR"
  VM_SSH_DIR=""
}

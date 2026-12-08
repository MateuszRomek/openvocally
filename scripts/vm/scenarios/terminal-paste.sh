#!/usr/bin/env bash
# Sourced by scripts/vm/check.sh: defines scenario_open and scenario_read for Terminal.app.

if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: source scripts/vm/scenarios/terminal-paste.sh (from scripts/vm/check.sh)

Opens a Terminal.app window in the guest whose shell copies every byte it receives to
/tmp/ov/pasted.txt, so the paste is read back from what the terminal delivered.
HELP
  exit 0
fi

scenario_app=Terminal
scenario_bundle=com.apple.Terminal

# Non-canonical mode hands each pasted byte to cat at once, so the text needs no Return.
scenario_open() {
  vm_ssh "printf '%s\n' '#!/bin/sh' 'clear' 'stty -icanon' 'exec cat >/tmp/ov/pasted.txt' >/tmp/ov/sink.command &&
    chmod +x /tmp/ov/sink.command && open -a Terminal /tmp/ov/sink.command &&
    for i in \$(seq 1 40); do pgrep -qx cat && break; sleep 0.5; done; sleep 1; pgrep -x Terminal | head -1"
}

scenario_read() {
  vm_ssh cat /tmp/ov/pasted.txt
}

#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: scripts/lib/dev-display.sh

Prints the display the Debug app's windows open on, the value for its -devDisplay argument:
DEV_DISPLAY when set (main, secondary or a display id), else secondary when two or more
displays are attached, else nothing. Launch scripts pass it so a script run keeps its windows
off the display you work on.
HELP
  exit 0
fi

if [[ -n "${DEV_DISPLAY:-}" ]]; then
  printf '%s\n' "$DEV_DISPLAY"
  exit 0
fi
count="$(python3 -I -c '
import ctypes
cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
n = ctypes.c_uint32(0)
cg.CGGetActiveDisplayList(0, None, ctypes.byref(n))
print(n.value)
')"
if ((count >= 2)); then echo secondary; fi

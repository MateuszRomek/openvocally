#!/bin/bash
set -euo pipefail

if [[ "${1:-}" == "--help" || $# -ne 2 ]]; then
  cat <<'HELP'
Usage: sudo bash tcc-grant.sh <bundle id> <designated requirement>

Runs inside the guest, as root, with SIP off. Grants the app Accessibility, Post Event,
Listen Event and Screen Recording in the system TCC database and Microphone in the admin
user's, keyed to the designated requirement (codesign -dr - on the host), then restarts
tccd. A later build signed with the same identity keeps the grants.
HELP
  [[ "${1:-}" == "--help" ]]
  exit $?
fi
bundle="$1"
requirement="$2"

[[ "$(csrutil status)" == *disabled* ]] || {
  echo "SIP is on in the guest; the TCC databases are read-only." >&2
  exit 1
}
blob="$(mktemp)"
trap 'rm -f "$blob"' EXIT
printf '%s' "$requirement" | csreq -r- -b "$blob"
csreq="$(xxd -p "$blob" | tr -d '\n')"

# auth_value 2 is allowed and auth_reason 4 is "set by System Settings", as a click would.
grant() {
  local db="$1" service="$2"
  sqlite3 "$db" "insert or replace into access (service, client, client_type, auth_value,
    auth_reason, auth_version, csreq, flags) values ('$service', '$bundle', 0, 2, 4, 1, X'$csreq', 0);"
  echo "granted $service in $db"
}
system="/Library/Application Support/com.apple.TCC/TCC.db"
user="/Users/admin/Library/Application Support/com.apple.TCC/TCC.db"
for service in kTCCServiceAccessibility kTCCServicePostEvent kTCCServiceListenEvent kTCCServiceScreenCapture; do
  grant "$system" "$service"
done
# tccd creates the user database on the first per-user prompt, which this image never had.
# The checks play a WAV fixture instead of the microphone, so they need no Microphone grant.
if [[ -f "$user" ]]; then
  grant "$user" kTCCServiceMicrophone
else
  echo "skipped kTCCServiceMicrophone: no user TCC database yet"
fi
killall tccd 2>/dev/null || true

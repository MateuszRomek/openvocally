#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: scripts/check-feature-flags.sh
Fails when a FEATURE_<NAME> compile-time flag can reach a Release binary or outlives its
feature. App code defines a flag only in the Debug SWIFT_ACTIVE_COMPILATION_CONDITIONS of
project.yml. Package code defines it only with
.define("FEATURE_<NAME>", .when(configuration: .debug)) in OpenVocallyKit/Package.swift.
A flag that no Swift file tests any more must be removed.
HELP
  exit 0
fi
cd "$(dirname "$0")/.."
status=0
used="$(grep -rhoE '#(if|elseif)[^/]*FEATURE_[A-Z0-9_]+' --include='*.swift' App OpenVocallyKit/Sources OpenVocallyKit/Tests 2>/dev/null \
  | grep -oE 'FEATURE_[A-Z0-9_]+' | sort -u || true)"
debug_line="$(awk '/^ *Debug:/{d=1} /^ *Release:/{d=0} d && /SWIFT_ACTIVE_COMPILATION_CONDITIONS/' project.yml)"
app_defined="$(printf '%s\n' "$debug_line" | grep -oE 'FEATURE_[A-Z0-9_]+' | sort -u || true)"
pkg_debug="$(grep -oE '\.define\("FEATURE_[A-Z0-9_]+", *\.when\(configuration: *\.debug\)\)' OpenVocallyKit/Package.swift \
  | grep -oE 'FEATURE_[A-Z0-9_]+' | sort -u || true)"
pkg_all="$(grep -oE '"FEATURE_[A-Z0-9_]+"' OpenVocallyKit/Package.swift | tr -d '"' | sort -u || true)"
yml_elsewhere="$(awk '/^ *Debug:/{d=1} /^ *Release:/{d=0} !(d && /SWIFT_ACTIVE_COMPILATION_CONDITIONS/)' project.yml \
  | grep -oE "(^|[^A-Z0-9_])FEATURE_[A-Z0-9_]+" | grep -oE "FEATURE_[A-Z0-9_]+" | sort -u || true)"
for flag in $pkg_all; do
  if ! printf '%s\n' "$pkg_debug" | grep -qx "$flag"; then
    echo "$flag: define it only with .define(\"$flag\", .when(configuration: .debug)) in OpenVocallyKit/Package.swift." >&2
    status=1
  fi
done
for flag in $yml_elsewhere; do
  echo "$flag: append it only to the Debug SWIFT_ACTIVE_COMPILATION_CONDITIONS in project.yml." >&2
  status=1
done
for flag in $used; do
  if ! printf '%s\n%s\n' "$app_defined" "$pkg_debug" | grep -qx "$flag"; then
    echo "$flag: tested in Swift but never defined for Debug. Define it as this script's --help says." >&2
    status=1
  fi
done
for flag in $(printf '%s\n%s\n' "$app_defined" "$pkg_all" | sort -u); do
  if ! printf '%s\n' "$used" | grep -qx "$flag"; then
    echo "$flag: no #if tests it. The feature shipped or was dropped, so remove the flag." >&2
    status=1
  fi
done
exit "$status"

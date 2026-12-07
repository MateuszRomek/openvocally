#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: scripts/check-repo-layout.sh
Fails when the generated Xcode project is committed (change project.yml and run make
generate instead), or when a CONTEXT.md or docs/adr/ is added. Architecture and decisions
live in docs/architecture.md, and a decision's reasoning goes in its pull request.
HELP
  exit 0
fi
cd "$(dirname "$0")/.."
status=0
if git ls-files --error-unmatch OpenVocally.xcodeproj >/dev/null 2>&1; then
  echo "OpenVocally.xcodeproj is committed. Remove it from git; change project.yml and run make generate." >&2
  status=1
fi
for path in $(git ls-files --cached --others --exclude-standard | grep -E '(^|/)CONTEXT\.md$|^docs/adr/' || true); do
  echo "$path: put architecture and decisions in docs/architecture.md, and a decision's reasoning in its pull request." >&2
  status=1
done
exit "$status"

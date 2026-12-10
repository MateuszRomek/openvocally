#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: scripts/check-design-coverage.sh
Fails when a public View in OpenVocallyKit/Sources/DesignSystem has no entry in the Design
Gallery (App/Sources/Debug/DesignGallery.swift and its DesignGallery+*.swift extensions)
or no row in the Components table of docs/design.md.
HELP
  exit 0
fi
cd "$(dirname "$0")/.."
gallery_files=(App/Sources/Debug/DesignGallery*.swift)
status=0
while IFS= read -r name; do
  if ! grep -qw "$name" "${gallery_files[@]}"; then
    echo "$name: render every variant of it in the gallery's components or panels section of App/Sources/Debug/DesignGallery.swift or a DesignGallery+<Area>.swift extension." >&2
    status=1
  fi
  if ! grep -q "^| \`$name\b" docs/design.md && ! grep -q "^| .*\`$name[(\` ]" docs/design.md; then
    echo "$name: add a row for it to the Components table in docs/design.md." >&2
    status=1
  fi
done < <(grep -rhoE '^public struct [A-Z][A-Za-z0-9]*(<[^>]*>)?: View' OpenVocallyKit/Sources/DesignSystem \
  | sed -E 's/^public struct ([A-Za-z0-9]+).*/\1/' | sort -u)
exit "$status"

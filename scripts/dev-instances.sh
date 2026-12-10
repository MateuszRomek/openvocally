#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'HELP'
Usage: scripts/dev-instances.sh status|clean|prune|guard <executable>

Manages the running OpenVocally Dev apps of every checkout of this repository, the main one
and its worktrees. Checkouts build and test in parallel, but only one Dev app runs at a time:
every Debug build shares the bundle id com.openvocally.app.debug, and the app prohibits a
second instance (LSMultipleInstancesProhibited).

  status  lists each running Dev app: its pid, the checkout it was built in, whether that
          checkout still exists, and who holds that checkout's Debug app lock.
  clean   quits this checkout's Dev app (.agents/skills/verify-openvocally/cleanup.sh).
  prune   quits the Dev apps whose checkout is a worktree (.claude/worktrees/* or
          .orchestrate/*/worktrees/*) that was deleted or is no longer registered with git.
          Never touches the main checkout's app, a live worktree's app or any other process.
  guard   exits 1 and names the holder when a Dev app other than <executable> runs. Every
          script that launches the Dev app calls it first, because macOS would otherwise
          start nothing and the script would drive the other checkout's build.
HELP
}

case "${1:-}" in
  --help | -h)
    usage
    exit 0
    ;;
  status | clean | prune) command="$1" ;;
  guard)
    command=guard
    own="${2:?guard needs the executable the caller launches}"
    ;;
  *)
    usage >&2
    exit 64
    ;;
esac

cd "$(dirname "$0")/.."
if [[ "$command" == clean ]]; then
  exec .agents/skills/verify-openvocally/cleanup.sh
fi

common="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)"
main_checkout="$(dirname "$common")"
registered="$(git worktree list --porcelain | sed -n 's/^worktree //p')"

# One line per Dev app: "<pid>\t<checkout>\t<executable>". The checkout is the path before the
# build folder.
instances() {
  ps -axo pid=,comm= | awk '{
    pid = $1; sub(/^[ \t]*[0-9]+[ \t]+/, "")
    if (match($0, /\/\.build\/DerivedData(-perf)?\/Build\/Products\/Debug\/OpenVocally Dev\.app\/Contents\/MacOS\/OpenVocally$/))
      print pid "\t" substr($0, 1, RSTART - 1) "\t" $0
  }'
}

is_registered() { grep -qxF -- "$1" <<<"$registered"; }

# A worktree checkout of this repository that is gone or that git no longer lists.
is_orphan() {
  local checkout="$1"
  case "$checkout" in
    "$main_checkout"/.claude/worktrees/* | "$main_checkout"/.orchestrate/*/worktrees/*) ;;
    *) return 1 ;;
  esac
  [[ ! -d "$checkout" ]] || ! is_registered "$checkout"
}

lock_holder() {
  local lock="$1/.build/debug-app.lock" holder
  [[ -d "$lock" ]] || {
    echo free
    return
  }
  holder="$(cat "$lock/pid" 2>/dev/null || true)"
  if [[ -n "$holder" ]] && kill -0 "$holder" 2>/dev/null; then
    echo "pid $holder ($(ps -o command= -p "$holder" | cut -c1-80))"
  else
    echo "stale"
  fi
}

quit() {
  local pid="$1" executable="$2"
  # The pid may have been reused since the listing; quit it only if it still runs that app.
  [[ "$(ps -o comm= -p "$pid" 2>/dev/null)" == "$executable" ]] || return 0
  kill "$pid"
  for _ in $(seq 1 20); do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.25
  done
  echo "pid $pid did not quit in 5 s; stopping it." >&2
  kill -9 "$pid" 2>/dev/null || true
}

list="$(instances)"
if [[ "$command" == guard ]]; then
  while IFS=$'\t' read -r pid checkout executable; do
    [[ -n "$pid" && "$executable" != "$own" ]] || continue
    echo "Another OpenVocally Dev app is running (pid $pid), built in $checkout:" >&2
    echo "  $executable" >&2
    if is_orphan "$checkout"; then
      echo "Its checkout was removed; free it with: make dev-prune" >&2
    else
      echo "Free it with: (cd '$checkout' && make dev-clean)" >&2
    fi
    exit 1
  done <<<"$list"
  exit 0
fi
if [[ "$command" == status ]]; then
  if [[ -z "$list" ]]; then
    echo "No OpenVocally Dev app is running."
    exit 0
  fi
  printf '%-7s %-8s %-9s %-40s %s\n' PID KIND CHECKOUT LOCK PATH
  while IFS=$'\t' read -r pid checkout executable; do
    if [[ "$checkout" == "$main_checkout" ]]; then kind=main
    elif is_registered "$checkout" || is_orphan "$checkout"; then kind=worktree
    else kind=other; fi
    if is_orphan "$checkout"; then state=removed
    elif [[ -d "$checkout" ]]; then state=exists
    else state=missing; fi
    printf '%-7s %-8s %-9s %-40s %s\n' "$pid" "$kind" "$state" "$(lock_holder "$checkout")" "$checkout"
  done <<<"$list"
  exit 0
fi

pruned=0
while IFS=$'\t' read -r pid checkout executable; do
  [[ -n "$pid" ]] && is_orphan "$checkout" || continue
  quit "$pid" "$executable"
  echo "quit pid $pid from removed checkout $checkout"
  pruned=$((pruned + 1))
done <<<"$list"
echo "Pruned $pruned Dev app(s)."

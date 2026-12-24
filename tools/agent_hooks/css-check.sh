#!/usr/bin/env bash
# Known troubles of CSS: things that will stutter, jump or flash, each with
# what to write instead. ui-check.sh calls this and prints it below its hints.
#
#   css-check.sh [REPO]       -> hints on stdout
#
# Exit: 0 nothing to say | 1 hints printed | 2 no style sheets, or no Sindri-UI
#
#   style sheets ─▶ `sindri css` (Sindri-UI, the sibling repo) ─▶ MAYBE CSS ...
#
# Example: a side pane slid away with `transform: translateX(-100%)` while its
# neighbour does not know. The hint names the grid with its two columns.
# The list of all troubles: Sindri-UI/docs/TROUBLES.md.
#
# Sindri-UI is found beside Otter (or in SINDRI_HOME) and compiled when its
# sources are newer than the last build. Without it this check says nothing.
# Left out, because ui-hints.sh has them: tiny-text, slow-transition.
set -uo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
home="${SINDRI_HOME:-$here/../../../Sindri-UI}"
cache="${OTTER_CACHE:-$HOME/.cache/otter-agent-hooks}"
bin="$cache/sindri"
main="$home/src/sindri_ui/clients/cli/main.nim"

root="${1:-$PWD}"
root=$(git -C "$root" rev-parse --show-toplevel 2>/dev/null) || exit 2
[ -f "$main" ] || exit 2
cd "$root" || exit 2
mapfile -t css < <(git ls-files '*.css' 2>/dev/null | grep -vE 'nimcache|(^|/)build/|/build\.|node_modules|(^|/)submodules/|_backup/|\.stale|\.trash|/ref[0-9]|\.min\.css$' | while read -r f; do [ -f "$f" ] && echo "$f"; done)
[ "${#css[@]}" -gt 0 ] || exit 2

if [ ! -x "$bin" ] || [ -n "$(find "$home/src" -name '*.nim' -newer "$bin" -print -quit)" ]; then
  mkdir -p "$cache"
  pending=$(mktemp "$cache/sindri.XXXXXX") || exit 2
  trap 'rm -f "$pending"' EXIT
  (cd "$home" && nim c -d:release --hints:off --warnings:off --nimcache:"$cache/nimcache_sindri" -o:"$pending" "$main") >"$cache/sindri.log" 2>&1 || {
    echo "css-check: Sindri-UI could not be built, see $cache/sindri.log" >&2
    exit 2
  }
  mv -f "$pending" "$bin" || exit 2
fi

out=$("$bin" css "${css[@]}" | awk '
  /^[a-z][a-z-]* — /   { on = ($1 != "tiny-text" && $1 != "slow-transition"); if (on) print "MAYBE CSS " $0; next }
  /^not understood /   { on = 0; print "MAYBE CSS " $0; next }
  /^why: /             { on = 0; next }
  on')
[ -n "$out" ] || exit 0
printf '%s\n' "$out"
exit 1

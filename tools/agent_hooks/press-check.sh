#!/usr/bin/env bash
# press-check.sh [REPO] - pressable owlkettle widgets that do not answer the pointer.
#
# UI.md 7: every button shows that it can be pressed - a hover look on itself,
# or the pointer turns into a hand. A button that does neither looks dead.
#
#   for every Button / ToggleButton / MenuButton / CheckButton / LinkButton in
#   the owlkettle sources that carries style classes of its own (StyleClass("x")):
#
#     some rule names ".x" together with ":hover"        -> it answers: fine
#     the file sets a pointer cursor and names "x"       -> it answers: fine
#     ".x" paints a background of its own, no ":hover"   -> NO ANSWER: that
#        background covers the page's general hover (Atlas-Settings' order
#        buttons, 2026-12-07: `button.atlas-sort-chip { background: ... }` came
#        after `.atlas-settings button:hover` and won)
#     no ":hover" rule in the repo at all                -> NO ANSWER
#   A see-through button (background none / transparent) inside a row that
#   lights up under the pointer answers through the row: not reported.
#
# Style rules are read from *.css files and from CSS written inside Nim strings.
# A widget without classes of its own is the theme's: it has the theme's hover.
#
# A place that is right for a reason says so on the widget's line or the line
# above it:  # otter: press <why>
#
# Exit: 0 nothing | 1 findings printed | 2 no owlkettle sources
set -uo pipefail

root="${1:-$PWD}"
root=$(git -C "$root" rev-parse --show-toplevel 2>/dev/null) || exit 2
cd "$root" || exit 2
skip='nimcache|/build/|node_modules|/submodules/|_backup/|\.stale'
nims=$(git ls-files 'src/*.nim' 'examples/*.nim' 2>/dev/null | grep -vE "$skip" | xargs -r grep -l 'owlkettle' 2>/dev/null)
[ -n "$nims" ] || exit 2
css=$(git ls-files '*.css' 2>/dev/null | grep -vE "$skip")

# Every style rule of the repo, one per line: "selector { body".
rules=$( { for f in $css; do cat "$f"; done; for f in $nims; do grep -hE '\{|\}|:hover|background' "$f"; done; } \
  | tr '\n' ' ' | sed 's/}/}\n/g' | sed 's/^[[:space:]]*//')

anyhover=0
grep -q ':hover' <<< "$rules" && anyhover=1   # a here-string: with pipefail, grep -q closing a pipe early would read as "no"

# The pressable widgets with their classes:  file:line<TAB>class class ...
#   a widget line opens a block; its `style = [...]` line (deeper, within 12
#   lines) gives the classes. `# otter: press` on the line or above skips it.
widgets=$(for f in $nims; do
  awk -v F="$f" '
    function indent(s) { match(s, /^[ ]*/); return RLENGTH }
    /otter: press/ { quiet = NR + 1 }
    /^[ ]*(Button|ToggleButton|MenuButton|CheckButton|LinkButton)( *\{[^}]*\})? *:[ ]*$/ {
      if (NR <= quiet) next
      open = NR; deep = indent($0); next }
    open && (NR - open) <= 12 {
      if (indent($0) <= deep && $0 !~ /^[ ]*$/) { open = 0; next }
      if ($0 ~ /style *= */) {
        s = $0; cls = ""
        while (match(s, /StyleClass\("[^"]+"\)/)) {
          c = substr(s, RSTART + 12, RLENGTH - 14); cls = cls " " c
          s = substr(s, RSTART + RLENGTH) }
        if (cls != "") printf "%s:%d\t%s\n", F, open, cls
        open = 0 } }' "$f"
done)
[ -n "$widgets" ] || exit 0

answers() {
  # $1 class, $2 file -> 0 when the class answers the pointer
  local c="$1" f="$2"
  grep -F ".$c" <<< "$rules" | grep -qE "\.$c([^a-zA-Z0-9_-][^{]*)?:hover|:hover[^{]*\.$c([^a-zA-Z0-9_-]|$)" && return 0
  grep -q 'set_cursor_from_name' "$f" && grep -q "\"$c\"" "$f" && return 0
  return 1
}
paints() {
  # $1 class -> 0 when a rule without a state paints a background on it. A
  # see-through one (none, transparent, alpha 0) hides nothing: not counted.
  grep -E "\.$1([^a-zA-Z0-9_-]|$)" <<< "$rules" | grep -vE ':(hover|active|checked|focus|disabled|selected|backdrop)' \
    | grep -oE '\{[^}]*' | grep -oE 'background(-color|-image)? *:[^;}]*' \
    | grep -vqE ': *(none|transparent|alpha\([^)]*, *0(\.0*)?\)|rgba\([^)]*, *0(\.0*)?\)) *$'
}

found=""
while IFS=$'\t' read -r place classes; do
  [ -n "$place" ] || continue
  file=${place%%:*}
  ok=0; covered=0
  for c in $classes; do
    case "$c" in flat|suggested-action|destructive-action|linked|circular|pill) continue ;; esac
    if answers "$c" "$file"; then ok=1; break; fi
    paints "$c" && covered=1
  done
  [ "$ok" -eq 1 ] && continue
  # A see-through button lets the hover of what it sits on show through (a list
  # row that lights up under the pointer): only reported when the repo has no
  # hover at all.
  if [ "$covered" -eq 1 ] || [ "$anyhover" -eq 0 ]; then
    found="${found}  ${place}  ${classes# }
"
  fi
done <<< "$widgets"

[ -n "$found" ] || exit 0
n=$(printf '%s' "$found" | grep -c .)
printf 'NO ANSWER — %d pressable widget(s) with no hover look of their own and no pointer cursor; their own background hides the general hover, or there is none. Give each class a :hover (and :focus-visible) rule, or set the pointer cursor (UI.md 7).\n' "$n"
printf '%s' "$found" | head -${PRESS_CHECK_MAX:-12}
exit 1

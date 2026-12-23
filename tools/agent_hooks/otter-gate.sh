#!/usr/bin/env bash
# Measure a repo with Otter once enough lines have changed, and say what to fix.
#
#   otter-gate.sh                    -> check the repo holding the working directory
#   otter-gate.sh /path/to/repo      -> check that repo
#   otter-gate.sh --force /path      -> measure now, whatever the line count
#   otter-gate.sh --threshold 400 .  -> use a different line budget
#   OTTER_REPORT_LOG=off ...         -> print findings without de-duplication
#
# Exit: 0 nothing to report | 1 report printed on stdout | 2 not applicable.
#
# The gate counts lines added or removed since an anchor — across any number of
# commits, plus uncommitted work. The anchor also stores the churn already
# present when it was set, so a repo that was dirty to begin with does not trip
# the threshold on its first edit.
#
# Env: OTTER_LINE_THRESHOLD (150), OTTER_SKIP_ROOTS, OTTER_CACHE, OTTER_HOME.
set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
THRESHOLD="${OTTER_LINE_THRESHOLD:-150}"
CACHE="${OTTER_CACHE:-$HOME/.cache/otter-agent-hooks}"
STATE="$CACHE/state"
# Folders holding many sibling projects -- measuring them together means
# nothing. A folder like that has no `.nimble` of its own, so the check
# below already skips it; list extra ones here, separated by spaces.
SKIP_ROOTS="${OTTER_SKIP_ROOTS:-}"

force=0
target=""
while [ $# -gt 0 ]; do
  case "$1" in
    --force) force=1; shift ;;
    --threshold)
      [ $# -ge 2 ] || { echo "otter: --threshold needs a line count" >&2; exit 2; }
      THRESHOLD="$2"; shift 2 ;;
    --threshold=*) THRESHOLD="${1#*=}"; shift ;;
    -h|--help) sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) target="$1"; shift ;;
  esac
done
case "$THRESHOLD" in
  ''|*[!0-9]*) echo "otter: threshold must be a nonnegative integer" >&2; exit 2 ;;
esac
[ -n "$target" ] || target="$PWD"
[ -d "$target" ] || target=$(dirname "$target")
[ -d "$target" ] || exit 2

root=$(git -C "$target" rev-parse --show-toplevel 2>/dev/null) || exit 2
for skip in $SKIP_ROOTS; do [ "$root" = "$skip" ] && exit 2; done
# Only meaningful on Nim repos: a `.nimble` file must sit in the repo's own root.
[ -n "$(find "$root" -maxdepth 1 -name '*.nimble' -print -quit 2>/dev/null)" ] || exit 2

mkdir -p "$STATE"
key=$(printf '%s' "$root" | sha1sum | cut -c1-16)
mark="$STATE/$key.sha"
head=$(git -C "$root" rev-parse HEAD 2>/dev/null) || exit 2

# Lines touched between a commit and the current working tree.
churn_since() {
  git -C "$root" diff --numstat "$1" -- 2>/dev/null \
    | awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ {a += $1 + $2} END {print a + 0}'
}
anchor_here() { printf '%s %s' "$head" "$(churn_since "$head")" > "$mark"; }

changed=0
if [ "$force" = 0 ]; then
  [ -f "$mark" ] || { anchor_here; exit 0; }
  read -r base baseline < "$mark"
  : "${baseline:=0}"
  git -C "$root" cat-file -e "$base^{commit}" 2>/dev/null || { anchor_here; exit 0; }
  changed=$(( $(churn_since "$base") - baseline ))
  [ "$changed" -ge "$THRESHOLD" ] 2>/dev/null || exit 0
fi

bin=$("$here/otter-build.sh") || exit 2
query=$("$here/nqa-build.sh") || { echo "otter: nqa is needed to read the report, see nqa-build.sh" >&2; exit 2; }
json="$CACHE/last-stats-$key.json"
timeout "${OTTER_TIMEOUT:-240}" "$bin" stats "$root" --json > "$json" || {
  echo "otter: statistics failed or timed out" >&2; exit 2;
}
"$query" -e . "$json" >/dev/null 2>&1 || {
  echo "otter: invalid statistics JSON, see $json" >&2; exit 2;
}

# Anchor forward so the next window starts here, whatever the findings are.
anchor_here

report=$(REPO="$root" CHANGED="$changed" THRESH="$THRESHOLD" FORCED="$force" "$query" -r '
  def top(n): .[0:n];
  def nz(x): if (x // 0) > 0 then true else false end;
  [
    (if env.FORCED == "1"
       then "Otter measured \(env.REPO)."
       else "Otter measured \(env.REPO) after \(env.CHANGED) changed lines (threshold \(env.THRESH))." end),
    "Fix what is listed here before moving on; each item maps to a rule in CONVENTIONS.md.",
    ""
  ]
  + (if nz(.secrets.total - .secrets.historyCount) then
      ["SECRETS — \(.secrets.total - .secrets.historyCount) candidate(s). Remove or move behind config:"]
      + ([.secrets.items[]? | select(.inHistory | not) | "  \(.path):\(.line)  \(.kind)  \(.preview)"] | top(8))
     else [] end)
  + (if nz(.layout.total) then
      ["LAYOUT — \(.layout.total) place(s) where the order of a file is not helping (\(.layout.cuts) file(s) with a seam in them, \(.layout.scattered) group(s) sitting apart).",
       "  Rule: a routine belongs beside the thing that uses it, and a file that is already two files should be two files."]
      + ([.layout.items[]?
          | if .kind == "cut"
            then "  \(.path):\(.line)  SEAM — \(.evidence)\n      -> \(.remedy)"
            else "  \(.path):\(.line)  APART — \(.routines|join(", "))\n      \(.evidence)\n      -> \(.remedy)" end] | top(5))
     else [] end)
  + (if nz(.families.total) then
      ["FAMILIES — \(.families.total) group(s) of routines that are one routine with a knob on it (\(.families.routinesInFamilies) routines, about \(.families.linesSaved) lines).",
       "  Rule: no complex logic; build modular, parallel, multipass logic. Siblings differing in one or two places want one routine and a parameter."]
      + ([.families.items[]?
          | "  \(.level)  \(.members|join(", "))\n      varies in \(.varyingDims) direction(s)\(if (.axisNames|length) > 0 then " (" + (.axisNames|join(", ")) + ")" else "" end), \(.agreement*100|floor)% alike, \(.evidence)\n      -> \(.remedy)"] | top(4))
     else [] end)
  + (if nz(.kinds.total) then
      ["KINDS — \(.kinds.total) group(s) of types that are one type with a kind (\(.kinds.typesSeen) types read, \(.kinds.kept) kept on purpose).",
       "  Rule: types that hold the same fields are one type (CONVENTIONS.md, \"One type with a kind\"). A deliberate split: # otter: kind keep <reason>."]
      + ([.kinds.items[]?
          | "  \(.score)  \(.shape)  \(.members|join(", "))\n      \(.paths[0]):\(.lines[0])  \(.evidence)\n      -> \(.remedy)"] | top(4))
     else [] end)
  + (if nz(.mirrors.total) then
      ["MIRRORS — \(.mirrors.total) pair(s) of files that are one walk written twice.",
       "  Rule: one way to do one thing (WORKFLOW.md 4). The shared steps become one generic walk; each side keeps only what differs (a link)."]
      + ([.mirrors.items[]?
          | "  \(.score)  \(.pathA)  <->  \(.pathB)\(if .swap != "" then "   swap " + .swap else "" end)\n      \(.paired|length) paired, coverage \(.coverage)%, agreement \(.agreement)%\n      -> \(.remedy)"] | top(3))
     else [] end)
  + (if nz(.answerShapes.total) then
      ["ANSWER SHAPES — \(.answerShapes.total) hand-made (ok, X, err) shape(s): \(.answerShapes.inline) inline, \(.answerShapes.declared) declared.",
       "  Rule: did it work and what came back is Answer[T] from Fylgia-Utils (WORKFLOW.md 4); with nothing to hand back, tuple[ok: bool, err: string]."]
      + ([.answerShapes.files[]? | "  \(.count)  \(.path)"] | top(5))
     else [] end)
  + (if nz(.stamps.total) then
      ["STAMPS — \(.stamps.total) group(s) of routines that differ only in a few words (about \(.stamps.saved) lines).",
       "  Rule: write it once (CONVENTIONS.md, \"Reuse and Compression\"): a parameter, a generic, or a template with names in backticks."]
      + ([.stamps.items[]?
          | "  \(.members[0].path):\(.members[0].line)  \(.members|map(.name)|join(", "))\n      -> \(.remedy)"] | top(4))
     else [] end)
  + (if nz(.emptyOk.total) then
      ["EMPTY MEANS OK — \(.emptyOk.total) routine(s) that do something and hand back \"\" for success.",
       "  Rule: did it work is Outcome, never an empty text (WORKFLOW.md 4): succeeded(), failed(\"why\"), orReturn."]
      + ([.emptyOk.sites[]? | "  \(.)"] | top(5))
     else [] end)
  + (if nz([.embedded.items[]? | select((.path // "") | test("\\.(html|htm|css)$") | not)] | length) then
      ["EMBEDDED CODE — \(.embedded.total) string(s) hold another language (\(.embedded.totalLines) line(s)).",
       "  Rule: another language belongs in its own file. While it is inline, a comment on those lines is written the way THAT language writes one."]
      + ([.embedded.items[]? | select((.path // "") | test("\\.(html|htm|css)$") | not)
          | "  \(.path):\(.line)  \(.lines) line(s) of \(.language), comments are \(if (.comment // "") == "" then "not known - check before adding one" else .comment end)"] | top(8))
     else [] end)
  + (if nz([.aborts[]?] | length) then
      ["ENDINGS — \(.aborts|length) routine(s) can stop the program because of something well below them.",
       "  Rule: a raise three levels down can be caught here; a quit or a doAssert three levels down cannot be caught anywhere."]
      + ([.aborts[]?
          | "  \(.path):\(.line)  \(.routine)  \(.how) via \(.via|join(" -> "))"] | top(6))
     else [] end)
  + (if nz([.state.proven[]?] | length) then
      ["STATE — \(.state.proven|length) entry(s) where one write lands on another and is lost.",
       "  Rule: perceive data, build truth state, act on parsed data. A value written twice with no read between never reached anybody."]
      + ([.state.proven[]?
          | "  \(.path):\(.firstLine)  \(.witness) calls \(.first) then \(.second) (:\(.secondLine)) and nothing reads \(.type).\(.field) in between\n      -> fold the two into one writer, read it in between, or mark the entry `## otter:latest`"] | top(6))
     else [] end)
  + (if nz([.state.unread[]?] | length) then
      ["STATE — \(.state.unread|length) entry(s) written and never read.",
       "  Rule: every write is a claim about the world. A claim nobody reads is dead weight."]
      + ([.state.unread[]? | "  \(.)"] | top(6))
     else [] end)
  + (if nz(.placeholders.total) then
      ["PLACEHOLDERS — \(.placeholders.total) routine(s) that do not do the job yet.",
       "  Rule: a placeholder MUST be named with a ph_ prefix, or be finished."]
      + ([.placeholders.items[]? | select((.name // "") | startswith("ph_") | not)
          | "  \(.path):\(.line)  \(.name)"] | top(10))
     else [] end)
  + (if nz(.nest.triples + .nest.deeper) then
      ["NESTING — \(.nest.triples) triple and \(.nest.deeper) deeper site(s).",
       "  Rule: no loop nesting, no if nesting. Pull the inner block into an inline proc or a template."]
      + ([.nest.sites[]? | select((.depth // 0) >= 3)
          | "  \(.path):\(.line)  \(.fn)  depth \(.depth) (\(.keyword))"] | top(10))
     else [] end)
  + (if nz(.unusedFuncs.leftoverCount + .unusedFuncs.publicCount) then
      ["DEAD CODE — \(.unusedFuncs.leftoverCount) leftover (\(.unusedFuncs.leftoverLines) lines), \(.unusedFuncs.publicCount) unused public.",
       "  Rule: no backwards-compatibility shims or dead API. Delete it."]
      + ([.unusedFuncs.items[]? | select(.kind != "prepared")
          | "  \(.path):\(.line)  \(.name)  \(.kind), \(.lines) lines"] | top(8))
     else [] end)
  + (if nz([.roles[]? | select(.name == "undeclared") | .count] | first) then
      ["ROLES — \([.roles[]? | select(.name == "undeclared") | .count] | first) routine(s) declare no role pragma.",
       "  Rule: functions need a role pragma. Otter counts missing roles as undeclared."]
      + ([.roleless[]? | "  \(.)"] | top(10))
     else [] end)
  + (if nz(.config.deadCount + .config.unsetCount) then
      ["CONFIG — \(.config.deadCount) dead and \(.config.unsetCount) never-set field(s) on configurator types."]
      + ([.config.fields[]? | select(.verdict == "does nothing" or .verdict == "untouched" or .verdict == "never set")
          | "  \(.path):\(.line)  \(.typeName).\(.name)  \(.verdict)"] | top(10))
     else [] end)
  + (if nz([.files[]? | select((.health == "poor" or .health == "critical") and .codeLines >= 150)] | length) then
      ["OVERSIZED FILES — 150 code lines or more, and the routines are long even without their comments. Cut the longest ones:"]
      + ([.files[]? | select((.health == "poor" or .health == "critical") and .codeLines >= 150)
          | "  \(.path)  \(.codeLines) code lines (+\(.commentLines) comment), \(.functions) routines, avg \(.avgCodeLines | floor) code lines, deepest \(.deepest)"] | top(6))
     else [] end)
  + (if nz(.secrets.historyCount) then
      ["HINT (not a fault) — \(.secrets.historyCount) candidate(s) only old commits still hold; the files are clean. No edit removes them: if one was a real key, make a new key."]
      + ([.secrets.items[]? | select(.inHistory) | "  \(.path):\(.line)  \(.kind)  \(.preview)  in \(.commit[0:7])"] | top(4))
     else [] end)
  + (if nz([.files[]? | select((.health == "ok" or .health == "alright") and (.healthWithComments == "poor" or .healthWithComments == "critical"))] | length) then
      ["HINT (not a fault) — big only because of the docs; the code itself reads fine:"]
      + ([.files[]? | select((.health == "ok" or .health == "alright") and (.healthWithComments == "poor" or .healthWithComments == "critical"))
          | "  \(.path)  \(.lines) lines, \(.commentLines) of them comments"] | top(6))
     else [] end)
  + ["",
     "Coverage: \(.tests.buckets[0] // 0) of \(.functions) routines untested; \(.tests.tests) tests, \(.tests.declaredKinds) with a declared testKind.",
     "Shape: \(.totalLines) lines, \(.functions) routines, avg \(.avgLines | floor)."]
  | join("\n")
' "$json" 2>/dev/null)
queryStatus=$?
[ "$queryStatus" -eq 0 ] || exit 2

# What a single file and the call graph cannot show: borders, pins, leftovers,
# copies, open ends (repo-check.sh), and the UI rules (ui-check.sh).
extra=$(OTTER_REPORT_LOG=off "$here/repo-check.sh" "$root" 2>/dev/null; OTTER_REPORT_LOG=off "$here/ui-check.sh" "$root" 2>/dev/null; OTTER_REPORT_LOG=off "$here/door-check.sh" "$root" 2>/dev/null | head -40)
[ -n "${extra//[[:space:]]/}" ] && report="$report

$extra"
printf '%s\n' "$report" | bash "$here/report-once.sh" --root "$root"
reportStatus=$?
[ "$reportStatus" -eq 2 ] && exit 2

exit 1

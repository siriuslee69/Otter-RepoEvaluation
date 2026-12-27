#!/usr/bin/env bash
# Regression checks for the whole-repo, UI and stop-hook checks.
# {.testKind: tkRegression, covers: "repo-check.sh|ui-check.sh|ready-check.sh|done-check.sh|claude-stop-hook.sh".}
#
# A small repository is built with ONE of each mistake in it. Every heading must
# appear for the broken repo, and none for the repaired one.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
hooks="$root/tools/agent_hooks"
fx=$(mktemp -d "${TMPDIR:-/tmp}/otter-repo-checks.XXXXXX")
trap 'rm -rf "$fx"' EXIT
export OTTER_REPORT_LOG=off

r="$fx/Demo-Repo"
mkdir -p "$r/src/demo" "$r/src/clients/gtk" "$r/agents" "$r/evaluation/tests"
cd "$r"
git init -q . && git config user.email t@example.org && git config user.name t
printf 'task test, "x":\n  exec "nim c -r evaluation/tests/test_one.nim"\n' > demo.nimble
printf 'discard\n' > evaluation/tests/test_one.nim
printf 'discard\n' > evaluation/tests/test_two.nim
printf '# Borders\njob: keep demo data\nnever imports: bifrost, nebel\n' > agents/BORDERS.md
printf '# Progress\n\n## today\n- Not done: the second half\n' > agents/PROGRESS.md
printf 'import bifrost/wire\nproc pad(s: string): string =\n  result = s\n' > src/demo/a.nim
printf 'proc pad(s: string): string =\n  result = s\n# TODO finish this\n' > src/demo/b.nim
printf 'proc pad(s: string): string =\n  result = s\nproc save*(p: string): string {.inline.} =\n  ## p: the path. "" when it worked, else why not.\n  result = ""\n' > src/demo/c.nim
for i in 1 2 3 4 5 6 7 8 9 10; do printf '  paint(row, "#11223%s")\n' "$((i % 10))"; done > src/clients/gtk/row.nim
printf '.a:hover { color: red; }\n.b:hover { color: red; }\n.c:hover { color: red; }\n' > src/clients/gtk/style.css
printf 'old\n' > notes.md.trash
printf 'proc trimmed(s: string): string =\n  var\n    t: string = s\n  while t.len > 0 and t[0] == " "[0]:\n    t = t[1 .. ^1]\n  result = t\n' > src/demo/d.nim
sed "s/trimmed/cut/" src/demo/d.nim > src/demo/e.nim
mkdir -p src/clients/webui
printf 'function closeMenus(e) {\n  e.stopPropagation();\n}\ndocument.addEventListener("pointerdown", closeMenus);\nfunction onPaste(e) {\n  e.preventDefault();\n}\n' > src/clients/webui/app.js
git add -A . && git commit -qm first

out=$(bash "$hooks/repo-check.sh" "$r" || true)
for h in "BORDERS — this repo imports" "LEFTOVERS" "COPIES" "ERROR STYLE" "ORPHAN TESTS" "UNFINISHED" "OPEN ENDS" "no examples" "no README.md" "TWINS"; do
  printf '%s' "$out" | grep -q "$h" || { echo "repo-check missed: $h"; printf '%s\n' "$out"; exit 1; }
done
ui=$(bash "$hooks/ui-check.sh" "$r" || true)
for h in "PLAN" "COLOURS" "HOVER" "MOTION" "app.js:2:"; do
  printf '%s' "$ui" | grep -q "$h" || { echo "ui-check missed: $h"; printf '%s\n' "$ui"; exit 1; }
done
# A paste handler that stops its own event is not a swallowed click.
if printf '%s' "$ui" | grep -q "app.js:6:"; then echo "ui-check blamed a paste handler"; exit 1; fi

# The stop hook refuses a hand-over with FIX lines, once, and says why.
payload=$(printf '{"cwd":"%s","stop_hook_active":false}' "$r")
rc=0; printf '%s' "$payload" | bash "$hooks/claude-stop-hook.sh" > /dev/null 2> "$fx/stop" || rc=$?
[ "$rc" -eq 2 ] && grep -q "not a finished hand-over" "$fx/stop"
rc=0; printf '{"cwd":"%s","stop_hook_active":true}' "$r" | bash "$hooks/claude-stop-hook.sh" > /dev/null 2>&1 || rc=$?
[ "$rc" -eq 0 ]
rc=0; printf '%s' "$payload" | OTTER_STOP_HOOK=off bash "$hooks/claude-stop-hook.sh" > /dev/null 2>&1 || rc=$?
[ "$rc" -eq 0 ]

# Repaired: every heading is gone.
rm notes.md.trash evaluation/tests/test_two.nim src/demo/b.nim src/demo/e.nim
mkdir -p docs
printf "# UI plan\n\ngoal: a user can save a row\nkeep: the list of a similar program\nwalk: open, save\nsettings: theme\npeople complain about slow saving\n\nsave    30   A\nopen    12   A\ntheme   0.01 C\n" > docs/ui-plan.md
mkdir -p examples
printf 'echo 1\n' > examples/demo.nim
printf '# Demo\n## Installation\nx\n## Issue playbook\nnone\n' > README.md
printf '# Progress\n\n## today\n- Open (needs your decision): should the second half exist at all?\n' > agents/PROGRESS.md
printf 'proc pad*(s: string): string =\n  result = s\n' > src/demo/a.nim
printf 'import ./a\nproc save*(p: string): tuple[ok: bool, err: string] =\n  ## p: the path.\n  result = (pad(p).len > 0, "")\n' > src/demo/c.nim
printf 'function closeMenus(e) {\n  hideAll();\n}\ndocument.addEventListener("pointerdown", closeMenus);\n' > src/clients/webui/app.js
# A repo over the size limit is told to plan a cut, until the charter holds one.
out=$(OTTER_SIZE_LIMIT=1 bash "$hooks/repo-check.sh" "$r" || true)
if ! printf "%s" "$out" | grep -q "^SIZE"; then echo "repo-check missed: SIZE"; exit 1; fi
printf 'planned cut: the rows -> Demo-Rows\n' >> agents/BORDERS.md
out=$(OTTER_SIZE_LIMIT=1 bash "$hooks/repo-check.sh" "$r" || true)
if printf "%s" "$out" | grep -q "^SIZE"; then echo "SIZE ignores a planned cut"; exit 1; fi
# A program nothing imports needs no examples folder.
printf 'may be imported by: nobody\n' >> agents/BORDERS.md
mv examples examples.off
out=$(bash "$hooks/repo-check.sh" "$r" || true)
if printf "%s" "$out" | grep -q "no examples"; then echo "an app was asked for examples"; exit 1; fi
mv examples.off examples
printf 'const rowTint* = "#112233"\n' > src/clients/gtk/row.nim
printf '.a:hover, .a:focus { color: var(--text); transition: color 0.15s; }\n' > src/clients/gtk/style.css
git add -A . && git commit -qm repaired
rc=0; out=$(bash "$hooks/repo-check.sh" "$r") || rc=$?
[ "$rc" -eq 0 ] || { echo "repo-check still reports:"; printf '%s\n' "$out"; exit 1; }
rc=0; ui=$(bash "$hooks/ui-check.sh" "$r") || rc=$?
[ "$rc" -eq 0 ] || { echo "ui-check still reports:"; printf '%s\n' "$ui"; exit 1; }
rc=0; bash "$hooks/done-check.sh" --quick "$r" > "$fx/done" || rc=$?
[ "$rc" -eq 0 ] || { cat "$fx/done"; exit 1; }

# A folder that is no repo with a .nimble is left alone.
rc=0; bash "$hooks/repo-check.sh" "$fx" > /dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ]
# Hints: guesses that are printed, and never stop a hand-over.
printf '.btn { color: #777777; background: #888888; font-size: 8px; transition: all 0.8s; }\n.menu:hover .tools { display: block; }\n' > src/clients/gtk/hints.css
git add -A . && git commit -qm hints
ui=$(bash "$hooks/ui-check.sh" "$r" || true)
for h in "MAYBE CONTRAST" "MAYBE SMALL TEXT" "MAYBE SLOW" "MAYBE HOVER ONLY"; do
  printf '%s' "$ui" | grep -q "$h" || { echo "ui-hints missed: $h"; printf '%s\n' "$ui"; exit 1; }
done
# A press that hides the big thing its own button sits in is named TELEPORT, and
# a press whose button is outside what it hides is not.
cells=$(printf '<i>x</i>%.0s' $(seq 12))
printf '<section id="a"><button id="go">Go</button>%s</section><section id="b" hidden><p>1</p><p>2</p></section><button id="out">Out</button><script src="tele.js"></script>\n' "$cells" > src/clients/webui/tele.html
printf "document.getElementById('go').addEventListener('click', () => {\n  document.getElementById('a').hidden = true;\n  document.getElementById('b').hidden = false;\n});\ndocument.getElementById('out').addEventListener('click', () => {\n  document.getElementById('a').hidden = true;\n  document.getElementById('b').hidden = false;\n});\n" > src/clients/webui/tele.js
git add -A . && git commit -qm teleport
ui=$(bash "$hooks/ui-check.sh" "$r" || true)
printf '%s' "$ui" | grep -q "MAYBE TELEPORT" || { echo "ui-hints missed: TELEPORT"; printf '%s\n' "$ui"; exit 1; }
printf '%s' "$ui" | grep -q "#go" || { echo "TELEPORT did not name the button"; printf '%s\n' "$ui"; exit 1; }
tele=$(printf '%s\n' "$ui" | awk '/^MAYBE TELEPORT/ { on = 1; next } /^MAYBE/ { on = 0 } on')
if printf '%s' "$tele" | grep -q "#out"; then echo "TELEPORT named a button that stays"; exit 1; fi
# The button that stays still loses the place when the change is a cut with no colour in common: a JUMP.
jumps=$(printf '%s\n' "$ui" | awk '/^MAYBE JUMP/ { on = 1; next } /^MAYBE/ { on = 0 } on')
printf '%s' "$jumps" | grep -q "#out" || { echo "ui-hints missed: JUMP for #out"; printf '%s\n' "$ui"; exit 1; }
printf '%s' "$jumps" | grep -q "score " || { echo "JUMP shows no score"; exit 1; }
# Two separate plus buttons are named SEED.
printf '<ul><li>a</li></ul><button class="add-item">+</button><button class="add-other" aria-label="Add other">+</button>\n' > src/clients/webui/seed.html
git add -A . && git commit -qm seed
ui=$(bash "$hooks/ui-check.sh" "$r" || true)
printf '%s' "$ui" | grep -q "MAYBE SEED" || { echo "ui-hints missed: SEED"; printf '%s\n' "$ui"; exit 1; }
# A side pane slid away by a transform: the grid to write instead is named. Needs Sindri-UI beside Otter.
if [ -f "$root/../Sindri-UI/src/sindri_ui/level2/plain.nim" ]; then
  printf '.side { width: 240px; transition: transform .2s; }\n.side.shut { transform: translateX(-100%%); }\n.side:focus { opacity: 1; }\n' > src/clients/webui/pane.css
  git add -A . && git commit -qm pane
  ui=$(bash "$hooks/ui-check.sh" "$r" || true)
  printf '%s' "$ui" | grep -q "MAYBE CSS split-slide" || { echo "css-check missed the pane"; printf '%s\n' "$ui"; exit 1; }
  printf '%s' "$ui" | grep -q "grid-template-columns: 240px minmax(0, 1fr)" || { echo "css-check names no grid"; exit 1; }
  [ "$(SINDRI_HOME=/nowhere bash "$hooks/css-check.sh" "$r"; echo $?)" = 2 ] || { echo "css-check without Sindri-UI must say nothing"; exit 1; }
else
  echo "skipped: css-check (no Sindri-UI beside this repo)"
fi
rc=0; bash "$hooks/done-check.sh" --quick "$r" > "$fx/done" || rc=$?
[ "$rc" -eq 0 ] || { echo "hints stopped a hand-over"; cat "$fx/done"; exit 1; }

# ready-check names the user's words, says how to clear them, and never stops a hand-over.
printf '# Progress\n\n## today\n\nAsked: "make the list shorter for me please"\n' > agents/PROGRESS.md
git add -A . && git commit -qm quote
rc=0; out=$(OTTER_PROMPTS="$fx/prompts" bash "$hooks/ready-check.sh" "$r") || rc=$?
[ "$rc" -eq 1 ] || { echo "ready-check found nothing"; exit 1; }
for h in "USER WORDS — 1 place" "prompts keep" "agents/PROGRESS.md:5" "LICENCE"; do
  printf '%s' "$out" | grep -q "$h" || { echo "ready-check missed: $h"; printf '%s\n' "$out"; exit 1; }
done
[ ! -e "$fx/prompts" ] || { echo "ready-check wrote into the store"; exit 1; }
rc=0; bash "$hooks/ready-check.sh" "$fx" > /dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ]

printf 'repo check regressions passed\n'

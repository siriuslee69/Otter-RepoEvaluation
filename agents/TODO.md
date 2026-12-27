# To do

What is still to do in this repo. Rules: Agent-Conventions/WORKFLOW.md, section 8.
An item that is done is removed here and named in PROGRESS.md.

- [ ] STATE says "written and never read" for fields that ARE read through an index or a nested path.
  why: a finding that is wrong costs the next agent a search and teaches them to ignore STATE. Seen 2026-12-21 in Niri-Nim: `WindowState.titlebar` (read as `V.compositor.state.windows[i].titlebar` in src/server/decorations.nim:38) and `Shortcut.repeat`, `cooldownMs`, `allowWhenLocked` (read as `C.config.bindings[i].cooldownMs` in src/server/binding_fire.nim:20).
  start: cd ../Niri-Nim && OTTER_REPORT_LOG=off ../Otter-RepoEvaluation/tools/agent_hooks/otter-gate.sh --force . | grep -A6 "^STATE"
  done when: that command prints no STATE entry for the four fields, and a test in evaluation/tests feeds a field read as `a.b[i].f` and expects "read".
  needs: nobody
  plan: where the reader collects field reads, count `x[i].f` and `x.y[i].f` as a read of `f` on the element type of the indexed seq, not only `x.f`.

- [ ] Otter does not pass its own done-check: 199 triple and 33 deeper nesting sites.
  why: the tool that tells agents "no nesting" shows nesting; agents copy what they see.
  start: tools/agent_hooks/otter-gate.sh --force . | grep -A12 NESTING
  done when: done-check.sh prints `otter ok`.
  needs: nobody
  plan: deepest first (depth 4 and more: config_touch.nim mapTouches, taint.nim summarize, nim_parser.nim detectUserInputSignals, blast.nim feedersOf, test_ui/app.nim runSupervisor). Pull each inner block into an inline proc. docs/self-review.md lists which sites are misreadings of the parser; fix the parser for those instead.

- [ ] SECRETS reports 7 candidates; six are fixtures in evaluation/tests, one is in src/protocols/machine_code/taint.nim:134 and was not looked at.
  why: a real key hides among false alarms.
  start: tools/agent_hooks/otter-gate.sh --force . | grep -A9 SECRETS
  done when: the section is gone.
  needs: nobody
  plan: look at taint.nim:134 first. For the fixtures: build the sample values at run time (join two halves) so no file holds a key-shaped text, or teach the scorer that evaluation/tests fixtures marked `# otter: sample` are not keys.

- [ ] Four test files are in no task: test_child_enabled, test_ui_crash_example, test_ui_examples, test_ui_failure_example.
  why: a test nobody runs proves nothing; three of them fail on purpose (they are samples for the test UI) and sit in the wrong folder.
  start: tools/agent_hooks/repo-check.sh . | grep -A5 "ORPHAN TESTS"
  done when: repo-check prints no ORPHAN TESTS.
  needs: nobody
  plan: move the three samples that fail on purpose to examples/test_ui/ (they are input for the UI, not tests); add test_child_enabled and test_ui_examples to the test task.

- [ ] The web UI has no docs/ui-plan.md.
  why: without a press budget, layout changes cannot verify which actions deserve top-level space.
  start: tools/agent_hooks/ui-check.sh .
  done when: ui-check prints no PLAN finding.
  needs: nobody
  plan: write the press budget for the graph UI in docs/ui-plan.md (UI.md, "Planning a UI"). (The 144 typed colours in app.css were replaced by Atlas-UIKit CSS variables on 2026-12-01.)

- [ ] src/ holds 23 000 lines and three jobs.
  why: see WORKFLOW.md 2, Def. 4.
  start: grep "planned cut" agents/BORDERS.md
  done when: the line holds no "Open" and the cut is made.
  needs: user
  plan: src/protocols/machine_code and the statistical tests on binary streams each become a repo; Otter keeps repository measurements and the agent hooks.

- [ ] Five routine bodies are written out twice, five also stand in a neighbour repo.
  start: tools/agent_hooks/dup-check.sh --workspace .
  done when: it prints nothing.
  needs: nobody
  plan: keep one of each; what a neighbour holds too goes to Fylgia-Utils.

- [ ] dup-check.sh, repo-check.sh and ui-check.sh are shell and awk; Otter's own FAMILIES section finds near-twins in Nim, with the real parser.
  why: two finders for one question drift. The shell one is fast and runs without a build; the Nim one knows what a parameter is.
  start: read tools/agent_hooks/dup-check.sh and the FAMILIES part of `otter stats . --json`
  done when: one finder, called by both the gate and repo-check.
  needs: nobody
  plan: move TWINS / SAME SHAPE / ELSEWHERE into Otter's code_stats beside FAMILIES (it already has routine bodies and names), print them from `otter stats`, and let dup-check.sh become a three-line caller. Keep the headings and the test in evaluation/tests/test_repo_checks.sh unchanged.

- [ ] ui-check cannot see whether rows share an edge or whether a sheet should be a page.
  why: UI.md "Shared edges" and "Popup or full page" are checked by reading only.
  start: read Agent-Conventions/UI.md, "Planning a UI"
  done when: ui-check reports rows of data that are centred (CSS: text-align/justify-content center inside a list row; GTK: halign center on a label in a row).
  needs: nobody
  plan: start with the CSS case; count only selectors that also appear inside a repeated row (li, .row, .entry, listbox row). Report a file only above five hits, as COLOURS does.

- [ ] Atlas-Taskbar holds a contrast test that knows which rule wins (src/protocols/level1/contrastcheck.nim, `nimble checkContrast`); ui-hints.sh CONTRAST is a rough copy in awk.
  why: every UI repo needs the real test, and two contrast checkers drift.
  start: read Atlas-Taskbar/docs/menus.md, "Readable text, checked by itself"
  done when: the check lives in one shared place (Otter or Maya-Themes), the taskbar imports it, and ui-hints calls it.
  needs: nobody
  plan: move contrast.nim / contrastcheck.nim into Maya-Themes (it owns the colours), keep the taskbar's test as its first caller, let `otter` expose it as a command.

- [ ] The README names the test-window catalog `evaluation/tests/test_otter_catalog.nim`, and repo-check lists exactly that name under ORPHAN TESTS in every repo that follows it.
  why: the catalog is not a test (it starts `nimble test` itself), so adding it to the test task would make the suite start itself; the finding stays a FIX line in every repo.
  start: ../Otter-RepoEvaluation/tools/agent_hooks/repo-check.sh ../Bifrost-ExchangeProtocols  (before 2026-11-12 it printed the line; Bifrost renamed the file) and read README.md lines 212 and 232
  done when: the README names a file that repo-check does not call a test, and the repos that still use the old name (grep -rl test_otter_catalog ../*/evaluation/tests) are renamed.
  needs: nobody
  plan: the test window walks the whole evaluation/tests folder for the `otterUiTest` marker (src/protocols/test_ui/catalog.nim, discoverOtterUiTests), so any file name there works. Write `evaluation/tests/otter_catalog.nim` in the README (not outside evaluation/tests: the window would find nothing). Bifrost did this on 2026-11-12: `discoverOtterUiTests` still finds all five entries of its catalog at the new name (checked by calling it; the window itself was not opened).

- [ ] `continuity` cannot see boxes a script builds (createElement, innerHTML), so Eris-Messenger's web UI shows 37 click handlers and no finding.
  why: a teleport in a script-built UI is not reported; "no finding" reads as "fine".
  start: tools/agent_hooks/otter-build.sh, then `$(...) continuity ../Eris-Messenger`
  done when: a test page whose view is built with innerHTML / createElement gives the same verdicts as the static example in examples/ui_continuity/web.
  needs: nobody
  plan: in continuity_page.nim also read template strings (`innerHTML = `<section id="x">...``) and `createElement` chains into elements, then resolve ids against them.

- [ ] `nimble runExamples` fails to link now and then: two examples are both called pipeline.nim (examples/blast/src and examples/visibility/src), so the parallel build can write one program and one nim cache for both. Seen once in a done-check run; the next run was clean.
  why: `done-check.sh` shows `examples FIX` for every task in this repo, so a real example failure hides behind it.
  start: nimble runExamples 2>&1 | grep -B2 -A3 'echoBinSafe'
  done when: ten runs of `nimble runExamples` in a row print no link error.
  needs: nobody
  plan: rename one of them (examples/visibility/src/pipeline.nim -> visibility_pipeline.nim) and its three "nim c -r src/pipeline.nim" lines in its own header; nothing else names it.

- [ ] test_test_ui "missing orchestrator pings abort an active test process tree" failed once inside done-check with `cannot open: /tmp/otter-ui-orchestrator-lease-*/jobs/...command.pid.tmp-*`; it passes when run alone.
  why: a test that fails now and then teaches agents to ignore red lines.
  start: nim c --path:src -r evaluation/tests/test_test_ui.nim   (run it several times under load, for example beside `nimble test`)
  done when: twenty runs in a row pass.
  needs: nobody
  plan: look at atomicWrite in src/protocols/test_ui/jobs.nim: the temp file name ends in a counter or pid, and the lease folder may be removed by the previous test while the next one still writes into it.

- [ ] The continuity score weighs every press the same; the press budget of docs/ui-plan.md knows which presses are pressed all day.
  why: a jump on a tier A button costs the user far more than a jump on a button pressed once a month.
  start: `$(tools/agent_hooks/otter-build.sh) continuity .` in a repo that has docs/ui-plan.md with a press table
  done when: the UI-wide score is a mean weighted by presses per day, and a repo without a table keeps the plain mean.
  needs: nobody
  plan: read the rows of the plan table (`name  rate  tier`), match each to a press by its control name or aria-label, weight by the rate; print both numbers.

- [ ] `continuity` does not read style rules that live inside Nim strings (wayle_css*.nim in Atlas-Taskbar), so colour `joined` and style transitions are `-` or 0 for those views.
  why: owlkettle UIs that build their sheet in code look as if they have no colour tie and no fade.
  start: `$(tools/agent_hooks/otter-build.sh) continuity ../Atlas-Taskbar`  (tie 11, move 25)
  done when: a `const` string that holds a style sheet is read like a .css file, and the Atlas-Taskbar tie shows its real colours.
  needs: nobody
  plan: in continuity_page.styleRulesOf also take every Nim string constant with 3 or more `{ ... }` rules and a `.class` selector; keep the 20 000 rule cap.

- [ ] Otter's own door findings: 3 RE-READ (conventions.nim:332 checkNaming, secrets.nim:370 scoreValue, repo_graph/io_utils.nim:115 isScannablePath) and 3 NO DEADLINE (waitForExit() in test_ui/app.nim:310, test_ui/jobs.nim:427 and :661).
  why: the tool that tells other repos "every wait has a deadline" waits for a child program with none; a hung test child would hold the test UI forever.
  start: tools/agent_hooks/door-check.sh .
  done when: door-check prints nothing for this repo (a site that is right carries `# otter: door <word> <reason>`).
  needs: nobody
  plan: the three waitForExit() calls get a timeout (the job's own limit, then terminate); the three RE-READ sites are reviewed one by one: a plain character or extension test followed by a use of the same text is mostly fine and gets a written reason, a real check-then-decode is folded into one routine.

- [ ] ui-check: report NO BACK (a window without one back() reached by Escape AND the mouse back button) and OWN CHOOSER (an owlkettle app that shows GTK's FileChooserDialog).
  why: UI.md 7 "Back is one routine, reached four ways" and "A file chooser is Atlas-Explorer" (user 2026-11-25: "mouse back und esc für menüführung ... in die conventions und otter").
  start: tools/agent_hooks/ui-check.sh ../Draupnir-ExpertForge-ui (passes today without looking at either)
  done when: owlkettle sources with views but no `BackCapture` print NO BACK; web sources need a keydown Escape and a mouseup button 3 on document; `FileChooserDialog` in an owlkettle app prints OWN CHOOSER; a test holds a good and a bad fixture for each.
  needs: nobody
  plan: two greps in ui-hints.sh first (MAYBE lines), promoted to flush-check findings once the Atlas apps pass; Atlas-Taskbar and Atlas-Explorer still read back through their own captures (TODOs in those repos).

- [ ] `fix answers` rewrites inline (ok, X, err) tuples only; declared result objects (`FooResult = object ok, x, err`) are left. Bifrost and Geist were done by hand (2026-12-13), Nebel and the apps are not.
  why: ANSWER SHAPES keeps listing them, and an agent then rewrites them by hand.
  start: otter-repo-graph kinds <repo> | grep "type "
  done when: `fix answers` turns such an object into `Foo* = Answer[T]` (or replaces Foo by Answer[T] everywhere), renames the `x:` label in every `Foo(...)` constructor to `value:`, and the compiler loop fixes the readers; Geist's KeyResult and UserResult pass through it with its tests green.
  needs: nobody
  also: a tuple alias written as a block (`Name = tuple` with one field per line,
    Nebel handshake.nim AnsweredHello) is not read yet either.
  plan: a declared site in answer_fix.nim beside the alias site: read the object's fields from the type section (doc lines skipped), keep the type's own doc comment, drop field pragmas; constructors are found by the type's name in every file. Try first whether a custom pragma (`role`) may stay on a type alias.

- [ ] `otter-gate.sh --force` exits 1 even when it prints no finding (only the header and the Coverage/Shape lines).
  why: a script or agent reads exit 1 as "fix something", so a clean repo looks broken; Gaia-Keyboard (2026-12-19) showed it after its last finding was fixed.
  start: `OTTER_REPORT_LOG=off tools/agent_hooks/otter-gate.sh --force /mnt/temp/CodingMain/Gaia-Keyboard; echo $?` (prints the two header lines, exit 1)
  done when: the gate exits 0 when the report holds no finding line, and 1 only when one is printed; a test feeds a clean repo and a repo with one finding.
  needs: nobody
  plan: count the finding lines in `$report` before the final `exit 1` (the header and footer lines are not findings); keep exit 2 for "not applicable".

- [ ] `ready` names four things in this repo itself: 3 quotes of the user, one machine path (this file), two licence files, no docs on tests, benchmarks, statistics and layout.
  why: the tool that asks others for this should pass its own check before the repo is handed out.
  start: tools/agent_hooks/ready-check.sh .
  done when: it prints nothing.
  needs: nobody
  plan: `prompts keep .` first, then reword the three places with their ids; LICENSE.txt and UNLICENSE hold the same kind of text, keep UNLICENSE; write the path in this file as ../Gaia-Keyboard; the four documents can start from the README's chapters.

# Progress

Commit Message: Walks through calls and menus come from Skuld-GraphOrder

## 2026-12-31 Walks from Skuld

`blast` (who calls it, how far away), the reach of a test (`pipeline.reachedBy`) and the way between two builders of a menu
(`continuity_owl.upDepths`) had a walk of their own each. They use Skuld-GraphOrder now. `call_depth` keeps its own: it counts depth
inside of rings and names them. Tested: five affected test files; blast and continuity give the same as the binary before, on five repos.


## 2026-12-27 `regions`: big-region interaction opportunities

Which large places of a UI could still take a quick gesture (mouse: press, middle, right, wheel, back, forward; finger: press,
hold, four swipes). `code_stats/big_regions.nim` reads the measured pictures of `nimble testWindow` (build/**/<state>.json) or a
phone's `uiautomator dump` (*.uix) and the handlers in the Sindri xml. Offers only, printed by ui-hints.sh as MAYBE BIG REGION.
Tested: test_big_regions; run on Atlas-Taskbar and Atlas-Explorer. Not run on a real phone's dump.

## 2026-12-27 `ready`: is this repo fit for strangers, and whose words are in it

What was asked: more checks for production readiness, and one of them for the user's own words.
Agents quote the person they work for in their notes; that is personal data and has to be named,
not removed. An agent then rewords it, and the original can be kept to train and compare agents.

```text
  part                  where                                       why there
  --------------------  ------------------------------------------  ---------------------------
  whose words are these src/protocols/code_stats/user_words.nim     text in, finds out; no disk
  the kept originals    src/protocols/code_stats/prompt_store.nim   writes OUTSIDE every repo
  files and licences    src/protocols/code_stats/ready_files.nim    works on the list of tracked files
  documents and tasks   src/protocols/code_stats/ready_docs.nim     reads README, docs, .nimble
  all of it together    src/protocols/code_stats/ready.nim          one report, one heading per rule
  for agents            tools/agent_hooks/ready-check.sh            same contract as door-check.sh
```

Built as planned: 12 headings, each with the way to clear it. `prompts keep / list / show` holds the
originals in ~/.local/share/otter/prompts with the commits before and after the work. done-check
shows the result as a note, never as FIX. Described in README "Ready", OTTER.md 5, PROJECTS.md.

Read over every repo with a .nimble in the workspace, without changing one; that run corrected these rules:

```text
  misread                                      now
  -------------------------------------------  ------------------------------------------
  a chapter title quoted after `X.md`          no user words
  a heading that quotes marks all below it     only a heading that announces does
  "the user wants" in source (the app's user)  outside notes it must also sound typed
  the GPL taken for the AGPL it mentions       the licence named first counts
  Kotlin's `this@Screen.x`, `*.local`          no e-mail address
```

Two faults found on the way: the test list in the .nimble file said 31 names and held 32, so EVERY
nimble task of this repo stopped with a type error; and a clone of `.` got a prompt file without a
name (pinned by a test). Checked: `nimble test` exit 0, 461 OK, test_ready with 16 of them; the whole
cycle by hand in a throwaway clone (found, kept, shown, worktree and diff from the printed lines).

## 2026-12-24 Fix overlappingTemplateTest probability model (SP 800-22 Rev. 1a)

`overlapProbabilities` in `src/protocols/evaluation/templates.nim` previously computed a plain
Poisson distribution (`exp(-eta) * eta^i / i!`), giving `P(>=5) = 0.0037` at `eta = 1.0` instead
of ~`0.14` and causing `overlappingTemplateTest(bits, 9, 1032)` to fail with `p = 0.0000` on
uniform random streams (including `SHAKE256` and `Gimli-384`).

- Implemented `overlapCategoryProbability(u, eta)` using NIST SP 800-22 Rev. 1a §3.8's compound
  Poisson formula for general `(m, b)` and NIST STS 2.1.2's Hamano-Kanazawa probabilities
  `[0.364091, 0.185659, 0.139381, 0.100571, 0.070432, 0.139866]` for canonical `(m=9, b=1032)`.
- Updated the `overlapping_template_m3` reference entry in
  `evaluation/tests/fixtures/statistics/evaluation_reference.json` (`2.569119...`, `p = 0.766051...`)
  and added regression tests in `evaluation/tests/test_evaluation.nim` covering exact Hamano-Kanazawa
  and compound-Poisson tail probabilities plus 1,000,000-bit uniform and constant streams.
- Checked: `test_evaluation`, `test_smoke`, and `nim-check.sh` on modified files.

## 2026-12-24 MAYBE CSS

`css-check.sh` calls `sindri css` (sibling repo, compiled into the cache when its sources are newer). Tried on
the Eris of before its side bar was mended: it names the pane and the grid that the repair ended with.
Checked: evaluation/tests/test_repo_checks.sh.

## 2026-12-23 Three new findings with their rewrites

```text
  finding          command                  rewrites                                module
  ---------------  -----------------------  --------------------------------------  -------------------
  long exits       fix exits <repo>         if not x.ok: return ... -> x.orReturn   exit_fix*.nim
  STAMPS           stamps, fix stamps       clean groups become one template        stamps.nim, stamp_fix.nim
  EMPTY MEANS OK   stamps                   by hand (callers change)                empty_ok.nim
```

The gate prints STAMPS and EMPTY MEANS OK. Used on the Nebel stack: 634 lines of exits went,
every group of stamps in Geist, Nebel, Bifrost and Mani was merged by hand (they were cases for a
generic or a parameter, not for a template). `fix stamps --write` has only run on test files so
far: no real repo had a group left that it may rewrite. Checked: 32 test files, 444 OK.

## 2026-12-19 Two false positives that blocked the Gaia phone repos

```text
  check         what changed
  ------------  -----------------------------------------------------------------
  BORDERS       a forbidden name must end at a boundary: Atlas-Shell no longer
                matches the allowed Atlas-ShellKit library (repo-check.sh, both
                the import grep and the .gitmodules grep)
  DEAD CODE     a `method view` is owlkettle's drawing entry, called by the
                toolkit with no written call — exempt like converters and
                operators (unused.nim, one regression test in test_insights)
```

Asked by the Gaia coordinator: Gaia-Settings' done-check stayed FIX on these two
while its tests and real-input checks were green. Checked: test_insights exit 0
(new test [OK]); a fixture repo with only Atlas-ShellKit prints no BORDERS, the
same repo with a real Atlas-Shell entry prints both hits; Gaia-Settings measures
0 leftovers and only the report-only PINS line. Local commit, not pushed.

## 2026-12-13 Fewer wrong findings, found while Bifrost and Geist were worked to an empty list

```text
  section         what changed
  --------------  -----------------------------------------------------------------
  ROLES           a role at the forward declaration counts; roleless routines are named
  CONFIG          reads by neighbour repos and test blocks count; `# otter: field keep`
  STATE           a field read in a `test "..."` block is read
  DEAD CODE       default values, tables, quoted wirings and neighbours count as use
  OVERSIZED       150 lines of code or more
  FAMILIES        settings types are no family; only what gets smaller
  KINDS           joined groups from 70 points on
  RE-READ         only when both readers read the text differently
  SECRETS         values only old commits hold are a HINT line of the gate
  fix answers     a second pass wrote `Answer[T]Answer[T](..)` in five Nebel files: the
                    form that stands is now replaced (constructorStart, 2 tests)
```

Checked: `nimble test` exit 0. Bifrost and Geist print no finding but unpushed pins.

## 2026-12-08 fix answers, fix decls (the plan, then what was built)

Asked: where findings come back again and again and cost an agent many tokens but
have one mechanical answer, write that answer into Otter.

```text
  finding (where it was counted)               size                   answer
  -------------------------------------------  ---------------------  ---------------------------
  ANSWER SHAPES (Bifrost, Geist, Nebel)         156 + 214 + 338 sites  fix answers <repo> --write
  nim-check: var without value, let, repeated   every edit of a file   fix decls <file> --write
    var lines (Bifrost done-check: 30 lines in
    4 files)
```

```text
  part                                   where
  -------------------------------------  ---------------------------------------------
  text rewrite (sites, constructors,     src/protocols/code_stats/answer_fix.nim
    readers by name, one site the
    compiler named)
  compiler loop (nim check side by side, src/protocols/code_stats/answer_fix_loop.nim
    baseline, repairs, rounds)
  declaration fixer                      src/protocols/code_stats/decl_fix.nim
  CLI                                    otter-repo-graph fix answers | fix decls
  the bridge for foreign tuples          Fylgia-Utils: fromTuple (cf0b107)
  hints                                  ANSWER SHAPES heading and nim-check.sh name the
                                           command to run
  tests                                  evaluation/tests/test_answer_fix.nim (14),
                                           test_decl_fix.nim (3); both in `nimble test`
```

Checked on three repositories (README, Example 3): Bifrost 92 sites, Geist 192, Nebel 295;
all their suites pass with the same counts as before. Otter: nimble test 399 OK, 0 failed,
agent hook and repo check regressions passed.

Last problem and its fix: five runs on Bifrost, each one's LEFT list read and turned into
a rule (positional constructors after any `=`, typed initializers belong to their own
variable, multi-line compiler messages, a baseline so old errors are not counted, a
reader inside a constructor travels with it, `result` holders, object-field holders).


## 2026-12-06 KINDS grows: word kin, answer shapes, mirrors, many repos

Asked: a table of programming synonyms mined from CodingMain, with closeness values; field likeness
the biggest factor; KINDS for types AND routines across several repos, scanned in parallel, one set
compared against another; the additions listed in the last report; and an opinion on types whose
fields have the same byte widths (6 x uint8 vs 6 x int8).

```text
  part                                       where (all in Otter, code_stats/)
  -----------------------------------------  -------------------------------------------------
  word kin: synonyms, short forms, plurals,  word_kin.nim (table + kin(a, b) + opposite(a, b));
    opposites, with closeness 0..1             the counts behind it: `otter words <repo>...`
  name score uses word kin; a name pair      kinds.nim nameShare
    that differs in ONE opposite word
    (Client/Server) is strong evidence
  field score: kin field names count as      kinds.nim fieldShare; weights fields 0.6,
    the same name; same name + same byte       name 0.15, use 0.15, role 0.1
    width counts nearly as the same type
  fix text: {ok, err} core -> Answer[T]      kinds.nim remedyOf / proposedName
    or the (ok, err) pair, never "Step"
  inline (ok, X, err) tuples and objects     answer_shapes.nim -> section ANSWER SHAPES
    -> Answer[T]                               in `kinds`, `.answerShapes` in stats --json
  two files that mirror each other           mirrors.nim -> section MIRRORS: routines pair
    (handshake_tcp / handshake_dac)            up once one word is swapped, bodies alike
  wire records stay apart                    kinds.nim: both own an encoder AND a decoder
                                               -> two byte layouts, halved
  families: accessors are not a family       families.nim: members that share no name word
                                               beyond the verb are left out
  many repos: kinds A B C [--against D E]    kinds_across.nim: each repo read on its own
    types + routines + mirrors, cross only     thread (Fylgia parallelMap); only pairs that
                                               cross repos (or cross sides) are reported
  kinds --near Type                          the ten closest types with their parts
  kinds --layout                             same field count and byte widths, names
                                               unrelated: shown only on request (see below)
```

Same byte widths, different meaning (6 x uint8 vs 6 x int8): a type is what its fields MEAN.
Merging two unrelated types because their bytes line up adds a kind field that every reader
has to branch on, and hides which one a value is. It pays only when the fields also mean the
same (then it is the generic case, X[T]) or when both are wire records that one codec could
write. So: same name + same width counts toward the field score; bytes alone are shown on
request (`--layout`), never in the gate.

Done, same day. What it finds now:

```text
  repo / run                      before (12-05)       now
  ------------------------------  -------------------  -----------------------------------------
  Bifrost  kinds                  15 groups            18 groups; Tls13Client/ServerHello gone
                                                         (wire records); new: Tls13Client/Server
                                                         Output 99 (swap client|server), AcmeReply/
                                                         ClientResponse/HttpsReply (kin words)
  Nebel    kinds                  5 groups             8; NeedOutcome/OfferOutcome 88 (need|offer)
  Nebel    mirrors                -                    need.nim <-> offer.nim, 67, 4 routines
  Bifrost  before 18b2511         -                    handshake_dac <-> handshake_tcp, 52: the
                                                         pair the handshake driver replaced
  answer shapes                   -                    Bifrost 156, Nebel 338, Geist 214, Fylgia 21
  kinds Bifrost Nebel Geist       -                    1.7 s (583 types, 4 562 routines), the same
    Fylgia (across)                                      output with OTTER_THREADS=1; TWINS ACROSS:
                                                         7, all real (LE byte readers/writers in
                                                         Geist, Nebel and Bifrost; config candidates)
  words over 217 repos            -                    6.2 s
```

Wrong findings found on the way and fixed, each with a fixture:
- an `{ok, err}` core named a 15-field task "Answer": only types of 3 fields or fewer are named so.
- kind/case groups held together by ONE shared field (OverlayAccess/OverlayGrant): two needed.
- small types sharing only field types (MonitorPending/OverlaySubmission): need kin names.
- families: setters and one-call pass-throughs (setRelayBudget, recordTransferredBytes):
  under 3 body lines they are not members (examples/families/setters_shape).
- twins across matched on line letters alone (countHeader/tomlHeader 86%): now the called
  routines must overlap too (FunctionShape.callNames), and the names be related.
- the old handshake walks agreed only 38/45% line by line (DAC had split its steps): when the
  FILE names carry the same swapped word, a pair counts from 35%.

Tests: test_word_kin (5), test_kinds (15, 6 new), test_families (7, 1 new),
test_mirrors_across (5). Gate: MIRRORS and ANSWER SHAPES headings.

## 2026-12-05 KINDS: types that are one type with a kind

New: `code_stats/type_decls.nim` reads every object and tuple type with its fields (pragmas over
several lines, `}` or `.}`, multi-line tuples, `case` fields, aliases, enums). `config_touch`
now reads its settings types through it: it had its own reader, which took a two-line pragma
for a type name (three junk "types" in Nebel) and missed DaemonConfig, RelayConfig, RouterArgs …
`code_stats/kinds.nim` scores every pair (fields 0.5, name 0.2, use 0.2, role 0.1; unknown signals
left out), joins groups by mean cross score (no chaining), and names the fix by shape (same,
renamed, generic, kind, case, view, array). Command `kinds [--why A B]`, heading KINDS in the gate
and the diff review, `.kinds` in `stats --json`.

Calibrated against the hand list from Bifrost AME/DAC (Bifrost agents/PROGRESS.md, 2026-12-05):

```text
  found     AlgoList (6 lists), AmeTierMasks + PresetLayoutIds (array), keypairs, identity
            (AuthorityKey, IdentityKey, PinnedPeer as view), identity blocks, Package+Repair
            chunk, ScenarioPreset, results {ok,X,err} (two groups), stream results (Feed),
            DacLinkStep/AmeDacRelayStep, AmeDacClient/AmeTcpClient, addresses
  missed    DacParityShard (63 with RepairChunk; its name shares no word, its decoder is too
            short to compare), AmeLivenessOutcome, DacLinkKey (an address plus a carrier)
  kept out  AmeClientHello/AmeServerHello (29: decoders differ -> own byte layout)
```

Rules added the same day, after the Bifrost refactor showed them: types one routine takes side
by side (`issueAmeIdentityCertificate(a: AmeAuthorityKey, i: AmeIdentityKey)`) are two roles,
halved; a "view" pair (a type minus its secrets) is reported only while no routine turns one
into the other, and the advice is to keep both (the public half cannot hold a secret).

Thresholds: pairs 60, groups 55, decoders compared from 6 lines. 0.8 s on Bifrost (280 types).
Tests: test_kinds (8). config_touch: compared before/after on Otter, Bifrost and Nebel; no
settings type lost, the three junk names gone.


## 2026-12-01 Repo graph visualizer overhaul (Atlas-UIKit Flows design)

Asked: overhaul the Otter repo visualizer (graphs/nodes view of code), confirm whether it is still in Otter vs Ratatoskr, apply the graph design from Atlas-UIKit "Flows", and polish the UI overall.

Confirmed: the interactive repo graph visualizer lives in **Otter-RepoEvaluation** (`src/clients/webui/web/`, hosted by `src/clients/webui/app.nim` and shared by `src/clients/vscode_extension/src/extension.js`). `Ratatoskr-RepoVisualization` was the earlier TUI/starter prototype before the graph engine was merged into `src/protocols/repo_graph/`.

Plan (what goes where and why):

```text
  part                                           where
  ---------------------------------------------  ------------------------------------------------
  Atlas-UIKit Flows graph renderer (flared       src/clients/webui/web/app_flows.js
    tapered cubic wires, port-end glow,
    travelling light orbs on hover/select,
    Atlas input/output ports, role glyphs,
    wire tooltips, theme toggle, mouse-back)
  Single-source Atlas token stylesheet (dark     src/clients/webui/web/app.css
    + light tokens from Atlas-UIKit default.toml,
    12px glass node plates, dot-grid + corner
    sheen, unified glass top/side/drawer chrome)
  Theme toggle control + script wiring           src/clients/webui/web/index.html
  Wire hover/select + unified node/edge hooks    src/clients/webui/web/app_layers.js, app.js
  Rewrite all shared script URIs for VS Code     src/clients/vscode_extension/src/extension.js
```

Done (2026-12-01):
- Built `src/clients/webui/web/app_flows.js` implementing Atlas-UIKit `network.nim` / `figures.nim` Flows visuals: flared tapered cubic Bezier wires, port-end glow + halo filters, travelling light orbs animated only on hovered/selected wires, interactive wire tooltips + glass pill badges, Atlas input/output edge ports, role glyphs, and Dark/Light theme switching.
- Consolidated `src/clients/webui/web/app.css` from 3,029 lines of stacked overrides into 870 lines of single-source Atlas-UIKit dark/light tokens (`configs/default.toml`), 12px glass node plates, dot-grid canvas with corner sheen, and unified floating glass chrome.
- Wired hover/select highlighting, click-canvas-to-deselect, and mouse-back / Escape stepping in `app_layers.js`, and fixed all shared script URI rewrites in `src/clients/vscode_extension/src/extension.js`.
- Verified: JS syntax check on all 5 scripts, Node smoke check on `OtterFlows`, `nimble buildWebui` (`bin/otter-repo-graph-webui`), and `evaluation/tests/test_repo_graph.nim` (14/14 OK).

---

## 2026-11-19 (evening) `otter_repo_graph doors`

Asked (user, via Nebel's attack classes): "where possible deterministically in Otter, not just as
guidance". The five rules of docs/attack_classes.md that the SOURCE can show became findings:

```text
  part                                           where
  ---------------------------------------------  ---------------------------------------------
  the reading of one line (calls with their       src/protocols/code_stats/doors_text.nim
    arguments, whole-word search); comment and     (reuses codeOf / withoutStrings of
    string blanking is Otter's existing code)      state_writes.nim and indentOf / firstWord
                                                   of nesting.nim: no second copy)
  the five checks, the report, the JSON           src/protocols/code_stats/doors.nim
  the command                                     `otter-repo-graph doors <repo> [--json]`
  the hook                                        tools/agent_hooks/door-check.sh, called by
                                                  done-check.sh (FIX only for files changed in
                                                  the branch, else a note) and otter-gate.sh
  the test: a bad and a good sample per rule      evaluation/tests/test_doors.nim (9 OK)
```

Measured on the workspace the first time, and what the first run taught: the "two parsers on one
text" form flagged decoders that read DIFFERENT FIELDS of one buffer (17 hits in Bifrost, nearly all
noise): dropped. A bare `tag` and the `-Token` suffix are public words in Bifrost (a slot number, an
algorithm name): no longer secret names. `tools/`, `evaluation/`, `examples/` are not shipped code:
skipped. An `admit` of a repo's own (Nebel, Fjord) is not Fylgia's: only files that import the intake
module are asked. A literal timeout (`connect(h, p, 1000)`, `s.recv(n, 500)`) counts as a deadline.
After that: Bifrost 19, Nebel 11, Fjord 23, Geist 38, Otter 27, Torii 9, Eir 7, Fylgia 2, Tyr 1.

Known limits, said in the README ("Doors"): it follows a number only through plain assignments in
one routine; a secret under another name or a wait on a socket made non-blocking elsewhere is not
seen. A site that is right says so on its line (`# otter: door <word> <reason>`) and is counted.

## 2026-11-19 `otter_repo_graph similar`

Asked: a module that finds similar code heuristically, not with a perfect parser, and
gives the answer as vector distances. Use: the Mimic rewrite of the 28 FormAI repos goes
"compression first", so the shared parts must come from measured likeness, not from
guessing. Works on any folders, so it also serves the whole workspace.

Plan (what goes where):

```text
  part                                           where
  ---------------------------------------------  ----------------------------------------
  chunks: one routine / class / impl per piece,   src/protocols/code_stats/similar_chunks.nim
    cut by a heuristic (brace depth or indent)
  two vectors per chunk: SHAPE (what it is built  similar_vector.nim
    like: keywords, operators, 3-token runs) and
    WORDS (names split into words), hashed into
    fixed-size lists; distance = 1 - cosine
  candidates without comparing everything:        similar_index.nim
    SimHash bands (LSH), then the exact distance
  clusters: pairs under the limit joined into     similar_cluster.nim
    groups; a group that spans many repos is a
    candidate for one shared module
  text + json                                     similar.nim, json_out.nim
  command                                         src/clients/cli/otter_repo_graph.nim: similar
  example first                                   examples/similar/ (two small "repos")
  tests                                           evaluation/tests/test_similar.nim
```

Words: chunk = one routine-sized piece of a file. SHAPE vector = counts of token runs with
all names and values replaced by a class letter, so renamed copies match. WORDS vector =
counts of the words inside names (`retypeText` -> retype, text), so the same idea written
with other keywords still matches. Distance is 0 for the same, 1 for nothing in common.

Not perfect on purpose: strings and comments are cut by a simple scanner, a chunk end is the
matching brace (or the indent for Python). A wrong cut makes a worse hint, never a crash.


Done (2026-11-19):
- `otter_repo_graph similar <folder>...` with `--across`, `--by`, `--max-dist`, `--min-lines`,
  `--max-lines`, `--top`, `--pairs`, `--max-bucket`, `--json`; five modules
  `similar_types`, `similar_chunks`, `similar_vector`, `similar_index`, `similar_cluster`, plus
  `similar.nim` (pipeline and output); `evaluation/tests/test_similar.nim` (19 tests, in the
  test list); `examples/similar/`; README sections "Finding alike code" and playbook entries.
- Measured on the 26 FormAI repos: 34 231 chunks, 8 363 files, 23 s on one core, 881 clusters,
  324 of them across 3 or more repos. The widest clusters are platform code copied nearly
  verbatim into 10 to 22 repos (reveal.rs, host-bridge.ts, local_guard.py, terminal.py ...).
- Problem met: 743 struct and interface definitions formed one cluster of "nothing in common"
  (words 0.94). Cause: after type annotations are dropped, a bare field list has no shape left.
  Fix: type definitions and tables of values are compared by their words only, never against
  routines. Pairs fell from 38 684 to 7 620.
- Problem met: single-linkage clusters chained: at --max-dist:0.25 one cluster held 11 348 chunks from 26 repos. Fix: centre-star groups (a centre chunk and the chunks within the limit of IT, busiest centre first), so a group is at most twice the limit wide. Measured on the 26 FormAI repos at 0.15: 18.5 % of 946 689 chunk lines sit in alike groups (10.7 % inside one repo, 2.9 % across 2, 4.8 % across 3 or more); at 0.25: 46.6 %.

- Problem met: across languages the shape of a short routine was as far from its twin as from
  an unrelated one (0.22 against 0.25). Fix: type annotations, generics, `let`/`const`/`new`
  and `await` are left out of the shape, and every vector is weighed by how rare its parts are
  across all chunks (IDF); the SimHash is taken from the weighed vector.
---

## 2026-11-16 Continuity score and the seed

Asked: measure continuity as a number across the UI: size replaced, whether old and new look
alike, whether the pressed thing is joined to the new content (colour, distance), and short
transitions, each its own metric and then bundled. Also: an add button that looks like an
element of the list it adds to (named "seed" in UI.md 8), fixed first or last.

Plan (what goes where):

```text
  part                                           where
  ---------------------------------------------  --------------------------------------
  the rules, formulas, scale, the seed           Agent-Conventions/UI.md 3 and 8 (done)
  style sheet reader: colours + times of a        src/protocols/code_stats/continuity_style.nim
    class, id or tag
  the three metrics and the bundle (pure)         continuity_score.nim
  web: elements, css, js give the inputs          continuity_web.nim (+ page)
  owlkettle: builders, StyleClass, motion widgets continuity_owl.nim
  text + json: score per press and for the UI     continuity.nim, json_out.nim
  MAYBE JUMP (press under 50, not a teleport)      tools/agent_hooks/ui-hints.sh
  MAYBE SEED (many separate + buttons)             tools/agent_hooks/ui-hints.sh
  examples first: an opener with a colour,         examples/ui_continuity/ (web + owl)
    an adjacent panel, a transition
  tests                                           evaluation/tests/test_ui_continuity.nim
```

How each metric is measured from source (proxies, said so in UI.md):

```text
  stay  kept  = 1 - old size / whole screen at the start       elements (web), widgets (owl)
        alike = what old and new hold in common                 tags + classes + colours / widget
                                                                  kinds + style classes
  tie   joined = pressed thing and new thing share a colour     tokens in the style sheets
        near   = boxes between the pressed thing and the new    tree distance, 1 at 2 boxes,
                                                                  0 from 10
  move  seconds of a transition on old, new or pressed thing    css transition / animation;
                                                                  owl: Revealer, Stack, Crossfade
  a part that cannot be measured is left out, not 0; a teleport is capped at 39.
```

Pixel distances need a running window and are not measured.

Built (all of the plan):

```text
  continuity_style.nim       a style sheet read per element: fill and edge colours, longest time
  continuity_score.nim       kept, alike, joined, near, move -> stay, tie, move -> overall
  continuity_types.nim       ContinuityScore, weights, the cap of 39, jumpBelow 50
  continuity_page.nim        screen size, tree distance, the style rules of the repo
  continuity_web.nim         the parts from html + css + js for every scored press
  continuity_owl_read.nim    (split from continuity_owl) enums, builders with kinds, style
                             classes and motion, click handlers
  continuity_owl_model.nim   the model: who inserts whom, sizes, bags, motions
  continuity_owl.nim         the questions and the parts for owlkettle
  continuity.nim             score per press and per UI in the text and the JSON; JUMP lines
  ui-hints.sh                TELEPORT rows carry the score; MAYBE JUMP; MAYBE SEED
```

Checked: test_ui_continuity.nim now has 35 tests (formulas, style reader, the example press by
press, a page with no style sheet, hostile css), the shell regression has JUMP and SEED cases,
and every cut of the three example files was read with the bounds checks on. That fuzz found a
real bug in older code: `firstLiteral` sliced backwards when a quote was the last character of
a cut-off script (fixed, pinned in the garbage test).

The example scores: green opener beside its panel with a fade 80 (web) and 82 (owl); a tab swap
with a hard cut 34; a button inside the view it replaces 23, capped at 39. Real repos, read-only:
Atlas-Taskbar 33 (stay 63, tie 11, move 25), Hestia-NimUISetups 48.

## 2026-11-16 Continuity check (TELEPORT)

Asked: UI.md now has "Continuity: nothing teleports" (Agent-Conventions). Make Otter
find the places that break it, for owlkettle AND js/html: flag a routine that hides
something big, then say whether the pressed button's wrapper stays or goes with it.

Plan (what goes where):

```text
  part                                          where
  ────────────────────────────────────────────  ──────────────────────────────────────
  readers: continuity_types / _web / _owl       src/protocols/code_stats/ (Otter only reads repos)
  one answer, one text form, one JSON form      continuity.nim, json_out.nim
  command  `otter continuity <repo> [--json]`   src/clients/cli/otter_repo_graph.nim
  MAYBE TELEPORT line                           tools/agent_hooks/ui-hints.sh (calls the command)
  examples first: a page and a menu that        examples/ui_continuity/
    teleport, and ones that do not
  tests                                         evaluation/tests/test_ui_continuity.nim
  one line in UI.md section 11, one in TOOLS.md Agent-Conventions
```

How it decides (plain words):

```text
  1. BIG       the thing a press hides holds 12 or more elements (web) / widgets (owlkettle)
  2. HOME      the pressed button is on screen when the page or menu first opens
  3. GOES      the press hides a big thing that CONTAINS the button      -> TELEPORT
     STAYS     the button is outside what is hidden (a tab bar, a frame)  -> fine
  4. A press that only closes (Back, close button, nothing replaces it) is never flagged.
```

web: element tree of the html + click handlers of the js (also onclick="", one level of
helper functions, querySelectorAll('.page') hide-all loops).
owlkettle: what a click assigns (`M.view = vX`, or `M.toggleView(vX)` through a helper)
read against the `if` / `case` / early-return guards that decide which builder procs are
inserted; guards are evaluated for view = vX with a small three-valued evaluator.

Built (all of the plan):

```text
  continuity_types.nim   the answer: one press, one verdict (goes, stays, returns, closes, small)
  continuity_page.nim    html as a list of elements: size, hidden at the start, onclick text
  continuity_web.nim     css + js: handlers, what they hide and show, which pages a script loads
  continuity_guard.nim   an `if` worked out for view = vX: true, false or unknown
  continuity_walk.nim    the conditions over each line (if, elif, else, case/of, early return)
  continuity_owl.nim     enums + view fields, builders, click handlers, verdicts
  continuity.nim         the two readers together; text form; `otter-repo-graph continuity`
```

Checked: evaluation/tests/test_ui_continuity.nim (20 tests, in the nimble list), three of them
garbage and size tests (cut-off text of every kind, a 280 KB file of unclosed arrows, every
eleventh-byte cut of the three example files), the shell
regression gained a TELEPORT case, and the command was run read-only on every UI repo of the
workspace (no crash, under a second each).

What it found in the workspace (read-only; those repos were not changed):

```text
  Atlas-Taskbar   3 teleports: the profile button hides personalBar (pvPerformance); two chips of
                  the start menu hide startColumns (svGithub). The calendar button stays: it
                  now sits in the day plate, which is not hidden.
  Hestia-NimUISetups  2: the login button of two copies of one example hides the login box.
  others          none; Eris builds its boxes in js, which the reader cannot see (TODO.md).
```

One shared fix on the way: `attributeOf` (ui_depth.nim) found `id=` inside `data-id=`; it now
needs a space in front, and is exported so the page reader uses the same one.
Known limits are written in the module headers and the README issue playbook.

## 2026-11-12 UI hints (ui-hints.sh) and the stricter plan

Asked: a quick checker for owlkettle, web and Kotlin UIs that says "this might not be
a good idea"; UI.md overhauled along the four UIs that work (Avalon Cards, Atlas-Taskbar,
Irrlicht, Eris).

- tools/agent_hooks/ui-hints.sh: sixteen MAYBE hints (list in its header and in TOOLS.md).
  ui-check.sh prints them below its findings; done-check shows them as a note, never FIX.
- CONTRAST works out the ratio for a rule that sets text and background, and for
  theme variables: a text colour is reported when it reads on NONE of its theme's backgrounds.
- SETTINGS: a table "the program has X -> the UI should name Y" plus the keys of
  configs/default.toml that no UI file names.
- PLAN now wants a table: three or more rows with a rate and a tier.
- Known limits: the hints read text, not the screen. See-through backgrounds are not
  measured; Kotlin and owlkettle get fewer hints than CSS; SETTINGS matches English and
  a few German words.

## 2026-11-12 Twins, the split test, the UI plan, agents/TODO.md

Asked: a rule for when a repo is split and how the pieces meet; better detection
of routines written twice; more UI guidance; open items where the next agent finds them.

```text
  built                                   where
  ──────────────────────────────────────  ─────────────────────────────────────────
  dup-check.sh: TWINS, SAME SHAPE,        tools/agent_hooks; repo-check runs it,
    ELSEWHERE (--workspace)                 done-check runs the workspace form
  PLAN finding (docs/ui-plan.md)          ui-check.sh
  todo line (open items in TODO.md)       done-check.sh
  the split test, how pieces meet         Agent-Conventions/WORKFLOW.md 2 (Def. 3-5)
  agents/TODO.md, its item format         WORKFLOW.md 8, Proto-RepoTemplate
  press budget, walks, states, shared     Agent-Conventions/UI.md, "Planning a UI"
    edges, popup or full page
```

dup-check compares routine BODIES (comments and spacing removed). SAME SHAPE replaces
variable names by numbers but keeps calls and fields, so `x.len` and `x.high` differ.
TWINS, SAME SHAPE, COPIES, SIZE and ELSEWHERE are notes in done-check, not FIX lines:
older repos hold many, and each is a task of its own (see each repo's TODO.md).

What is left is in agents/TODO.md, here and in Nebel, Atlas-Taskbar, Atlas-Explorer,
Atlas-RightClickMenu and Avalon-PWManager.

## 2026-11-12 The harness run on the UI repos, and on Otter

Run on Avalon-PWManager, Atlas-Taskbar, Atlas-Explorer, Atlas-RightClickMenu, Nebel
and Otter. What the runs showed, and what was changed because of it:

```text
  what the run showed                              change
  ───────────────────────────────────────────────  ─────────────────────────────────
  CLICKS blamed paste and key handlers             only page-wide press/click listeners
                                                     (document, window, body) are read
  PROCESSES blamed a test supervisor (app.nim)     file filter no longer matches "app."
  UNFINISHED blamed text ABOUT the TODO search     TODO must start the comment
  ERROR STYLE blamed `"" when it is not a ...`     only wording that means "it worked"
  a program was asked for examples/                charter `may be imported by: nobody`
  nothing said "this repo has a second job"        SIZE: over 15 000 lines of Nim needs
                                                     `planned cut:` in agents/BORDERS.md
  reference designs counted as UI                  /ref1.. folders are skipped
```

Charters written: Otter, Atlas-Taskbar, Atlas-Explorer, Avalon-PWManager.

What done-check still says about Otter itself (older debt, see docs/self-review.md):
nesting (199 triple, 33 deeper), 7 SECRETS candidates that are test fixtures, four
test files no task runs, 144 colours typed in the web UI's style sheet.


## 2026-11-11 A harness for agents (tools/agent_hooks)

What was asked: the same feedback loops kept being done by hand (wrong repo for a
feature, half-finished reports, tasks that did not start, copies, unpushed pins).
Otter should catch them, and the conventions should stop them at the prompt.

Found by reading the user's requests in older chats and the PROGRESS files:

```text
  what kept happening                              now caught by
  ───────────────────────────────────────────────  ─────────────────────────────
  a feature built on the wrong side of a border    repo-check BORDERS (agents/BORDERS.md)
  a submodule re-written locally                   repo-check LOCAL COPY
  "why was X not pushed", a clone that cannot      repo-check PINS
    build
  reports with "not done" lists                    repo-check OPEN ENDS, the stop hook
  a nimble task or test that did not run           done-check tests / examples
  "" meaning success, helpers copied thrice        repo-check ERROR STYLE, COPIES
  *.trash and *_backup left behind                 repo-check LEFTOVERS
  UI: colours typed in widgets, no focus style,    ui-check
    swallowed clicks, stretching rows
```

Built:
- repo-check.sh, ui-check.sh, done-check.sh, claude-stop-hook.sh; otter-gate.sh
  appends the first two to its report.
- evaluation/tests/test_repo_checks.sh: a fake repo with one of each mistake, then
  repaired; run by `nimble test` beside test_agent_hooks.sh.
- Rules: Agent-Conventions/WORKFLOW.md (new), TOOLS.md, UI.md.

Known limits:
- nim-check.sh misreads some multi-line values inside a `var` block in test files
  as "var without a default"; done-check therefore blocks only on findings in src/.
- ui-check cannot see a screen. It finds causes a script can read; the checklist in
  UI.md ("Checking a UI before handing it over") covers the rest.
- Open (needs your decision): should PINS block a hand-over once pushing is allowed
  by default? Today it is a note, because a push needs your yes.


Features (Planned):
- Compile-time instrumentation blocks for parent repos.
- Monotonic function timing capture with start and end ticks.
- End-of-run timing log flush for test runs.
- Built-in benchmark and binary-stream evaluation helpers for parent repos.
- Shared repo graph UI and extension polish beyond the first merged pass.
- Parent-repo adoption of the pragma-driven test UI after Otter example validation.

Features (Done):
- 2026-11-01 self-check: extracted FFT stages and graph-edge collection,
  flattened the universal test, guard search, CSS and contested settings.
  Added FFT, universal block and graph resolution regression checks.
  The forced gate went from 203 depth-three / 42 depth-four sites to
  199 / 33. `nimble test` and individual Nim convention checks passed;
  `nimble runStatistics` and the forced gate still report findings.
  See docs/self-review.md for false positives and remaining work.
- 2026-10-30 Otter on Otter (docs/self-review.md, "third pass"). Running Otter
  on itself found false positives in Otter, which were fixed: the unused-import
  check now reads local module exports (279 -> 0; the compiler agrees), doc
  directives are read by whole word (`@tags` was taken as `@tag`), text inside
  `"""` strings is no longer read as code (6 placeholder false positives -> 0),
  method-style calls count as uses, and the secret scorer skips Nim declarations.
  Six "not dead" checks in test_repo_graph had been passing without analysing
  anything (no .git folder); they now run and assert no error. Nesting at depth
  5 (20 sites) is gone; two unused variables and two compiler hints are removed.
  282 checks pass, 0 fail, no compiler warnings.
- Tracing captures implicit results before the finally hook, fixing zero-valued
  exit logs on Nim 2.4.0. Fixtures cover one evaluation, early/explicit returns,
  generic/inferred result types, func/no-raise routines, and compile-time use.
- 2026-10-30 follow-up: templates, excursions, and matrix rank modules reduced
  to maximum nesting depth 2, with separate counting and scoring steps. Matrix
  blocks use the existing GF(2) reducer; four modules share chi-square scoring.
- Guarded template widths and matrix ranges before shifts, division, or indexing;
  factored rank logarithms avoid overflowing exponentials. Contracts check block
  ranges and scoring inputs. Invalid statistical dimensions fail finitely.
- Ten path-helper naming findings fixed with documented short parameter names;
  internal named calls updated. External named callers must use dir/p/b.
- Eleven new statistical cases cover 32 pre-refactor numerical results, every
  2x3 binary matrix, word crossings, cycle tails, saturation, and invalid sizes.
- Self-review documented in docs/self-review.md, including unresolved naming,
  nesting/layout work and confirmed false reports. Full gate still reports findings.
- Build-hook content fingerprints, atomic cache replacement, and failure propagation;
  shell regression cases cover stale timestamps, dependency/config changes, failed
  builds, malformed thresholds, CRLF, strings, and declaration boundaries.
- Source scans split from the statistics pipeline; corrected path-scoped input labels,
  deterministic local import depth, Git ignore negations, and source/test totals.
- Longest-run calculation uses shared helpers and probability tables, guards invalid
  block sizes, and checks block bounds with Var-Invariants.
- Routine roles, file descriptions, explicit variable defaults, and test-purpose
  markers brought up to date. Shared parsed-string insertion replaces three helpers.
- configs/default.toml owns metadata/build switches. Rune-Pragmas is directly pinned;
  Nimble-Tasks updated to include the shared preset reader. The selected debug and
  release test lists now match and include tracing and source-scan regressions.
- Constant-time check, `otter_repo_graph ct` (`src/protocols/machine_code*`):
    objdump.nim       objdump -d -M intel -l -> routines, instructions,
                      jump targets, source lines; _ZN names decoded
    instructions.nim  what each mnemonic reads/writes, sub-registers as
                      the full one, hidden registers (mul, div, push,
                      pop, call), cautious default counted in the report
    taint.nim         control-flow graph per routine, System V starting
                      marks (openArray = pointer marked, length public),
                      registers / flags / stack slots until nothing grows;
                      BRANCH, ADDRESS, DIVIDE, each with a trail back;
                      per-callee flow summaries (which args reach rax)
    census.nim        jumps vs Nim branch words per source line
    machine_code.nim  secret: pragmas from source, --routine:mod.name:args,
                      shipped build by default, --noinline opt-in,
                      "inlined from" / "inlined into"
  `secret: "a|b"` pragma added to Rune-Pragmas (aa16f89, pushed).
  Tyr, shipped build: constantTimeEqual, aes_core.init, expandKey128
  clean; encryptBlock one BRANCH on ctx.initialized (s* marks the whole
  object - see Issue Playbook); subByteFast (public-only path by design)
  flagged with --noinline; sboxCt clean with --noinline, inlined into
  expandKey128 / subBytes / encryptBlock in the shipped build.
- Every core used (Fylgia auto threader, `src/protocols/fylgia_threads.nim`):
    analyzeProject   three stages; every report inside one stage runs at once
    shape            duplicate pairs scored one row per core; the clumps
                     (Fylgia cloudNodes) no longer re-measure n x n per round
    checks           the hand-made threads and globals are gone
    parsing          every Nim file at once (`parseNimFiles`)
    secrets          one file per job; the folder and the history at once
    timeline         every picked commit read at once
    file walks       `ownFiles` never steps into a vendored folder (Tyr:
                     113 000 files under submodules/ and build/ skipped)
    outside programs `execCmdShared`: std/osproc is not safe across
                     threads (a test hung on a pipe its own process held)
  Tyr-Crypto, working tree: 14.5 s -> 2.4 s; fresh clone 7.5 s -> 1.1 s;
  report identical on Tyr, Fylgia and Bifrost.
  OTTER_THREADS=n (or FYLGIA_THREADS) caps it; `checks` without --parallel
  holds it at one.
- False findings fixed, all seen on Bifrost-ExchangeProtocols:
    secrets / embedded code   files `.gitignore` leaves out are skipped
                              (a vendored Android SDK gave 430 of 473)
    roles                     `proc f(L: T =` on its own line was read as the
                              body, so the role pragma after it was lost
    written and never read    reads through a call (`currentConfig().flag`),
                              a subscript (`tasks[i].hash`), a default
                              argument, a `seq[T]` parameter walked by `for`,
                              and `;`-separated parameters now count; tests
                              count as readers, never as writers
    one write lost            two calls in different branches of one
                              `if`/`case` never both run
    dead code                 a routine handed over by name
                              (`createThread(t, worker, a)`) is used
                              ... and so is a converter (the compiler calls
                              it), a generic call `decode[T](v)`, and an
                              operator (`$x`, `A[i]`)
                              ... and one passed on a continuation line
    placeholders              a no-input `default...`/`init...` routine hands
                              out a start value by design; a raise built
                              from the routine's own inputs is an error
                              helper, not a stub
    test coverage             `tests.untested` lists every routine no test
                              reaches; the walk follows routines passed by
                              name, starts from helpers in test files, and
                              no longer stops at a forward declaration
  Still unseen: reads inside `test "..."` blocks, which are not routines.
  Still unseen: which overload a call picks (the first is assumed), and
  calls made while compiling (`const x = f()`).
- report-once.sh prints a new finding under its heading and rule, with its
  detail lines; headings are never logged, details never printed alone.
- Agent hooks keep a local `.otter/reported-findings.log` in each checked
  repository. Previously recorded report rows stay out of later console
  output; removing a row makes Otter report it again.
- LAYOUT (`code_stats/layout.nim`): the first check that asks whether
  code is FINDABLE rather than whether it is right. Two findings from
  one idea -- a file has an order, and it is either telling you
  something or it is not.

    siblings apart  three routines that build the same thing, or three
                    steps one orchestrator calls, with a file of other
                    material between them
    a thin waist    a line in a long file where the top half stops
                    being needed by the bottom half, named with the
                    line number to cut at. Thin is both absolute and
                    proportional: twelve shared names is thin in a
                    file of thirty-six routines and fat in one of
                    fourteen.

- Visibility: `{.visGroup: 3.}` and `-d:otterVis:3` make a routine say
  when it starts, when it stops, and what every loop in it is doing,
  timed from the first message. With no group asked for the routine is
  handed back exactly as written and the runtime is not compiled in at
  all, so importing the module costs the same as not importing it.
- Multi-check runner: `otter_repo_graph checks . stats state ui
  yields:seal [--parallel]` reads the tree once for every check, builds
  only what is asked for, and can run the checks and the two readings
  at once. Serial and parallel give identical answers.
- Parser: a routine body ends at the routine's own indentation, not at
  the next routine. Tyr went from 3443 routines to 3883 - the 440 were
  written inside `when` blocks and had been swallowed whole.
- Usage counting: a macro applied as a pragma, and a call made from a
  module's own top level, both count as using a routine.
- Diff review: `otter_repo_graph diff` measures the tree twice - the
  working copy, and the tree at a revision unpacked into a scratch
  folder with `git archive` - and subtracts, so what comes back is what
  the change did rather than what the repository is like. Findings are
  matched by path, routine name and kind, never by line, so moved lines
  are not reported as new work.
- Contracts: moved out to the Var-Invariants repository and pinned back
  here as `submodules/Var-Invariants`. `needs` / `gives` / `keeps` and
  their `Run` tier are a library rather than a measurement, so they no
  longer sit in `src/protocols` and are no longer re-exported from the
  umbrella module. `config.nims` puts the submodule (or a sibling clone)
  on the path, so `import var_invariants` is all a routine here needs.
- Yield paths: `otter_repo_graph yields` names every way a routine can
  end, followed along the resolved call edges, with what stops the
  program told apart from what merely raises.
- State writes: `otter_repo_graph state` names who may change each entry
  of a shared object, and proves a lost write by naming the routine that
  calls two blind writers in a row.
- Code statistics: one pass over a tree gives per-file routine lengths
  and health bands, blocks inside blocks with the code in each last
  layer, declared-role tallies, unreachable routines, and how many
  tests reach each routine through the call graph.
- Test kinds: `testKind`, `covers`, and `pins` pragmas, read off
  annotated routines and off a marker comment above a `test "…"` block,
  with declared kinds counted apart from guessed ones.
- `stats` and `statsjson` nimble tasks and an `otter-repo-graph stats`
  command, with a JSON shape a window can draw straight from.
- Fixed the timing log writing blank rows: the exit hook runs after Nim
  has torn this module's globals down, so each finished line is now
  also kept in a flat block the module allocates itself and never frees.
- Initialized the repo layout from the shared template.
- Merged the former Sigma benchmark and statistical protocols directly into Otter.
- Removed the Sigma package and submodule dependency.
- Implemented timing state, logging, instrumentation macros, and smoke coverage.
- Added direct routine pragma coverage for `otterTimed` and the bench-named `otterBench` alias.
- Added source-aware debug enter/exit/exception tracing and the `otter-nim` CLI wrapper for plain Nim files.
- Merged the Ratatoskr-style repo parser, graph builder, role inference, exporters, and helper grouping into `src/protocols/repo_graph/`.
- Added sample function execution with generated argument objects and JSON results.
- Added a shared browser UI under `src/clients/webui/web/` plus a Nim WebUI host and a VS Code source extension shell.
- Restyled the shared WebUI menus with qlacier-style floating shells and collapsible action rails.
- Restored minimap rendering, offset-aware canvas scrolling, hover dropdowns, and aligned floating top controls.
- Reworked the visualizer chrome into one qlacier-style top row, restored separated left-rail groups, moved the active path chip to the canvas bottom-left, made wheel input zoom by default, and split frontend JS into focused loaded scripts.
- Added repo graph coverage in `tests/test_repo_graph.nim`.
- Added `.otterUiTest` metadata for menu, filters, panel grouping, and version tabs.
- Added automatic test-tree discovery, configured/fallback branding, custom CSS, and log output paths.
- Added a restartable WebUI host, independent spawner, isolated compile/run workers, cancellation, and atomic job states.
- Added `nimble testUi` and `nimble buildTestUi` plus grouped and standalone example tests.
- Added discovery, configuration, direct worker, and black-box spawner process tests.
- Adapted Tyr's dark interop-laboratory theme to the reusable Otter test dashboard while retaining Otter menus, filters, grouping, and version tabs.
- Added ordered per-panel version execution, status glyphs on version tabs, and an editable/native-picker output path carried into each worker.
- Consolidated dashboard customization into eleven solid semantic colors; Otter now derives all gradients, transparency, surfaces, glows, shadows, and state treatments internally.
- Added checkbox/card multi-selection with Ctrl/Cmd and Shift ranges, selected-card batch runs, structured worker failure details, source popups, and plain-text/JSON clipboard export.
- Added safe `autopush`, `switch`, and fast-forward-only `applyNightly` Nimble tasks (now from the Nimble-Tasks submodule) for the nightly development workflow.
- Split the Test UI runtime into a monitored main supervisor, direct WebUI host, relay-only orchestrator, persistent test backend, and disposable per-test workers.
- Made every `.otterUiTest` routine run on its own joined thread inside its isolated worker process.
- Added contracts proving distinct persistent process identities, dedicated test threads, worker-crash containment, and backend reuse after a test process exits.
- Added repository-wide optional `defined(...)` discovery, a startup compile-flag dropdown, backend allowlisting, worker `-d:` propagation, and nested-runner inheritance through `OTTER_UI_FLAGS`.
- Expanded card names to two compact lines and kept native/WASM target names normalized as lowercase version tabs.
- Added TOML `default_flags`, host-capability filtering for SIMD defaults, native compiler switches, WASM host-flag filtering, and explicit ARC/ORC selection without overriding Nim's default memory manager.
- Added non-destructive first-run generation of `tests/.otter/config.toml` and `config.css`, a runnable Test UI catalog example, and detailed README guidance for parent setup, flag flow, process isolation, and WebAssembly SIMD.
- Added wildcard safe defaults, separate compile/run timing, horizontally scrollable version tabs, and repeated-click card deselection.

Features (In Progress):
- Convention follow-up (see docs/self-review.md): 131 naming
  candidates; 232 nesting sites at depth 3+ (199 triple, 33 at depth 4); a seam
  in code_stats/state_writes.nim; six oversized files; 42 embedded-language
  strings (webui HTML in app.js); nine exported routines with no caller in the
  workspace, awaiting an owner decision.
- Broader parent-repo integration patterns beyond single-file auto-wrapping.
- Deeper sample-object generation for harder Nim types and more private-function cases.
- Keep extending parent-repo test metadata and runtime flag coverage as new suites are adopted.

Notes:
- The updated compiler also exposed incorrect implicit-result values in trace
  logs. Explicit value capture before finally fixes the ordering; statement
  bodies keep their control flow. Expanded integration checks pass in both modes.
- Nim 2.4.0 exposed an existing machine-code test assumption about optimized
  source locations. The test now keeps the constant-time sample strict and uses
  a fixed regression fixture to require reporting a secret added branch. No
  production machine-code findings were suppressed or changed.
- Latest follow-up: 30 deeply nested sites and 10 naming candidates removed without
  changing checker thresholds. Remaining findings are explicit in docs/self-review.md.
- Follow-up validation: 20 programs / 275 unittest cases plus shell regressions;
  expanded statistical tests also pass in release mode. Existing probability
  models and valid-input results are preserved within numerical tolerance.
- Latest review: Otter's own heuristics produced false positives, and the build hook
  could report success using a stale binary. Both reliability problems were fixed
  with regression coverage. See docs/self-review.md for candidate-by-candidate
  interpretation, remaining work, and reproduction commands.
- Initial review validation (2026-10-29): 20 test programs / 263 unittest cases
  plus shell-hook regressions;
  matching release builds and CLI/WebUI builds. An isolated copy built and ran
  evaluation/statistics with pinned direct dependencies and no sibling repositories.
- The full convention gate is not clean: nesting, layout, naming, and known detector
  limitations are retained explicitly. Windows runtime and browser interactions
  were not exercised in this Linux session.

- Last change/problem: `ct` first reported four leaks in Tyr's sboxCt that
  were not there. gcc keeps a loop counter in rdx across a call to a
  routine it knows leaves rdx alone; reading every call as "all scratch
  registers become secret" marked the counter. Then the allocator on an
  error path looked like it handed back a secret pointer.
- Fix attempts: per-callee summaries - the registers a routine really
  writes, and which arguments reach rax, found by the same walk one
  argument at a time (lazy, cached, cautious on call loops). Worked: the
  false findings are gone, the three samples still answer right. Still
  open: one shared "other memory" mark (see Issue Playbook), and s* marks
  public fields of a secret object.

- Last change/problem (2026-10-30, Otter on Otter): the gate reported six
  placeholders in the test suite, and a first look at the import check reported
  279 unused imports. Both were Otter's own errors: fixture text in strings
  read as code, and a text match that ignored exported names. Fixes: parser
  blanks triple-quoted lines, and the import check reads local exports. Each
  fix has a regression test, and the new tests fail on the code from before.
  Open: the layout hint cannot move `isFunctionStartLine` because Nim needs
  declaration order; the check should respect it.

## 2026-11-30: conservative default-value suggestion

`nim-check.sh` now spots the narrow case where a typed, single-variable `var`
is followed (ignoring blank/comment lines) by its same-indent, single-line
assignment. It prints the candidate initializer as a review suggestion and
never rewrites source. Branch-aware first-write analysis remains open. The
README documents the checker boundary.

## 2026-12-03 graph canvas

The WebUI arranges visible calls left to right and labels inferred I/O using parsed
call names. Selection shows direct callees, including hidden helpers. Card layout
measures wrapped content before routing edges. A headless Chromium fixture covered
helper filtering, I/O placement, comments, scrollable callee rows, and tall cards.

Folder and protocol-module selection now drives a bounded graph overview.
Cross-module links open the corresponding module. Source-backed snapshots
preserve repeated call sites in the expanded list, with branch headings and
callee documentation. Card and wire renders replace their completed fragments
together within each layer.

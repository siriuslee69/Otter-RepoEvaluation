# Otter-RepoEvaluation

## Installation

NixOS: enter a shell with the compiler and checking tools, then build the CLI.

```sh
nix-shell -p nim git gcc binutils
git clone --recurse-submodules https://github.com/siriuslee69/Otter-RepoEvaluation.git
cd Otter-RepoEvaluation
nimble install --depsOnly --yes
nimble buildCli
./bin/otter-repo-graph stats .
```

Windows 11: install Nim 2 or later with its C compiler and Git, then run:

```powershell
git clone --recurse-submodules https://github.com/siriuslee69/Otter-RepoEvaluation.git
cd Otter-RepoEvaluation
nimble install --depsOnly --yes
nimble buildCli
.\bin\otter-repo-graph.exe stats .
```

Existing checkouts need `git submodule update --init --recursive`.
The shell hooks need Bash, Git, awk, sha256sum, and GNU core utilities. They read their JSON with `nqa`, which `nqa-build.sh` compiles from the Null-QueryAPIs repository beside this one. The machine-code
`ct` check currently needs Linux/x86-64 and `objdump`; ordinary source statistics
use the Nim CLI on either platform.

Project metadata and build switches live in [configs/default.toml](configs/default.toml).
Leave its timing and tracing switches off for ordinary builds. Enable them from
the compiler command line when needed, for example `nim c -d:otterTiming app.nim`.
Test UI settings are separate: Otter creates `evaluation/tests/.otter/config.toml`
and `config.css` on first discovery. Those files control the test window and jobs.

## What Otter does

Compile-time timing instrumentation, debug tracing, and interactive Nim repo graph analysis.

Otter reads a repository, connects routines to their callers, and reports what
the source shows. A finding is a candidate to inspect. The review of Otter itself,
including confirmed problems and remaining work, is in [docs/self-review.md](docs/self-review.md).

## Purpose
- Let a parent repo enable function timing with `-d:otterTiming`.
- Auto-wrap plain Nim files with `otter-nim` for crash tracing and timing without hand edits.
- Parse Nim repos into function graphs with roles, comments, sockets, and helper-grouped orchestrators.
- Run best-effort sample calls against selected functions to inspect output.
- Compare algorithm runtimes and evaluate binary streams with the built-in statistical suite.
- Expose the graph through a Nim WebUI shell and a VS Code webview that can hand queued notes to the Codex extension.
- Discover `.otterUiTest` routines and run each selected test in an isolated compiler/worker process from a test WebUI.
- Measure a whole repository: per-file routine lengths, blocks inside blocks, declared roles, and how much of the tree the tests actually reach.

## Main Workflows

### 1. Instrument a repo or file
1. Import `otter_repo_evaluation`.
2. Wrap routines with `otterInstrument:` or attach `.otterTimed.`, `.otterInstrument.`, or `.otterBench.`.
3. Run with `-d:otterTiming`.
4. Read `build/otter_timings.log`.

For a plain Nim file:

```sh
nimble buildNimCli
./bin/otter-nim c -r my_file.nim
```

### 2. Analyze a repo graph

```sh
nimble buildCli
./bin/otter-repo-graph snapshot .
./bin/otter-repo-graph artifacts .
./bin/otter-repo-graph run . 'src/protocols/foo::bar:42'
```

### 3. Measure a repository

```sh
nimble stats                      # the summary, on this repository
nimble statsjson                  # the whole shape, to evaluation/statistics
./bin/otter-repo-graph stats <dir>
./bin/otter-repo-graph stats <dir> --json
```

### Keep agent reports from repeating

The shared agent checks keep a finding log in the repository they check:

```sh
tools/agent_hooks/nim-check.sh src/protocols/example.nim
tools/agent_hooks/otter-gate.sh --force .
```

The single-file `nim-check.sh` also suggests an initializer when a typed
single-variable declaration is immediately followed (ignoring blank/comment
lines) by a same-indent, single-line assignment. This is a review candidate,
not an automatic rewrite; the checker deliberately does not infer defaults
across branches, multi-line expressions, or intervening code.

New report lines are printed and added to `.otter/reported-findings.log` in
that repository. Later runs leave already recorded lines out of the report.
When a finding points to source code, Otter matches the file, source line text,
and diagnostic, so moving the line does not make the same result appear new.

A new finding is printed under its heading and rule, with its detail lines
(the `->` suggestion) beneath it, so it still reads on its own:

```
[LAYOUT] 3 place(s) where the order of a file is not helping ...
  Rule: a routine belongs beside the thing that uses it, ...
  src/net/session.nim:706  SEAM — only 12 of the 36 routine(s) above ...
      -> cut at line 706: 36 routine(s) and about 576 lines above, ...
```

The heading is context, not a finding: its counts change on every run, so it
is never logged. A detail line is never printed without its finding.

The log is local to the checked repository. Remove one row to show that result
again, or delete the file to start with an empty log. Set
`OTTER_REPORT_LOG=off` to print every finding without using a log. Set
`OTTER_REPORT_LOG=path` to store it at a different path; a relative path is
resolved from the checked repository root.

```
Files: 61   Lines: 10457
Routines: 412   average 18.5 lines
Templates: 15   macros: 5   template calls: 654
Nesting: 326 double, 88 triple, 58 deeper
Nested routines: 165 (165 outside math)
Input handlers: 3   truth states: 27   math: 0
Tests: 43 (4 with a declared kind)
Untested routines: 182 of 412
Edge-case cover: 99   benchmark cover: 8
Never called: 42
```

From code, one call answers everything a window needs to draw:

```nim
import otter_repo_evaluation
var s: ProjectStats = analyzeProject(".")
for line in summaryLines(s):
  echo line
```

| field | what it holds |
|---|---|
| `files` | one `FileStat` per file: length, routine count, average routine length, a health band, a size band, input handlers, templates, nesting, untested routines |
| `nest` | template uses, double / triple / deeper sites, nested routines split by whether they are math, the lines inside each last layer, and the worst sites by name and line |
| `tests` | routines by how many tests reach them (0, 1, 2, 3, 4, 5+), and how many are reached by an edge case, a benchmark, a regression, or a bugfix test |
| `roles` | what each routine declared itself to be, tallied, with `undeclared` counted as its own finding |
| `unused` | routines nothing calls and no test reaches |

A routine counts as tested when a test calls it **or calls something
that calls it**: the walk follows the call graph, so a helper three
calls down is not reported as untested.

Nesting means a block inside another block. `else`, `elif`, `of`,
`except` and `finally` carry on a block that is already open and never
add a level of their own, and a routine written inside another one
starts with a clean stack — so pulling an inline proc out of a loop
removes the nesting instead of hiding it.

### 4. Say what a test is for

Tests carry `testKind`, from the shared pragma file:

```nim
proc wideRange() {.testKind: tkEdgeCase, covers: "parseWidth".} = …
```

`test "…"` is a call to a template, so no pragma can be hung on it.
The kind goes on the line above instead, in the same words:

```nim
# {.testKind: tkEdgeCase.}
test "an empty list is refused":
  check mean(@[]) == 0
```

The kinds are `tkUnit`, `tkEdgeCase`, `tkBenchmark`, `tkRegression`,
`tkBugfix`, `tkIntegration`, `tkFuzz`, `tkSmoke`, `tkProperty`, and
`tkOther`. A declared kind always wins; the wording is only read when
there is none, and `declaredKinds` says how many were declared so a
guess is never mistaken for a promise.

The pragmas themselves come from
`Rune-Pragmas/meta/runePragmas.nim`, one shared file that repositories
import. Otter reads those names out of whatever tree it is pointed at,
so a repository that renames them drops out of every chart.

### 5. Open the interactive UI

```sh
nimble buildWebui
./bin/otter-repo-graph-webui
```

Use the folder picker on the left to open a source, evaluation, or tools
subtree containing Nim routines. Under `src/protocols`, modules with the same
path across dependency levels share one entry. The default overview shows up
to 30 procedures and 30 call connections, prioritizing meta-orchestrators and
orchestrators. Click a dashed module node to follow a cross-module call.

Click a procedure to toggle its scrollable list of resolved calls. Repeated
calls appear in source order, with condition headings for branches. Hover a
call to read the callee’s comments, or hover a bottom-edge glyph to read its
label.

VS Code extension source lives in `src/clients/vscode_extension/`.
Open that folder in VS Code and run the `Otter Repo Graph: Open` command.

### 6. Open the pragma-driven test UI

The runnable annotation example lives at
[`examples/test_ui_catalog.nim`](examples/test_ui_catalog.nim). A parent
repository places the same kind of file below its own `evaluation/tests/` directory.

Minimal parent layout:

```text
my-project/
|-- src/
|-- evaluation/
|   `-- tests/
|       `-- test_otter_catalog.nim
|-- submodules/
|   `-- Otter-RepoEvaluation/
|-- config.nims
`-- my_project.nimble
```

Add Otter's source directory to `config.nims`:

```nim
import std/os

var
  repoRoot = thisDir()
  otterSrc = joinPath(repoRoot, "submodules", "Otter-RepoEvaluation", "src")

if dirExists(otterSrc):
  switch("path", otterSrc.replace('\\', '/'))
```

Annotate zero-argument routines in `evaluation/tests/test_otter_catalog.nim`:

```nim
import std/unittest
import otter_repo_evaluation

proc vectorV1*() {.otterUiTest: ("Vector check", "Crypto",
    "functional, vectors", "Version 1").} =
  check 2 + 2 == 4

proc vectorV2*() {.otterUiTest: ("Vector check", "Crypto",
    "functional, vectors, wasm", "wasm").} =
  check 3 + 3 == 6

proc parserSmoke*() {.otterUiTest: ("Parser smoke", "Core",
    "functional, parser", "").} =
  check @[1, 2, 3].len == 3
```

The parent Nimble file needs two small tasks. The executable can be built from
Otter's source because it discovers the parent repository at runtime:

```nim
import std/os

proc otterRoot(): string =
  result = joinPath(getCurrentDir(), "submodules", "Otter-RepoEvaluation")

proc testUiPath(): string =
  result = joinPath(getCurrentDir(), "build", "otter-test-ui")

task buildTestUi, "Build the Otter Test UI":
  mkDir("build")
  exec "nim c --path:" & quoteShell(joinPath(otterRoot(), "src")) &
    " --out:" & quoteShell(testUiPath()) & " " &
    quoteShell(joinPath(otterRoot(), "src", "clients", "test_ui", "app.nim"))

task testUi, "Open the Otter Test UI":
  exec "nimble buildTestUi -y"
  exec quoteShell(testUiPath()) & " --repo-root:" & quoteShell(getCurrentDir())
```

Run it from the parent repository:

```sh
nimble testUi
```

Otter tries renderers in this order: WebView, Vivaldi, Firefox, Brave, then
Chrome. It uses a private profile below the temporary Test UI runtime directory.

Before the catalog becomes runnable, Otter scans project `.nim`, `.nims`, and
`.nimble` files for project-controlled `defined(name)` conditions and opens an
optional flag dropdown. Selected names become validated `-d:name` compiler
arguments for every launched test. Compiler/target facts such as `windows`,
`linux`, `release`, `threads`, and `wasm32` are excluded. The Flags button in
the output bar can reopen the selector during the session.

The four metadata values are:

```text
(test panel name, menu point, comma-separated filters, version tab)
```

Tests with the same menu point and test panel name share one panel. Two or more
versions become tabs. A single version remains a plain panel without a tab.
Leave the version string empty on grouped routines to keep one tab-free panel;
running that panel launches all of its routines as separate isolated jobs.

The grouping rules are exact:

```text
same menu + same panel name + named versions -> one card with version tabs
same menu + same panel name + empty versions -> one card running all routines
different menu or panel name                -> different card
```

The conventional target labels `Native`/`native` and `WASM`/`wasm` are
normalized to lowercase `native` and `wasm`. Otter does not invent a WASM
compiler command from the label. The annotated WASM routine must call the
parent project's Emscripten helper, as Tyr does, or directly perform its WASM
compile and run steps.

Every click starts a separate worker process. That worker compiles the selected
source with `OtterUiTarget` set to the selected routine, starts one dedicated
thread for that routine, joins it, and writes its output to a log. No two tests
share one process or one thread.

The persistent runtime has three independent backend processes beside the
actual WebUI window:

```text
main supervisor
  |-> WebUI host -> relay orchestrator -> test backend -> worker process
  |        ^              ^                    ^             `-> test thread
  |        |              |                    |
  `--------+--------------+--------------------+  monitor/restart
```

The WebUI callback sends test messages only to the relay orchestrator. The
orchestrator forwards each message unchanged to the test backend. Only the test
backend discovers tests, launches workers, polls state, or stops jobs. The main
supervisor monitors and restarts both backends. Compiler errors, assertions,
explicit exits, and native crashes stay inside the disposable worker and do not
occupy or terminate the WebUI, main supervisor, relay, or test backend.

When one panel has named version tabs, its Run button executes every version in
tab order. Each version starts only after the prior version finishes. Tabs are
for inspecting individual source, result, and log details; their glyph shows
idle, running, passed, failed, or stopped state. The output bar accepts a typed
directory and provides a native folder picker. Its selected directory is passed
through the relay and test backend into every worker.

Version tabs form a horizontal scrollable flex list. They keep a fixed usable
width rather than shrinking into unreadable labels when a card has many
versions.

Each result card shows actual test run time first and compiler time second:

```text
18 ms run · 742 ms compile
```

The aggregate `durationMs` remains in job JSON for diagnostics, while
`runDurationMs` and `compileDurationMs` provide the separate phases.

### First-run configuration

On first discovery, Otter creates these paths when they are absent:

```text
evaluation/tests/.otter/
|-- config.toml
`-- config.css
```

Creation is file-by-file and non-destructive. If the directory exists, Otter
uses it. If one file exists, Otter preserves it and creates only the missing
file. Existing contents are never replaced. This also means a repository can
commit either file and let Otter generate the other one locally.

Optional project settings live beside the test files:

```text
evaluation/tests/
|-- .otter/
|   |-- config.toml
|   `-- config.css
`-- test_example.nim
```

`evaluation/tests/.otter/config.toml` supports:

```toml
title = "My Project Tests"
banner = "Choose a test and inspect its isolated result."
output_path = "evaluation/tests/.otter/results"
default_flags = ["*"]
```

`default_flags` contains desired startup selections. `"*"` asks Otter to enable
every discovered safe compiler capability supported by the current host. This
currently includes `sse2`, `avx2`, `aesni`, and `neon` where available. It
intentionally excludes third-party `has...` integrations, compiler-internal
conditions such as `sizeof_Int128`,
`gcArc`/`gcOrc`, target/test modes, debug or unsafe switches, and experimental
algorithm alternatives. Explicit names can be added beside `"*"` when a
repository deliberately wants one of those choices.

The host-sensitive SIMD names are preselected only when supported by the
current CPU. `gcArc` and `gcOrc` map to Nim's `--mm:arc` and `--mm:orc`; neither
is selected by `"*"`, and they cannot be selected together. This leaves Nim's
configured memory-manager default unchanged unless the user explicitly changes
it.

`config.css` is appended after Otter's built-in stylesheet. Its public theme is
an intentionally small set of solid colors. Otter builds gradients, transparent
surfaces, shadows, glows, hover colors, and state backgrounds from these values:

```css
:root {
  --otter-color-background: #101a21;
  --otter-color-gradient: #8a969b;
  --otter-color-surface: #0b151c;
  --otter-color-border: #8abdc9;
  --otter-color-text: #dce8ed;
  --otter-color-muted: #8ca4ae;
  --otter-color-primary: #73d7d0;
  --otter-color-secondary: #cf7ba9;
  --otter-color-success: #73d7a7;
  --otter-color-failure: #ff718b;
  --otter-color-running: #e4bd72;
}
```

The colors are grouped by role:

```text
background  <- page base, dark shadows, inactive control fills
gradient    <- far end of the page gradient, alternate glass tint
surface     <- menus, cards, hero, output bar
border      <- panel borders and background grid
text        <- main text and automatically mixed light tones
muted       <- secondary text, source paths, idle tabs
primary     <- menus, run controls, links, first background glow
secondary   <- filters, stopped state, circuit accents, second glow
success     <- passed cards, tabs, badges, and result text
failure     <- failed cards, stop controls, tabs, badges, and result text
running     <- queued/running cards, tabs, badges, and result text
```

Users only choose regular colors. They do not need to write `rgba(...)`,
transparency values, shadows, or gradient expressions. If either configuration
file was absent on first run, Otter writes the editable defaults shown above.

### Compile flag discovery

Otter scans project `.nim`, `.nims`, and `.nimble` files while excluding build,
result, Git, and submodule trees. It reads symbols from `when defined(name)` and
`elif defined(name)` conditions. The resulting names form an allowlist:

```text
source conditions -> discovered allowlist -> startup dropdown
                  -> validated selection -> worker compiler arguments
```

Unknown names sent to the backend are rejected. Built-in target/compiler facts
such as `windows`, `linux`, `release`, `threads`, and `wasm32` are not offered.
Selected ordinary names become `-d:name`. `gcArc` and `gcOrc` become
`--mm:arc` and `--mm:orc`, and the UI prevents selecting both. If neither is
selected, Otter does not add a memory-manager option and Nim keeps its normal
configured default.

For native targets, the known SIMD selections also receive required compiler
switches:

```text
sse2  -> -d:sse2  --passC:-msse2
avx2  -> -d:avx2  --passC:-mavx2 --passL:-mavx2
aesni -> -d:aesni --passC:-maes
neon  -> -d:neon
```

Configured SIMD defaults are checked against the current CPU. x86 uses CPUID
and XCR0, including operating-system AVX state support. ARM64 enables NEON by
architecture. Unsupported configured defaults remain visible but unchecked.

### Emscripten and SIMD

Emscripten can use WebAssembly SIMD. The important distinction is that
WebAssembly exposes portable 128-bit `simd128` operations. It does not expose
the host's SSE2, AVX2, AES-NI, or NEON instruction sets as interchangeable
backends:

```text
x86 native      -> SSE2 / AVX2 / AES-NI intrinsics
ARM native      -> NEON intrinsics
WebAssembly     -> WASM SIMD128 operations (`-msimd128`)
```

Enabling `-d:avx2` during an Emscripten build would select Tyr's x86 AVX2 code,
not translate that code into WASM SIMD. It can therefore fail compilation or
choose an invalid target path. Otter passes host SIMD defaults to native nested
compilers but filters `sse2`, `avx2`, `aesni`, and `neon` from Tyr's Emscripten
compiler arguments.

To use SIMD in a WASM test, the parent library needs a separate WASM SIMD128
implementation or a portability layer that emits WASM vectors, plus
`-msimd128` in the Emscripten compile/link flags. Tyr and SIMD-Nexus do not yet
provide that backend, so Tyr's WASM tabs currently use scalar WASM code rather
than pretending desktop SIMD flags are portable.

### Selecting and sharing failures

Each test panel has a checkbox and the entire card is clickable except for its
version tabs, Run button, and failure link. A plain click selects one card,
`Ctrl`/`Cmd` toggles cards, and `Shift` selects a visible range. When any cards
are selected, `Run visible` becomes `Run selected` and a Deselect button appears.
The checkbox and card use the same selection state and modifier rules. Shift
selection suppresses native text highlighting. Small highlighted copy controls
beside the test name and source path copy those values without changing selection.

Failed tests display their available failure message directly in the card.
Opening it shows a non-fullscreen dialog with the message, source path, line,
and nearby Nim code. The dialog closes with its close button, backdrop click,
or `Escape`. Plain text and JSON buttons copy a shareable report containing the
test name, menu, version, routine, message, source location, exit code, log path,
and code excerpt.

## Instrumentation Example

```nim
import otter_repo_evaluation

otterInstrument:
  proc parseInput*(s: string): int =
    var
      t: int = 0
    t = s.len
    result = t

  proc runCase*(s: string): int =
    var
      t: int = 0
    t = parseInput(s)
    result = t + 1
```

Direct pragma form:

```nim
import otter_repo_evaluation

proc parseInput*(s: string): int {.otterBench.} =
  var
    t: int = 0
  t = s.len
  result = t
```

### 2. Compare algorithms

```nim
import otter_repo_evaluation

var
  algorithms: array[1, BenchAlgo]
  results: seq[BenchResult] = @[]

algorithms[0] = BenchAlgo(name: "work", run: proc() = discard)
results = compareAlgorithms(algorithms, loops = 1000, warmup = 10)
echo formatBenchResults(results)
```

For repeated timing samples, per-operation medians, and throughput:

```nim
algorithms[0].bytesPerOp = 64
var stable = compareAlgorithmsStable(algorithms, loops = 1000,
  warmup = 100, samples = 9)
echo formatStableBenchResults(stable)
```

For a practical parameter preset and the lower-cost core statistical diagnostics:

```nim
var params = nistParamsForBits(bytes.len * 8)
var diagnostics = nistCoreSuiteFromBytes(bytes, params)
```

The core suite runs frequency, block frequency, runs, longest-run, matrix-rank,
spectral, approximate-entropy, serial, and both cumulative-sums diagnostics.
It is useful for deterministic engineering checks. It is not the official
multi-sequence SP 800-22 process and must not be treated as a security proof.

For fixed-versus-random timing leakage measurements:

```nim
var timing = welchTimingLeakage("encrypt", fixedSamples, randomSamples,
  threshold = 4.5)
```

The result contains first- and second-order Welch t-statistics. For repeated
statistical windows, `evaluateFailureProportion` compares the observed failure
rate with an alpha-centered normal bound. Packed `gf2Rank` and `gf2Nullity`
support linear-invariant certificates over bit matrices.

The benchmark and NIST-style statistical evaluation protocols live inside
Otter. They have no Sigma package or submodule dependency.

╭⟢ Asking one question at a time 🌊

The `stats` command measures everything and says a lot. Most of the
time the question is smaller than that, and asking it small is what
keeps the answer readable. Each command below answers one question and
prints nothing else. Every one of them also takes `--json`.

**Def. 1: a *finding*** is one thing a command noticed, in one place,
that somebody may want to do something about.

**Def. 2: a *chain*** is a list of routine names written with arrows -
`seal -> gcmSeal -> init` - meaning the first calls the second, which
calls the third. Chains are read left to right, nearest first.

### Before changing a routine: what can it reach

```sh
./bin/otter-repo-graph blast <dir> <name> [--callers:n] [--feeders:m]
```

Two directions, with their own depths, because they answer different
questions. `n` is how far **up** through callers; `m` is how far
**down** into the arguments handed in.

```
myfunc(t(), x(a(b())))     m = 1  ->  t, x
                           m = 2  ->  t, x, a
                           m = 3  ->  t, x, a, b
```

Going up is worth more, so `n = 2, m = 1` is the default. Two mistakes
this is meant to stop: cleaning a value a caller already cleaned, and
guessing the range of a parameter that only ever receives 0, 1 and 2.

### When a test fails: where do the values go wrong

```sh
otter-repo-graph trace <dir> <testFile> [--keep] [--timeout:SEC]
```

Runs one test with **every routine under `src/` traced**: each call with
its arguments, its result, and its `var` parameters as they leave (a
routine's outputs), indented by depth. Nothing in the project is changed:

```
  <parent>/<repo>/                  the project, untouched
  <parent>/<repo>__otter_trace/     a copy beside it (so ../Sibling paths work):
     src/ evaluation/ tests/ configs/ and every top-level file: copied,
     every src module wrapped in otterTraceFile(...)
     other folders (submodules, data): linked, only read
     .otter-trace-copy                 marker - the only kind of folder trace deletes
```

Example 1: the Kyber cached-multiply bug (a missing final reduction):

```
[trace] > polyvecBaseMulAccMontgomery            the working twin
[trace]   > polyReduce  r=(coeffs: [575, -1657, 1140, 1778, ...
[trace]   < polyReduce  r=(coeffs: [575, -1657, 1140, -1551, ...   <- reduced here
[trace] < polyvecBaseMulAccMontgomery
[trace] > polyvecBaseMulAccMontgomeryCached      the broken one
[trace] < polyvecBaseMulAccMontgomeryCached      <- no polyReduce inside
```

What is traced and what is not, and why:

```
  traced                      left alone
  --------------------------  -----------------------------------------------
  proc func method converter  template macro iterator (no body to wrap once)
  generic routines            routines run at compile time (when nimvm)
  {.raises: [].} routines     compileTime / importc / exportc routines
  (try/finally, no except)    parameters named "_"
```

The first 8 calls of each routine are shown, then only counted; the last
line lists how often each routine ran. Built with `-d:otterTrace`;
without it `otterTraceFile` returns the code unchanged.

Implicit return values are assigned before the exit trace runs. Explicit
`result` assignments and `return` statements keep their control flow, and a
routine body is evaluated once. This also applies to generic and inferred types.

### Before writing a call: how can it end

```sh
./bin/otter-repo-graph yields <dir> <name>
```

A signature names one of the answers. This names the rest.

```
loadWidth  src/config.nim:32
  yields on success: int
  can end with:
    RangeDefect     loadWidth                              [a defect]
    IOError         loadWidth -> readRaw -> readFile       [library]
    ValueError      loadWidth -> parseWidth -> parseInt    [library]
```

The important line is the one that is not an exception at all:

```
    doAssert        seal -> gcmSeal -> check   STOPS THE PROGRAM
```

An exception three levels down can be caught here. A `quit` or a
failed `doAssert` three levels down cannot be caught anywhere, so
those are listed on their own in `stats --json` under `aborts`.

### Before adding a writer: who else changes this

```sh
./bin/otter-repo-graph state <dir> [typeName]
```

```
Feed  (truth_state)  src/feed.nim:15   5 entrie(s)
    entry         replaced by         folded by     read by
    price         ingest, resample                  render     ! overwrite
    volume        ingest              accumulate    render
    lastSeen      ingest, resample                             ! never read
```

**Def. 3: a *blind write*** replaces an entry without reading it
first - `S.price = p`. **Def. 4: a *folding write*** reads it and puts
it back changed - `S.volume = S.volume + 1`, `S.rows.add(row)`. Only
two blind writes can lose information; a folding write carries the
other's work forward.

A loss is proven rather than guessed. Two blind writers are a shape,
not a bug, so a **witness** is looked for - a routine calling one and
then the other with nothing between them that reads the entry:

```
  ! Feed.price - ingest and resample each replace it without reading it first.
    runFeed calls ingest (src/feed.nim:60) then resample (:61) and nothing
    reads price in between, so what ingest stored is gone.
```

If only the newest value matters - a live feed where older readings
are meant to fall on the floor - say so on the entry and it stops
being reported:

```nim
type Feed = object
  ticker*: string   ## otter:latest
```

### Before saying a change is finished: what did it do

```sh
./bin/otter-repo-graph diff <dir> [rev]
```

Measures the tree once and lets the diff decide which part of the
answer is yours.

```
what changed   working tree vs HEAD
  4 file(s), 9 hunk(s), +212 -38 lines

  on lines you changed
    NESTING        parseFrame is 4 blocks deep (if)
                   src/net/client.nim:88   otter-repo-graph stats . --json   (.nest.sites)

  what you may have cut off
    DEAD CODE      you removed the last call to oldParse
                   src/legacy.nim:12   otter-repo-graph blast . oldParse

  what the changed routines reach
    parseFrame            6 caller(s) within 2 hop(s): handshake, session, runLoop

  read these first
    src/net/client.nim                            2 on your lines, 1 nearby
```

`git diff --unified=0` names the lines that moved, so a finding on one
of them is yours, a finding elsewhere in a file you touched is worth a
glance, and the rest is the repository rather than the change. Nothing
is checked out, stashed, reset or unpacked, so this is safe to run on
a folder somebody is in the middle of editing. ʕ•́ᴥ•̀ʔっ♡

Every finding carries **the command that found it**, because a reader
who has to work out how to look again mostly does not look again.

One measurement cannot notice a finding the change caused somewhere
else. The commonest of those is caught anyway, and without a second
tree: the lines a change *removes* name what they called, so any of
those names that nothing calls any more is a routine just orphaned -
usually in a file the author never opened. `--out:FILE` writes the
whole answer as JSON.

### Two more

```sh
./bin/otter-repo-graph ui <dir>       # how many clicks to each control
```

Counts, for every button, input, select and link of a front end, how
many things a person must open first. It reads text, not a running
page, so it can show a priority inversion but cannot promise there is
not one it missed. Controls reachable only by a key are counted apart:
nothing hides them, but somebody who does not know the key cannot
reach them at all.

Routine families, embedded code and layout have no command of their
own; all three appear in `stats` and in the gate script. A **family**
is a group of routines that are one routine with a knob on it.
**Embedded code** is a string holding another language - the report
names which, because a comment written on those lines has to be
written the way *that* language writes one.

### Kinds: are these types one type? 🧩

```sh
./bin/otter-repo-graph kinds <dir>                    # KINDS, MIRRORS, ANSWER SHAPES
./bin/otter-repo-graph kinds <dir> --why TypeA TypeB  # the score of two types
./bin/otter-repo-graph kinds <dir> --near Type        # the ten closest types
./bin/otter-repo-graph kinds <dir> --layout           # also: same byte widths
./bin/otter-repo-graph kinds A B C                    # across repositories
./bin/otter-repo-graph kinds A B --against C D        # only A,B against C,D
./bin/otter-repo-graph words <dir>... [--unknown]     # the words names are made of
```

**Def. K1 (kind group).** Types that hold the same fields and want to be
one type: one generic, or one type with a `kind` enum.

Step 1, a score from 0 to 100 for every pair of types. The fields decide;
the rest only tips a close call:

```text
  signal  weight  counted as
  ──────  ──────  ─────────────────────────────────────────────────────
  fields   0.6    shared (name, type) pairs; or shared types alone, when
                  3+ match and at least one name is shared. Names are read
                  in canonical words (Def. K2): `addr` and `address` are one
                  name. Same name, other type: 0.8 when both types have the
                  same byte width (uint8 / int8), else 0.5
  name     0.15   kin of the name words (Def. K2), repo prefix (Ame, Dac)
                  left out; a kin last word (Result, Shard) counts more; two
                  names that differ in ONE alternative word (Def. K3) are 0.9+
  use      0.15   the same verbs in the routines named after them
                  (encodeX / encodeY); two decoders 80%+ alike
  role     0.1    the same role pragma
```

A signal that cannot be measured is left out, not counted as 0. The score
is halved for:

```text
  two byte layouts    the decoders (6+ lines) differ, or both types are wire
                      records (an encoder AND a decoder each) sharing under
                      3 in 4 fields: Tls13ClientHello / Tls13ServerHello
  two roles           one routine takes both side by side
                      (`issue(a: AuthorityKey, i: IdentityKey)`): merged, they
                      could be swapped and still compile
```

Groups are joined when their mean score is 60 or more. A kind or case
group needs two shared fields; small types (under 4 fields) that share
only their field TYPES need kin names too.

Step 2, how they differ decides the fix:

```text
  shape     how the members differ                  write instead
  ────────  ──────────────────────────────────────  ─────────────────────
  same      nothing                                 one type
  renamed   field names only                        one type
  generic   one field's type, the rest shared       X[T]
  retyped   the same names and byte widths, only    X[T], and a routine
              the number types differ (6 x uint8      that converts when
              vs 6 x int8)                            both are needed
  kind      a shared core, each adds 0 to 2         one type + kind enum
  case      a shared core, each adds 3 or more      a `case kind` object
  view      one is the other minus its secrets      keep both; one routine
                                                      strips (reported only
                                                      while none does)
  array     3+ fields of one type, named after      array[Enum, T]
              the kinds of another group
```

A group whose shared fields are `ok: bool` and `err: string` is told to use
the workspace's own shapes: `Answer[T]` from Fylgia-Utils, or the
`(ok, err)` pair when nothing else is handed back.

Example 1 (Bifrost, 2026-12-06):

```text
  99  same  Tls13ClientOutput, Tls13ServerOutput
      ...; names differ in one word: client|server
      -> one type Tls13Output; the others go
  81  generic  Tls13RecordResult, Tls13HandshakeResult, ProtocolStreamFrameResult, ...
      -> one Answer[T] (Fylgia protocols/containers/answer); the value goes in `value`
```

A type that is its own on purpose says so: `# otter: kind keep <reason>`,
on its line or the line above. Fixtures: `examples/kinds/ame_dac_shape`.

**Same bytes, other meaning (`--layout`).** Two types with the same number
of fields and the same byte widths in the same order, but unrelated names,
are listed only on request, never in the gate. A type is what its fields
MEAN: merging `DiskCounters {reads, writes, errors: uint32}` with
`WindowBox {width, height, depth: int32}` would add a kind that every
reader has to branch on and hide which one a value is. It pays only when
the fields also mean the same (that is the `retyped` shape above) or when
one codec could write both wire records.

#### Word kin 🌿

**Def. K2 (kin).** How near two name words are, 0 to 1, from the table in
`src/protocols/code_stats/word_kin.nim`. One group per line: a head word,
then each member with its closeness to the head:

```text
  answer      result 1, res .9, outcome .9, ret .7, reply .6
  address     addr 1, endpoint .9, url .7, uri .7, host .7, target .7, ...

  1.0  the same meaning, a short form or a plural     err = error
  0.9  used for the same thing nearly always         outcome ~ result
  0.8  used for the same thing often                 count ~ length
  0.7  related; the same thing in some code bases    host ~ address
  0.6  loosely related                               policy ~ config

  kin(a, b) = 1 when equal (plural cut off), else the best product of the
              two closenesses in a shared group:  kin(outcome, res) = 0.81
```

**Def. K3 (alternatives).** Words that name two KINDS of one thing:
`client server`, `tcp udp dac tls`, `encrypt decrypt`, `need offer`. They
are not kin, but two names that differ in exactly one such word are strong
evidence of one type with a kind.

Where the table comes from: every type, field and routine name in 217
repositories of the workspace (161 602 names, 9 400 different words), split
at capital letters. The groups used most (uses in source names, 2026-12-06):

```text
  uses  group        words seen
  ────  ───────────  ──────────────────────────────────────────────
  8312  identifier   key id name serial identifier ident uuid uid
  5452  create       build init new gen create generate make spawn
  5408  data         byte data raw payload body buffer content buf blob
  5283  write        set store send write save put push commit flush
  4294  read         get read load find fetch take pull receive lookup
  3350  packet       block record frame chunk part packet segment shard
  3270  check        verify require ensure check validate test guard
  2917  state        state mode step status stage phase condition
  2910  parse        parse decode unpack scan deserialize
  2604  index        at index slot cursor offset position pos idx
```

To keep it current: `words ../*/ --unknown` lists the frequent words that
are in no group yet; add a word to the group it belongs to, with its
closeness.

#### Mirrors: two files, one walk 🪞

**Def. K4 (mirror).** Two files whose routines pair up by name, equal or
equal but for one word, with bodies alike line by line or by the routines
they call. The fix: one walk that takes a link (the few routines that
differ); each side keeps only its link.

```text
  MIRRORS - 1 pair(s) of files that are one walk written twice
    52  src/protocols/ame/level3/handshake_dac.nim  <->  ..._tcp.nim   swap dac|tcp
        4 paired, coverage 76%, agreement 69%: ...
        -> one walk over a link: the 4 shared steps become one generic routine
```

That is Bifrost before 2026-12-06. A pair counts from 60% agreement, or
from 35% when the FILE names carry the same swapped word as the routines
(two walks of one protocol written by hand agree less line by line).
Fixture: `examples/mirrors/carrier_shape`.

#### Answer shapes: `(ok, X, err)` by hand ✋

`Answer[T]` (Fylgia-Utils) is the one shape for "did it work, and what came
back". KINDS cannot see an inline `tuple[ok: bool, link: Link, err: string]`
(it has no name), so ANSWER SHAPES reads them from the text, beside declared
objects with `ok` and `err`:

```text
  beside ok and err   fix
  ──────────────────  ─────────────────────────────────────────────
  nothing             the (ok, err) pair (an inline one already is)
  one field x: T      Answer[T]
  two or more         Answer[O], O an object holding them
```

#### Stamps: routines that differ only in a few words ⟡

**Def. (stamp).** A group of routines in one file whose words are the same one after the
other, except in a few places. **Def. (hole).** Such a place, with the words that stand in it.

```text
  proc needLocal(S: var Session, source: var Session,    name: string): Outcome = ...
  proc needRemote(S: var Session, source: var NebelLink, name: string): Outcome = ...
                                              ^^^^^^^^^ the only hole: a type
```

```text
  what stands in the holes          STAMPS says   write instead
  ────────────────────────────────  ────────────  ─────────────────────────────────────────
  nothing differs but the name      same          one routine
  only values: 1, "default"         parameter     one routine that takes the value
  only types                        generic       proc need*[T: Session | NebelLink](...)
  names of other routines too       template      a template with backticks, see below
```

A template can put a NAME together. Between backticks its parameters are replaced, and what
stands beside them is joined on. This is Nim itself; no macro is needed:

```nim
template kemCalls*(kem, lib: untyped) =
  proc `kem AmeSeal`*(k: seq[byte]): Sealed = lib.seal(k)
  proc `kem AmeOpen`*(k, c: seq[byte]): seq[byte] = lib.open(k, c)

kemCalls(hqc, tyr_hqc)       # writes hqcAmeSeal and hqcAmeOpen
kemCalls(frodo, tyr_frodo)   # writes frodoAmeSeal and frodoAmeOpen
```

```sh
./bin/otter-repo-graph stamps <repo>                 # both lists: STAMPS and EMPTY MEANS OK
./bin/otter-repo-graph fix stamps <repo> [--write]   # rewrites groups that are a clean template
```

`fix stamps` compiles every file it changed. A file with a new compiler error is put back as it
was and listed as LEFT. `same`, `parameter` and `generic` are only reported: the callers have to
change too, and which name stays is a person's choice. Small groups are left out: a stamp counts
when it saves 6 lines (8 for a pair) and at most a third of its places differ.

#### Empty means ok: a text that is "" when all went well

EMPTY MEANS OK names routines that DO something and hand back a `string` that is empty on
success. `if send(x).len == 0` reads like a failure. They hand back `Outcome` instead:
`succeeded()` or `failed("why")`. Routines that only look (`...Error`, `...Problem`, `check...`)
are left alone: there the text is the answer.

#### Fixing them: `fix answers`, `fix exits` and `fix decls` 🔧

Some findings have exactly one right answer. Typing that answer in by hand,
file after file, costs an agent hours and teaches nothing. Otter does it.

```sh
git commit -am "before fix answers"          # the rewrite is undone with git checkout .
./bin/otter-repo-graph fix answers <repo>            # dry run: what would change
./bin/otter-repo-graph fix answers <repo> --write    # rewrite, then let nim check point
./bin/otter-repo-graph fix exits <repo> --write      # if not x.ok: return refuse(x.err) -> x.orReturn
./bin/otter-repo-graph fix decls <file|folder> --write
```

`fix answers` works in two halves:

```text
  half          what it does                                   module
  ────────────  ─────────────────────────────────────────────  ────────────────────
  1. the text   every tuple[ok: bool, x: T, err: string] in    answer_fix.nim
                src/ that is a routine's return type, a
                variable's, a parameter's or an alias
                becomes Answer[T]; inside the routine:
                  (ok: false, x: @[], err: "why") -> refuse[T]("why")
                  (ok: true,  x: v,   err: "")    -> answer(v)
                  result.x                         -> result.value
                readers in other files, by routine name
  2. compiler   `nim check` on every file that changed or      answer_fix_loop.nim
                names a rewritten routine, side by side, and
                each error it knows is answered, up to 6 rounds:
                  undeclared field 'x' ... Answer   -> .value
                  undeclared 'Answer' / 'answer'    -> the import
                  a tuple where Answer is wanted    -> the Answer form,
                                                       or fromTuple(call)
                  an Answer where a tuple is held   -> the holder too
                  answer(v) of the wrong type       -> answer[T](v)
                  a callback whose proc type changed -> its return type too
                then the same readers in README.md and docs/*.md
```

Errors that were there before the run are checked first and not counted. What
is left is printed as `LEFT - file:line  message`: those places need a person.

Example 3: three repositories, 2026-12-08, bottom first (each one's pin moved
before the next was run):

```text
  repo     tuples  files  readers  mismatches  left for a person      suites after
  ───────  ──────  ─────  ───────  ──────────  ─────────────────────  ────────────────
  Bifrost      92     59      155          55  1 (a soak file built   1033 OK, 0 failed
                                                 with --threads:on)
  Geist       192     81      261         115  4 (NullOpen belongs    533 OK, 0 failed
                                                 to Null-QueryAPIs)
  Nebel       295    102      625         270  5 (a block tuple, a    451 + 86 + 12 OK
                                                 parameter named
                                                 refuse)
```

Each run took 3 to 15 minutes, nearly all of it `nim check`. Every place left
for a person in these runs became a rule of the loop, except the three named.

`fromTuple` (Fylgia, protocols/containers/answer) is the bridge to a routine
that still answers a tuple, usually one in another repository that was not
rewritten yet. When that repository changes, `fromTuple` of an Answer hands it
back unchanged, so nothing breaks.

`fix decls` answers the declaration findings of nim-check.sh: a start value for
every `var` (0, "", @[], nil, default(T)), `let` -> `var` inside routines (a
module-level `let` stays: a module-level `var` is not gcsafe), and single `var`
lines in a row -> one block. nim-check.sh names the command under its findings.

#### Across repositories 🌉

`kinds A B C` reads each repository on its own thread (Fylgia's
`parallelMap`) and compares only pairs from two different repositories;
`kinds A B --against C D` only pairs with one side in A, B and the other in
C, D. It prints KINDS, MIRRORS, TWINS ACROSS (one routine written in two
repositories: the same body by lines AND by calls, names equal or kin) and
the answer-shape count per repository. Four repositories (Bifrost, Nebel,
Geist, Fylgia: 583 types, 4 562 routines) take 1.7 s; `words` over 217
repositories takes 6 s. Fixtures: `examples/across/{lower,upper}_repo`.

### Continuity: does a press take its own button along? 🪟

```sh
./bin/otter-repo-graph continuity <dir> [--json]   # exit 1 when one does
./bin/otter-repo-graph regions <dir> [--finger] [--json]   # large places where the wheel, a button or a swipe does nothing
```

Agent-Conventions/UI.md, "Continuity: nothing teleports", asks that a press
which changes the view keeps the pressed thing on screen and makes room
around it. A user who presses a button and sees that button vanish with
everything else has been moved to a new place and has to look around again.
This command finds the one sign of that which source text shows.

**Def. 1 (press).** A click handler: `addEventListener('click', ...)`,
`.onclick = ...`, `onclick="..."` (web), `proc clicked()` (owlkettle).
**Def. 2 (big).** A thing that holds 12 or more elements (web) or widgets
(owlkettle). Twelve is a column of a menu; a small note stays under it.
**Def. 3 (teleport).** A press hides a big thing, its own button is inside
that thing, the button was on screen when the page opened, and something else
takes the room.

```text
  press ──▶ hides something BIG? ──no──▶ not asked again
               │yes
               ▼
  is the pressed button inside it?
     │no                     │yes
     ▼                       ▼
   stays          on screen at the start, and something else takes the room?
   (a tab bar,         │no                         │yes
    a frame)           ▼                           ▼
                  returns / closes / small       GOES  = teleport
                  (Back, a close button,
                   a small note)
```

```text
  continuity: 12 press(es) hide something big, 3 of them take their own button along
    continuity score 48 (stay 58, tie 45, move 44) over 9 press(es) that replace one thing with another
    TELEPORT  web/js/app.js:17  #open-settings  hides #overview
        what goes: #overview (13 elements, web/index.html:13); the button stands inside it
        takes the room: #settings
        score 23 (stay 70, tie 0, move 0)
    JUMP  web/js/app.js:22  #tab-reports  hides #overview
        score 34 (stay 64, tie 38, move 0)
    the rest: 5 stay (the frame is outside what is hidden), 2 return, 1 close, 1 small
```

**How the web is read.** The page is read as a tree of boxes (html), the
hidden classes come from the style sheets (css), and each click handler (js)
is read for what it hides and shows: `.hidden = true`, `.style.display`,
`.classList.add/remove/toggle`, `.setAttribute('hidden')`, `.remove()`, a
`forEach` that hides every `.page`, and one level of named functions with
their string argument filled in (`showPage('b')`). A script is matched only
to the pages that load it, so two copies of one example do not mix.

**How owlkettle is read.** There is no box to hide: the menu is drawn again
from a state. So the reading runs the other way round:

```text
  button "Report"  --click-->  M.view = vReport              (what a click sets)
                                    │
  menu(M):  var bare = M.view in {vReport}                    (what is drawn)
            if not bare: insert(headerBar(M))   <- false for vReport
                                    │
  headerBar holds the "Report" button  ──▶  the button goes with its view
```

`if`, `elif`, `else`, `case`/`of` and an early `return` above an `insert(...)`
are written down (`continuity_walk.nim`) and worked out with the view set to
what the click sets (`continuity_guard.nim`; three answers: true, false,
unknown). A condition on something else (a search text, a flag) is unknown and
never counts as "hidden".

**The score.** Every press that replaces one big thing with another also gets
the three metrics of UI.md 3, "Measuring continuity", each 0 to 100, and the
mean of them. The whole UI gets the mean of its presses.

```text
  metric  made of                          counted from                      weight
  ------  -------------------------------  --------------------------------  ------
  stay    kept  = 1 - old / whole screen    elements (web), widgets (owl)       0.6
          alike = what old and new share   tags, classes, colours / widget    0.4
                                             kinds, style classes, colours
  tie     joined = one colour in common    fills and edges in the .css files   0.5
          near   = boxes between them      tree distance; 1 up to 2 boxes,     0.5
                                             0 from 10
  move    seconds of a transition          css transition / animation; in      -
                                             owlkettle also Revealer, Stack,
                                             Crossfade (0.2 s when not written)
```

A part nobody could measure is left out, not counted as 0: a page with no style
sheet is not a page with no colour. A press that takes its own button along has
no tie and is capped at 39. The metrics come out as `-` when not measured.

```text
  the example, press by press                          stay  tie  move  score
  ---------------------------------------------------  ----  ---  ----  -----
  green opener, panel next to it, 0.15 s fade (web)       47   94   100     80
  green Settings in the frame, owl view with a fade       51   94   100     82
  a tab swap with a hard cut, no colour between them      64   38     0     34
  the button that is inside the view it replaces          70    0     0     23
```

`ui-check.sh` reports NO ANSWER through `tools/agent_hooks/press-check.sh`: owlkettle
buttons with a style class of their own and neither a `:hover` rule for it nor a pointer
cursor - when that class paints its own background (which covers the general hover) or the
repo has no hover at all. It found the dead order buttons of Atlas-Settings and the image
viewer's primary button; `# otter: press <why>` marks a place that is right.

`ui-check.sh` also prints a press under 50 that is no teleport as `MAYBE JUMP`:
the user keeps their button and still loses their place.

`ui-check.sh` prints known troubles of style sheets as `MAYBE CSS`, through
`tools/agent_hooks/css-check.sh`. The list and the reading of CSS live in Sindri-UI
(command `sindri css`), which must lie beside this repo; without it nothing is said.
Example: `.side.shut { transform: translateX(-100%) }` prints the grid that makes the
cell narrower instead: `grid-template-columns: 240px minmax(0, 1fr)` and `0px minmax(0, 1fr)`.

**The seed.** UI.md 8, "The seed", asks that adding to a list is an element of
the list (same box, a plus, a soft accent colour, fixed at the end where new
elements appear) and not a + in a header. `ui-check.sh` names two or more
separate add buttons as `MAYBE SEED` (a guess from the source: `<button>+</button>`,
classes and labels that say add, new or plus, owlkettle `text = "+"` or a plus
glyph, `FloatingActionButton`). It does not look at lists; it counts plus buttons.

`ui-check.sh` prints the same finding as `MAYBE TELEPORT`. It is a guess: a
login screen that gives way to the app is reported too, and may be right.

### Doors: what may a stranger's number or text do before it is checked? 🚪

```sh
./bin/otter-repo-graph doors <repo> [--json]      # exit 1 when a rule is broken
tools/agent_hooks/door-check.sh <repo>            # the same, for agents (done-check runs it)
```

Five rules from Nebel's `docs/attack_classes.md` (108 attacks, eight habits). They read the
SOURCE of `src/`, line by line, with no types. What they name is a place to look, with the
line and the reason in words:

```text
  heading         class  what it found
  --------------  -----  -----------------------------------------------------------------
  OUTSIDE NUMBER    1    a number returned by a reader (readU16, readU32Le, parseInt ...) or
                         computed from one reaches newSeq, newString, setLen, alloc, repeat,
                         sleep, a `for` bound or a `while` condition, and no `if` that refuses
                         (return, raise, continue, break) or `bounded`, `min`, `clamp` came first
  OPEN DOOR         2    a type with `tag: "doored"` is taken as `var` by a routine with no
                         `Admitted` parameter; or `admit(` is called from a routine that is not
                         tagged `door` (only in files that import Fylgia's intake)
  RE-READ           3    a parameter that holds a text or bytes is asked about (isX, validX,
                         checkX, okX, allowedX, safeX, looksLikeX) and a later call takes the
                         same parameter as it was, AND the check judged a changed
                         copy (strip, toLower, parse, decode ...; or it is not in this repo) or
                         the later call takes the format apart (parse, decode, read)
  SECRET BRANCH     4    a name that reads like a secret (mac, psk, secret, password, cookie,
                         expectedTag ...) is compared with == or !=, indexed in an `if`, or
                         looped over with a break/return inside
  NO DEADLINE       6    recv, recvFrom, recvLine, accept, acceptAddr, connect or waitForExit
                         with no word that names a time (timeout, deadline, ...Ms); `connect`
                         with three arguments, `s.recv(n, 500)` and `waitForExit(2000)` count
```

A site that is right for a reason says so on its line or the line above, and the reason is
required (three characters or more):

```nim
# otter: door deadline the socket is non-blocking; wait_readable answered first
let n = recvFrom(...)
```

The word after `door` is one of `number open reread secret deadline`. Such a site is counted
(`allowed` in the report) and not listed. `done-check.sh` turns a finding into FIX only for
a file changed in the branch; the other findings of the repo are a note with their number.
Tests, examples, benchmarks and `tools/` are not read.

What it cannot see: a number that travels through a field or a call; a secret under another
name; a wait on a socket that was made non-blocking elsewhere. Those stay with the lab runs
(`evaluation/stress`) and with review.

### Ready: may a stranger have this repository? 📦

```sh
./bin/otter-repo-graph ready <repo> [--json]      # exit 1 when there is something to do
tools/agent_hooks/ready-check.sh <repo>           # the same, for agents (done-check shows it as a note)
```

It reads the files git tracks, because those are what a stranger gets, and changes none of
them. Every heading prints how it is cleared. What the other checks say already (keys: the
gate; leftovers, pins and borders: `repo-check.sh`) is not said again.

```text
  heading        what it found
  -------------  ---------------------------------------------------------------------
  USER WORDS     text the user typed, still word for word (Def. 1 below)
  PERSONAL       a home folder with a name, an e-mail address, the folder this
                 machine keeps its projects in
  PRIVATE FILE   a private key, .env, userconfig.toml, a database, a log
  LICENCE        none, two, or another one than configs/default.toml names
  THIRD PARTY    a font, a folder below third_party/ or vendor/, or a submodule of
                 somebody else, with no licence beside it and in no THIRD_PARTY file
  BUILD FILE     compiler output in git, or a .gitignore that would let it in
  DEPENDENCY     config.nims or the .nimble file looks for ../Name, and no submodule
                 of that name exists: a fresh clone does not build
  COMMAND        a document names a nimble task that does not exist
  LINK           a document points to a file that is not there
  DOCS           CONTRIBUTING.md, configs/default.toml, or a document below docs/ on
                 tests, benchmarks, statistics or the code layout is missing
  VERSION        the version typed a second time, in the .nimble file or below nix/
  DEBUG          debugEcho or `when false:` in src/
```

**Def. 1 (user words).** A sentence the user wrote to an agent, copied into a file. It says
who somebody is by how they write, so it counts as personal data. The same request in the
agent's words does not:

```text
  flagged    Asked: "please dont resize the menus ever"
  silent     Asked: the menus keep their size, whatever is in them
```

**Def. 2 (sign).** One thing that speaks for user words. Signs are added up; from 60 points on
a place is reported, with its signs, so the number can be argued with:

```text
  sign                                                              points
  ----------------------------------------------------------------  ------
  a speaker is named: user: / (user / asked: / prompt: / nutzer:        45
  the heading announces it: "Original prompt"                           30
  only the word prompt stands nearby                                    15
  set apart: "quotation marks" (also „ “ « ») or a > block              35
             a code box below an announcement                           30
             *cursive*                                                  25
  sounds typed: i, dont, pls, make sure, bitte; an order; a small       20, two 35,
             first letter                                               three 45
```

A quote alone (35) is mostly a button's label, a name alone (45) mostly an agent's sentence.
Outside agent notes (`agents/`, CLAUDE.md, AGENTS.md) a speaker must be named as well, and in
source only comments are read. It works by signs, so it can be wrong both ways: at 70 % look
first, and a request copied without any mark is not seen.

**What to do with a flagged quote.** Keep the original, then reword the place:

```sh
otter-repo-graph prompts keep .                            # all of them
otter-repo-graph prompts keep . --at:agents/PROGRESS.md:42 # or one
```

```text
  before   Asked: "please dont resize the menus ever"
  after    Asked (p-1f0c9a3e55): the menus keep their size, whatever is in them
```

A quote that stays on purpose says why, on its line or on the line above. Without a reason
the mark does not count:

```text
  <!-- otter: prompt keep the wording is the specification -->
```

**Def. 3 (kept prompt).** The original, stored outside every repository in
`~/.local/share/otter/prompts/<repo>.jsonl`: one line of JSON each, readable by its owner only.
`OTTER_PROMPTS` names another folder; one inside the repository is refused, because it would
be committed one day. With each text stand the commit before the work and the commit that first held
the text, so that another agent can be given the same task and compared:

```sh
otter-repo-graph prompts list [repo] [--json]   # without a repo: all of them
otter-repo-graph prompts show p-1f0c9a3e55
```

```text
  p-1f0c9a3e55  Demo-Repo  2026-12-01
  from    agents/PROGRESS.md:42
  under   2026-12-01 Menus

  please dont resize the menus ever

  start   git worktree add ../Demo-Repo-p-1f0c9a3e55 <commit before the work>
  compare git diff <before> <after>
```

Two limits. The store holds what the note quoted, which can be a part of the prompt. And
rewording changes the file of today only: older commits and commit messages keep the quote. A
quote reworded BEFORE it is committed never gets there. `ready` names commit messages that seem to
hold one in a HINT line.

### Constant time: does a secret steer the machine code? 🔐

```sh
./bin/otter-repo-graph ct src/app.nim                       # secret: pragmas
./bin/otter-repo-graph ct ./myBinary '--routine:eq:s[],s[]' # any binary
./bin/otter-repo-graph ct src/app.nim --noinline --json
```

Def. 1 *Constant-time*: a routine takes the same time whatever secret it
was handed. On x86-64, three things break that:

```
  ┌──────────────┬───────────────────────────────┬──────────────────────┐
  │ report word  │ what the machine code does    │ why it leaks         │
  ├──────────────┼───────────────────────────────┼──────────────────────┤
  │ BRANCH       │ jumps or not, by a secret     │ one way is longer    │
  │ ADDRESS      │ reads/writes table[secret]    │ the cache remembers  │
  │ DIVIDE       │ divides a secret              │ div time varies      │
  └──────────────┴───────────────────────────────┴──────────────────────┘
```

We say which parameters are secret with the shared pragma:

```nim
import runePragmas

proc constantTimeEqual(a, b: openArray[byte]): bool {.secret: "a|b".} =
  ...
```

or, without touching the source, one word per parameter:

```
  s / p    a number, secret / public             --routine:sboxCt:s
  s[]      an openArray (pointer, then length)   --routine:eq:s[],s[]
  s@       a seq or string (length, then pointer)
  s*       var, ptr, array, object (an address)  --routine:aes_core.encryptBlock:s*,s*,p*
  sf       a float
```

`aes_core.encryptBlock` names the module too; plain `init` would also
match Nim's own `system.init`.

**How it works.** A `.nim` file is first built exactly as it ships
(`-d:release --debugger:native`, inlining on). Then:

```
  binary ──objdump -d -M intel -l──> routines, instructions, source lines
                                         │
  secret parameters ──System V──> marks on rdi, rsi, rdx, rcx, r8, r9
                                         │
             walk every block forward, merge marks where paths meet,
             repeat until no mark grows (Def. 2: "taint")
                                         │
  every BRANCH / ADDRESS / DIVIDE on a mark, with the trail back:
```

```
LEAKS  earlyExitEqual  [_ZN10ct_samples14earlyExitEqualE...]  22 instructions, 1 finding(s)
  BRANCH   0xbe90  je  0xbe80  (ct_samples.nim:33)
             flags  <- 0xbe8d  cmp  BYTE PTR [rdi+rax*1], cl  (ct_samples.nim:33)
             [rdi]  <- parameter `a`: rdi points at secret bytes
```

Def. 2 A *mark* has two bits. `tbSecret`: the value is secret.
`tbPointer`: the value is the address of secret bytes, which itself is
public. Reading through a `tbPointer` gives `tbSecret`. Only `tbSecret`
is ever reported, so an openArray's length and the loop that walks it
stay quiet.

**Inlining.** The default build is the real one. A small `{.inline.}`
helper then has no symbol of its own; its instructions sit inside its
callers, and their source lines still point at it:

```
warning: `sboxCt` has no symbol in the binary: inlined into expandKey128,
         subBytes, encryptBlock - check those with their secret parameters
  BRANCH   0xdd80  je  0xe408  (aes_core.nim:71)  inlined from requireInitialized
```

`--noinline` builds with `-fno-inline` so every helper can be checked on
its own as well. Both answers matter: the helper alone, and what the
compiler made of it in place.

**Calls.** A call into the same binary uses what the called routine
really does: the registers it writes, and which arguments reach `rax`
(found by the same walk, one argument at a time, kept once worked out).
A call that leaves the binary counts as "every argument reaches every
scratch register".

**Branch census.** Under each routine, a count per source line:

```
  branches: 2 in the Nim lines, 38 jump(s) in the machine code, 1 on 1 line(s) with no branch in the Nim
    added  material.nim:394  1 jump(s)
    added  aes_blocks.nim:117  16 jump(s)  - indexing: bounds check
```

A line with jumps but no `if elif while for case of and or try except`
in the Nim got them from the compiler. That is usually harmless (bounds
checks, Nim's error check after a call, an unrolled loop test: 37 of
`constantTimeEqual`'s 38 jumps sit on its one `while` line). Comparing
whole-routine totals would therefore always say "more"; per line it
says *where*. The census points; the walk decides. An added jump the
walk also flagged is printed `SECRET`.

Exit code: 0 clean, 1 findings, 2 nothing could be checked.

### Layout: is a routine anywhere near the thing that uses it?

Every other check asks whether the code is right. This one asks
whether it is **findable**, which is the question a maintainer meets
first. Two findings, one idea: a file has an order, and that order is
either telling you something or it is not.

**Siblings sitting apart.** Three routines that build the same thing,
or three steps one orchestrator calls in a row, belong within sight of
each other. When they drift apart nothing breaks and nobody notices:

```text
  line  223   initAmePskAuthentication          ─┐
  line  ...   (fifteen hundred lines of other     │  all three build
              things, none of them related)       │  one AmeAuthentication
  line 1784   initAmePinnedAuthentication        ─┤
  line 1792   initAmeCertificateAuthentication   ─┘
```

Distance alone is not the test - a long file can hold siblings at
either end and read perfectly well. What counts is how much OTHER
material sits between them, so the measure is a ratio: members that
fill most of the span they cover are a section, not a scatter.

Two grounds count as evidence that routines are siblings:

```text
  the same routine calls all of them      they are its steps
  they all return the same type AND       they are alternatives,
  share a prefix or suffix                named as a set by somebody
```

The second half of that second rule matters. A shared return type on
its own is far too weak: a byte buffer is a medium, not an identity,
and every encoder in a file returns one. `initAmePsk…` /
`initAmePinned…` / `initAmeCertificate…` share both ends of their
names, which is the author saying they are a set.

**A file that is already two files.** A big file is not automatically
a problem. A big file with a **thin waist** is: somewhere in it there
is a line where the top half stops being needed by the bottom half.

```text
  routines above the cut:  36
  routines below the cut:  63
  routines above that the bottom half actually calls:  12
                                                       ^^
                     everything else above is private business
                     the bottom half never touches
```

Cutting there produces two files that share twelve names, and one
import line carries them. A file that is genuinely one thing has no
such line - wherever you cut it, the bottom half reaches back into
most of the top half - and is reported as nothing, however long.

Note the direction. Nim declares before use, so "nothing above calls
below" is true almost everywhere and is worth nothing as a signal.
The waist is the other direction: how much of the top the bottom
NEEDS.

Thin means both few and proportional: at most twelve shared names AND
at most 40% of the routines above the cut. Twelve is a thin waist in a
file of thirty-six routines and a fat one in a file of fourteen, where
it means the bottom half needs six of every seven routines above it.

Both halves of a cut must carry at least 30% of the file's routines
**and** 30% of its lines. Routines alone are not enough - fourteen
small helpers at the top of a file are half its routines and a
fourteenth of its lines, and lifting them out is not the repair
anybody wanted.

Findings are sorted worst-first, cuts ahead of scatters, because a
gate prints the first few and nothing else.

### Several questions at once

```sh
./bin/otter-repo-graph checks <dir> stats state ui yields:seal [--parallel]
```

Reading the tree is most of the work; the checks on top of it are
quick. So the reading happens once and every check is handed the same
result, and only what is asked for is built — `checks . ui` never
parses a routine.

`--parallel` runs the checks at the same time, and the two readings at
the same time as well. Without it they run one after another, which is
the right choice on a small board, on a machine already busy, or where
heat matters more than minutes. **Neither form changes a single line
of any answer.** ʕ•́ᴥ•̀ʔっ♡

```
── state  (2316 ms)
── ui     (1602 ms)
── reading the tree, once: 32007 ms
── 3 check(s), together, 3918 ms of work on top
```

The reading is timed apart from the checks on purpose. Folded into the
first check it would make that one look slow and the rest look free,
which is the opposite of what is true.

╭⟢ Promises a routine has to keep 🐦‍🔥

This used to live here, as `src/protocols/invariants.nim`, and was
re-exported from Otter's umbrella module. It is a library rather than a
measurement, so it now has its own repository:

```
submodules/Var-Invariants    <- pinned here
../Var-Invariants            <- or a sibling clone
```

`config.nims` finds either, so one import is enough:

```nim
import var_invariants

proc withdraw(balance, amount: int): int {.
  needs: amount <= balance,
  gives: result >= 0
.} =
  balance - amount
```

| word | checked | what it says |
|---|---|---|
| `needs` | on the way in | "I refuse bad input." |
| `gives` | on the way out | "I promise good output." |
| `keeps` | at both ends | "I do not break this." |

The three above are checked while the compiler runs a routine and cost
nothing in the finished program. `needsRun`, `givesRun` and `keepsRun`
are the same three carried into the program as well. The full
explanation - the two tiers, `forall` / `exists`, `old(x)`, and why the
names are not `requires` and `ensures` - is in that repository's README.

**What Otter still has to know about it.** A pragma is applied by name
and never called, so a macro written to be used as one reads as a
routine nothing uses. Otter counts a name written in a pragma as a use,
which is why `needs` and friends do not show up as dead code in the
repositories that import them. See `pragmaNames` in
`src/protocols/repo_graph/nim_parser.nim`.

╭⟢ Making a program say where it is 🍣

`src/protocols/visibility.nim` puts the debugging echoes in for you,
and takes them back out.

```nim
import otter_repo_evaluation/protocols/visibility

proc parseFrame(b: seq[byte]): Frame {.visGroup: 3.} =
  ...
```

```sh
nim c -d:otterVis:3 app.nim
```

```
[vis 3]      0.000 ms  -> parseFrame            src/net.nim:88
[vis 3]      0.031 ms    | loop 1 begins        src/net.nim:94
[vis 3]   4102.884 ms    | loop 1 ended after 65536 turn(s)
[vis 3]   4102.901 ms  <- parseFrame  (4102.9 ms)
```

**Def. 5: a *group*** is a plain number written on a routine. A whole
path through a program can carry one number, so lighting that path up
means adding one switch and touching nothing else.

| switch | what it does |
|---|---|
| `-d:otterVis:3` | group 3 talks |
| `-d:otterVis:1,3,7` | three groups talk |
| `-d:otterVis:all` | every group that carries the pragma |
| *nothing* | nothing at all |
| `-d:otterVisEvery:1000` | a word every 1000 turns of a loop |

The time is milliseconds since the first message, so **the gaps are
the thing to read**. A routine that never prints its `<-` line is the
one that stalled. A loop that prints `begins` and never `ended` is the
loop it stalled in. Depth is printed as indentation, so the shape of
the calls reads down the left-hand edge, and a loop inside a loop is
numbered after it and printed one step further in.

Nothing asked for means nothing at all. ୨୧ The decision is made while
the program is being built, so with the group off the routine is
handed back exactly as it was written — no branch, no timer, no
string. The runtime itself sits behind the same switch, so importing
the module costs the same as not importing it. Two programs, one with
the pragma and one without, build to the same number of bytes, and
`nimble test` compiles both and compares them.

The `<-` line is put in with `defer`, so it prints on an early
`return` and on the way out of an exception too — a routine that threw
is a routine somebody wants to see leave. A loop written inside a
routine written inside the body is left alone: it belongs to that
routine, which can carry its own pragma.

## Repo Graph Surface

The merged graph layer ports the Ratatoskr parser into Otter and extends it with:
- function sockets from parameter and return types,
- hoverable doc/comment payloads,
- orchestrator helper grouping,
- graph JSON export,
- sample-function execution,
- shared WebUI/VS Code frontend assets.

Main graph modules:
- `src/protocols/repo_graph/`
  - parser, graph builder, role inference, grouping, exporters, sample runner.
- `src/clients/cli/otter_repo_graph.nim`
  - repo graph CLI.
- `src/clients/webui/`
- Nim WebUI host plus shared HTML/CSS/JS graph client.
- `src/clients/vscode_extension/`
- source-only VS Code extension wrapper around the same frontend.

The shared WebUI now uses qlacier-style floating menu shells: repo root search on the left, centered file/view/selection menus, collapsible action rails on the left edge, and node/workspace utilities on the right.

## Main State
- `OtterTimingTuple`
  - one timing span plus source location.
- `OtterTimingMemory`
  - process-local timing store and flush metadata.
- `BenchAlgo` / `BenchResult`
  - one callable benchmark case and its monotonic timing result.
- `NistParams` / `NistResult`
  - settings and outcomes for binary-stream statistical evaluation.
- `FunctionInfo`
  - one parsed Nim function plus sockets, comments, tags, and role data.
- `RepoGraph`
  - full function/call/group graph for one analyzed repo.
- `RunSampleResult`
  - best-effort sample execution result for one selected function.

## Commands
- `nimble test`
  - run all 23 selected test programs and, on POSIX, the shell-hook regressions.
    Deliberate crash/failure examples are launched only by the isolation tests.
- `nimble runTests`
  - run the same selected suite as `nimble test`.
- `nimble buildtests`
  - compile the same programs in release mode.
- `nimble runStatistics`
  - check Otter's own file conventions and write full findings to
    `evaluation/statistics/conventions.json`.
- `nimble testUi`
  - discover `.otterUiTest` routines, build the host, and open the isolated test dashboard.
- `nimble buildTestUi`
  - build `bin/otter-test-ui` without opening a browser.
- `nimble buildNimCli`
  - build `bin/otter-nim`.
- `nimble buildCli`
  - build `bin/otter-repo-graph`.
- `./bin/otter-repo-graph continuity <dir> [--json]`
  - a press that hides the big thing its own button sits in (js/html and owlkettle);
    exit 1 when there is one. The hint `MAYBE TELEPORT` of `ui-check.sh` calls it.
- `./bin/otter-repo-graph similar <folder>... [--across] [--by:shape|words|both] [--max-dist:0.15] [--min-lines:10] [--max-lines:400] [--top:30] [--pairs:N] [--max-bucket:3000] [--json]`
  - code that is alike across folders and languages (js ts rs go py c java), as
    distances and clusters; every folder counts as one repo (`--across` keeps only
    pairs from different folders). See "Finding alike code" below.
- `./bin/otter-repo-graph ct <binary|file.nim> [--routine:name:args] [--noinline] [--json]`
  - secret-dependent branches, addresses and divisions in machine code.
- `./bin/otter-repo-graph doors <repo> [--json]`
  - OUTSIDE NUMBER, OPEN DOOR, RE-READ, SECRET BRANCH, NO DEADLINE (see "Doors" above);
    exit 1 when one is found. `tools/agent_hooks/door-check.sh` runs it for agents.
- `./bin/otter-repo-graph ready <repo> [--json]`
  - may a stranger have this repository: the user's own words, private files, licences, build
    files, dead commands and links, documents (see "Ready" above); exit 1 when something is
    found. `tools/agent_hooks/ready-check.sh` runs it for agents.
- `./bin/otter-repo-graph prompts keep [repo] [--at:path:line]... | list [repo] [--json] | show <id>`
  - the original of a flagged quote, kept outside every repository.
- `nimble buildWebui`
  - build `bin/otter-repo-graph-webui`.
- `nimble runWebui`
  - compile and run the WebUI shell.
- `nimble buildvscode`
  - verify the VS Code extension source files exist.
- `nimble find`
  - switch submodule URLs to local sibling clones when available.

## Finding alike code

`similar` answers: which code, in which folders and languages, is built alike? It is a
hint for people deciding what to share, not a proof.

```
  folders ─► files ─► chunks ─► two vectors ─► candidates ─► pairs ─► clusters
             js ts    one        SHAPE: how     SimHash      exact     joined
             rs go    routine    it is built    buckets      distance  groups
             py c     each       WORDS: what
                                 its names say
```

Words used here:

- **chunk**: one routine, method or type definition, cut out of a file by a plain scanner
  (comments and strings blanked, the matching brace or the indent ends it). No real parser,
  so a wrong cut gives a worse hint, never a crash.
- **shape**: the chunk read as a stream of small classes. Every name becomes `I` (or `C`
  when called), numbers `N`, strings `S`; `for`, `loop`, `while` all count as one LOOP and
  `fn`, `function`, `def`, `func` as one FUNC; type annotations and `let`/`const` are left
  out. So `blendRows` in TypeScript and `blend_rows` in Rust read almost the same.
- **words**: the names inside the chunk cut into words (`retypeText` -> retype, text).
- **distance**: 1 minus the cosine of two vectors: 0 the same, 1 nothing in common. Each
  vector is weighed by how rare its parts are across ALL chunks, so what every routine has
  counts for little.
- **type definitions and tables of values** have no shape to speak of; they are compared by
  words only and never against routines.
- **cluster**: a centre chunk and the chunks within the limit of it (busiest centre first; no chains). A cluster that spans many
  repos is a routine that wants one home. Its mean distances say how loose it is.

```sh
otter-repo-graph similar ../Repo1 ../Repo2 ../Repo3 --across --top:20
otter-repo-graph similar ../Repo1 ../Repo2 --across --by:words --max-dist:0.3 --pairs:15
otter-repo-graph similar ../Repo1 ../Repo2 --across --json
```

Measured on 26 repos (34 231 chunks in 8 363 files): 23 s, one core. `examples/similar/` holds
the same routine in four languages; `evaluation/tests/test_similar.nim` reads its answers.

## Issue Playbook
- `fix answers` needs Fylgia-Utils with `fromTuple` (commit cf0b107 or later) on the
  repository's Nim path; with an older pin every wrapped foreign call stays in LEFT as
  `undeclared identifier: 'fromTuple'`. Move the repository's Fylgia pin first. It
  checks with plain `nim check`: code behind a `-d:` switch that is off is not seen,
  so run the repository's flag tasks (Bifrost: testMinimalAme, testHandshakeFlags) after.
  A destructured tuple `var (ok, b, err) = f()` cannot become an Answer and stays in LEFT.
- Source reports are best-effort readings, not compiler proofs. Unused-import
  candidates are read from the exports of local modules; modules outside the
  repository (std, submodules) are never reported. For an exact check run
  `nim check --warnings:on <file>.nim` and look for `UnusedImport`; that check
  sees only the defines it is given. Grouped bracket imports are currently
  skipped by import binding analysis. Dependency depth counts local modules;
  cycles are reported separately.
- The gate reads its JSON with `nqa`, built by `tools/agent_hooks/nqa-build.sh`
  from the Null-QueryAPIs repository (or `NQA_HOME`). Without a build the gate prints
  `otter: nqa is needed to read the report, see nqa-build.sh` and exits 2. Run `nimble buildCli` in Null-QueryAPIs, or set `NQA_HOME`.
  provides it.
- The gate prints each finding once per repository. To see every finding
  again, set `OTTER_REPORT_LOG=off`.
- `analyzeProject` needs a `.git` folder. Without one it returns an empty
  report with `error` set, so a test fixture must create `.git` (see
  `evaluation/tests/test_repo_graph.nim`) and should assert that `error` is empty.
- The checking hook builds a current CLI from content hashes, including config
  and dependency sources. A failed rebuild returns exit 2 and names `build.log`;
  it never hands out the previous binary as a successful check.
- Non-exported function sample runs can fail:
  - exported functions use import mode;
  - private functions fall back to include mode only when the source file has no `when isMainModule`.
- Very large repos create dense root graphs:
  - use orchestrator expansion or enter a group with `Tab` in the UI.
- Statistical results need adequate input sizes:
  - use the NIST parameter ranges appropriate for the supplied byte stream;
  - short streams intentionally produce failed or empty test outcomes.
  - non-overlapping template widths must be in `1..(sizeof(int)*8-2)`;
    invalid dimensions yield an empty result. Overlapping tests with a degenerate
    probability model fail with p=0. Invalid matrix ranges return rank zero.
- Path-helper named arguments follow the short-name conventions:
  - use `listNimFiles(dir = root, b = true)`; `toModulePath` uses `dir` and `p`.
    Positional argument order is unchanged. See the dated follow-up in
    [the self-review](docs/self-review.md) for the refactoring and test results.
- VS Code packaging is not built in this shell:
  - the extension is source-only to avoid a local Node toolchain requirement here.
- Test UI routines must take no parameters:
  - put setup values inside the routine or call a helper from it so the worker has one unambiguous entry point.
- Test discovery reads literal pragma strings:
  - use four direct string literals rather than constants or computed expressions.

- `ct` errs toward marking too much; known places (where it is wrong the
  other way is a bug - please add a sample to test_machine_code):
  - `s*` makes a whole object secret, public fields included: Tyr's
    `encryptBlock` reports `if not ctx.initialized` as a BRANCH;
  - all memory that is neither the stack, nor secret bytes, nor
    per-thread (`fs:`) data shares ONE mark: once a secret is stored
    there, any later load from such memory is secret. Seen in
    `--noinline` builds of Tyr's `expandKey128` (Nim's error flag);
  - an `object` parameter is taken to arrive as an address; a small one
    travelling by value needs `--routine` with `s` words instead.
- `continuity` sees the end of a press, not its motion: it cannot tell whether
  the pressed thing slides to its place or jumps. A finding is a strong sign of
  a teleport; no finding is no promise of a smooth one.
- The continuity score counts boxes and widgets, not pixels: `near` is a tree
  distance, `alike` compares what two things hold, not how they look when drawn.
  A real window would give the pixels; this does not open one.
- Colours and times are read from `.css` files. A rule written inside a Nim string
  (owlkettle apps that build their style sheet in code) is not read, so its colour
  is `-` and its transition is found only through the motion widgets of the view.
  Rules with a pseudo class and `@media` blocks are left out on purpose.
- `continuity` cannot see boxes a script builds (`createElement`, `innerHTML`),
  a listener on the whole page that reads `event.target`, a function whose name
  comes from a variable, or an owlkettle button built by a helper that is handed
  the click as a parameter. Those presses are not counted; the report says how
  many handlers it did read.
- `continuity` reads files written by strangers, so every limit has a number
  (`code_stats/continuity_types.nim`): a file over 1 000 000 bytes is skipped, a
  file is asked each question at most 4000 times, a bracket is followed for at
  most 20 000 characters, and 200 ways up through the builders are tried per
  button. A style sheet is read for at most 20 000 rules, and each element's
  look is worked out once, so thousands of presses cost no more than one. A file that hits one gives fewer answers, never a hang or a crash
  (`test_ui_continuity.nim`, suite "files written by a stranger").
- `continuity` treats a thing as big from 12 elements or widgets (`bigSize` in
  `code_stats/continuity_types.nim`). A view picked by a string or a number
  instead of an enum is not read.
- `ct` does not look inside called routines for findings: a leak inside
  a callee is reported only when that callee is checked by name.
- `ct` reads x86-64, System V (Linux) only; Windows' calling convention
  puts arguments in other registers.
- Optimized source locations are approximate. A real secret branch can be
  assigned to a source line without a branch word, or to a neighboring routine.
  Inspect the reported instruction and trail; the census still marks it SECRET.
- An instruction missing from `machine_code/instructions.nim` is read
  cautiously and counted under "not in the table"; add it there when
  one shows up often.

- `similar` cuts files with a scanner, not a parser. A routine whose first line it does
  not recognise (an unusual declaration style) is missed; a regex literal or a macro that
  holds a stray brace can end a chunk early. Both give fewer or worse hints, never a crash.
  Look at the file and line printed beside each member before acting on a cluster.
- `similar` groups by centre, not by chains: every member is within `--max-dist` of the
  group's centre, so two members can be up to twice that apart. A group whose mean shape
  is near `--max-dist` is a loose family. Lower `--max-dist` (0.05 keeps only near copies).
- Across languages the shape distance is larger than inside one (a Rust loop over a range is
  not a JavaScript loop with a counter). The same routine in two languages usually lands
  between 0.15 and 0.35; read the words distance beside it.
- Very common code fills one bucket with thousands of chunks. Those buckets are skipped and
  counted (`--max-bucket`); raising the limit makes the run slower and the hints no better.
- Chunks under `--min-lines` (10) are not compared; one-line getters would all look alike.
  Minified files (a line over 1 500 characters) and files over 1 MB are skipped.

## License
Released under [The Unlicense](LICENSE.txt).

## Development Conventions (Short)
- Import shared pragmas from Rune-Pragmas and give every routine a role.
- Start each Nim file with a `##` description. Explain parameter meanings below
  the declaration; use short names, capitals for collections, and `S` for state.
- Group declarations, give variables starting values, and keep them above loops.
- Split repeated calculations into helpers and tables. Keep loops and decisions
  shallow enough to read one step at a time.
- Use Var-Invariants for useful bounds and state promises; use `Run` forms for
  checks that must also run with runtime inputs.
- Keep tests in `evaluation/tests/`, benchmarks in `evaluation/benchmarks/`,
  and statistics in `evaluation/statistics/`. Declare each test's `testKind`.
- Keep timing capture monotonic, process-local, and source-location aware.
- Keep graph parsing deterministic and comment-preserving.
- Prefer one shared graph model for CLI, WebUI, and VS Code instead of parallel feature copies.
- Update `agents/PROGRESS.md` and this README when public behavior changes.
- Follow the full workspace rules in the Agent-Conventions repo.

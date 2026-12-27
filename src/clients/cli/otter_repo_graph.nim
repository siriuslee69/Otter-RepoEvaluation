## ============================================================
## | Otter Repo Graph CLI                                     |
## | -> Analyze repos, write artifacts, and run sample calls  |
## ============================================================

import std/[cpuinfo, json, os, strutils]

import runePragmas
import ../../otter_repo_evaluation
import ../../protocols/trace_run
import ../../protocols/machine_code
import ../../protocols/code_stats/doors
import ../../protocols/code_stats/ready_types
import ../../protocols/code_stats/ready_files
import ../../protocols/code_stats/ready
import ../../protocols/code_stats/prompt_store
import ../../protocols/code_stats/answer_fix_loop
import ../../protocols/code_stats/decl_fix
import ../../protocols/code_stats/exit_fix_loop
import ../../protocols/code_stats/stamp_fix

proc runTraceCmd(A: seq[string]) {.role: orchestrator, tag: "tracing".} =
  ## otter trace <repoRoot> <testFile> [--keep] [--timeout:SEC]
  var
    P: seq[string] = @[]
    keep: bool = false
    secs: int = 600
    o: (string, int) = ("", 0)
  for a in A:
    if a == "--keep": keep = true
    elif a.startsWith("--timeout:"): secs = parseInt(a[10 .. ^1])
    else: P.add(a)
  if P.len < 2:
    echo "Usage: otter_repo_graph trace <repoRoot> <testFile> [--keep] [--timeout:SEC]"
    quit(2)
  o = runTrace(P[0], P[1], currentSourcePath().parentDir.parentDir.parentDir, secs, keep)
  stdout.write(o[0])
  quit(o[1])

proc runCtCmd(A: seq[string]) {.role: orchestrator, tag: "machineCode".} =
  ## otter ct <binary|file.nim> [--routine:name:args]... [--noinline] [--json]
  ## Exit 0 clean, 1 findings, 2 nothing could be checked.
  var
    T: seq[string] = @[]
    S: seq[RoutineSpec] = @[]
    got: tuple[ok: bool, spec: RoutineSpec, error: string] = (false, RoutineSpec(), "")
    r: CtReport = CtReport()
  for a in A:
    if a.startsWith("--routine:"): got = parseRoutineFlag(a[10 .. ^1])
    elif not a.startsWith("--"): T.add(a)
    if a.startsWith("--routine:") and not got.ok:
      echo got.error
      quit(2)
    if a.startsWith("--routine:"): S.add(got.spec)
  if T.len != 1:
    echo "Usage: otter_repo_graph ct <binary|file.nim> [--routine:name:args] [--noinline] [--json]"
    quit(2)
  r = ctCheck(T[0], S, "--noinline" in A)
  if "--json" in A: echo pretty(ctJson(r))
  else:
    for line in ctLines(r): echo line
  if r.error.len > 0: quit(2)
  if findingCount(r) > 0: quit(1)

proc printUsage() {.role: helper, tag: "graph|execution".} =
  echo "Usage:"
  echo "  otter_repo_graph snapshot [repoRoot] [--include-tests]"
  echo "  otter_repo_graph artifacts [repoRoot] [outputDir] [--include-tests]"
  echo "  otter_repo_graph run [repoRoot] [functionId] [--include-tests]"
  echo "  otter_repo_graph trace <repoRoot> <testFile> [--keep] [--timeout:SEC]"
  echo "      every routine under src/ traced (arguments, results, var outputs)"
  echo "  otter_repo_graph stats [repoRoot] [--json]"
  echo "  otter_repo_graph blast [repoRoot] <name> [--callers:n] [--feeders:m] [--json]"
  echo "  otter_repo_graph ui [repoRoot] [--json]"
  echo "  otter_repo_graph continuity [repoRoot] [--json]"
  echo "      a press that hides the big thing its own button sits in (js/html, owlkettle)"
  echo "  otter_repo_graph regions [repoRoot] [--finger] [--json]"
  echo "      big-region interaction opportunities: large places where a button, the wheel or a swipe does nothing"
  echo "  otter_repo_graph kinds [repoRoot] [--json] [--layout] [--why TypeA TypeB] [--near Type]"
  echo "      types that are one type with a kind (CONVENTIONS.md, \"One type with a kind\"),"
  echo "      files that are one walk written twice (MIRRORS), hand-made (ok, X, err) (ANSWER SHAPES)"
  echo "  otter_repo_graph kinds repoA repoB [repoC...] [--against repoD...] [--json] [--layout]"
  echo "      the same across repositories, read in parallel; only pairs that cross are compared"
  echo "  otter_repo_graph fix answers [repoRoot] [--write] [--files:a.nim,b.nim] [--jobs:N] [--rounds:N] [--nim:FLAGS]"
  echo "      rewrites hand-made (ok, X, err) tuples into Answer[T], then lets nim check point at every"
  echo "      reader (.X -> .value) and missing import; prints what is left for a person."
  echo "      --rounds:0 writes the text half only (no nim check)"
  echo "  otter_repo_graph fix exits [repoRoot] [--write] [--files:a.nim,b.nim] [--jobs:N] [--rounds:N] [--nim:FLAGS]"
  echo "      hand-made ways to leave a routine that failed, as orReturn / orRaise / failed / Outcome"
  echo "      (Fylgia containers/answer); lists the ones it leaves alone and what the compiler still says"
  echo "  otter_repo_graph fix stamps [repoRoot] [--write] [--files:a.nim,b.nim] [--jobs:N] [--nim:FLAGS]"
  echo "      three or more routines of a file that differ only in a few words, written by one template;"
  echo "      a file that gives a new compiler error is put back"
  echo "  otter_repo_graph stamps [repoRoot]"
  echo "      routines that differ only in a few words (STAMPS), and routines that do something and"
  echo "      hand back an empty text for success (EMPTY MEANS OK)"
  echo "  otter_repo_graph fix decls <file|folder>... [--write]"
  echo "      nim-check's declaration findings, answered: a start value for every var, let -> var"
  echo "      inside routines, single var lines in a row -> one block"
  echo "  otter_repo_graph words repo... [--top:N] [--unknown]"
  echo "      the name words used most, and their kin group (word_kin.nim)"
  echo "  otter_repo_graph doors [repoRoot] [--json]"
  echo "      five rules about what a stranger's bytes may do: OUTSIDE NUMBER, OPEN DOOR, RE-READ,"
  echo "      SECRET BRANCH, NO DEADLINE (Nebel docs/attack_classes.md); exit 1 when something is found"
  echo "  otter_repo_graph ready [repoRoot] [--json]"
  echo "      may a stranger have this repo: the user's own words, paths of this machine, private files,"
  echo "      licences, build files, pins, dead commands and links, docs; exit 1 when something is found"
  echo "  otter_repo_graph prompts keep [repoRoot] [--at:path:line]... | list [repoRoot] [--json] | show <id>"
  echo "      the original of a quote, kept outside every repo with the commits before and after the work"
  echo "  otter_repo_graph similar <folder>... [--across] [--by:shape|words|both] [--max-dist:0.15]"
  echo "      [--min-lines:10] [--max-lines:400] [--top:30] [--pairs:N] [--max-bucket:3000] [--json]"
  echo "      code that is alike across folders and languages (js ts rs go py c java), as vector"
  echo "      distances and clusters; each folder counts as one repo"
  echo "  otter_repo_graph state [repoRoot] [typeName] [--json]"
  echo "  otter_repo_graph yields [repoRoot] <name> [--json]"
  echo "  otter_repo_graph diff [repoRoot] [rev] [--json] [--out:FILE]"
  echo "  otter_repo_graph checks [repoRoot] <check> [check...] [--parallel]"
  echo "      checks: stats  state[:Type]  yields:name  blast:name  ui  continuity"
  echo "  otter_repo_graph ct <binary|file.nim> [--routine:name:args] [--noinline] [--json]"
  echo "      secret-dependent branches, addresses and divisions in machine code"
  echo "      args per parameter: s p | s[] p[] (openArray) | s@ p@ (seq) | s* p* | sf pf"


proc flagPresent(args: seq[string], flag: string): bool {.role: helper, tag: "graph|execution".} =
  for a in args:
    if a == flag:
      result = true
      return


proc positionalArgs(args: seq[string]): seq[string] {.role: helper, tag: "graph|execution".} =
  for a in args:
    if a.startsWith("--"):
      continue
    result.add(a)


proc flagText(args: seq[string], flag, d: string): string {.role: helper, tag: "graph|execution".} =
  ## args: the words   flag: "--by:"   d: the value when the flag is absent.
  ## The text after the colon of the first word that starts with `flag`.
  result = d
  for a in args:
    if a.startsWith(flag):
      return a[flag.len .. ^1]

proc flagInt(args: seq[string], flag: string, d: int): int {.role: helper, tag: "graph|execution".} =
  ## args: the words   flag: "--top:"   d: the value when absent or not a number.
  result = d
  try:
    result = parseInt(flagText(args, flag, $d))
  except ValueError:
    result = d

proc flagFloat(args: seq[string], flag: string, d: float): float {.role: helper, tag: "graph|execution".} =
  ## args: the words   flag: "--max-dist:"   d: the value when absent or not a number.
  result = d
  try:
    result = parseFloat(flagText(args, flag, $d))
  except ValueError:
    result = d

proc cliArgs(): seq[string] {.role: helper, tag: "graph|execution".} =
  var
    i: int = 1
  while i <= paramCount():
    result.add(paramStr(i))
    i = i + 1


proc runSnapshot(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  var
    items: seq[string] = @[]
    rootDir: string = "."
    includeTests: bool = false
    g: RepoGraph = default(RepoGraph)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  includeTests = flagPresent(args, "--include-tests")
  g = analyzeRepo(rootDir, includeTests)
  echo toGraphJson(g)


proc runArtifacts(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  var
    items: seq[string] = @[]
    rootDir: string = "."
    outputDir: string = ""
    includeTests: bool = false
    g: RepoGraph = default(RepoGraph)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  if items.len > 1:
    outputDir = items[1]
  if outputDir.len == 0:
    outputDir = defaultOutputDir(rootDir)
  includeTests = flagPresent(args, "--include-tests")
  g = analyzeRepo(rootDir, includeTests)
  discard writeArtifacts(g, outputDir)
  for line in graphSummaryLines(g):
    echo line
  echo "Artifacts: " & outputDir


proc runSample(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  var
    items: seq[string] = @[]
    rootDir: string = "."
    functionId: string = ""
    includeTests: bool = true
    r: RunSampleResult = default(RunSampleResult)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  if items.len > 1:
    functionId = items[1]
  if functionId.len == 0:
    printUsage()
    quit(1)
  includeTests = true
  r = runFunctionSample(rootDir, functionId, includeTests)
  echo toRunSampleJson(r)
  if not r.ok:
    quit(1)


proc flagValue(args: seq[string], flag: string, fallback: int): int
    {.role: parser, tag: "graph|execution".} =
  ## args: the words after the command   flag: what to look for
  ## fallback: what to use when it is absent or unreadable.
  var prefix: string = flag & ":"
  result = fallback
  for a in args:
    if not a.startsWith(prefix):
      continue
    try:
      result = parseInt(a[prefix.len .. ^1])
    except ValueError:
      result = fallback

proc textAfter(args: seq[string], flag: string): string {.role: parser,
    tag: "graph|execution".} =
  ## args: the words after the command   flag: what to look for.
  ## What was written after `--flag:`, or "" when it was not given.
  var prefix: string = flag & ":"
  result = ""
  for a in args:
    if a.startsWith(prefix):
      result = a[prefix.len .. ^1]

proc runBlast(args: seq[string]) {.role: actor,
    tag: "graph|execution".} =
  ## args: the words after `blast`. What one change to a routine or a
  ## type can reach, up through its callers and down into what is
  ## handed to it.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    name: string = ""
    n: int = 0
    m: int = 0
    r: BlastRadius = default(BlastRadius)
    g: RepoGraph = default(RepoGraph)
  items = positionalArgs(args)
  if items.len < 2:
    echo "Usage: otter_repo_graph blast <repoRoot> <name> " &
      "[--callers:n] [--feeders:m] [--json]"
    quit(1)
  rootDir = items[0]
  name = items[1]
  n = flagValue(args, "--callers", defaultCallerDepth)
  m = flagValue(args, "--feeders", defaultFeederDepth)
  g = analyzeRepo(rootDir)
  r = blastRadius(g, name, n, m)
  if flagPresent(args, "--json"):
    echo blastJson(r)
    return
  for line in blastLines(r):
    echo line
  if r.error.len > 0:
    quit(1)

proc runUi(args: seq[string]) {.role: actor,
    tag: "graph|stats|execution".} =
  ## args: the words after `ui`. How many things a person must open
  ## before each control of a front end can be reached.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    r: UiDepthReport = default(UiDepthReport)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  r = uiDepthOf(rootDir, listAllSourceFiles(rootDir))
  if flagPresent(args, "--json"):
    echo uiDepthJson(r)
    return
  for line in uiDepthLines(r):
    echo line
  if r.error.len > 0:
    quit(1)

proc runContinuity(args: seq[string]) {.role: actor,
    tag: "graph|stats|execution".} =
  ## args: the words after `continuity`. The presses of a front end that hide
  ## the very button that was pressed (js/html and owlkettle). Exit 1 when
  ## there is one.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    r: ContinuityReport = default(ContinuityReport)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  r = continuityOf(rootDir, listAllSourceFiles(rootDir))
  if flagPresent(args, "--json"):
    echo continuityJson(r)
  else:
    for line in continuityLines(r):
      echo line
  if r.error.len > 0 or r.teleports().len > 0:
    quit(1)

proc runRegions(args: seq[string]) {.role: actor, tag: "graph|stats|execution".} =
  ## args: the words after `regions`. Offers, not mistakes: exit 0 either way, 2 when there is nothing to measure.
  var
    items: seq[string] = positionalArgs(args)
    rootDir: string = (if items.len > 0: items[0] else: ".")
    r: RegionReport = bigRegionsOf(rootDir, listAllSourceFiles(rootDir), flagPresent(args, "--finger"))
  if flagPresent(args, "--json"): echo bigRegionsJson(r)
  else:
    for line in bigRegionLines(r): echo line
  if r.error.len > 0: quit(2)

proc dirsBeforeAndAfter(args: seq[string], mark: string):
    tuple[before, after: seq[string]] {.role: parser, tag: "graph|execution".} =
  ## args: the words after a command. mark: "--against". The folders
  ## named before the mark and after it, in order.
  var
    seenMark: bool = false
  result = (before: @[], after: @[])
  for a in args:
    if a == mark:
      seenMark = true
      continue
    if a.startsWith("--") or not dirExists(a):
      continue
    if seenMark:
      result.after.add(a)
    else:
      result.before.add(a)

proc answersJson(A: seq[(string, int)]): JsonNode {.role: dataWriter,
    tag: "graph|stats".} =
  ## A: (repository, hand-made answers). One object per repository.
  result = newJArray()
  for (n, c) in A:
    result.add(%*{"repo": n, "answerShapes": c})

proc runKindsAcross(args: seq[string], D: tuple[before, after: seq[string]])
    {.role: actor, tag: "graph|stats|execution".} =
  ## args: the words after `kinds`. D: the folders on each side. KINDS,
  ## MIRRORS and TWINS ACROSS over several repositories, read in parallel.
  ## Exit 1 when something crosses.
  var
    r: AcrossReport = kindsAcross(D.before, D.after,
      flagPresent(args, "--layout"))
  if flagPresent(args, "--json"):
    echo $(%*{"repos": r.repos, "sides": r.sides,
      "kinds": kindJson(r.kinds), "mirrors": mirrorJson(r.mirrors),
      "twins": %r.twins, "answers": answersJson(r.answers),
      "routinesSeen": r.routinesSeen, "error": r.error})
  else:
    for line in acrossLines(r):
      echo line
  if r.error.len > 0 or r.kinds.total + r.mirrors.total + r.twins.len > 0:
    quit(1)

proc runKinds(args: seq[string]) {.role: actor, tag: "graph|stats|execution".} =
  ## args: the words after `kinds`. Types that are one type with a kind,
  ## files that mirror each other, and hand-made (ok, X, err) shapes.
  ## `--why A B`: the score of two types and its parts. `--near T`: the ten
  ## types closest to T. `--layout`: also same-byte-width types. Two or
  ## more folders, or `--against`: across repositories (kinds_across.nim).
  ## Exit 1 when something is found.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    g: RepoGraph = RepoGraph()
    shapes: seq[FunctionShape] = @[]
    files: seq[string] = @[]
    r: KindReport = KindReport()
    m: MirrorReport = MirrorReport()
    a: AnswerReport = AnswerReport()
    D: tuple[before, after: seq[string]] = dirsBeforeAndAfter(args,
      "--against")
  if D.before.len + D.after.len >= 2:
    runKindsAcross(args, D)
    return
  items = positionalArgs(args)
  if items.len > 0 and dirExists(items[0]):
    rootDir = items[0]
    items = items[1 .. ^1]
  g = analyzeRepo(rootDir)
  shapes = shapeReport(g.functions, rootDir).shapes
  files = listAllSourceFiles(rootDir)
  if flagPresent(args, "--why") and items.len >= 2:
    echo explainPair(sourceTypes(rootDir, files), shapes, items[0], items[1])
    return
  if flagPresent(args, "--near") and items.len >= 1:
    for line in nearLines(viewsOfRepo(sourceTypes(rootDir, files), shapes).V,
        items[0]):
      echo line
    return
  r = kindsForRepo(rootDir, files, shapes, flagPresent(args, "--layout"))
  m = mirrorsOf(sourceShapes(rootDir, shapes))
  a = answerShapesOf(rootDir, sourceOnly(rootDir, files),
    sourceTypes(rootDir, files))
  if flagPresent(args, "--json"):
    echo $(%*{"kinds": kindJson(r), "mirrors": mirrorJson(m),
      "answerShapes": answerJson(a)})
  else:
    for line in kindsLines(r) & mirrorLines(m) & answerLines(a):
      echo line
  if r.error.len > 0 or r.total + m.total + a.total > 0:
    quit(1)

proc runFixDecls(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  ## args: the words after `fix decls`: files or folders, `--write`.
  ## decl_fix.nim on every .nim file named (folders: all of theirs).
  var
    P: seq[string] = @[]
    d: DeclFix = DeclFix()
    total: DeclFix = DeclFix()
    files: int = 0
  for a in positionalArgs(args):
    if dirExists(a):
      for p in walkDirRec(a):
        if p.endsWith(".nim") and "/submodules/" notin p and "/nimcache" notin p:
          P.add(p)
    elif fileExists(a):
      P.add(a)
  for p in P:
    d = fixDecls(readFile(p))
    if d.values + d.lets + d.merged == 0:
      continue
    files = files + 1
    total.values = total.values + d.values
    total.lets = total.lets + d.lets
    total.merged = total.merged + d.merged
    echo "  ", p, "  ", d.values, " value(s), ", d.lets, " let(s), ", d.merged, " line(s) merged"
    if flagPresent(args, "--write"):
      writeFile(p, d.text)
  echo "DECL FIX - ", files, " file(s): ", total.values, " start value(s), ",
    total.lets, " let -> var, ", total.merged, " var line(s) merged into blocks",
    (if flagPresent(args, "--write"): "" else: " (dry run: add --write)")

proc runStamps(args: seq[string]) {.role: actor, tag: "graph|stats|execution".} =
  ## args: the words after `stamps`. Exit 1 when something is found.
  var
    root: string = "."
    files: seq[string] = @[]
    S: StampReport = StampReport()
    E: EmptyOkReport = EmptyOkReport()
  if positionalArgs(args).len > 0:
    root = positionalArgs(args)[0]
  files = sourceOnly(root, listAllSourceFiles(root))
  S = stampsOf(root, files)
  E = emptyOkOf(root, files)
  for line in stampLines(S) & emptyOkLines(E):
    echo line
  quit(ord(S.total + E.total > 0))

proc runFix(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  ## args: the words after `fix`. `answers [root]`: answer_fix_loop.nim;
  ## `exits [root]`: exit_fix_loop.nim; `stamps [root]`: stamp_fix.nim.
  ## Exit 1 when compiler errors are left, 2 on a wrong call.
  var
    items: seq[string] = positionalArgs(args)
    O: FixRunOptions = FixRunOptions(root: ".", targets: @[], write: false,
      rounds: 12, jobs: countProcessors(), nimFlags: "")
    R: FixRunReport = FixRunReport()
    X: ExitRunReport = ExitRunReport()
    T: StampRunReport = StampRunReport()
  if items.len > 0 and items[0] == "decls":
    runFixDecls(args[1 .. ^1])
    return
  if items.len == 0 or items[0] notin ["answers", "exits", "stamps"]:
    echo "Usage: otter_repo_graph fix answers|exits|stamps [repoRoot] [--write] [--files:a.nim,b.nim] [--jobs:N] [--rounds:N] [--nim:FLAGS]"
    quit(2)
  if items.len > 1:
    O.root = items[1]
  O.write = flagPresent(args, "--write")
  O.rounds = flagInt(args, "--rounds:", 12)
  O.jobs = flagInt(args, "--jobs:", max(1, countProcessors()))
  O.nimFlags = flagText(args, "--nim:", "")
  for p in flagText(args, "--files:", "").split(','):
    if p.strip().len > 0:
      O.targets.add(p.strip())
  if items[0] == "exits":
    X = fixExitsIn(O)
    for line in exitLines(X, O.write):
      echo line
    quit(ord(X.left.len > 0))
  if items[0] == "stamps":
    T = fixStampsIn(O)
    for line in stampFixLines(T, O.write):
      echo line
    quit(ord(T.left.len > 0))
  R = fixAnswers(O)
  for line in fixLines(R, O.write):
    echo line
  if R.left.len > 0:
    quit(1)

proc runWords(args: seq[string]) {.role: actor, tag: "graph|stats|execution".} =
  ## args: the words after `words`: repositories, `--top:N` (60),
  ## `--unknown`. The name words used most, with their kin group.
  var
    roots: seq[string] = @[]
    top: int = parseInt(flagText(args, "--top:", "60"))
  for a in positionalArgs(args):
    if dirExists(a):
      roots.add(a)
  if roots.len == 0:
    roots = @["."]
  for line in wordLines(wordCounts(roots), top, flagPresent(args,
      "--unknown")):
    echo line

proc similarOptionsOf(args: seq[string]): SimilarOptions {.role: parser,
    tag: "graph|execution".} =
  ## args: the words after `similar`. The options they ask for; every
  ## flag that is absent keeps its start value.
  var
    o: SimilarOptions = defaultSimilarOptions()
  o.minLines = flagInt(args, "--min-lines:", o.minLines)
  o.maxLines = flagInt(args, "--max-lines:", o.maxLines)
  o.maxDist = flagFloat(args, "--max-dist:", o.maxDist)
  o.by = flagText(args, "--by:", o.by)
  o.top = flagInt(args, "--top:", o.top)
  o.pairsTop = flagInt(args, "--pairs:", o.pairsTop)
  o.maxBucket = flagInt(args, "--max-bucket:", o.maxBucket)
  o.across = flagPresent(args, "--across")
  result = o

proc runSimilar(args: seq[string]) {.role: actor,
    tag: "graph|stats|execution".} =
  ## args: the words after `similar`. Code that is alike across folders and
  ## languages. Exit 2 on a wrong folder or option, else 0.
  var
    roots: seq[string] = positionalArgs(args)
    o: SimilarOptions = similarOptionsOf(args)
    r: SimilarReport = SimilarReport()
  if roots.len == 0:
    roots = @["."]
  if o.by notin ["shape", "words", "both"]:
    echo "similar: --by must be shape, words or both"
    quit(2)
  r = similarOf(roots, o)
  if flagPresent(args, "--json"):
    echo similarJson(r, o)
  else:
    for line in similarLines(r, o):
      echo line
  if r.error.len > 0:
    quit(2)

proc runState(args: seq[string]) {.role: actor,
    tag: "graph|stats|execution".} =
  ## args: the words after `state`. Who may change each entry of a
  ## shared object, and where two of them lose each other's work.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    focus: string = ""
    r: StateReport = default(StateReport)
    g: RepoGraph = default(RepoGraph)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  if items.len > 1:
    focus = items[1]
  g = analyzeRepo(rootDir)
  r = stateWritesOf(g, focus)
  if flagPresent(args, "--json"):
    echo stateJson(r)
    return
  for line in stateLines(r):
    echo line
  if r.error.len > 0:
    quit(1)

proc runDoors(args: seq[string]) {.role: actor,
    tag: "graph|execution".} =
  ## args: the words after `doors`. The five rules about what a stranger's bytes
  ## may do (docs: src/protocols/code_stats/doors.nim). Exit 1 when one is broken.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    r: DoorReport = default(DoorReport)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  r = doorReport(analyzeRepo(rootDir), rootDir)
  if flagPresent(args, "--json"):
    echo doorJson(r)
  else:
    for line in doorLines(r):
      echo line
  if r.findings.len > 0:
    quit(1)

proc runReady(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  ## args: the words after `ready`. May a stranger have this repository
  ## (src/protocols/code_stats/ready.nim)? Exit 1 when there is something to do.
  var
    items: seq[string] = positionalArgs(args)
    r: ReadyReport = readyReport(if items.len > 0: items[0] else: ".")
  if r.error.len > 0:
    echo r.error
    quit(2)
  if flagPresent(args, "--json"):
    echo readyJson(r)
  else:
    for line in readyLines(r):
      echo line
  if r.total() > 0:
    quit(1)

proc keepCmd(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  ## args: the words after `prompts keep`: a repository, and `--at:path:line` for
  ## single places. Without one, every quote that is found.
  var
    items: seq[string] = positionalArgs(args)
    dir: string = if items.len > 0: items[0] else: "."
    only: seq[string] = @[]
    F: seq[WordsFind] = @[]
    got: tuple[ok: bool, added: seq[KeptPrompt], known: int, err: string] =
      (ok: false, added: @[], known: 0, err: "")
  for a in args:
    if a.startsWith("--at:"):
      only.add(a[5 .. ^1])
  for f in wordsFinds(dir, trackedFiles(dir)):
    if only.len == 0 or (f.path & ":" & $f.line) in only:
      F.add(f)
  if F.len == 0:
    echo "no quote found" & (if only.len > 0: " at " & only.join(", ") else: "")
    quit(1)
  got = keepPrompts(dir, F)
  if not got.ok:
    echo "not kept: " & got.err
    quit(1)
  for p in got.added:
    echo p.id & "  " & p.path & ":" & $p.line
  echo $got.added.len & " kept, " & $got.known & " known already: " &
    storeFile(repoName(dir))

proc listCmd(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  ## args: the words after `prompts list`: a repository, or nothing for all.
  var
    items: seq[string] = positionalArgs(args)
    all: JsonNode = newJArray()
  for p in keptPrompts(if items.len > 0: repoName(items[0]) else: ""):
    all.add(promptJson(p))
    if not flagPresent(args, "--json"):
      echo p.id & "  " & p.day & "  " & p.repo & "  " & p.heading
  if flagPresent(args, "--json"):
    echo pretty(all)

proc showCmd(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  ## args: the words after `prompts show`: one id.
  var
    items: seq[string] = positionalArgs(args)
  for p in keptPrompts():
    if items.len > 0 and p.id == items[0]:
      echo promptLines(p).join("\n")
      return
  echo "no prompt of that id in " & storeFolder()
  quit(1)

proc runPrompts(args: seq[string]) {.role: actor, tag: "graph|execution".} =
  ## args: the words after `prompts`: keep, list or show.
  var
    rest: seq[string] = if args.len > 1: args[1 .. ^1] else: @[]
  case (if args.len > 0: args[0] else: "")
  of "keep": keepCmd(rest)
  of "list": listCmd(rest)
  of "show": showCmd(rest)
  else:
    echo "Usage: otter_repo_graph prompts keep [repo] [--at:path:line]... | list [repo] [--json] | show <id>"
    quit(2)

proc runYields(args: seq[string]) {.role: actor,
    tag: "graph|execution".} =
  ## args: the words after `yields`. Every way one routine can end,
  ## followed as far down through the repository as it goes.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    name: string = ""
    r: YieldPaths = default(YieldPaths)
    g: RepoGraph = default(RepoGraph)
  items = positionalArgs(args)
  if items.len < 2:
    echo "Usage: otter_repo_graph yields <repoRoot> <name> [--json]"
    quit(1)
  rootDir = items[0]
  name = items[1]
  g = analyzeRepo(rootDir)
  r = yieldPathsOf(g, name, escapingOf(g))
  if flagPresent(args, "--json"):
    echo yieldJson(r)
    return
  for line in yieldLines(r):
    echo line
  if r.error.len > 0:
    quit(1)

proc runDiff(args: seq[string]) {.role: actor,
    tag: "graph|stats|execution".} =
  ## args: the words after `diff`. What this change did to the tree,
  ## rather than what the tree is like.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    rev: string = "HEAD"
    out0: string = ""
    r: DiffReview = default(DiffReview)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  if items.len > 1:
    rev = items[1]
  r = diffReview(rootDir, rev)
  out0 = textAfter(args, "--out")
  if out0.len > 0:
    writeFile(out0, pretty(diffJson(r)))
    echo "wrote " & out0
    return
  if flagPresent(args, "--json"):
    echo diffJson(r)
    return
  for line in diffLines(r):
    echo line
  if r.error.len > 0:
    quit(1)

proc runChecksCmd(args: seq[string]) {.role: actor,
    tag: "graph|stats|execution".} =
  ## args: the words after `checks`. Several questions, one reading of
  ## the tree, answered together or one after another.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    R: seq[CheckRequest] = @[]
    got: tuple[ok: bool, req: CheckRequest] = (false, CheckRequest())
    bParallel: bool = false
    got0: tuple[readMillis: int, rows: seq[CheckResult]] = (0, @[])
    i: int = 1
  items = positionalArgs(args)
  if items.len < 2:
    echo "Usage: otter_repo_graph checks <repoRoot> <check> [check...] " &
      "[--parallel]"
    echo "  checks: stats  state[:Type]  yields:name  blast:name  ui"
    quit(1)
  rootDir = items[0]
  while i < items.len:
    got = parseCheck(items[i])
    if not got.ok:
      echo "no check named " & items[i] &
        "; the checks are stats, state, yields, blast, ui"
      quit(1)
    R.add(got.req)
    i = i + 1
  bParallel = flagPresent(args, "--parallel")
  got0 = runChecks(rootDir, R, bParallel)
  for line in checkLines(got0.readMillis, got0.rows, bParallel):
    echo line

proc runStats(args: seq[string]) {.role: actor,
    tag: "graph|stats|execution".} =
  ## args: the words after `stats`. Prints the summary a person reads,
  ## or the whole shape a window reads, but never both.
  var
    items: seq[string] = @[]
    rootDir: string = "."
    s: ProjectStats = default(ProjectStats)
  items = positionalArgs(args)
  if items.len > 0:
    rootDir = items[0]
  s = analyzeProject(rootDir)
  if flagPresent(args, "--json"):
    echo statsJson(s)
    return
  for line in summaryLines(s):
    echo line
  if s.error.len > 0:
    quit(1)


proc runCli*() {.role: orchestrator, tag: "graph|execution".} =
  var
    args: seq[string] = @[]
    cmd: string = ""
    rest: seq[string] = @[]
  args = cliArgs()
  if args.len == 0 or args[0] == "--help" or args[0] == "-h":
    printUsage()
    return
  cmd = args[0]
  if args.len > 1:
    rest = args[1 .. ^1]
  else:
    rest = @[]
  case cmd
  of "snapshot":
    runSnapshot(rest)
  of "artifacts":
    runArtifacts(rest)
  of "run":
    runSample(rest)
  of "stats":
    runStats(rest)
  of "blast":
    runBlast(rest)
  of "ui":
    runUi(rest)
  of "continuity":
    runContinuity(rest)
  of "regions":
    runRegions(rest)
  of "stamps":
    runStamps(rest)
  of "kinds":
    runKinds(rest)
  of "fix":
    runFix(rest)
  of "words":
    runWords(rest)
  of "similar":
    runSimilar(rest)
  of "doors":
    runDoors(rest)
  of "ready":
    runReady(rest)
  of "prompts":
    runPrompts(rest)
  of "state":
    runState(rest)
  of "yields":
    runYields(rest)
  of "diff":
    runDiff(rest)
  of "checks":
    runChecksCmd(rest)
  of "trace":
    runTraceCmd(rest)
  of "ct":
    runCtCmd(rest)
  else:
    printUsage()
    quit(1)


when isMainModule:
  runCli()

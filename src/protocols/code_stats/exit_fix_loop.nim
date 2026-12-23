## ==============================================================
## | exit_fix_loop.nim  <-  exit_fix.nim over a repository        |
## |------------------------------------------------------------|
## |   1. read     every .nim file of the repo; the names of all   |
## |               types that have ok and err, here and one level  |
## |               down in submodules/*/src                        |
## |   2. rewrite  the chosen files (src/ unless told otherwise)   |
## |   3. write    the changed files          (only with --write)  |
## |   4. check    `nim check` on each of them, side by side       |
## |   5. repair   a file that lacks the words gets                |
## |               `import protocols/containers/answer`            |
## |   6. repeat   4 and 5 while something was repaired            |
## ==============================================================
##
## What the compiler still says is printed as `file:line  message`; those few
## places need a person. Commit before a run: `git checkout .` undoes it.

import std/[os, sets, strutils]

import ./answer_fix_loop
import ./exit_fix
import ./kinds
import ../repo_graph/io_utils
import runePragmas

type
  ExitRunReport* {.role: truthState, tag: "fix".} = object
    ## What a run did, added up over all files. kept: `file:line` of the exits
    ## left alone (exit_fix.nim, Def. 2). left: compiler errors for a person.
    files*, merged*, shorter*, named*, imports*, rounds*: int
    linesBefore*, linesAfter*: int
    kept*, left*: seq[string]

proc typeFiles(root: string): seq[string] {.role: dataFetcher, tag: "fix".} =
  ## root: a repository. Its own .nim files and those of the libraries it pins.
  result = repoNimFiles(root)
  for kind, dir in walkDir(root / "submodules"):
    if not dirExists(dir / "src"):
      continue
    for p in walkDirRec(dir / "src"):
      if p.endsWith(".nim"):
        result.add(p)

proc fixExitsIn*(O: FixRunOptions): ExitRunReport {.role: orchestrator,
    tag: "fix".} =
  ## O: what to do. Steps 1 to 6 of the header; the report of the run.
  var
    N: HashSet[string] = initHashSet[string]()
    changed: seq[string] = @[]
    f: ExitFix = ExitFix()
    before: string = ""
    errs: seq[CheckError] = @[]
    fixes: FixRunReport = FixRunReport()
    imports: int = -1
  result = ExitRunReport()
  for p in typeFiles(O.root):
    N.incl(failableTypes(readFile(p)))
  for p in (if O.targets.len > 0: O.targets else: sourceOnly(O.root,
      repoNimFiles(O.root))):
    before = readFile(p)
    f = fixExits(before, N)
    for l in f.kept:
      result.kept.add(relTo(O.root, p) & ":" & $l)
    if f.text == before:
      continue
    changed.add(absolutePath(p))
    result.merged = result.merged + f.merged
    result.shorter = result.shorter + f.shorter
    result.named = result.named + f.named
    result.linesBefore = result.linesBefore + before.countLines()
    result.linesAfter = result.linesAfter + f.text.countLines()
    if O.write:
      writeFile(p, f.text)
  result.files = changed.len
  while O.write and changed.len > 0 and result.rounds < O.rounds and
      fixes.imports > imports:
    imports = fixes.imports
    result.rounds = result.rounds + 1
    errs = runChecks(O, changed)
    discard repairRound(O, errs, fixes)
  result.imports = fixes.imports
  for e in errs:
    result.left.add(relTo(O.root, e.path) & ":" & $e.line & "  " &
      e.msg.split("\n")[0])

proc exitLines*(R: ExitRunReport, write: bool): seq[string] {.role: helper,
    tag: "fix".} =
  ## R: a run, for a person: the counts, what was left alone, what is broken.
  result = @["EXITS - " & $(R.merged + R.shorter + R.named) &
    " hand-made exit(s) in " & $R.files & " file(s): " & $R.merged &
    " check(s) -> orReturn/orRaise, " & $R.shorter &
    " -> failed/succeeded, " & $R.named & " pair(s) -> Outcome; " &
    $(R.linesBefore - R.linesAfter) & " line(s) less, " & $R.imports &
    " import(s) added, " & $R.rounds & " check round(s)."]
  if not write:
    result.add("  (dry run: nothing written; add --write)")
  if R.kept.len > 0:
    result.add("KEPT - " & $R.kept.len & " exit(s) whose short form would " &
      "not mean the same (exit_fix.nim, Def. 2):")
    for k in R.kept:
      result.add("  " & k)
  if R.left.len > 0:
    result.add("LEFT - " & $R.left.len & " compiler error(s), for a person:")
    for l in R.left:
      result.add("  " & l)

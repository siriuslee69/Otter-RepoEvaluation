## ==============================================================
## | answer_fix_loop.nim  <-  the whole repository, with the compiler |
## |------------------------------------------------------------|
## | answer_fix.nim rewrites text. This file walks a repository  |
## | with it and then lets the Nim compiler point at every       |
## | reader it could not see:                                    |
## |                                                             |
## |   1. read     every .nim file of the repo (no submodules)   |
## |   2. rewrite  answer tuples in the chosen files (src/)      |
## |   3. callers  `v.X` -> `v.value`, by routine name           |
## |   4. write    the changed files                             |
## |   5. check    `nim check` on every file that changed or     |
## |               names a rewritten routine, side by side       |
## |   6. repair   each error this loop knows how to answer:     |
## |                 undeclared field 'X' ... Answer -> .value    |
## |                 undeclared 'Answer' / 'answer' / 'refuse'    |
## |                   -> import protocols/containers/answer     |
## |   7. repeat   5 and 6 until nothing is repaired (at most 6) |
## |                                                             |
## | What stays is printed as `file:line  message`: those few    |
## | places need a person (a tuple unpacked into three names, a  |
## | value of another type handed to answer()).                  |
## ==============================================================
##
## The repository should be committed before a run: the rewrite is
## undone with `git checkout .`, and `git diff` shows every change.

import std/[algorithm, os, osproc, sets, strutils, tables]

import ./answer_fix
import ./inventory
import ./kinds
import ../repo_graph/io_utils
import runePragmas

type
  FixRunOptions* {.role: configurator, tag: "fix".} = object
    ## root: the repository. targets: files whose tuples are rewritten
    ## (empty: its src/). write: change files (else only report).
    ## rounds: most check rounds. jobs: checks run side by side.
    ## nimFlags: extra words for `nim check` (e.g. --threads:on).
    root*: string
    targets*: seq[string]
    write*: bool
    rounds*: int
    jobs*: int
    nimFlags*: string

  FixRunReport* {.role: truthState, tag: "fix".} = object
    ## What a run did. rewrites/skips: per file (relative path). readers:
    ## `.X` turned into `.value`. imports: files that got the import.
    ## left: compiler errors nobody answered, `file:line  message`.
    rewrites*: seq[(string, AnswerRewrite)]
    skips*: seq[(string, AnswerSkip)]
    files*: int
    edits*: int
    readers*: int
    mismatches*: int
    docs*: int
    imports*: int
    rounds*: int
    left*: seq[string]
    earlier*: int

  CheckError* {.role: preparedData, tag: "fix".} = object
    ## One `file(line, col) Error: message` of `nim check`.
    path*: string
    line*: int
    col*: int
    msg*: string

const
  answerImport*: string = "import protocols/containers/answer"
    ## What a file that now names Answer needs (Fylgia-Utils on the path).
  answerWords: array[8, string] = ["Answer", "answer", "refuse", "Outcome",
    "succeeded", "failed", "orReturn", "orRaise"]
    ## The names that module hands out.

proc repoNimFiles*(root: string): seq[string] {.role: dataFetcher,
    tag: "fix".} =
  ## root: a repository. Every .nim file of its own (no submodules).
  result = @[]
  for p in listAllSourceFiles(root):
    if p.endsWith(".nim") and "/submodules/" notin normalizeSlashes(p):
      result.add(absolutePath(p))

proc docFiles(root: string): seq[string] {.role: dataFetcher, tag: "fix".} =
  ## root: a repository. README.md and every .md below docs/: their code
  ## examples read the same fields, and no compiler checks them.
  result = @[]
  if fileExists(root / "README.md"):
    result.add(root / "README.md")
  if dirExists(root / "docs"):
    for p in walkDirRec(root / "docs"):
      if p.endsWith(".md"):
        result.add(p)

proc relTo*(root, p: string): string {.role: helper, tag: "fix".} =
  ## root/p: a repository and a file in it. The file's path from the root.
  result = normalizeSlashes(relativePath(p, absolutePath(root)))

proc placeOf(line: string): tuple[ok: bool, path: string, line, col: int,
    rest: string] {.role: parser, tag: "fix".} =
  ## line: one printed line. ok when it starts with `path(line, col) `
  ## (the path holds no space); rest: what follows that.
  var
    a: int = line.find(".nim(")
    b: int = 0
    nums: seq[string] = @[]
  result = (ok: false, path: "", line: 0, col: 0, rest: "")
  if a < 0 or ' ' in line[0 ..< a]:
    return
  b = line.find(") ", a)
  if b < 0:
    return
  nums = line[a + 5 ..< b].split(", ")
  if nums.len != 2 or not nums[0].allCharsInSet(Digits) or
      not nums[1].allCharsInSet(Digits):
    return
  result = (ok: true, path: line[0 ..< a + 4], line: parseInt(nums[0]),
    col: parseInt(nums[1]), rest: line[b + 2 .. ^1])

proc parseErrors(output: string): seq[CheckError] {.role: parser,
    tag: "fix".} =
  ## output: what `nim check` printed. Every `path(line, col) Error: msg`;
  ## the lines below one that carry no place of their own belong to its
  ## msg (a long type mismatch goes on over several lines).
  var
    p: tuple[ok: bool, path: string, line, col: int, rest: string] = (false,
      "", 0, 0, "")
    open: bool = false
  result = @[]
  for line in output.splitLines():
    p = placeOf(line)
    if p.ok:
      open = p.rest.startsWith("Error: ")
      if open:
        result.add(CheckError(path: p.path, line: p.line, col: p.col,
          msg: p.rest[7 .. ^1]))
      continue
    if open and result[^1].msg.len < 4000:
      result[^1].msg.add("\n" & line)


proc runChecks*(O: FixRunOptions, P: seq[string]): seq[CheckError] {.
    role: dataFetcher, tag: "fix".} =
  ## O: options. P: files to check. `nim check` on each, side by side;
  ## every error they print, once.
  var
    tmp: string = getTempDir() / "otter-fix-answers-" & $getCurrentProcessId()
    cmds: seq[string] = @[]
    seen: HashSet[string] = initHashSet[string]()
    key: string = ""
  result = @[]
  createDir(tmp)
  for i, p in P:
    cmds.add("nim check --hints:off --warnings:off --colors:off " &
      "--errorMax:200 " & O.nimFlags & " " & quoteShell(p) & " > " &
      quoteShell(tmp / ($i & ".txt")) & " 2>&1")
  discard execProcesses(cmds, {poEvalCommand}, n = max(1, O.jobs))
  for i in 0 ..< P.len:
    for e in parseErrors(readFile(tmp / ($i & ".txt"))):
      key = e.path & ":" & $e.line & ":" & $e.col & ":" & e.msg
      if key notin seen:
        seen.incl(key)
        result.add(e)
  removeDir(tmp)

proc needsImport(msg: string): bool {.role: parser, tag: "fix".} =
  ## msg: an error message. True when the file lacks Answer or its helpers.
  for w in answerWords:
    for form in ["undeclared identifier: ", "undeclared routine: ",
        "undeclared field: "]:
      if (form & "'" & w & "'") in msg:
        return true
  result = false

proc fieldOf(msg: string): string {.role: parser, tag: "fix".} =
  ## msg: an error message. X of "undeclared field: 'X' for type
  ## ...Answer...", "" for every other message.
  var
    a: int = msg.find("undeclared field: '")
    b: int = 0
  result = ""
  if a < 0 or "Answer" notin msg or needsImport(msg):
    return
  a = a + "undeclared field: '".len
  b = msg.find('\'', a)
  if b > a and msg[a ..< b] != "." and msg[a ..< b] != "value":
    result = msg[a ..< b]

proc between(s, a, b: string, fromEnd: bool): string {.role: parser,
    tag: "fix".} =
  ## s: a message. The text between `a` and the next `b` ("" when either
  ## is missing). fromEnd: take the LAST `a`.
  var
    i: int = if fromEnd: s.rfind(a) else: s.find(a)
    j: int = 0
  result = ""
  if i < 0:
    return
  i = i + a.len
  j = s.find(b, i)
  if j < 0:
    j = s.len
  result = s[i ..< j]

proc unqualified*(t: string): string {.role: sanitizer, tag: "fix".} =
  ## t: a type as the compiler prints it. Module names dropped:
  ##   "seq[handshake_records.AmeClientFinish]" -> "seq[AmeClientFinish]"
  var
    word: string = ""
  result = ""
  for c in t:
    if c in {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
      word.add(c)
      continue
    if c != '.':
      result.add(word)
      result.add(c)
    word = ""
  result.add(word)

proc argumentFix(text: string, e: CheckError): tuple[text: string,
    ok: bool] {.role: orchestrator, tag: "fix".} =
  ## text/e: a file and a "type mismatch" of a call whose routine now takes
  ## an Answer. An argument the compiler lists as `[n] call(..): tuple[ok:
  ## bool, ..` is wrapped in fromTuple.
  var
    expr: string = ""
    callee: string = ""
  result = (text: text, ok: false)
  for l in e.msg.split("\n"):
    if not l.startsWith("  [") or ": tuple[ok: bool" notin l or "] " notin l:
      continue
    expr = l[l.find("] ") + 2 ..< l.find(": tuple[ok: bool")]
    if "(" notin expr:
      continue
    callee = expr[0 ..< expr.find("(")]
    callee = callee[callee.rfind(".") + 1 .. ^1]
    return wrapCallAt(text, e.line, callee)

proc defaultAt(text: string, line: int, valueType: string): tuple[text: string,
    ok: bool] {.role: orchestrator, tag: "fix".} =
  ## text/line: where the compiler said "got 'tuple[..]' for
  ## 'default(tuple[..])' but expected 'Answer[T]'". The one
  ## `default(tuple[...])` on that line becomes `default(Answer[T])`.
  var
    m: string = maskCode(text)
    ls: int = lineIndex(text, line)
    at: int = -1
    close: int = 0
  result = (text: text, ok: false)
  if ls >= 0:
    at = m.find("default(tuple[", ls)
  if at < 0 or at > m.find('\n', ls):
    return
  close = closeOf(m, at + 13)
  if close < 0:
    return
  result = (text: applyEdits(text, @[FixEdit(first: at + 8, last: close + 1,
    by: "Answer[" & valueType & "]")]).text, ok: true)

proc mismatchFix(text: string, e: CheckError): tuple[text: string,
    ok: bool] {.role: orchestrator, tag: "fix".} =
  ## text: the file of e. e: a "type mismatch: got 'A' for 'expr' but
  ## expected 'B'" error. One of the three answers of answer_fix.nim:
  ##
  ##   got        expr          expected     answer
  ##   ---------  ------------  -----------  -----------------------------
  ##   a tuple    (..), if ..   Answer[T]    constructorsOn (the Answer form)
  ##   a tuple    call(..)      Answer[T]    wrapCallAt    (fromTuple)
  ##   Answer[T]  anything      tuple[..]    holderAt      (the holder too)
  ##   Answer[A]  answer(..)    Answer[B]    retypeAt      (answer[B](..))
  ##   proc: tuple a name        proc: Answer routineNamed  (its return type)
  ## A type the compiler prints as `Alias = Answer[T]` is read as Answer[T].
  var
    got: string = between(e.msg, "got '", "' for '", false)
    expr: string = between(e.msg, "' for '", "' but expected '", false)
    want: string = between(e.msg, "' but expected '", "'", true)
    field: string = ""
    callee: string = ""
  result = (text: text, ok: false)
  if "type mismatch" notin e.msg:
    return
  if got.len == 0 and "Answer[" in e.msg:
    return argumentFix(text, e)
  if got.len == 0:
    return
  if " = " in got:
    got = got[got.find(" = ") + 3 .. ^1]
  if " = " in want:
    want = want[want.find(" = ") + 3 .. ^1]
  if got.startsWith("proc ") and "tuple[ok: bool" in got and
      expr.allCharsInSet({'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}):
    return routineNamed(text, expr)
  if got.startsWith("proc ") and "tuple[ok: bool" in got and
      expr.startsWith("proc"):
    return lambdaAt(text, e.line)
  if got.startsWith("Answer[") and want.startsWith("tuple["):
    return holderAt(text, e.line)
  if got.startsWith("Answer[") and want.startsWith("Answer["):
    return retypeAt(text, e.line, unqualified(want[7 ..< ^1]))
  if not want.startsWith("Answer[") or not (got.startsWith("(") or
      got.startsWith("tuple[")):
    return
  if expr.startsWith("default(tuple["):
    return defaultAt(text, e.line, unqualified(want[7 ..< ^1]))
  if expr.startsWith("(") or expr.startsWith("if "):
    for part in between(got, "tuple[", "]", false).split(", "):
      if ':' in part and part.split(':')[0].strip() notin ["ok", "err"]:
        field = part.split(':')[0].strip()
    return constructorsOn(text, e.line, e.col, unqualified(want[7 ..< ^1]),
      field)
  if got.startsWith("tuple[") and '(' in expr:
    callee = expr[0 ..< expr.find('(')]
    callee = callee[callee.rfind('.') + 1 .. ^1]
    return wrapCallAt(text, e.line, callee)

proc readerFix(text: string, e: CheckError, field: string): tuple[
    text: string, ok: bool] {.role: orchestrator, tag: "fix".} =
  ## text: one file. e: an "undeclared field" error at a `.X`. The `.X`
  ## becomes `.value`; when the column misses, the line's only `.X` does.
  var
    ls: int = lineIndex(text, e.line)
    le: int = 0
    at: int = 0
    hits: seq[int] = @[]
  result = (text: text, ok: false)
  if ls < 0:
    return
  le = text.find('\n', ls)
  if le < 0:
    le = text.len
  at = ls + e.col - 1
  if at < le and text.continuesWith("." & field, at) and (at + 1 +
      field.len >= text.len or text[at + 1 + field.len] notin
      {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}):
    hits = @[at]
  else:
    at = text.find("." & field, ls)
    while at >= 0 and at < le:
      if at + 1 + field.len >= text.len or text[at + 1 + field.len] notin
          {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}:
        hits.add(at)
      at = text.find("." & field, at + 1)
  if hits.len != 1:
    return
  result = (text: text[0 .. hits[0]] & "value" & text[hits[0] + 1 +
    field.len .. ^1], ok: true)

proc importAt(lines: seq[string]): int {.role: parser, tag: "fix".} =
  ## lines: one file. The line index after its last top-level import (or
  ## 0 when it has none).
  var
    open: int = 0
    i: int = 0
  result = 0
  while i < lines.len:
    if lines[i].startsWith("import ") or lines[i].startsWith("from "):
      open = lines[i].count('[') - lines[i].count(']')
      while open > 0 and i + 1 < lines.len:
        i = i + 1
        open = open + lines[i].count('[') - lines[i].count(']')
      result = i + 1
    i = i + 1

proc addImport(text: string): tuple[text: string, ok: bool] {.
    role: orchestrator, tag: "fix".} =
  ## text: one file. Adds `import protocols/containers/answer` unless it
  ## is there already. A file that imports another module called
  ## `answer` gets it under the name fylgiaAnswer.
  var
    lines: seq[string] = text.split('\n')
    line: string = answerImport
  result = (text: text, ok: false)
  for l in lines:
    if "protocols/containers/answer" in l:
      return
    if l.startsWith("import") and (l.strip().endsWith("/answer") or
        l.strip().endsWith(" answer")):
      line = answerImport & " as fylgiaAnswer"
  lines.insert(line, importAt(lines))
  result = (text: lines.join("\n"), ok: true)

proc repairFile(text: string, F: seq[CheckError],
    R: var FixRunReport): tuple[text: string, ok: bool] {.
    role: orchestrator, tag: "fix".} =
  ## text: one file. F: its errors. Each one this loop can answer, from
  ## the last line up, so an answer does not move the lines still to come.
  var
    S: seq[CheckError] = F
    got: tuple[text: string, ok: bool] = (text, false)
    imported: bool = false
  result = (text: text, ok: false)
  S.sort(proc (a, b: CheckError): int =
    result = cmp(b.line, a.line)
    if result == 0:
      result = cmp(b.col, a.col))
  for e in S:
    got = (result.text, false)
    if fieldOf(e.msg).len > 0:
      got = readerFix(result.text, e, fieldOf(e.msg))
      if got.ok:
        R.readers = R.readers + 1
    elif "type mismatch" in e.msg:
      got = mismatchFix(result.text, e)
      if got.ok:
        R.mismatches = R.mismatches + 1
    elif needsImport(e.msg) and not imported:
      imported = true
      got = addImport(result.text)
      if got.ok:
        R.imports = R.imports + 1
    if got.ok:
      result = (text: got.text, ok: true)

proc repairRound*(O: FixRunOptions, E: seq[CheckError],
    R: var FixRunReport): HashSet[string] {.role: truthBuilder, tag: "fix".} =
  ## E: the errors of one check round. Each one this loop can answer is
  ## answered in its file (inside the repository only). The files changed.
  var
    byFile: Table[string, seq[CheckError]] =
      initTable[string, seq[CheckError]]()
    root: string = normalizeSlashes(absolutePath(O.root)) & "/"
    got: tuple[text: string, ok: bool] = ("", false)
  result = initHashSet[string]()
  for e in E:
    if normalizeSlashes(e.path).startsWith(root) and "/submodules/" notin
        normalizeSlashes(e.path):
      byFile.mgetOrPut(e.path, @[]).add(e)
  for path, F in byFile:
    got = repairFile(readFile(path), F, R)
    if got.ok and O.write:
      writeFile(path, got.text)
      result.incl(path)

proc mentions(text: string, N: HashSet[string]): bool {.role: parser,
    tag: "fix".} =
  ## text: a file. True when any name of N stands in it as a word.
  var
    at: int = 0
  for n in N:
    at = text.find(n)
    while at >= 0:
      if (at == 0 or text[at - 1] notin {'a' .. 'z', 'A' .. 'Z', '0' .. '9',
          '_'}) and (at + n.len >= text.len or text[at + n.len] notin
          {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}):
        return true
      at = text.find(n, at + 1)
  result = false

proc errorKey(root: string, e: CheckError): string {.role: parser,
    tag: "fix".} =
  ## root/e: the repository and one error. What stays the same when lines
  ## above it move: the file and the first line of the message.
  result = relTo(root, e.path) & "|" & e.msg.split("\n")[0]

proc fixAnswers*(O: FixRunOptions): FixRunReport {.role: orchestrator,
    tag: "fix".} =
  ## O: what to do. Steps 1 to 7 of the header; the report of the run.
  var
    all: seq[string] = repoNimFiles(O.root)
    targets: HashSet[string] = initHashSet[string]()
    texts: Table[string, string] = initTable[string, string]()
    aliases: Table[string, AnswerShape] = initTable[string, AnswerShape]()
    defined: CountTable[string] = initCountTable[string]()
    rewritten: Table[string, AnswerShape] = initTable[string, AnswerShape]()
    named: HashSet[string] = initHashSet[string]()
    byName: Table[string, AnswerShape] = initTable[string, AnswerShape]()
    changed: HashSet[string] = initHashSet[string]()
    toCheck: seq[string] = @[]
    errs: seq[CheckError] = @[]
    f: AnswerFileFix = AnswerFileFix()
    r: tuple[text: string, applied: int] = ("", 0)
    repaired: HashSet[string] = initHashSet[string]()
    before: CountTable[string] = initCountTable[string]()
    key: string = ""
  result = FixRunReport()
  for p in (if O.targets.len > 0: O.targets else: sourceOnly(O.root, all)):
    targets.incl(absolutePath(p))
  for p in all:
    texts[p] = readFile(p)
    for n in routineNames(texts[p]):
      defined.inc(n)
    if p in targets:
      for k, v in collectAliases(texts[p]):
        aliases[k] = v
  for p in all:
    if p notin targets:
      continue
    f = fixAnswersInText(texts[p], aliases)
    for w in f.rewrites:
      result.rewrites.add((relTo(O.root, p), w))
      named.incl(w.name)
      if w.kind == "routine":
        rewritten[w.name] = w.shape
    for s in f.skips:
      result.skips.add((relTo(O.root, p), s))
    if f.edits > 0:
      texts[p] = f.text
      result.edits = result.edits + f.edits
      changed.incl(p)
  byName = uniqueRewritten(defined, rewritten)
  for p in all:
    r = applyEdits(texts[p], callerEdits(texts[p], byName))
    if r.applied > 0:
      texts[p] = r.text
      result.readers = result.readers + r.applied
      changed.incl(p)
  for p in docFiles(O.root):
    r = applyEdits(readFile(p), callerEdits(readFile(p), byName))
    if r.applied > 0:
      result.docs = result.docs + r.applied
      if O.write:
        writeFile(p, r.text)
  result.files = changed.len
  if not O.write:
    return
  for p in all:
    if p in changed or mentions(texts[p], named):
      toCheck.add(p)
  if changed.len == 0:
    toCheck = all
  for e in (if O.rounds > 0: runChecks(O, toCheck) else: @[]):
    before.inc(errorKey(O.root, e))
  for p in changed:
    writeFile(p, texts[p])
  while result.rounds < O.rounds:
    result.rounds = result.rounds + 1
    errs = runChecks(O, toCheck)
    repaired = repairRound(O, errs, result)
    if repaired.len == 0:
      break
  ## An error counts as older than the run only in a file the run did not
  ## change: in a changed file it may be the rewrite's own (nebel/handshake.nim:
  ## a moved Bifrost pin broke it first, the rewrite left it broken). A
  ## repair-only run (nothing rewritten) shows everything that is left.
  for e in errs:
    key = errorKey(O.root, e)
    if before.getOrDefault(key) > 0 and e.path notin changed and
        changed.len > 0:
      before.inc(key, -1)
      result.earlier = result.earlier + 1
      continue
    result.left.add(relTo(O.root, e.path) & ":" & $e.line & "  " &
      e.msg.split("\n")[0])

proc fixLines*(R: FixRunReport, write: bool): seq[string] {.role: helper,
    tag: "fix".} =
  ## R: a run. What it did, for a person: counts, skips, and what is left.
  result = @[]
  result.add("ANSWER FIX - " & $R.rewrites.len & " site(s) became Answer[T] " &
    "in " & $R.files & " file(s); " & $R.edits & " edit(s), " & $R.readers &
    " reader(s) -> .value, " & $R.mismatches & " type mismatch(es) answered, " & $R.imports & " import(s) added, " & $R.docs & " reader(s) in README/docs, " & $R.rounds &
    " check round(s).")
  if not write:
    result.add("  (dry run: nothing written; add --write)")
  for (p, s) in R.skips:
    result.add("  skip  " & p & ":" & $s.line & "  " & s.why)
  if R.earlier > 0:
    result.add("  (" & $R.earlier & " error(s) were there before the run; not counted)")
  if R.left.len > 0:
    result.add("LEFT - " & $R.left.len & " compiler error(s) this loop " &
      "cannot answer; each needs a person:")
    for l in R.left:
      result.add("  " & l)

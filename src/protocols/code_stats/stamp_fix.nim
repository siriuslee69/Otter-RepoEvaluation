## ==============================================================
## | stamp_fix.nim  <-  a stamp becomes a template                 |
## |------------------------------------------------------------|
## |   before                          after                      |
## |     proc peersDir*(h: Home) ..      template stampDir(word)  |
## |     proc spoolDir*(h: Home) ..        proc `word Dir`*(h ..  |
## |     proc logDir*(h: Home) ..        stampDir(peers)          |
## |                                     stampDir(spool)          |
## |                                     stampDir(log)            |
## ==============================================================
##
## Def. 1 (word pasting): inside a template, a name in backticks is put together
## from its parts, and a part that is a parameter is filled in:
##
##   `word DirName`   with word = peers   ->   peersDirName
##
## Nim does this by itself; no macro is needed. A maintainer reads the template
## as an ordinary routine with a gap in it.
##
## Def. 2 (stem): what is left of the members' names after the part they share is
## taken off (peers, spool, log). A hole made of the stem and a fixed rest is
## written with word pasting; any other hole becomes a parameter of its own.
##
## What is rewritten: stamps that say "template" (stamps.nim), three members or
## more, all in one file, with the same plain comments inside. Each routine is
## replaced where it stands, so the order of the file does not change; its own
## description moves above its line.
##
## The loop: check -> rewrite -> check again. A file that gives a new compiler
## error (its own or in a file that calls a member) is put back as it was and
## listed as LEFT.

import std/[algorithm, os, sets, strutils]

import ./answer_fix
import ./answer_fix_loop
import ./kinds
import ./stamps
import ../repo_graph/io_utils
import runePragmas

type
  StampFix* {.role: truthState, tag: "fix".} = object
    ## text: the file after the fix. groups/routines: what was rewritten.
    text*: string
    groups*, routines*: int
    names*: seq[string]

  StampRunReport* {.role: truthState, tag: "fix".} = object
    ## A run over a repository. left: files put back, with the first error.
    files*, groups*, routines*, linesLess*: int
    left*: seq[string]

  Gap {.role: preparedData, tag: "fix".} = object
    ## How one hole is written in the template, and what each member's line
    ## hands in for it ("" when the stem already covers it).
    hole: seq[string]
    inside, param: string

proc sharedStart(A: seq[string]): int {.role: math, tag: "fix".} =
  ## A: words. How many letters they share at the front.
  result = 0
  while true:
    for a in A:
      if result >= a.len or a[result] != A[0][result]:
        return
    result = result + 1

proc sharedEnd(A: seq[string], front: int): int {.role: math, tag: "fix".} =
  ## A/front: words, and what they share at the front already.
  result = 0
  while true:
    for a in A:
      if result >= a.len - front or a[a.len - 1 - result] !=
          A[0][A[0].len - 1 - result]:
        return
    result = result + 1

proc isName(s: string): bool {.role: parser, tag: "fix".} =
  ## s: could stand in the code as a name of its own.
  result = s.len > 0 and s[0] in Letters
  for c in s:
    result = result and c in Letters + Digits

proc stemsOf*(names: seq[string]): seq[string] {.role: parser, tag: "fix".} =
  ## names: the members. Def. 2; empty when a stem would be no name.
  var
    a: int = sharedStart(names)
    b: int = sharedEnd(names, a)
  result = @[]
  # `Hash` and `Host` share an H: a stem starts where a word of the name starts
  while a > 0 and names[0][a - 1] in UppercaseLetters:
    a = a - 1
  while b > 0 and names[0][names[0].len - b] in LowercaseLetters:
    b = b - 1
  for n in names:
    result.add(n[a ..< n.len - b])
    if not isName(result[^1]):
      return @[]

proc pasted(hole, S: seq[string]): string {.role: parser, tag: "fix".} =
  ## hole/S: the hole written with the stem: "`nebel word Slots`"; "" when it is
  ## not made of the stem and a fixed rest.
  var
    at: int = if S.len > 0: hole[0].find(S[0]) else: -1
    front: string = ""
    back: string = ""
  if at < 0 or hole[0][0] notin Letters:
    return ""
  front = hole[0][0 ..< at]
  back = hole[0][at + S[0].len .. ^1]
  for i in 0 ..< hole.len:
    if hole[i] != front & S[i] & back:
      return ""
  result = "`" & [front, "word", back].join(" ").strip() & "`"
  if front.len + back.len == 0:
    result = "word"

proc gapsOf(S: Stamp, stems: seq[string]): seq[Gap] {.role: parser, tag: "fix".} =
  ## S/stems: every hole and how it is filled.
  var
    n: int = 0
    g: Gap = Gap()
  result = @[]
  for h in S.holes:
    g = Gap(hole: h, inside: pasted(h, stems))
    if g.inside.len == 0:
      n = n + 1
      g.param = "part" & $n
      g.inside = g.param
    result.add(g)

proc plainComments(text, m: string, r: StampRoutine): seq[string] {.role: parser,
    tag: "fix".} =
  ## text/m/r: the `#` comments inside a routine that are not its description.
  var
    L: seq[string] = text.split('\n')
    M: seq[string] = m.split('\n')
  result = @[]
  for i in r.line - 1 ..< r.lastLine:
    if L[i].strip().startsWith("##"):
      continue
    if L[i].strip(leading = false).len > M[i].strip(leading = false).len:
      result.add(L[i][M[i].strip(leading = false).len .. ^1].strip())

proc description(L: seq[string], r: StampRoutine): seq[string] {.role: parser,
    tag: "fix".} =
  ## L/r: the `##` lines of a routine, at the left wall.
  result = @[]
  for i in r.line - 1 ..< r.lastLine:
    if L[i].strip().startsWith("##"):
      result.add(L[i].strip())

proc bodyOf(text: string, r: StampRoutine, G: seq[Gap]): seq[string] {.
    role: parser, tag: "fix".} =
  ## text/r/G: the first member with its holes filled in, two steps further right,
  ## without its description.
  var
    first: int = lineIndex(text, r.line)
    last: int = r.words[^1].last
    E: seq[FixEdit] = @[]
  result = @[]
  for w in r.words:
    for g in G:
      if w.text == g.hole[0]:
        E.add(FixEdit(first: w.first - first, last: w.last - first,
          by: g.inside))
  for l in applyEdits(text[first ..< last], E).text.split('\n'):
    if not l.strip().startsWith("##"):
      result.add(if l.len > 0: "  " & l else: l)

proc templateName(names: seq[string], stem, text: string): string {.role: parser,
    tag: "fix".} =
  ## names/stem/text: "stamp" and the part the members share; a number behind it
  ## when the file has that name already.
  var
    rest: string = names[0].replace(stem, "")
    n: int = 2
  if rest.len == 0:
    rest = "routine"
  result = "stamp" & rest[0].toUpperAscii() & rest[1 .. ^1]
  while result in text:
    result = result.strip(chars = Digits, leading = false) & $n
    n = n + 1

proc oneFits(S: Stamp, text, m: string): bool {.role: parser, tag: "fix".} =
  ## S/text/m: a stamp of this file that can be rewritten (header).
  result = S.says == "template" and S.members.len >= 3
  for r in S.members:
    result = result and plainComments(text, m, r) ==
      plainComments(text, m, S.members[0])
  # one word that fills two different holes cannot be told apart
  for i in 0 ..< S.holes.len:
    for j in i + 1 ..< S.holes.len:
      result = result and S.holes[i][0] != S.holes[j][0]

proc rewrite(text: string, S: Stamp): string {.role: actor, tag: "fix".} =
  ## text/S: the file with this one stamp as a template.
  var
    L: seq[string] = text.split('\n')
    names: seq[string] = @[]
    stems: seq[string] = @[]
    G: seq[Gap] = @[]
    params: seq[string] = @[]
    name: string = ""
    given: seq[string] = @[]
    put: seq[string] = @[]
  for r in S.members:
    names.add(r.name)
  stems = stemsOf(names)
  if stems.len == 0:
    stems = names
  G = gapsOf(S, stems)
  name = templateName(names, stems[0], text)
  params = @["word"]
  for g in G:
    if g.param.len > 0:
      params.add(g.param)
  for i in countdown(S.members.high, 0):
    given = @[stems[i]]
    for g in G:
      if g.param.len > 0:
        given.add(g.hole[i])
    put = description(L, S.members[i])
    put.add(name & "(" & given.join(", ") & ")")
    if i == 0:
      put = @["template " & name & "(" & params.join(", ") &
        ": untyped) {.role: helper.} =",
        "  ## Writes one routine of this kind; a name in backticks is put together,",
        "  ## word = " & stems[0] & " gives " & names[0] & "."] &
        bodyOf(text, S.members[0], G) & @[""] & put
    L = L[0 ..< S.members[i].line - 1] & put & L[S.members[i].lastLine .. ^1]
  result = L.join("\n")

proc fixStamps*(text: string): StampFix {.role: orchestrator, tag: "fix".} =
  ## text: one Nim file. Every stamp in it that can be, as a template.
  var
    again: bool = true
    m: string = ""
    next: string = ""
  result = StampFix(text: text)
  while again:
    again = false
    m = maskCode(result.text)
    for s in stampsIn(routinesOf("", result.text)).items:
      if again or not oneFits(s, result.text, m):
        continue
      next = rewrite(result.text, s)
      if next.countLines() >= result.text.countLines():
        continue
      result.text = next
      result.groups = result.groups + 1
      result.routines = result.routines + s.members.len
      for r in s.members:
        result.names.add(r.name)
      again = true

proc usersOf(files, names: seq[string]): seq[string] {.role: dataFetcher,
    tag: "fix".} =
  ## files/names: the files that say one of these names.
  var
    W: HashSet[string] = names.toHashSet()
    text: string = ""
  result = @[]
  for p in files:
    text = readFile(p)
    for w in wordsOf(text, maskCode(text), 0, text.len):
      if w.text in W:
        result.add(absolutePath(p))
        break

proc errorSet(E: seq[CheckError]): HashSet[string] {.role: parser, tag: "fix".} =
  ## E: compiler errors without their line, which a rewrite moves.
  result = initHashSet[string]()
  for e in E:
    result.incl(e.path & "  " & e.msg.split('\n')[0])

proc fixStampsIn*(O: FixRunOptions): StampRunReport {.role: orchestrator,
    tag: "fix".} =
  ## O: what to do. One file after the other: check, rewrite, check again, and
  ## back as it was when that gave a new error.
  var
    all: seq[string] = repoNimFiles(O.root)
    f: StampFix = StampFix()
    before: string = ""
    P: seq[string] = @[]
    news: seq[string] = @[]
    old: HashSet[string] = initHashSet[string]()
  result = StampRunReport()
  for p in (if O.targets.len > 0: O.targets else: sourceOnly(O.root, all)):
    before = readFile(p)
    f = fixStamps(before)
    if f.groups == 0:
      continue
    news = @[]
    if O.write:
      P = usersOf(all, f.names)
      old = errorSet(runChecks(O, P))
      writeFile(p, f.text)
      for e in errorSet(runChecks(O, P)) - old:
        news.add(e)
    if news.len > 0:
      writeFile(p, before)
      news.sort()
      result.left.add(relTo(O.root, p) & "  " & news[0])
      continue
    result.files = result.files + 1
    result.groups = result.groups + f.groups
    result.routines = result.routines + f.routines
    result.linesLess = result.linesLess + before.countLines() - f.text.countLines()

proc stampFixLines*(R: StampRunReport, write: bool): seq[string] {.role: helper,
    tag: "fix".} =
  ## R: a run, for a person.
  result = @["STAMP FIX - " & $R.routines & " routine(s) in " & $R.groups &
    " group(s) written by a template, " & $R.files & " file(s), " &
    $R.linesLess & " line(s) less."]
  if not write:
    result.add("  (dry run: nothing written, nothing compiled; add --write)")
  for l in R.left:
    result.add("  LEFT - put back: " & l)

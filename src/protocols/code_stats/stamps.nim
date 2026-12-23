## ==============================================================
## | stamps.nim  <-  routines that are the same but for a few words |
## |------------------------------------------------------------|
## |   proc peersDir*(h: Home): string =  h.base / peersDirName   |
## |   proc spoolDir*(h: Home): string =  h.base / spoolDirName   |
## |   proc logDir*(h: Home): string   =  h.base / logDirName     |
## |        ^^^^^                                  ^^^^^           |
## |        the only words that differ                            |
## ==============================================================
##
## Def. 1 (stamp): two or more routines whose words are the same, one by one,
## except in a few places. Comments do not count.
## Def. 2 (hole): one of those places. Places that change together (the same word
## twice) are one hole.
##
##   the holes hold                 says        what to write instead
##   -----------------------------  ----------  ------------------------------------
##   nothing but the name           same        one routine; the others go
##   only numbers and texts         parameter   one routine that takes the value
##   types (and values)             generic     one routine for any T
##   names of routines, constants   template    a template that writes them all
##                                                (stamp_fix.nim does it)
##
## Def. 3 (free hole): a hole that says nothing about the work: the routine's name,
## the name of one of its parameters, a word inside its pragma. Not counted above.
##
## A template that needs more than `mostGiven` words per line beside the name is no
## help to a reader: such a group is not reported. Nor is one where more than a third
## of the words differ; those routines only happen to have the same length.
##
## How it differs from families.nim: that file measures the SHAPE of routines
## (counts of loops, branches ...) and finds relatives. This file compares the
## words, so what it reports can be replaced without thinking.
##
## Reported: three or more members that save `minSavedMany` lines, or a pair that
## saves `minSavedPair`. Below that the repetition is easier to read than its cure.

import std/[algorithm, sequtils, strutils, tables]

import ./answer_fix
import ../repo_graph/io_utils
import runePragmas

type
  Word* {.role: preparedData, tag: "stats".} = object
    ## One word, number, text or sign of the code: text[first ..< last].
    text*: string
    first*, last*: int

  StampRoutine* {.role: preparedData, tag: "stats".} = object
    ## One routine at the left wall of a file. line/lastLine: 1-based.
    path*, name*: string
    line*, lastLine*: int
    codeLines*: int
      ## lines that are not empty and not only a comment
    words*: seq[Word]

  Stamp* {.role: preparedData, tag: "stats".} = object
    ## A group (Def. 1). holes: per hole, the word of each member; the first
    ## one is the name. saved: lines that would go.
    members*: seq[StampRoutine]
    holes*: seq[seq[string]]
    says*: string
    given*: int
      ## holes that are not free (Def. 3)
    saved*: int

  StampReport* {.role: truthState, tag: "stats".} = object
    ## items: most lines saved first.
    items*: seq[Stamp]
    total*, saved*: int

const
  leastWords: int = 18
    ## Shorter routines are not compared: a one-line getter is no bloat.
  mostHoles: int = 6
  mostGiven: int = 2
  minSavedMany*: int = 6
  minSavedPair*: int = 8
  stampsShown*: int = 12
  starts: array[2, string] = ["proc ", "func "]
  letters: set[char] = {'a' .. 'z', 'A' .. 'Z', '_', '\x80' .. '\xff'}

proc wordEnd(m: string, i: int): int {.role: parser, tag: "stats".} =
  ## m/i: masked text and where a word starts. Where it ends (one past).
  result = i + 1
  if m[i] in letters or m[i] in Digits:
    while result < m.len and (m[result] in letters or m[result] in Digits or
        (m[i] in Digits and m[result] == '\'')):
      result = result + 1
  elif m[i] in {'"', '\''}:
    result = m.find(m[i], i + 1) + 1
    if result == 0:
      result = m.len

proc wordsOf*(text, m: string, first, last: int): seq[Word] {.role: parser,
    tag: "stats".} =
  ## text/m: a file and its mask (maskCode). first ..< last: a region.
  var
    i: int = first
    e: int = 0
  result = @[]
  while i < last:
    if m[i] in Whitespace:
      i = i + 1
      continue
    e = min(wordEnd(m, i), last)
    result.add(Word(text: text[i ..< e], first: i, last: e))
    i = e

proc startsRoutine(l: string): bool {.role: parser, tag: "stats", inline.} =
  ## l: a masked line.
  result = l.startsWith(starts[0]) or l.startsWith(starts[1])

proc routinesOf*(path, text: string): seq[StampRoutine] {.role: parser,
    tag: "stats".} =
  ## path/text: one Nim file. Its routines at the left wall, words and all.
  var
    m: string = maskCode(text)
    L: seq[string] = m.split('\n')
    at: seq[int] = @[0]
    j: int = 0
    r: StampRoutine = StampRoutine()
  result = @[]
  for l in L:
    at.add(at[^1] + l.len + 1)
  for i in 0 ..< L.len:
    if not startsRoutine(L[i]):
      continue
    j = i + 1
    while j < L.len and (L[j].strip().len == 0 or L[j][0] in {' ', ')'}):
      j = j + 1
    while L[j - 1].strip().len == 0:
      j = j - 1
    r = StampRoutine(path: path, line: i + 1, lastLine: j,
      words: wordsOf(text, m, at[i], min(at[j], text.len)))
    for k in i ..< j:
      r.codeLines = r.codeLines + ord(L[k].strip().len > 0)
    if r.words.len >= leastWords:
      r.name = r.words[1].text
      result.add(r)

proc isLiteral(s: string): bool {.role: parser, tag: "stats", inline.} =
  result = s[0] in Digits or s[0] in {'"', '\''}

proc isWord(s: string): bool {.role: parser, tag: "stats", inline.} =
  result = s[0] in letters or isLiteral(s)

proc holesOf*(R: seq[StampRoutine]): tuple[fits: bool, holes: seq[seq[string]]] {.
    role: parser, tag: "stats".} =
  ## R: routines with equally many words. fits: they are a stamp (Def. 1): signs
  ## agree everywhere, a name stands against a name, a text against a text.
  var
    column: seq[string] = @[]
  result = (false, @[])
  for p in 0 ..< R[0].words.len:
    column = @[]
    for r in R:
      column.add(r.words[p].text)
    if column.count(column[0]) == column.len or column in result.holes:
      continue
    for w in column:
      if not isWord(w) or isLiteral(w) != isLiteral(column[0]):
        return
    result.holes.add(column)
    if result.holes.len > mostHoles:
      return
  result.fits = true

proc isTypeHole(R: seq[StampRoutine], hole: seq[string]): bool {.role: parser,
    tag: "stats".} =
  ## R/hole: every place of this hole follows `:` or stands inside `[ ]` (a word
  ## like `var` may stand between), and starts like a type or is one of Nim's own.
  const
    own: array[12, string] = ["int", "uint8", "uint16", "uint32", "uint64",
      "int8", "int16", "int32", "int64", "float", "string", "bool"]
    before: array[7, string] = [":", "[", "var", "ref", "ptr", "sink", "lent"]
  var
    W: seq[Word] = R[0].words
  result = hole[0][0] in UppercaseLetters or hole[0] in own
  for p in 1 ..< W.len:
    if W[p].text == hole[0] and R[1].words[p].text == hole[1]:
      result = result and W[p - 1].text in before

proc freeWord(W: seq[Word], p: int): bool {.role: parser, tag: "stats".} =
  ## W/p: the words of a routine and a place. Def. 3: the name, a parameter's name
  ## where it is declared, or a word between `{.` and `.}`.
  var
    depth: int = 0
    pragma: bool = false
    head: bool = true
  if p == 1:
    return true
  for i in 0 ..< p:
    case W[i].text
    of "(": depth = depth + 1
    of ")": depth = depth - 1
    of "{": pragma = W[i + 1].text == "."
    of "}": pragma = false
    of "=": head = head and (depth > 0 or pragma)
    else: discard
  result = pragma or (head and depth == 1 and p + 1 < W.len and
    W[p - 1].text in ["(", ",", ";"] and W[p + 1].text in [":", ","])

proc isFree*(R: seq[StampRoutine], hole: seq[string]): bool {.role: parser,
    tag: "stats".} =
  ## R/hole: Def. 3: the first place of this hole is a free one.
  var
    same: bool = false
  for p in 0 ..< R[0].words.len:
    same = true
    for i in 0 ..< R.len:
      same = same and R[i].words[p].text == hole[i]
    if same:
      return freeWord(R[0].words, p)
  result = false

proc saysOf*(R: seq[StampRoutine], H: seq[seq[string]]): tuple[word: string,
    given: int] {.role: parser, tag: "stats".} =
  ## R/H: a stamp and its holes. The word of the table in the header, and how many
  ## holes are not free.
  var
    literals: int = 0
    types: int = 0
    rest: int = 0
  for h in H:
    if isFree(R, h):
      continue
    if isLiteral(h[0]):
      literals = literals + 1
    elif isTypeHole(R, h):
      types = types + 1
    else:
      rest = rest + 1
  result.given = literals + types + rest
  if rest > 0:
    result.word = "template"
  elif types > 0:
    result.word = "generic"
  elif literals > 0:
    result.word = "parameter"
  else:
    result.word = "same"

proc mostlySame(R: seq[StampRoutine]): bool {.role: parser, tag: "stats".} =
  ## R: a stamp. At most a third of the places differ.
  var
    differ: int = 0
  for p in 0 ..< R[0].words.len:
    for r in R:
      if r.words[p].text != R[0].words[p].text:
        differ = differ + 1
        break
  result = differ * 3 <= R[0].words.len

proc savedBy(S: Stamp): int {.role: math, tag: "stats".} =
  ## S: lines of code of all members, less what the short form needs: one body, and
  ## for a template its own head and one line per member.
  for r in S.members:
    result = result + r.codeLines
  result = result - S.members[0].codeLines
  if S.says == "template":
    result = result - 3 - S.members.len

proc groupFrom(A: seq[StampRoutine], first: int, taken: var seq[bool]): Stamp {.
    role: truthBuilder, tag: "stats".} =
  ## A/first/taken: routines with equally many words; the group of the first one.
  var
    G: seq[StampRoutine] = @[A[first]]
  result = Stamp()
  for i in first + 1 ..< A.len:
    if not taken[i] and holesOf(G & @[A[i]]).fits:
      G.add(A[i])
      taken[i] = true
  if G.len < 2:
    return
  result.members = G
  result.holes = holesOf(G).holes
  (result.says, result.given) = saysOf(G, result.holes)
  result.saved = savedBy(result)

proc worthIt*(S: Stamp): bool {.role: parser, tag: "stats", inline.} =
  ## S: long enough and alike enough to be reported (header).
  result = (S.members.len >= 3 and S.saved >= minSavedMany) or
    (S.members.len == 2 and S.saved >= minSavedPair)
  result = result and mostlySame(S.members) and
    (S.says != "template" or S.given <= mostGiven)

proc stampsIn*(R: seq[StampRoutine]): StampReport {.role: orchestrator,
    tag: "stats".} =
  ## R: routines of one or more files. Every stamp worth reporting.
  var
    byLen: OrderedTable[int, seq[StampRoutine]] = initOrderedTable[int,
      seq[StampRoutine]]()
    taken: seq[bool] = @[]
    s: Stamp = Stamp()
  result = StampReport()
  for r in R:
    byLen.mgetOrPut(r.words.len, @[]).add(r)
  for A in byLen.values:
    taken = newSeq[bool](A.len)
    for i in 0 ..< A.len:
      if taken[i]:
        continue
      s = groupFrom(A, i, taken)
      if s.members.len > 1 and s.worthIt():
        result.items.add(s)
        result.saved = result.saved + s.saved
  result.total = result.items.len
  result.items.sort(proc (a, b: Stamp): int = cmp(b.saved, a.saved))

proc stampsOf*(root: string, files: seq[string]): StampReport {.
    role: orchestrator, tag: "stats".} =
  ## root/files: a repository and its source files. Compared across all of them.
  var
    R: seq[StampRoutine] = @[]
  for p in files:
    if p.endsWith(".nim"):
      R.add(routinesOf(relTo(root, p), readFile(p)))
  result = stampsIn(R)

proc oneFile(S: Stamp): bool {.role: parser, tag: "stats".} =
  ## S: three members or more, all in one file: what `fix stamps` can rewrite.
  result = S.members.len >= 3
  for r in S.members:
    result = result and r.path == S.members[0].path

proc remedyOf*(S: Stamp): string {.role: parser, tag: "stats".} =
  ## S: what to do about it, in one sentence.
  case S.says
  of "same": result = "one routine; the others go"
  of "parameter": result = "one routine that takes the value"
  of "generic": result = "one routine for any T"
  else: result = "a template that writes them all" &
    (if S.oneFile(): ": otter-repo-graph fix stamps" else: "")

proc stampLines*(S: StampReport): seq[string] {.role: helper, tag: "stats".} =
  ## S: the report for a person.
  result = @["STAMPS - " & $S.total & " group(s) of routines that differ only " &
    "in a few words; about " & $S.saved & " line(s) could go."]
  for i in 0 ..< min(S.items.len, stampsShown):
    result.add("  " & S.items[i].members[0].path & ":" &
      $S.items[i].members[0].line & "  " & $S.items[i].members.len & "x, saves " &
      $S.items[i].saved & "  -> " & remedyOf(S.items[i]))
    for h in S.items[i].holes:
      result.add("      " & h.join(" / "))

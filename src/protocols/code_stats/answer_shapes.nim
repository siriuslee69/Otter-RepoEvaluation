## ==============================================================
## | answer_shapes.nim  <-  (ok, X, err) written out by hand      |
## |------------------------------------------------------------|
## | The workspace has ONE shape for "did it work, and what came  |
## | back": Answer[T] from Fylgia-Utils (WORKFLOW.md 4).          |
## |                                                             |
## |   Answer[T] = {ok: bool, value: T, err: string}             |
## |                                                             |
## | Most code still writes it out, under a new name each time:  |
## |                                                             |
## |   proc connect(...): tuple[ok: bool, link: Link, err: string]   <- inline
## |   DacFrameResult = object {ok, payload, err}                    <- declared
## |                                                             |
## | KINDS cannot see the first kind: an inline tuple has no      |
## | name, so it is no type. This file reads them from the text.  |
## ==============================================================
##
## What is reported, and what is said:
##
##   fields beside ok and err   where              fix
##   -------------------------  -----------------  -------------------------
##   none                       an object          the (ok, err) pair
##   none                       an inline tuple    nothing: that IS the pair
##   one, `x: T`                anywhere           Answer[T]
##   two or more                handed back by 2   ONE name for the shape
##                              or more routines
##   two or more                anywhere else      nothing: wrapping them would
##                                                   add a type and save none
##
## Not reported: `Answer` itself, and types with the role `decision`
## (a Step carries `err` beside what to send; it is no answer).

import std/[algorithm, strutils, tables]

import ./type_decls
import ./word_kin
import ../repo_graph/io_utils
import runePragmas

type
  AnswerSite* {.role: preparedData, tag: "stats".} = object
    ## One hand-made answer. where: "inline" or "type <Name>".
    ## values: the fields beside ok and err, as written ("link: NebelLink").
    path*: string
    line*: int
    where*: string
    values*: seq[string]
    handsBack: bool
      ## written as the return type of a routine, not as a variable
    remedy*: string

  AnswerReport* {.role: truthState, tag: "stats".} = object
    ## sites: every hand-made answer, file by file. inline/declared: how
    ## many of each. byFile: (path, count), most first.
    sites*: seq[AnswerSite]
    total*: int
    inline*: int
    declared*: int
    byFile*: seq[(string, int)]
    error*: string

const
  answerSitesShown*: int = 40
    ## Sites printed in the text report; the JSON holds all of them.
  answerFilesShown*: int = 10
    ## Files printed in the text report, most sites first.

proc topLevelParts(s: string): seq[string] {.role: parser, tag: "stats".} =
  ## s: the inside of `tuple[...]`. Split at commas that are not inside
  ## another pair of brackets: `a: seq[(int, int)], b: int` -> 2 parts.
  var
    depth: int = 0
    part: string = ""
  result = @[]
  for c in s:
    if c in {'[', '('}:
      depth = depth + 1
    if c in {']', ')'}:
      depth = depth - 1
    if c == ',' and depth == 0:
      result.add(part.strip())
      part = ""
      continue
    part.add(c)
  if part.strip().len > 0:
    result.add(part.strip())

proc tupleFields(inner: string): seq[(string, string)] {.role: parser,
    tag: "stats".} =
  ## inner: the inside of `tuple[...]`. Each field as (name, type);
  ## `a, b: int` gives two. Names without a type take the next type.
  var
    waiting: seq[string] = @[]
    name: string = ""
    typ: string = ""
  result = @[]
  for p in topLevelParts(inner):
    if ':' notin p:
      waiting.add(p.replace("*", "").strip())
      continue
    name = p[0 ..< p.find(':')].replace("*", "").strip()
    typ = p[p.find(':') + 1 .. ^1].strip()
    if '=' in typ:
      typ = typ[0 ..< typ.find('=')].strip()
    for w in waiting:
      result.add((w, typ))
    waiting = @[]
    result.add((name, typ))

proc answerValues(F: seq[(string, string)]): tuple[isAnswer: bool,
    values: seq[string]] {.role: parser, tag: "stats".} =
  ## F: fields as (name, type). isAnswer: it holds `ok: bool` and
  ## `err: string` (or `error`). values: the other fields, `name: type`.
  var
    hasOk: bool = false
    hasErr: bool = false
  result = (isAnswer: false, values: @[])
  for (n, t) in F:
    if n == "ok" and t == "bool":
      hasOk = true
      continue
    if canonWord(n) == "error" and t == "string":
      hasErr = true
      continue
    result.values.add(n & ": " & t)
  result.isAnswer = hasOk and hasErr

proc remedyFor(values: seq[string], inline: bool): string {.role: helper,
    tag: "stats".} =
  ## values: the fields beside ok and err. inline: written in a signature
  ## or a `var` line. The fix; "" when there is nothing to fix.
  result = ""
  if values.len == 0 and not inline:
    return "the (ok, err) pair: tuple[ok: bool, err: string]"
  if values.len == 1:
    return "Answer[" & values[0][values[0].find(':') + 2 .. ^1] & "]"
  if values.len >= 2:
    return "one name for it: type X = tuple[ok: bool, " & values.join(", ") &
      ", err: string]"

proc closingBracket(s: string, open: int): int {.role: parser,
    tag: "stats".} =
  ## s: a text. open: the index of a `[`. The index of its `]`, -1 when
  ## the text ends first.
  var
    depth: int = 0
    i: int = open
  result = -1
  while i < s.len:
    if s[i] == '[':
      depth = depth + 1
    if s[i] == ']':
      depth = depth - 1
      if depth == 0:
        return i
    i = i + 1

proc lineAt(s: string, at: int): int {.role: parser, tag: "stats".} =
  ## s: a text. at: an index in it. The 1-based line the index is on.
  var
    i: int = 0
  result = 1
  while i < at and i < s.len:
    if s[i] == '\n':
      result = result + 1
    i = i + 1

proc withoutComments(s: string): string {.role: sanitizer, tag: "stats".} =
  ## s: a file. The same text with every `#` comment blanked out (spaces,
  ## so indexes and line numbers stay where they were). Quotes are kept.
  var
    quoted: bool = false
    comment: bool = false
  result = s
  for i, c in s:
    if c == '\n':
      comment = false
      quoted = false
      continue
    if comment:
      result[i] = ' '
      continue
    if c == '"':
      quoted = not quoted
    if c == '#' and not quoted:
      comment = true
      result[i] = ' '

proc isReturnType(s: string, at: int): bool {.role: parser, tag: "stats".} =
  ## s: a text. at: where a `tuple[` starts. True for `proc f(...): tuple[`.
  var
    i: int = at - 1
  while i >= 0 and s[i] in {' ', '\n', ':'}:
    i = i - 1
  result = i >= 0 and s[i] == ')'

proc worthSaying(A: seq[AnswerSite]): seq[AnswerSite] {.role: parser,
    tag: "stats".} =
  ## A: every hand-made answer. Those with one value or none, and of the larger ones
  ## those that two or more routines hand back in the same shape.
  var
    count: CountTable[string] = initCountTable[string]()
  for s in A:
    if s.handsBack and s.values.len >= 2:
      count.inc(s.values.join(", "))
  for s in A:
    if s.values.len < 2 or (s.handsBack and count[s.values.join(", ")] >= 2):
      result.add(s)

proc inlineSites(text, rel: string): seq[AnswerSite] {.role: parser,
    tag: "stats".} =
  ## text: one file, comments blanked. rel: its path for the report.
  ## Every `tuple[...]` that is an answer with a value.
  var
    at: int = text.find("tuple[")
    close: int = 0
    got: tuple[isAnswer: bool, values: seq[string]] = (false, @[])
  result = @[]
  while at >= 0:
    close = closingBracket(text, at + 5)
    if close < 0:
      return
    got = answerValues(tupleFields(text[at + 6 ..< close]))
    if got.isAnswer and got.values.len > 0:
      result.add(AnswerSite(path: rel, line: lineAt(text, at),
        where: "inline", values: got.values,
        handsBack: isReturnType(text, at),
        remedy: remedyFor(got.values, true)))
    at = text.find("tuple[", close)

proc declaredSites(S: TypeScan): seq[AnswerSite] {.role: parser,
    tag: "stats".} =
  ## S: the types of the source. Each OBJECT that is an answer. Tuple
  ## types are read with the inline ones (their text is a `tuple[`).
  var
    F: seq[(string, string)] = @[]
    got: tuple[isAnswer: bool, values: seq[string]] = (false, @[])
  result = @[]
  for d in S.decls:
    if d.name == "Answer" or d.role == "decision" or
        "tuple" in d.declText.split('=', 1)[^1]:
      continue
    F = @[]
    for f in d.fields:
      F.add((f.name, f.typeText))
    got = answerValues(F)
    if got.isAnswer:
      result.add(AnswerSite(path: d.path, line: d.line, where: "type " &
        d.name, values: got.values, remedy: remedyFor(got.values, false)))

proc answerShapesOf*(rootDir: string, files: seq[string],
    S: TypeScan): AnswerReport {.role: orchestrator, tag: "stats".} =
  ## rootDir: the repository. files: its source files (tests left out by
  ## the caller). S: their types. Every hand-made answer, file by file.
  var
    rel: string = ""
    root: string = normalizeSlashes(rootDir)
    count: CountTable[string] = initCountTable[string]()
  result = AnswerReport(sites: @[], total: 0, inline: 0, declared: 0,
    byFile: @[], error: "")
  for path in files:
    if not path.endsWith(".nim"):
      continue
    rel = normalizeSlashes(path)
    if root.len > 0 and rel.startsWith(root):
      rel = rel[root.len .. ^1].strip(chars = {'/'}, trailing = false)
    result.sites.add(inlineSites(withoutComments(
      readLinesSafe(path).join("\n")), rel))
  result.sites = worthSaying(result.sites)
  result.inline = result.sites.len
  result.sites.add(worthSaying(declaredSites(S)))
  result.declared = result.sites.len - result.inline
  result.total = result.sites.len
  for s in result.sites:
    count.inc(s.path)
  for p, n in count:
    result.byFile.add((p, n))
  result.byFile.sort(proc (a, b: (string, int)): int =
    result = cmp(b[1], a[1])
    if result == 0:
      result = cmp(a[0], b[0]))

proc answerLines*(r: AnswerReport): seq[string] {.role: helper,
    tag: "stats".} =
  ## r: the findings. A heading, the busiest files, and a few sites.
  result = @[]
  if r.total == 0:
    return
  result.add("ANSWER SHAPES - " & $r.total & " hand-made (ok, X, err) " &
    "shape(s): " & $r.inline & " inline, " & $r.declared & " declared. " &
    "Answer[T] (Fylgia protocols/containers/answer) replaces them. " &
    "Rewrite them with: otter-repo-graph fix answers <repo> --write " &
    "(commit first; it prints what is left for a person).")
  for (p, n) in r.byFile[0 ..< min(answerFilesShown, r.byFile.len)]:
    result.add("  " & align($n, 4) & "  " & p)
  for s in r.sites[0 ..< min(answerSitesShown, r.sites.len)]:
    result.add("      " & s.path & ":" & $s.line & "  " & s.where & " {" &
      s.values.join(", ") & "}  -> " & s.remedy)

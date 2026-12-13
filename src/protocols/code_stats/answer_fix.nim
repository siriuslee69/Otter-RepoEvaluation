## ==============================================================
## | answer_fix.nim  <-  (ok, X, err) tuples rewritten to Answer[T] |
## |------------------------------------------------------------|
## | answer_shapes.nim FINDS the hand-made answers. This file     |
## | REWRITES them, in the text, without a model and without an  |
## | agent reading every routine:                                |
## |                                                             |
## |   before                                                    |
## |     proc load(p: string): tuple[ok: bool, rows: Rows,       |
## |         err: string] =                                      |
## |       if bad: return (ok: false, rows: @[], err: "bad")     |
## |       result = (ok: true, rows: r, err: "")                 |
## |   after                                                     |
## |     proc load(p: string): Answer[Rows] =                    |
## |       if bad: return refuse[Rows]("bad")                    |
## |       result = answer(r)                                    |
## ==============================================================
##
## Def. 1 (answer tuple): a `tuple[...]` with exactly three fields:
##   `ok: bool`, `err: string`, and ONE value field `X: T`.
##   Tuples with two or more value fields are left alone (they need an
##   object first; a person names it).
##
## Def. 2 (site): where an answer tuple is written.
##
##   site                         what is rewritten
##   ---------------------------  ------------------------------------------
##   a routine's return type      the type, and inside the routine body:
##                                  constructors and `result.X`
##   a variable's type            the type, and in the variable's block:
##                                  constructors and `v.X`
##   a type alias `R = tuple[..]` the alias becomes `R = Answer[T]`, and every
##                                  routine returning R is treated as above
##   anything else (an object     left alone, reported as a skip
##     field, a parameter)
##
## Def. 3 (constructor): `(ok: A, X: V, err: E)` with exactly those three
## names, in any order. Positional `(A, V, E)` is read only right after
## `return` or an `=`, and only when A is the word true or false.
##
##   constructor                          becomes
##   -----------------------------------  ---------------------------------
##   ok true,  err ""                     answer(V)       V a name or call
##                                        answer[T](V)    anything else
##   ok false, V a default, err ""        default(Answer[T])
##   ok false, V a default, err not ""    refuse[T](E)
##   anything else                        Answer[T](ok: A, value: V, err: E)
##
##   "a default" is @[], "", 0, 0.0, false, nil, default(..), or Name().
##   refuse[T] keeps no value, so a failure that hands back a partial
##   value keeps the long form and loses nothing.
##
## Def. 4 (reader): `v.X` where v holds a rewritten answer. Inside one
## file this module finds them by name (a variable assigned from a
## rewritten routine). Everywhere else the compiler finds them:
## answer_fix_loop.nim runs `nim check` and turns each
## "undeclared field: 'X' for type ...Answer" into `.value`.
##
## Every routine here takes text and gives text: nothing reads a disk.

import std/[algorithm, sequtils, sets, strutils, tables]

import runePragmas

type
  AnswerShape* {.role: preparedData, tag: "fix".} = object
    ## field: the value field's name (X). valueType: its type (T).
    ## order: the three field names in the order the tuple lists them.
    field*: string
    valueType*: string
    order*: seq[string]

  FixEdit* {.role: preparedData, tag: "fix".} = object
    ## Replace text[first ..< last] with `by`.
    first*: int
    last*: int
    by*: string

  AnswerRewrite* {.role: preparedData, tag: "fix".} = object
    ## One site that became Answer[T]. kind: routine, variable or alias.
    line*: int
    name*: string
    kind*: string
    shape*: AnswerShape

  AnswerSkip* {.role: preparedData, tag: "fix".} = object
    ## One answer tuple left alone, and why.
    line*: int
    why*: string

  AnswerFileFix* {.role: truthState, tag: "fix".} = object
    ## text: the file after the rewrite. edits: how many places changed.
    text*: string
    edits*: int
    rewrites*: seq[AnswerRewrite]
    skips*: seq[AnswerSkip]

const
  identChars: set[char] = {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}
  routineWords: array[5, string] = ["proc", "func", "method", "template",
    "converter"]

# ---------------------------------------------------------------- text

proc maskCode*(s: string): string {.role: sanitizer, tag: "fix".} =
  ## s: a Nim file. The same text, same length, with comments and the
  ## inside of strings and char literals blanked to spaces. Searching the
  ## mask finds code only; indexes stay valid for the original.
  ##   `x = "a(b" # c(`   ->   `x = "   "     `
  var
    i: int = 0
    quote: int = 0          # 0 none, 1 "..", 3 """.."""
    comment: bool = false
  result = s
  while i < s.len:
    if s[i] == '\n':
      comment = false
      if quote == 1:
        quote = 0
      i = i + 1
      continue
    if comment:
      result[i] = ' '
      i = i + 1
      continue
    if quote == 3:
      if s.continuesWith("\"\"\"", i):
        quote = 0
        i = i + 3
        continue
      result[i] = ' '
      i = i + 1
      continue
    if quote == 1:
      if s[i] == '\\' and i + 1 < s.len and s[i + 1] != '\n':
        result[i] = ' '
        result[i + 1] = ' '
        i = i + 2
        continue
      if s[i] == '"':
        quote = 0
      else:
        result[i] = ' '
      i = i + 1
      continue
    if s.continuesWith("\"\"\"", i):
      quote = 3
      i = i + 3
      continue
    if s[i] == '"':
      quote = 1
      i = i + 1
      continue
    if s[i] == '#':
      comment = true
      result[i] = ' '
      i = i + 1
      continue
    if s[i] == '\'' and i + 2 < s.len and s[i + 2] == '\'' and
        (i == 0 or s[i - 1] notin identChars):
      result[i + 1] = ' '
      i = i + 3
      continue
    if s[i] == '\'' and i + 3 < s.len and s[i + 1] == '\\':
      result[i + 1] = ' '
      result[i + 2] = ' '
      i = i + 3
      continue
    i = i + 1

proc closeOf*(m: string, open: int): int {.role: parser, tag: "fix".} =
  ## m: masked text. open: index of `(`, `[` or `{`. The index of the
  ## bracket that closes it, -1 when the text ends first.
  var
    depth: int = 0
    i: int = open
  result = -1
  while i < m.len:
    if m[i] in {'(', '[', '{'}:
      depth = depth + 1
    elif m[i] in {')', ']', '}'}:
      depth = depth - 1
      if depth == 0:
        return i
    i = i + 1

proc topParts*(m: string, first, last: int): seq[(int, int)] {.role: parser,
    tag: "fix".} =
  ## m: masked text. first ..< last: the inside of a bracket pair. Each
  ## top-level comma part as (start, end), spaces trimmed.
  ##   `a: seq[(int, int)], b: int` -> two parts
  var
    depth: int = 0
    start: int = first
    i: int = first
  result = @[]
  while i <= last:
    if i == last or (m[i] == ',' and depth == 0):
      var
        a: int = start
        b: int = i
      while a < b and m[a] in Whitespace:
        a = a + 1
      while b > a and m[b - 1] in Whitespace:
        b = b - 1
      if b > a:
        result.add((a, b))
      start = i + 1
    elif m[i] in {'(', '[', '{'}:
      depth = depth + 1
    elif m[i] in {')', ']', '}'}:
      depth = depth - 1
    i = i + 1

proc lineOf*(s: string, at: int): int {.role: parser, tag: "fix".} =
  ## s: a text. at: an index. The 1-based line the index is on.
  var
    i: int = 0
  result = 1
  while i < at and i < s.len:
    if s[i] == '\n':
      result = result + 1
    i = i + 1

proc lineStart(s: string, at: int): int {.role: parser, tag: "fix".} =
  ## s: a text. at: an index. Where its line begins.
  result = at
  while result > 0 and s[result - 1] != '\n':
    result = result - 1

proc lineEnd(s: string, at: int): int {.role: parser, tag: "fix".} =
  ## s: a text. at: an index. Where its line ends (the `\n`, or s.len).
  result = at
  while result < s.len and s[result] != '\n':
    result = result + 1

proc indentAt(s: string, ls: int): int {.role: parser, tag: "fix".} =
  ## s: a text. ls: a line start. How many spaces open the line.
  result = 0
  while ls + result < s.len and s[ls + result] == ' ':
    result = result + 1

proc blankLine(m: string, ls: int): bool {.role: parser, tag: "fix".} =
  ## m: masked text. ls: a line start. True when the line holds no code.
  result = m[ls ..< lineEnd(m, ls)].strip().len == 0

proc wordAt(s: string, at: int, w: string): bool {.role: parser,
    tag: "fix".} =
  ## s: a text. True when `w` stands at `at` as a whole word.
  result = s.continuesWith(w, at) and (at == 0 or s[at - 1] notin
    identChars) and (at + w.len >= s.len or s[at + w.len] notin identChars)

proc blockEnd(m: string, after, indent: int): int {.role: parser,
    tag: "fix".} =
  ## m: masked text. after: an index on the opening line. indent: the
  ## opening line's indent. Where the first later code line with an
  ## indent <= `indent` begins (or m.len): the end of the block.
  var
    ls: int = lineEnd(m, after) + 1
  result = m.len
  while ls < m.len:
    if not blankLine(m, ls) and indentAt(m, ls) <= indent:
      return ls
    ls = lineEnd(m, ls) + 1

# ---------------------------------------------------------- the shape

proc shapeOf*(text, m: string, first, last: int): tuple[ok: bool,
    shape: AnswerShape, why: string] {.role: parser, tag: "fix".} =
  ## text/m: the file and its mask. first ..< last: the inside of
  ## `tuple[...]`. ok when it is an answer tuple (Def. 1).
  var
    names: seq[string] = @[]
    waiting: seq[string] = @[]
    part: string = ""
    name: string = ""
    typ: string = ""
    hasOk: bool = false
    hasErr: bool = false
  result = (ok: false, shape: AnswerShape(), why: "")
  for (a, b) in topParts(m, first, last):
    part = text[a ..< b]
    if ':' notin m[a ..< b]:
      waiting.add(part.replace("*", "").strip())
      continue
    name = part[0 ..< part.find(':')].replace("*", "").strip()
    typ = part[part.find(':') + 1 .. ^1].strip()
    for w in waiting & @[name]:
      names.add(w)
      if w == "ok" and typ == "bool":
        hasOk = true
      elif w == "err" and typ == "string":
        hasErr = true
      elif w == "error" and typ == "string":
        result.why = "the error field is called `error`, Answer says `err`"
      else:
        result.shape.field = w
        result.shape.valueType = typ
    waiting = @[]
  result.shape.order = names
  if result.why.len > 0:
    return
  if not (hasOk and hasErr):
    result.why = "not an answer"
    return
  if names.len == 2:
    result.why = "not an answer"
    return
  if names.len != 3:
    result.why = "two or more value fields: an object must be named first"
    return
  result.ok = true

proc isDefaultValue*(v: string): bool {.role: parser, tag: "fix".} =
  ## v: a value as written. True for what default(T) would give anyway.
  var
    t: string = v.strip()
  if t in ["@[]", "\"\"", "0", "0.0", "false", "nil", "''", "{}"]:
    return true
  if t.startsWith("default(") or t.startsWith("newSeq[") and
      t.endsWith("]()"):
    return true
  if t.len > 2 and t.endsWith("()") and t[0] in {'A' .. 'Z'} and
      t[0 ..< ^2].allCharsInSet(identChars + {'[', ']', '.'}):
    return true
  if t.startsWith("0'") and t.len <= 5:
    return true
  result = false

proc isNameOrCall(v: string): bool {.role: parser, tag: "fix".} =
  ## v: a value as written. True for `x`, `a.b`, `f(x)`, `a.f(x)`: its type
  ## is already T, so `answer(v)` needs no `[T]`.
  var
    t: string = v.strip()
    head: string = ""
  if t.len == 0 or t[0] notin {'a' .. 'z', 'A' .. 'Z', '_'}:
    return false
  head = t
  if '(' in t:
    if not t.endsWith(")"):
      return false
    head = t[0 ..< t.find('(')]
  result = head.allCharsInSet(identChars + {'.'}) and t notin
    ["true", "false", "nil"]

proc constructorText*(sh: AnswerShape, okText, valueText,
    errText: string): string {.role: helper, tag: "fix".} =
  ## sh: the shape. The three parts as written. The Answer form (Def. 3).
  var
    a: string = okText.strip()
    v: string = valueText.strip()
    e: string = errText.strip()
  if a == "true" and e == "\"\"":
    if isNameOrCall(v):
      return "answer(" & v & ")"
    return "answer[" & sh.valueType & "](" & v & ")"
  if a == "false" and isDefaultValue(v) and e == "\"\"":
    return "default(Answer[" & sh.valueType & "])"
  if a == "false" and isDefaultValue(v) and e != "\"\"":
    return "refuse[" & sh.valueType & "](" & e & ")"
  result = "Answer[" & sh.valueType & "](ok: " & a & ", value: " & v &
    ", err: " & e & ")"

# ------------------------------------------------- edits in one region

proc constructorStart(m: string, open: int): int {.role: parser, tag: "fix".} =
  ## m/open: a masked file and a `(`. Where the constructor it belongs to
  ## begins: the bracket itself, or the `Answer[T]` already written in front
  ## of it, so a second pass replaces the form instead of writing it twice.
  ## -1 when another name stands there: a call, or an object of its own.
  var
    i: int = open - 1
    depth: int = 0
  if i < 0 or m[i] notin identChars + {']'}:
    return open
  if m[i] != ']':
    return -1
  while i >= 0 and (depth > 0 or m[i] == ']'):
    if m[i] == ']':
      depth = depth + 1
    if m[i] == '[':
      depth = depth - 1
    i = i - 1
  result = -1
  if i >= 5 and m[i - 5 .. i] == "Answer":
    result = i - 5

proc constructorEdit(text, m: string, open, close: int, sh: AnswerShape,
    positional: bool, trusted: bool = false): tuple[ok: bool, edit: FixEdit] {.
    role: parser,
    tag: "fix".} =
  ## text/m: file and mask. open/close: a `(` and its `)`. positional:
  ## also read `(A, V, E)`. ok when the bracket is a constructor of sh.
  var
    P: seq[(int, int)] = topParts(m, open + 1, close)
    got: Table[string, string] = initTable[string, string]()
    part: string = ""
    colon: int = 0
    first: int = constructorStart(m, open)
  result = (ok: false, edit: FixEdit())
  if P.len != 3 or first < 0:
    return
  for (a, b) in P:
    part = text[a ..< b]
    colon = m[a ..< b].find(':')
    if colon <= 0 or not part[0 ..< colon].strip().allCharsInSet(identChars):
      break
    got[part[0 ..< colon].strip()] = part[colon + 1 .. ^1]
  if got.len == 3 and "ok" in got and "err" in got and sh.field in got:
    return (ok: true, edit: FixEdit(first: first, last: close + 1,
      by: constructorText(sh, got["ok"], got[sh.field], got["err"])))
  if not positional or got.len > 0:
    return
  for i, n in sh.order:
    got[n] = text[P[i][0] ..< P[i][1]]
  if not trusted and got["ok"].strip() notin ["true", "false"]:
    return
  result = (ok: true, edit: FixEdit(first: first, last: close + 1,
    by: constructorText(sh, got["ok"], got[sh.field], got["err"])))

proc afterReturn(m: string, open: int, holder: string): bool {.role: parser,
    tag: "fix".} =
  ## m: masked text. open: a `(`. holder: `result` or a variable. True when
  ## the bracket is handed to that holder: `return (` and `result = (` for
  ## the routine; `x = (` and `x: T = (` for the variable x. A positional
  ## `(a, b, c)` anywhere else belongs to someone else.
  var
    before: string = m[lineStart(m, open) ..< open].strip()
  if holder == "result":
    return before.endsWith("return") or before.endsWith("result =") or
      before == "result="
  result = (before.endsWith("=") and (before[0 ..< ^1].strip() == holder or
    before.startsWith(holder & ":") or before.startsWith("var " & holder) or
    before.endsWith(" " & holder & " =")))

proc readerEdits*(text, m: string, first, last: int, holder,
    field: string): seq[FixEdit] {.role: parser, tag: "fix".} =
  ## text/m: file and mask. first ..< last: a region. Every `holder.field`
  ## in it, as an edit to `holder.value`.
  var
    pat: string = holder & "." & field
    at: int = m.find(pat, first)
  result = @[]
  if field == "value":
    return
  while at >= 0 and at < last:
    if wordAt(m, at, holder) and (at + pat.len >= m.len or
        m[at + pat.len] notin identChars):
      result.add(FixEdit(first: at + holder.len + 1, last: at + pat.len,
        by: "value"))
    at = m.find(pat, at + 1)

proc typedInit(m: string, open: int): bool {.role: parser, tag: "fix".} =
  ## m: masked text. open: a `(`. True when it starts the value of a typed
  ## declaration `name: T = (`: that value belongs to the variable, whose
  ## own site rewrites it, not to the routine around it.
  var
    before: string = m[lineStart(m, open) ..< open].strip()
  result = before.endsWith("=") and not before.endsWith("==") and
    ":" in before

proc declares(m: string, open: int, holder: string): bool {.role: parser,
    tag: "fix".} =
  ## m: masked text. open: a `(` that starts a typed declaration's value.
  ## True when the name declared on that line is `holder`.
  var
    t: string = m[lineStart(m, open) ..< open].strip()
  if t.startsWith("var ") or t.startsWith("let "):
    t = t[4 .. ^1].strip()
  result = t.startsWith(holder) and t[holder.len .. ^1].replace("*",
    "").strip().startsWith(":")

proc applyEdits*(text: string, E: seq[FixEdit]): tuple[text: string,
    applied: int] {.role: helper, tag: "fix".} =
  ## text: a file. E: edits, any order. Applied from the back; an edit
  ## that overlaps one already taken is dropped.
  var
    S: seq[FixEdit] = E
    lastFirst: int = high(int)
  result = (text: text, applied: 0)
  S.sort(proc (a, b: FixEdit): int = cmp(b.first, a.first))
  for e in S:
    if e.last > lastFirst:
      continue
    result.text = result.text[0 ..< e.first] & e.by & result.text[e.last .. ^1]
    lastFirst = e.first
    result.applied = result.applied + 1

proc renamedReaders(s, holder, field: string): string {.role: helper,
    tag: "fix".} =
  ## s: a piece of code. The same with every `holder.field` read as
  ## `holder.value`: a constructor `(ok: true, x: result.x, ..)` that is
  ## rewritten carries its readers along.
  var
    m: string = maskCode(s)
  result = s
  if holder.len > 0:
    result = applyEdits(s, readerEdits(s, m, 0, s.len, holder, field)).text

proc regionEdits*(text, m: string, first, last: int, sh: AnswerShape,
    holder: string): seq[FixEdit] {.role: parser, tag: "fix".} =
  ## text/m: file and mask. first ..< last: a routine body or a variable's
  ## block. holder: `result` or the variable's name. Every constructor of
  ## sh and every `holder.X`, as edits; a reader inside a constructor goes
  ## with the constructor's edit.
  var
    i: int = first
    close: int = 0
    got: tuple[ok: bool, edit: FixEdit] = (false, FixEdit())
    C: seq[FixEdit] = @[]
  result = @[]
  while i < last:
    if m[i] != '(':
      i = i + 1
      continue
    close = closeOf(m, i)
    if close < 0 or close >= last:
      i = i + 1
      continue
    if typedInit(m, i) and not declares(m, i, holder):
      i = i + 1
      continue
    got = constructorEdit(text, m, i, close, sh, afterReturn(m, i, holder))
    if got.ok:
      got.edit.by = renamedReaders(got.edit.by, holder, sh.field)
      C.add(got.edit)
      i = close + 1
    else:
      i = i + 1
  for r in readerEdits(text, m, first, last, holder, sh.field):
    if not C.anyIt(r.first >= it.first and r.last <= it.last):
      result.add(r)
  result.add(C)


# ------------------------------------------------------------- sites

proc routineHeader(m: string, at: int): tuple[found: bool, start: int,
    name: string, iter: bool] {.role: parser, tag: "fix".} =
  ## m: masked text. at: an index inside a routine's signature. The line
  ## where the signature begins and the routine's name.
  var
    ls: int = lineStart(m, at)
    t: string = ""
    word: string = ""
  result = (found: false, start: 0, name: "", iter: false)
  while true:
    t = m[ls ..< lineEnd(m, ls)].strip()
    word = t.split({' ', '\t'})[0]
    if word in routineWords or word == "iterator":
      t = t[word.len .. ^1].strip()
      result.name = ""
      for c in t:
        if c in identChars:
          result.name.add(c)
        elif c != '`':
          break
      return (found: true, start: ls, name: result.name,
        iter: word == "iterator")
    if ls == 0:
      return
    ls = lineStart(m, ls - 1)

proc bodyStart(m: string, after: int): int {.role: parser, tag: "fix".} =
  ## m: masked text. after: an index past the return type. The index just
  ## past the `=` that opens the body; -1 for a forward declaration.
  var
    depth: int = 0
    i: int = after
  result = -1
  while i < m.len:
    if m[i] in {'(', '[', '{'}:
      depth = depth + 1
    elif m[i] in {')', ']', '}'}:
      depth = depth - 1
    elif m[i] == '\n' and depth == 0 and m[lineStart(m, i) ..< i].strip(
        ).len > 0 and not m[lineStart(m, i) ..< i].strip().endsWith(","):
      return -1
    elif m[i] == '=' and depth == 0 and (i == 0 or m[i - 1] notin
        {'=', '<', '>', '!'}) and (i + 1 >= m.len or m[i + 1] != '='):
      return i + 1
    i = i + 1

proc varScope(m: string, ls: int): int {.role: parser, tag: "fix".} =
  ## m: masked text. ls: the start of a line that declares a variable.
  ## The indent its scope is bounded by: the line's own indent for
  ## `var x...`, the indent of the block keyword for a line inside a
  ## `var` block. -1 when the line is not a variable declaration.
  var
    t: string = m[ls ..< lineEnd(m, ls)].strip()
    own: int = indentAt(m, ls)
    p: int = ls
  if t.startsWith("var ") or t.startsWith("let "):
    return own
  while p > 0:
    p = lineStart(m, p - 1)
    if blankLine(m, p) or indentAt(m, p) >= own:
      continue
    t = m[p ..< lineEnd(m, p)].strip()
    if t in ["var", "let"]:
      return indentAt(m, p)
    return -1
  result = -1

proc aliasName(m: string, at: int): string {.role: parser, tag: "fix".} =
  ## m: masked text. at: the index of `tuple[`. The alias name when the
  ## line reads `Name* = tuple[` (a pragma may sit between), else "".
  var
    before: string = m[lineStart(m, at) ..< at].strip()
    name: string = ""
  if not before.endsWith("="):
    return ""
  before = before[0 ..< ^1].strip()
  if "{." in before:
    before = before[0 ..< before.find("{.")].strip()
  name = before.replace("*", "").strip()
  if name.len > 0 and name.allCharsInSet(identChars) and name[0] in
      {'A' .. 'Z'}:
    result = name

# ----------------------------------------------------- one whole file

proc collectAliases*(text: string): Table[string, AnswerShape] {.
    role: parser, tag: "fix".} =
  ## text: one file. Every `Name = tuple[...]` that is an answer tuple.
  var
    m: string = maskCode(text)
    at: int = m.find("tuple[")
    close: int = 0
    name: string = ""
    got: tuple[ok: bool, shape: AnswerShape, why: string] = (false,
      AnswerShape(), "")
  result = initTable[string, AnswerShape]()
  while at >= 0:
    close = closeOf(m, at + 5)
    if close < 0:
      return
    name = aliasName(m, at)
    got = shapeOf(text, m, at + 6, close)
    if name.len > 0 and got.ok:
      result[name] = got.shape
    at = m.find("tuple[", close)

proc routineSite(text, m: string, at, typeEnd: int, sh: AnswerShape,
    S: var AnswerFileFix, E: var seq[FixEdit]): bool {.role: truthBuilder,
    tag: "fix".} =
  ## A return type at..<typeEnd that is answer shape sh: the body's edits
  ## go to E, the rewrite to S. False when this is no routine signature.
  var
    h: tuple[found: bool, start: int, name: string, iter: bool] =
      routineHeader(m, at)
    body: int = 0
  if not h.found:
    return false
  if h.iter:
    S.skips.add(AnswerSkip(line: lineOf(text, at), why: "an iterator " &
      "yields tuples; left alone"))
    return true
  body = bodyStart(m, typeEnd)
  if body > 0:
    E.add(regionEdits(text, m, body, blockEnd(m, h.start, indentAt(m,
      h.start)), sh, "result"))
  S.rewrites.add(AnswerRewrite(line: lineOf(text, at), name: h.name,
    kind: "routine", shape: sh))
  result = true

proc paramSite(text, m: string, at: int, sh: AnswerShape,
    S: var AnswerFileFix, E: var seq[FixEdit]): bool {.role: truthBuilder,
    tag: "fix".} =
  ## A parameter `name: tuple[...]` at `at`: `name.X` in the routine's
  ## body goes to E. False when `at` is not inside a parameter list.
  var
    h: tuple[found: bool, start: int, name: string, iter: bool] =
      routineHeader(m, at)
    open: int = 0
    close: int = 0
    body: int = 0
    t: string = ""
    name: string = ""
  if not h.found:
    return false
  open = m.find('(', h.start)
  close = if open >= 0: closeOf(m, open) else: -1
  if open < 0 or at < open or at > close:
    return false
  t = m[open + 1 ..< at].strip(leading = false)
  if not t.endsWith(":"):
    return false
  t = t[0 ..< ^1].strip(leading = false)
  while t.len > 0 and t[^1] in identChars:
    name = t[^1] & name
    t = t[0 ..< ^1]
  if name.len == 0:
    return false
  body = bodyStart(m, close + 1)
  if body > 0:
    E.add(readerEdits(text, m, body, blockEnd(m, h.start, indentAt(m,
      h.start)), name, sh.field))
  S.rewrites.add(AnswerRewrite(line: lineOf(text, at), name: name,
    kind: "parameter", shape: sh))
  result = true

proc variableSite(text, m: string, at: int, sh: AnswerShape,
    S: var AnswerFileFix, E: var seq[FixEdit]): bool {.role: truthBuilder,
    tag: "fix".} =
  ## A `name: tuple[...]` at `at` inside a var block: its block's edits
  ## go to E. False when the line declares no variable.
  var
    ls: int = lineStart(m, at)
    scope: int = varScope(m, ls)
    t: string = m[ls ..< at].strip()
    name: string = ""
  if scope < 0 or not t.endsWith(":"):
    return false
  t = t[0 ..< ^1].strip()
  if t.startsWith("var ") or t.startsWith("let "):
    t = t[4 .. ^1].strip()
  name = t.replace("*", "").strip()
  if not name.allCharsInSet(identChars):
    return false
  E.add(regionEdits(text, m, at, blockEnd(m, at, scope - 1) - 1,
    sh, name))
  S.rewrites.add(AnswerRewrite(line: lineOf(text, at), name: name,
    kind: "variable", shape: sh))
  result = true

proc aliasRoutines(text, m: string, A: Table[string, AnswerShape],
    S: var AnswerFileFix, E: var seq[FixEdit]) {.role: truthBuilder,
    tag: "fix".} =
  ## Routines whose return type is an alias of A: rewrite their bodies.
  var
    at: int = 0
    j: int = 0
  for name, sh in A:
    at = m.find(name)
    while at >= 0:
      j = at - 1
      while j >= 0 and m[j] in Whitespace:
        j = j - 1
      if wordAt(m, at, name) and j > 0 and m[j] == ':' and m[j - 1] == ')':
        discard routineSite(text, m, at, at + name.len, sh, S, E)
      at = m.find(name, at + 1)

proc typeEdit(text, m: string, at, close: int, sh: AnswerShape): FixEdit {.
    role: parser, tag: "fix".} =
  ## The edit of `tuple[...]` at at..close into `Answer[T]`. A tuple that
  ## ran over two lines in a signature kept the pragma on the next line;
  ## so does the Answer:
  ##   proc f(): tuple[ok: bool, x: X,       proc f(): Answer[X] {.
  ##       err: string] {.role: parser.} ->     role: parser.} =
  var
    ls: int = lineStart(m, at)
  result = FixEdit(first: at, last: close + 1, by: "Answer[" & sh.valueType &
    "]")
  if "\n" in m[at .. close] and m.continuesWith(" {.", close + 1) and
      close + 4 < m.len and m[close + 4] != '\n':
    result.last = close + 4
    result.by = result.by & " {.\n" & spaces(indentAt(m, ls) + 4)

proc procTypeOrLambda(m: string, at: int): bool {.role: parser,
    tag: "fix".} =
  ## m: masked text. at: a return type `tuple[` after `):`. True when the
  ## parameters belong to `proc (` itself: a proc type (`Ask* = proc (..):
  ## tuple[..]`) or a proc written in place (`result = proc (..): ..`).
  var
    i: int = m.rfind(')', last = at)
    depth: int = 0
  while i >= 0:
    if m[i] == ')':
      depth = depth + 1
    elif m[i] == '(':
      depth = depth - 1
      if depth == 0:
        break
    i = i - 1
  if i <= 0:
    return false
  result = m[max(0, i - 12) ..< i].strip(leading = false).endsWith("proc") or
    m[max(0, i - 12) ..< i].strip(leading = false).endsWith("func")

proc procBodyEdits(text, m: string, at, close: int, sh: AnswerShape):
    seq[FixEdit] {.role: parser, tag: "fix".} =
  ## A proc type has no body: nothing. A proc written in place has one: its
  ## constructors and `result.X`, up to the end of the block it opens.
  var
    body: int = bodyStart(m, close + 1)
    ls: int = lineStart(m, at)
  result = @[]
  while ls > 0 and "proc" notin m[ls ..< lineEnd(m, ls)]:
    ls = lineStart(m, ls - 1)
  if body > 0:
    result = regionEdits(text, m, body, blockEnd(m, ls, indentAt(m, ls)), sh,
      "result")

proc siteEdits(text, m: string, at, close: int, sh: AnswerShape,
    S: var AnswerFileFix, E: var seq[FixEdit]): bool {.role: truthBuilder,
    tag: "fix".} =
  ## One answer tuple `tuple[...]` at at..close with shape sh: its type
  ## edit and the edits of what it holds go to E, the rewrite to S
  ## (Def. 2). False when the place is none this file knows.
  var
    before: string = m[max(0, at - 400) ..< at].strip(leading = false)
    skipsBefore: int = S.skips.len
  result = false
  if aliasName(m, at).len > 0:
    S.rewrites.add(AnswerRewrite(line: lineOf(text, at),
      name: aliasName(m, at), kind: "alias", shape: sh))
    result = true
  elif before.endsWith(":") and before[0 ..< ^1].strip(
      leading = false).endsWith(")") and procTypeOrLambda(m, at):
    result = true
    E.add(procBodyEdits(text, m, at, close, sh))
    S.rewrites.add(AnswerRewrite(line: lineOf(text, at), name: "proc",
      kind: "proc type", shape: sh))
  elif before.endsWith(":") and before[0 ..< ^1].strip(
      leading = false).endsWith(")"):
    result = routineSite(text, m, at, close + 1, sh, S, E)
  elif before.endsWith("default("):
    result = true
  elif before.endsWith(":"):
    result = variableSite(text, m, at, sh, S, E) or
      paramSite(text, m, at, sh, S, E)
  if result and S.skips.len == skipsBefore:
    E.add(typeEdit(text, m, at, close, sh))

proc fixAnswersInText*(text: string, A: Table[string, AnswerShape]):
    AnswerFileFix {.role: orchestrator, tag: "fix".} =
  ## text: one file. A: answer aliases of the whole repository (from
  ## collectAliases). The file with every answer tuple it can rewrite
  ## rewritten (Def. 2), and what it left alone.
  var
    m: string = maskCode(text)
    E: seq[FixEdit] = @[]
    at: int = m.find("tuple[")
    close: int = 0
    got: tuple[ok: bool, shape: AnswerShape, why: string] = (false,
      AnswerShape(), "")
  result = AnswerFileFix(text: text, edits: 0, rewrites: @[], skips: @[])
  while at >= 0:
    close = closeOf(m, at + 5)
    if close < 0:
      break
    got = shapeOf(text, m, at + 6, close)
    if not got.ok and got.why != "not an answer":
      result.skips.add(AnswerSkip(line: lineOf(text, at), why: got.why))
    if got.ok and not siteEdits(text, m, at, close, got.shape, result, E):
      result.skips.add(AnswerSkip(line: lineOf(text, at), why:
        "an object field or a generic argument"))
    at = m.find("tuple[", close)
  aliasRoutines(text, m, A, result, E)
  (result.text, result.edits) = applyEdits(text, E)

# ------------------------------------------- one place the compiler named

proc lineIndex*(text: string, line: int): int {.role: parser, tag: "fix".} =
  ## text: a file. line: 1-based. Where that line begins; -1 past the end.
  var
    n: int = 1
    i: int = 0
  if line == 1:
    return 0
  while i < text.len:
    if text[i] == '\n':
      n = n + 1
      if n == line:
        return i + 1
    i = i + 1
  result = -1

proc holderAt*(text: string, line: int): tuple[text: string, ok: bool] {.
    role: orchestrator, tag: "fix".} =
  ## text: a file. line: where the compiler said "got 'Answer[..]' but
  ## expected 'tuple[ok: bool, X: T, err: string]'". The tuple that holds
  ## the value is rewritten as a variable or parameter site: the one on
  ## that line, else the declaration `name: tuple[` of the name assigned
  ## on that line, searched upwards.
  var
    m: string = maskCode(text)
    ls: int = lineIndex(text, line)
    at: int = -1
    close: int = 0
    t: string = ""
    name: string = ""
    S: AnswerFileFix = AnswerFileFix()
    E: seq[FixEdit] = @[]
    got: tuple[ok: bool, shape: AnswerShape, why: string] = (false,
      AnswerShape(), "")
  result = (text: text, ok: false)
  if ls < 0:
    return
  at = m.find("tuple[", ls)
  if (at < 0 or at > lineEnd(m, ls)) and ls > 0 and m[lineStart(m, ls - 1) ..<
      ls - 1].strip().endsWith("=") and "tuple[" in m[lineStart(m, ls - 1) ..<
      ls - 1]:
    ls = lineStart(m, ls - 1)
    at = m.find("tuple[", ls)
  if at < 0 or at > lineEnd(m, ls):
    t = m[ls ..< lineEnd(m, ls)].strip()
    if '=' notin t:
      return
    name = t[0 ..< t.find('=')].strip()
    if ':' in name:
      name = name[0 ..< name.find(':')].strip()
    name = name[name.rfind('.') + 1 .. ^1]
    if not name.allCharsInSet(identChars) or name.len == 0:
      return
    if name == "result":
      at = m.rfind("tuple[", last = ls)
      if at < 0 or routineHeader(m, ls).start > at:
        return
    else:
      at = m.rfind(name & ": tuple[", last = ls)
      if at < 0:
        return
      at = at + name.len + 2
  close = closeOf(m, at + 5)
  if close < 0:
    return
  got = shapeOf(text, m, at + 6, close)
  if not got.ok:
    return
  if not siteEdits(text, m, at, close, got.shape, S, E):
    E = @[FixEdit(first: at, last: close + 1, by: "Answer[" &
      got.shape.valueType & "]")]
  result = (text: applyEdits(text, E).text, ok: true)

proc constructorAt*(text: string, line, col: int, valueType,
    field: string): tuple[text: string, ok: bool] {.role: orchestrator,
    tag: "fix".} =
  ## text: a file. line/col: where the compiler said "got '(bool, ..)'
  ## for '(..)' but expected 'Answer[T]'". valueType: T. field: the value
  ## field's name ("" when the compiler showed no names: then the order
  ## is ok, value, err). The first `(` from there becomes the Answer form.
  var
    m: string = maskCode(text)
    ls: int = lineIndex(text, line)
    open: int = 0
    close: int = 0
    sh: AnswerShape = AnswerShape(field: field, valueType: valueType,
      order: @["ok", field, "err"])
    got: tuple[ok: bool, edit: FixEdit] = (false, FixEdit())
  result = (text: text, ok: false)
  if ls < 0:
    return
  if sh.field.len == 0:
    sh.field = "value"
    sh.order = @["ok", "value", "err"]
  open = m.find('(', ls + max(0, col - 1))
  if open < 0 or open > lineEnd(m, ls) + 1 + lineEnd(m, lineEnd(m, ls) + 1):
    return
  close = closeOf(m, open)
  if close < 0:
    return
  got = constructorEdit(text, m, open, close, sh, true)
  if not got.ok:
    return
  result = (text: applyEdits(text, @[got.edit]).text, ok: true)

proc wrapCallAt*(text: string, line: int, callee: string): tuple[
    text: string, ok: bool] {.role: orchestrator, tag: "fix".} =
  ## text: a file. line: where the compiler said "got 'tuple[ok..]' for
  ## 'callee(..)' but expected 'Answer[T]'". The one call of `callee` on
  ## that line becomes `fromTuple(callee(..))` (Fylgia: an old tuple of a
  ## routine not yet changed, often in another repository).
  var
    m: string = maskCode(text)
    ls: int = lineIndex(text, line)
    at: int = 0
    hits: seq[int] = @[]
    open: int = 0
    close: int = 0
    last: int = 0
    start: int = 0
  result = (text: text, ok: false)
  if ls < 0 or callee.len == 0:
    return
  last = ls
  for k in 0 ..< 6:
    last = min(m.len, lineEnd(m, last) + 1)
  at = m.find(callee & "(", ls)
  while at >= 0 and at < last:
    if wordAt(m, at, callee):
      hits.add(at)
    at = m.find(callee & "(", at + 1)
  if hits.len != 1:
    return
  start = hits[0]
  while start > 0 and m[start - 1] in identChars + {'.'}:
    start = start - 1
  if m[max(0, start - 10) ..< start].strip(leading = false).endsWith(
      "fromTuple("):
    return
  open = hits[0] + callee.len
  close = closeOf(m, open)
  if close < 0:
    return
  result = (text: applyEdits(text, @[FixEdit(first: close + 1,
    last: close + 1, by: ")"), FixEdit(first: start, last: start,
    by: "fromTuple(")]).text, ok: true)

# ------------------------------------------------- readers by name

proc enclosingIndent(m: string, ls: int): int {.role: parser, tag: "fix".} =
  ## m: masked text. ls: a line start. The indent of the block that holds
  ## the line: the nearest earlier code line with a smaller indent that is
  ## not a bare `var`/`let`. -1 at the top level.
  var
    own: int = indentAt(m, ls)
    p: int = ls
    t: string = ""
  result = -1
  while p > 0:
    p = lineStart(m, p - 1)
    if blankLine(m, p) or indentAt(m, p) >= own:
      continue
    t = m[p ..< lineEnd(m, p)].strip()
    if t in ["var", "let", "const"]:
      own = indentAt(m, p)
      continue
    return indentAt(m, p)

proc callerEdits*(text: string, R: Table[string, AnswerShape]):
    seq[FixEdit] {.role: parser, tag: "fix".} =
  ## text: any file. R: routine name -> shape, for routines that became
  ## Answer[T] and whose name is not used by any other routine. Each
  ## `v.X` where v was assigned from such a routine, and each
  ## `name(...).X`, as an edit to `.value`.
  var
    m: string = maskCode(text)
    at: int = 0
    open: int = 0
    close: int = 0
    ls: int = 0
    t: string = ""
    v: string = ""
  result = @[]
  for name, sh in R:
    at = m.find(name)
    while at >= 0:
      open = at + name.len
      if not wordAt(m, at, name) or open >= m.len or m[open] notin
          {'(', '['}:
        at = m.find(name, at + 1)
        continue
      if m[open] == '[':
        open = closeOf(m, open) + 1
      close = if open > 0 and open < m.len and m[open] == '(':
        closeOf(m, open) else: -1
      if close > 0 and m.continuesWith("." & sh.field, close + 1) and
          (close + 2 + sh.field.len >= m.len or m[close + 2 +
          sh.field.len] notin identChars):
        result.add(FixEdit(first: close + 2, last: close + 2 +
          sh.field.len, by: "value"))
      ls = lineStart(m, at)
      t = m[ls ..< at].strip()
      if t.endsWith("=") and not t.endsWith("=="):
        t = t[0 ..< ^1].strip()
        if ':' in t:
          t = t[0 ..< t.find(':')].strip()
        for w in ["var ", "let "]:
          if t.startsWith(w):
            t = t[w.len .. ^1].strip()
        v = t
        if v.len > 0 and v.allCharsInSet(identChars + {'.'}) and v != "result":
          result.add(readerEdits(text, m, at, blockEnd(m, at,
            enclosingIndent(m, ls)), v, sh.field))
      at = m.find(name, at + 1)

proc routineNames*(text: string): seq[string] {.role: parser, tag: "fix".} =
  ## text: one file. The name of every routine it declares.
  var
    m: string = maskCode(text)
    ls: int = 0
    h: tuple[found: bool, start: int, name: string, iter: bool] = (false,
      0, "", false)
  result = @[]
  while ls < m.len:
    for w in routineWords:
      if m[ls ..< lineEnd(m, ls)].strip().startsWith(w & " "):
        h = routineHeader(m, ls)
        if h.found and h.name.len > 0:
          result.add(h.name)
    ls = lineEnd(m, ls) + 1

proc uniqueRewritten*(defined: CountTable[string], rewritten: Table[string,
    AnswerShape]): Table[string, AnswerShape] {.role: parser, tag: "fix".} =
  ## defined: how often each routine name is declared in the repository.
  ## rewritten: name -> shape of rewritten routines (each counted once
  ## per declaration in `defined`). Only names every declaration of which
  ## was rewritten: for those a reader can be fixed by name alone.
  var
    seen: HashSet[string] = initHashSet[string]()
  result = initTable[string, AnswerShape]()
  for name, sh in rewritten:
    if name notin seen and defined.getOrDefault(name) == 1:
      result[name] = sh
    seen.incl(name)

proc retypeAt*(text: string, line: int, newType: string): tuple[
    text: string, ok: bool] {.role: orchestrator, tag: "fix".} =
  ## text: a file. line: where the compiler said "got 'Answer[A]' for
  ## 'answer(..)' but expected 'Answer[B]'". The one answer / refuse /
  ## Answer built on that line is given the type B:
  ##   answer(x)         -> answer[B](x)
  ##   refuse[A]("why")  -> refuse[B]("why")
  var
    m: string = maskCode(text)
    ls: int = lineIndex(text, line)
    hits: seq[(int, string)] = @[]
    at: int = 0
    close: int = 0
  result = (text: text, ok: false)
  if ls < 0:
    return
  for w in ["answer", "refuse", "Answer"]:
    at = m.find(w, ls)
    while at >= 0 and at < lineEnd(m, ls):
      if wordAt(m, at, w) and at + w.len < m.len and m[at + w.len] in
          {'[', '('}:
        hits.add((at, w))
      at = m.find(w, at + 1)
  if hits.len != 1:
    return
  at = hits[0][0] + hits[0][1].len
  if m[at] == '(':
    return (text: applyEdits(text, @[FixEdit(first: at, last: at,
      by: "[" & newType & "]")]).text, ok: true)
  close = closeOf(m, at)
  if close < 0:
    return
  result = (text: applyEdits(text, @[FixEdit(first: at + 1, last: close,
    by: newType)]).text, ok: true)

proc routineNamed*(text, name: string): tuple[text: string, ok: bool] {.
    role: orchestrator, tag: "fix".} =
  ## text: a file. name: a routine handed where a proc type that now
  ## answers Answer[T] is wanted (a callback in a test). Its own return
  ## tuple becomes Answer[T], body included.
  var
    m: string = maskCode(text)
    at: int = 0
    open: int = 0
    close: int = 0
    S: AnswerFileFix = AnswerFileFix()
    E: seq[FixEdit] = @[]
    got: tuple[ok: bool, shape: AnswerShape, why: string] = (false,
      AnswerShape(), "")
  result = (text: text, ok: false)
  for w in ["proc ", "func "]:
    at = m.find(w & name)
    while at >= 0 and not (wordAt(m, at + w.len, name) and
        lineStart(m, at) == at - indentAt(m, lineStart(m, at))):
      at = m.find(w & name, at + 1)
    if at >= 0:
      break
  if at < 0:
    return
  open = m.find('(', at)
  close = if open >= 0: closeOf(m, open) else: -1
  if close < 0:
    return
  at = m.find("tuple[", close)
  if at < 0 or not m[close + 1 ..< at].strip().startsWith(":") or
      m[close + 1 ..< at].strip() != ":":
    return
  close = closeOf(m, at + 5)
  got = shapeOf(text, m, at + 6, close)
  if close < 0 or not got.ok or not siteEdits(text, m, at, close, got.shape,
      S, E):
    return
  result = (text: applyEdits(text, E).text, ok: true)

proc constructorsOn*(text: string, line, col: int, valueType,
    field: string): tuple[text: string, ok: bool] {.role: orchestrator,
    tag: "fix".} =
  ## Like constructorAt, for every constructor of the statement that
  ## starts on `line` (from `col` on): `if a: (true, x, "") else: (..)`
  ## has two.
  var
    m: string = maskCode(text)
    ls: int = lineIndex(text, line)
    stop: int = 0
    i: int = 0
    close: int = 0
    sh: AnswerShape = AnswerShape(field: field, valueType: valueType,
      order: @["ok", field, "err"])
    got: tuple[ok: bool, edit: FixEdit] = (false, FixEdit())
    E: seq[FixEdit] = @[]
  result = (text: text, ok: false)
  if ls < 0:
    return
  if sh.field.len == 0:
    sh.field = "value"
    sh.order = @["ok", "value", "err"]
  stop = lineEnd(m, ls)
  while stop < m.len and (m[ls ..< stop].count({'(', '[', '{'}) > m[ls ..<
      stop].count({')', ']', '}'})):
    stop = lineEnd(m, stop + 1)
  i = ls + max(0, col - 1)
  while i < stop:
    if m[i] == '(':
      close = closeOf(m, i)
      if close > 0:
        got = constructorEdit(text, m, i, close, sh, true, true)
        if got.ok:
          E.add(got.edit)
          i = close
    i = i + 1
  if E.len > 0:
    result = (text: applyEdits(text, E).text, ok: true)

proc lambdaAt*(text: string, line: int): tuple[text: string, ok: bool] {.
    role: orchestrator, tag: "fix".} =
  ## text: a file. line: where the compiler said "got 'proc (..): tuple[..]'
  ## for 'proc (..)'": a proc written in place (a callback in a test). Its
  ## return tuple, the first `tuple[` from that line on, becomes Answer[T].
  var
    m: string = maskCode(text)
    ls: int = lineIndex(text, line)
    at: int = 0
    close: int = 0
    S: AnswerFileFix = AnswerFileFix()
    E: seq[FixEdit] = @[]
    got: tuple[ok: bool, shape: AnswerShape, why: string] = (false,
      AnswerShape(), "")
  result = (text: text, ok: false)
  if ls < 0:
    return
  at = m.find("tuple[", ls)
  if at < 0 or lineOf(text, at) > line + 3:
    return
  close = closeOf(m, at + 5)
  if close < 0:
    return
  got = shapeOf(text, m, at + 6, close)
  if not got.ok or not siteEdits(text, m, at, close, got.shape, S, E):
    return
  result = (text: applyEdits(text, E).text, ok: true)

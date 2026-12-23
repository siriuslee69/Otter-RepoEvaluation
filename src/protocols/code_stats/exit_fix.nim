## ==============================================================
## | exit_fix.nim  <-  one short way to leave a routine that failed |
## |------------------------------------------------------------|
## | A routine calls another one, the call fails, the reason has  |
## | to go up. By hand that takes four lines and a variable, and  |
## | every author writes it a little differently. Fylgia's        |
## | containers/answer has one word for it; this file finds the   |
## | hand-made exits and rewrites them:                           |
## |                                                             |
## |   before                              after                  |
## |     var                                 var                  |
## |       got: Answer[Row] =                  row: Row =         |
## |         refuse[Row]("")                     default(Row)     |
## |     got = readRow(A)                    row = readRow(A)     |
## |     if not got.ok:                        .orReturn          |
## |       return refuse[Doc](got.err)                            |
## |     row = got.value                                          |
## ==============================================================
##
## Def. 1 (exit): the lines that end a routine with a reason.
##
##   written by hand                              becomes
##   -------------------------------------------  --------------------------
##   x = f()                                      x = f().orReturn
##   if not x.ok: return refuse[T](x.err)           (and x.value becomes x)
##   if not x.ok: result.err = x.err; return      the same
##   if not x.ok: return (false, "a: " & x.err)   f().orReturn("a: ")
##   if not x.ok: raise newException(E, x.err)    f().orRaise(E)
##   return refuse[T]("why")                      return failed("why")
##   result.err = "why"; return                   return failed("why")
##   tuple[ok: bool, err: string]                 Outcome
##   return (true, "")                            return succeeded()
##
## Def. 2 (kept): an exit that is left as it is, because the short form would
## not do the same:
##
##   - a comment stands inside it (the comment would be lost)
##   - `result` already holds something when `result.err = ..` is reached, or
##     may hold it in an earlier turn of the loop around it: `failed` hands
##     back a fresh result, so what was collected would be lost
##   - the variable is read in another way (`x.ok` kept for later, `x` handed on)
##   - the routine hands back a type of its own that this file cannot see
##     both `ok` and `err` of
##
## Text in, text out; nothing here reads a disk. exit_fix_loop.nim walks a
## repository with it and lets the compiler check the result.

import std/[sequtils, sets, strutils]

import ./answer_fix
import ./decl_fix
import runePragmas

type
  ExitFix* {.role: truthState, tag: "fix".} = object
    ## text: the file after the fix. merged: checks that became orReturn or
    ## orRaise. shorter: `failed` in place of a longer form. named: hand-made
    ## pairs that became Outcome. kept: lines of the exits left (Def. 2).
    text*: string
    merged*: int
    shorter*: int
    named*: int
    kept*: seq[int]

  Region {.role: preparedData, tag: "fix".} = object
    ## One routine: its lines first .. last, the line its body begins on,
    ## what it hands back, and whether it is a template (left alone).
    first, last, body: int
    gives: string
    isTemplate: bool

  Check {.role: preparedData, tag: "fix".} = object
    ## One `if not x.ok:` and the exit under it. raises: the error type, ""
    ## when the routine hands the reason back. before: text put in front.
    ## fresh: false for `result.err = ..`, which keeps what `result` holds.
    found, fresh: bool
    name, raises, before: string
    first, last: int

  Holder {.role: preparedData, tag: "fix".} = object
    ## Where a variable is declared: the line, its last line, its type and the
    ## value it starts with; blockLast: the last line of its var block.
    found: bool
    first, last, blockLast: int
    typ, start: string

const
  wordChars: set[char] = {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}
  handPair: string = "tuple[ok: bool, err: string]"
  widest: int = 100
    ## columns; a line that gets longer is broken after its last comma

# --------------------------------------------------------------- lines

const
  emptyWords: array[4, string] = ["result.err = ", "result.ok = false",
    "result = default(", "result = (false, \"\")"]
    ## what a routine may do with `result` and still hold nothing in it

proc indentOf(m: string): int {.role: parser, tag: "fix".} =
  ## m: one masked line. How many spaces open it.
  result = 0
  while result < m.len and m[result] == ' ':
    result = result + 1

proc empty(m: string): bool {.role: parser, inline, tag: "fix".} =
  ## m: one masked line. True when it holds no code.
  result = m.strip().len == 0

proc hasComment(l, m: string): bool {.role: parser, inline, tag: "fix".} =
  ## l/m: a line and its mask. A string keeps its quotes in the mask, so only
  ## a comment makes the mask end earlier than the line.
  result = m.strip(leading = false).len < l.strip(leading = false).len

proc lastUnder(M: seq[string], i: int): int {.role: parser, tag: "fix".} =
  ## M/i: the masked file and a line. The last code line that is indented
  ## deeper than line i and follows it directly; i when there is none.
  var
    k: int = i + 1
  result = i
  while k < M.len and (empty(M[k]) or indentOf(M[k]) > indentOf(M[i])):
    if not empty(M[k]):
      result = k
    k = k + 1

proc joined(L: seq[string], first, last: int): string {.role: parser,
    tag: "fix".} =
  ## L/first/last: some lines as one text.
  result = L[first .. last].join("\n")

proc oneLine(s: string): string {.role: sanitizer, tag: "fix".} =
  ## s: an expression over several lines. The same on one line.
  var
    P: seq[string] = @[]
  for l in s.splitLines():
    P.add(l.strip())
  result = P.join(" ")

proc wordsAt(m, w: string): seq[int] {.role: parser, tag: "fix".} =
  ## m/w: a masked line and a name. Every place the name stands as a word of
  ## its own and not as a field (`.w`).
  var
    at: int = m.find(w)
    stop: int = 0
  result = @[]
  while at >= 0:
    stop = at + w.len
    if (at == 0 or m[at - 1] notin wordChars + {'.', '`'}) and
        (stop >= m.len or m[stop] notin wordChars):
      result.add(at)
    at = m.find(w, at + 1)

# ------------------------------------------------------------- routines

proc resultTypeOf(L, M: seq[string], first: int): tuple[ends: int,
    gives: string] {.role: parser, tag: "fix".} =
  ## L/M/first: the file, its mask, the line a routine begins on. ends: the
  ## line with the `=` that opens the body, -1 without a body. gives: the
  ## type it hands back, "" when none.
  var
    depth: int = 0
    text: string = ""
    k: int = first
    colon: int = -1
    pragma: int = 0
  result = (-1, "")
  while k < M.len and k < first + 24:
    for i, c in M[k]:
      if c in {'(', '[', '{'}:
        depth = depth + 1
      elif c in {')', ']', '}'}:
        depth = depth - 1
      if depth == 0 and c == ':' and colon < 0:
        colon = text.len + i
      if depth == 0 and c == '=' and i == M[k].strip(leading = false).high:
        result.ends = k
    text.add(L[k] & "\n")
    if result.ends >= 0:
      break
    k = k + 1
  if result.ends < 0 or colon < 0:
    return
  result.gives = text[colon + 1 .. ^1].strip()
  pragma = result.gives.find("{.")
  if pragma >= 0:
    result.gives = result.gives[0 ..< pragma]
  result.gives = oneLine(result.gives.strip().strip(leading = false,
    chars = {'='}).strip())

proc regionsOf(L, M: seq[string]): seq[Region] {.role: parser, tag: "fix".} =
  ## L/M: a file and its mask. Every routine with a body, also those inside
  ## another one and the nameless ones (`result = proc (q: Query): ... =`).
  var
    t: string = ""
    head: tuple[ends: int, gives: string] = (-1, "")
    word: string = ""
  result = @[]
  for i in 0 ..< M.len:
    t = M[i].strip()
    word = t.split({' ', '*', '('})[0]
    if word notin ["proc", "func", "method", "template", "converter",
        "iterator", "macro"] and "= proc (" notin t and "= proc(" notin t:
      continue
    head = resultTypeOf(L, M, i)
    if head.ends < 0:
      continue
    result.add(Region(first: i, last: max(head.ends, lastUnder(M, i)),
      body: head.ends + 1, gives: head.gives,
      isTemplate: word in ["template", "macro", "iterator"]))

proc regionAt(R: seq[Region], line: int): int {.role: parser, tag: "fix".} =
  ## R/line: the innermost routine that holds this line, -1 when none does.
  result = -1
  for i, r in R:
    if line >= r.body and line <= r.last and
        (result < 0 or r.first > R[result].first):
      result = i

proc isPair(t: string): bool {.role: parser, inline, tag: "fix".} =
  ## t: a type as written. The pair of `ok` and `err`, named or not.
  result = t == "Outcome" or t == handPair

proc canFail(t: string, N: HashSet[string]): bool {.role: parser,
    tag: "fix".} =
  ## t/N: a type as written; the names of the repository's own types that have
  ## both `ok` and `err`. True when `failed` can build it.
  result = isPair(t) or t.startsWith("Answer[") or t in N

# ---------------------------------------------------------------- exits

proc insideOf(t, m: string, open: int): tuple[ok: bool, text: string] {.
    role: parser, tag: "fix".} =
  ## t/m/open: a statement, its mask, an opening bracket. What is inside, when
  ## the bracket closes at the very end of the statement.
  var
    close: int = closeOf(m, open)
  result = (false, "")
  if close == m.strip(leading = false).high:
    result = (true, t[open + 1 ..< close].strip())

proc failurePart(t: string): tuple[ok: bool, text: string] {.role: parser,
    tag: "fix".} =
  ## t: what stands behind `return`. The reason, when it is one of the failed
  ## forms of Def. 1:
  ##   refuse[T](W)   failed(W)   (false, W)   (ok: false, err: W)
  ##   Name(ok: false, err: W)                         -> W
  var
    m: string = maskCode(t)
    open: int = m.find('(')
    head: string = ""
    P: seq[(int, int)] = @[]
    a, b: string = ""
  result = (false, "")
  if open < 0:
    return
  head = m[0 ..< open].strip()
  if head == "failed" or (head.startsWith("refuse[") and head.endsWith("]")):
    return insideOf(t, m, open)
  if head.len > 0 and (head[0] notin {'A' .. 'Z'} or
      not head.allCharsInSet(wordChars)):
    return
  if not insideOf(t, m, open).ok:
    return
  P = topParts(m, open + 1, closeOf(m, open))
  if P.len != 2:
    return
  a = t[P[0][0] ..< P[0][1]].strip()
  b = t[P[1][0] ..< P[1][1]].strip()
  if a == "ok: false" and b.startsWith("err: "):
    return (true, b[5 .. ^1].strip())
  if a == "false" and head.len == 0:
    result = (true, b)

proc beforeOf(reason, name: string): tuple[ok: bool, text: string] {.
    role: parser, tag: "fix".} =
  ## reason/name: what an exit says and the variable it asked. ok when it is
  ## `x.err`, or a text with `x.err` at its end; text: what stands in front.
  var
    tail: string = name & ".err"
    r: string = oneLine(reason)
  result = (r == tail, "")
  if result.ok or not r.endsWith("& " & tail):
    return
  result.text = r[0 ..< r.len - tail.len - 2].strip()
  result.ok = wordsAt(maskCode(result.text), name).len == 0

proc statementsIn(M: seq[string], first, last: int): seq[int] {.role: parser,
    tag: "fix".} =
  ## M/first/last: a block. The lines its statements begin on.
  result = @[]
  for k in first .. last:
    if not empty(M[k]) and (result.len == 0 or
        indentOf(M[k]) <= indentOf(M[result[0]])):
      result.add(k)

proc askedName(m: string): string {.role: parser, tag: "fix".} =
  ## m: a masked line. x of `if not x.ok:`, "" for every other line.
  var
    t: string = m.strip()
  result = ""
  if t.startsWith("if not ") and t.endsWith(".ok:"):
    result = t[7 ..< t.len - 4]
    if result.len == 0 or not result.allCharsInSet(wordChars) or
        result == "result":
      result = ""

proc checkAt(L, M: seq[string], i: int): Check {.role: parser, tag: "fix".} =
  ## L/M/i: the check that begins on line i. Not found when the lines under it
  ## are something else than one exit with the variable's own reason.
  var
    last: int = lastUnder(M, i)
    S: seq[int] = @[]
    t: string = ""
    f: tuple[ok: bool, text: string] = (false, "")
    P: seq[(int, int)] = @[]
  result = Check(name: askedName(M[i]), first: i, last: last, fresh: true)
  if result.name.len == 0 or last == i:
    return
  for k in i .. last:
    if hasComment(L[k], M[k]):
      return
  if last + 1 < M.len and indentOf(M[last + 1]) == indentOf(M[i]) and
      (M[last + 1].strip().startsWith("else") or
      M[last + 1].strip().startsWith("elif")):
    return
  S = statementsIn(M, i + 1, last)
  t = joined(L, S[0], if S.len > 1: S[1] - 1 else: last).strip()
  if S.len == 2 and t.startsWith("result.err = ") and
      M[S[1]].strip() == "return":
    result.fresh = false
    f = (true, t[13 .. ^1])
  elif S.len == 1 and t.startsWith("return "):
    f = failurePart(t[7 .. ^1])
    if t == "return " & result.name:
      f = (true, result.name & ".err")
  elif S.len == 1 and t.startsWith("raise newException(") and t.endsWith(")"):
    P = topParts(maskCode(t), 19, t.high)
    if P.len == 2:
      result.raises = t[P[0][0] ..< P[0][1]]
      f = (true, t[P[1][0] ..< P[1][1]])
  if f.ok:
    f = beforeOf(f.text, result.name)
    result.found = f.ok
    result.before = f.text

# ------------------------------------------------------------ variables

proc declLine(l, m, name: string): tuple[ok: bool, typ, start: string] {.
    role: parser, tag: "fix".} =
  ## l/m: a statement that may run over lines, and its mask. ok when it reads
  ## `name: T = V` (a `var` may stand in front).
  var
    t: string = l.strip()
    n: string = m.strip()
    depth: int = 0
  result = (false, "", "")
  if n.startsWith("var "):
    t = t[4 .. ^1]
    n = n[4 .. ^1]
  if not n.startsWith(name & ": "):
    return
  for i, c in n:
    if c in {'(', '[', '{'}:
      depth = depth + 1
    elif c in {')', ']', '}'}:
      depth = depth - 1
    if depth == 0 and c == '=':
      return (true, oneLine(t[name.len + 2 ..< i]).strip(), t[i + 1 .. ^1].strip())

proc holderOf(L, M: seq[string], r: Region, name: string): Holder {.
    role: parser, tag: "fix".} =
  ## L/M/r/name: where routine r declares this variable. Not found when it is
  ## a parameter, or declared twice.
  var
    keyword: int = -1
    last: int = 0
    got: tuple[ok: bool, typ, start: string] = (false, "", "")
    hits: int = 0
  for k in r.body .. r.last:
    if empty(M[k]):
      continue
    if keyword >= 0 and indentOf(M[k]) <= indentOf(M[keyword]):
      keyword = -1
    if M[k].strip() == "var":
      keyword = k
      continue
    if keyword < 0 and not M[k].strip().startsWith("var "):
      continue
    last = lastUnder(M, k)
    got = declLine(joined(L, k, last), joined(M, k, last), name)
    if got.ok:
      hits = hits + 1
      result = Holder(found: true, first: k, last: last,
        blockLast: (if keyword >= 0: lastUnder(M, keyword) else: last),
        typ: got.typ, start: got.start)
  result.found = result.found and hits == 1

proc startsEmpty(v: string): bool {.role: parser, tag: "fix".} =
  ## v: the value a variable starts with. True when it is only a stand-in, to
  ## be replaced before anybody reads it.
  var
    t: string = v.strip()
  result = isDefaultValue(t) or t in ["(false, \"\")", "(true, \"\")",
    "(ok: false, err: \"\")", "(ok: true, err: \"\")", "succeeded()",
    "failed(\"\")"] or
    (t.startsWith("refuse[") and t.endsWith("(\"\")")) or
    (t.startsWith("Answer[") and t.endsWith("]()"))

proc onlyStandInsAfter(L, M: seq[string], h: Holder): bool {.role: parser,
    tag: "fix".} =
  ## h: a declaration that asks for its value at once. True when nothing
  ## happens between it and the end of its var block.
  var
    k: int = h.last + 1
    t: string = ""
  result = true
  while k <= h.blockLast:
    if not empty(M[k]):
      t = joined(L, k, lastUnder(M, k))
      result = result and "=" in t and
        isDefaultValue(t[t.rfind("= ") + 1 .. ^1])
      k = lastUnder(M, k)
    k = k + 1

# ------------------------------------------------------------- one merge

proc asOperand(e: string): string {.role: helper, tag: "fix".} =
  ## e: an expression. The same, in brackets when `.orReturn` behind it would
  ## belong to its last part only: `a & b` -> `(a & b)`.
  var
    m: string = maskCode(e)
    depth: int = 0
  result = e
  for c in m:
    if c in {'(', '[', '{'}:
      depth = depth + 1
    elif c in {')', ']', '}'}:
      depth = depth - 1
    elif depth == 0 and c in Whitespace:
      return "(" & e & ")"

proc leaving(e: string, c: Check): string {.role: helper, tag: "fix".} =
  ## e/c: the call and its check, as one expression.
  var
    args: seq[string] = @[]
  result = asOperand(e) & (if c.raises.len > 0: ".orRaise" else: ".orReturn")
  if c.raises.len > 0:
    args.add(c.raises)
  if c.before.len > 0:
    args.add(c.before)
  if args.len > 0:
    result.add("(" & args.join(", ") & ")")

proc fitted(s: string): string {.role: helper, tag: "fix".} =
  ## s: a statement. When its last line is too wide it is broken behind its
  ## last comma that leaves enough room, indented four further.
  var
    at: int = s.rfind('\n') + 1
    line: string = s[at .. ^1]
    m: string = maskCode(line)
    cut: int = 0
  result = s
  if line.len <= widest:
    return
  cut = m.rfind(", ", last = widest - 2)
  if cut < 0:
    cut = m.rfind("(", last = widest - 2)
    if cut < 0 or cut + 1 >= line.len:
      return
    return s[0 ..< at] & line[0 .. cut] & "\n" &
      spaces(indentOf(line) + 4) & line[cut + 1 .. ^1]
  result = s[0 ..< at] & line[0 .. cut] & "\n" & spaces(indentOf(line) + 4) &
    line[cut + 2 .. ^1]

proc assignBefore(L, M: seq[string], c: Check): tuple[ok: bool, first: int,
    call: string] {.role: parser, tag: "fix".} =
  ## c: a check. The statement `x = call` that ends on the line before it.
  var
    k: int = c.first - 1
    t: string = ""
  result = (false, 0, "")
  while k >= 0 and not empty(M[k]) and indentOf(M[k]) > indentOf(M[c.first]):
    k = k - 1
  if k < 0 or indentOf(M[k]) != indentOf(M[c.first]):
    return
  t = joined(L, k, c.first - 1).strip()
  if not t.startsWith(c.name & " = "):
    return
  for j in k ..< c.first:
    if hasComment(L[j], M[j]):
      return
  result = (true, k, t[c.name.len + 3 .. ^1])

proc saysNothing(s: string): bool {.role: parser, tag: "fix".} =
  ## s: a line from its word `result` on. True for the words that leave
  ## `result` as empty as it began, or only name the reason.
  for w in emptyWords:
    result = result or s.startsWith(w)

proc cleanUntil(M: seq[string], r: Region, line: int): bool {.role: parser,
    tag: "fix".} =
  ## M/r/line: an exit through `result.err` on this line. True when `result`
  ## holds nothing by then: before it, and in the rest of the outermost loop
  ## around the line, it is named only by the words in `emptyWords`.
  var
    stop: int = line - 1
    t: string = ""
  result = true
  for k in r.body ..< line:
    t = M[k].strip()
    if (t.startsWith("for ") or t.startsWith("while ")) and
        lastUnder(M, k) >= line:
      stop = lastUnder(M, k)
      break
  for k in r.body .. stop:
    for at in wordsAt(M[k], "result"):
      result = result and saysNothing(M[k][at .. ^1])

type
  Merge {.role: truthState, tag: "fix".} = object
    ## The plan for one variable: which lines go, and what replaces others.
    ok: bool
    drop: HashSet[int]
    put: seq[(int, string)]
    checks, reads: int

proc plainReads(M: seq[string], r: Region, name: string, skip: HashSet[int]):
    tuple[ok: bool, lines: seq[int]] {.role: parser, tag: "fix".} =
  ## Every line that names the variable outside `skip`. ok when each use is
  ## `x.value`, so that x can become the value itself.
  var
    after: string = ""
  result = (true, @[])
  for k in r.body .. r.last:
    if k in skip:
      continue
    for at in wordsAt(M[k], name):
      after = M[k][at + name.len .. ^1]
      if not after.startsWith(".value") or (after.len > 6 and
          after[6] in wordChars):
        return (false, @[])
      result.lines.add(k)

proc withoutValue(l, m, name: string): string {.role: helper, tag: "fix".} =
  ## l/m/name: a line and its mask. Every `x.value` read as `x`.
  var
    A: seq[int] = wordsAt(m, name)
    k: int = A.high
  result = l
  while k >= 0:
    result = result[0 ..< A[k] + name.len] & result[A[k] + name.len + 6 .. ^1]
    k = k - 1

proc handedTo(M: seq[string], line: int, name: string): string {.role: parser,
    tag: "fix".} =
  ## M/line/name: y when the whole line reads `y = x.value`, else "".
  var
    t: string = M[line].strip()
  result = ""
  if t.endsWith(" = " & name & ".value") and lastUnder(M, line) == line:
    result = t[0 ..< t.len - name.len - 9]
    if not result.allCharsInSet(wordChars + {'.'}):
      result = ""

proc nextCode(M: seq[string], line: int): int {.role: parser, tag: "fix".} =
  ## M/line: the next line with code on it.
  result = line + 1
  while result < M.len and empty(M[result]):
    result = result + 1

proc planFor(L, M: seq[string], R: seq[Region], at: int, name: string,
    N: HashSet[string]): Merge {.role: truthBuilder, tag: "fix".} =
  ## L/M/R: the file. at: the routine. name: a variable it asks. N: canFail's
  ## names. The plan that turns every check of this variable into orReturn or
  ## orRaise; not ok when one place does not fit.
  var
    r: Region = R[at]
    h: Holder = holderOf(L, M, r, name)
    skip: HashSet[int] = initHashSet[int]()
    c: Check = Check()
    a: tuple[ok: bool, first: int, call: string] = (false, 0, "")
    C: seq[(Check, int, string)] = @[]
    reads: tuple[ok: bool, lines: seq[int]] = (false, @[])
    inner: string = ""
    pad: string = ""
    target: string = ""
    atOnce: bool = false
  result = Merge(ok: false)
  if not h.found or not (isPair(h.typ) or h.typ.startsWith("Answer[")):
    return
  for k in h.first .. h.last:
    skip.incl(k)
    if hasComment(L[k], M[k]):
      return
  atOnce = not startsEmpty(h.start)
  for k in r.body .. r.last:
    if askedName(M[k]) != name:
      continue
    c = checkAt(L, M, k)
    if not c.found or regionAt(R, k) != at:
      return
    if c.raises.len == 0 and not canFail(r.gives, N):
      return
    if not c.fresh and not cleanUntil(M, r, k):
      return
    if M[c.last].strip() == "return " & name and
        h.typ != r.gives and not (isPair(h.typ) and isPair(r.gives)):
      return
    a = assignBefore(L, M, c)
    if atOnce and C.len == 0:
      if nextCode(M, h.blockLast) != k or not onlyStandInsAfter(L, M, h):
        return
      a = (true, h.first, h.start)
    if not a.ok:
      return
    C.add((c, a.first, a.call))
    for j in a.first .. c.last:
      if j >= c.first or a.first != h.first:
        skip.incl(j)
  if C.len == 0:
    return
  reads = plainReads(M, r, name, skip)
  if not reads.ok or (isPair(h.typ) and reads.lines.len > 0):
    return
  if not isPair(h.typ):
    inner = h.typ[7 ..< ^1]
  if inner.len > 0 and reads.lines.len == 1 and C.len == 1 and
      reads.lines[0] == nextCode(M, C[0][0].last) and
      indentOf(M[reads.lines[0]]) == indentOf(M[C[0][0].first]):
    target = handedTo(M, reads.lines[0], name)
  if inner.len > 0 and startValue(inner).len == 0 and target.len == 0:
    return
  result = Merge(ok: true, checks: C.len, reads: reads.lines.len)
  for i, (check, first, call) in C:
    pad = spaces(indentOf(M[check.first]))
    for j in check.first .. check.last:
      result.drop.incl(j)
    if first != h.first:
      for j in first ..< check.first:
        result.drop.incl(j)
    if isPair(h.typ):
      result.put.add((check.last, fitted(pad & leaving(call, check))))
    elif target.len > 0:
      result.drop.incl(reads.lines[0])
      result.put.add((check.last, fitted(pad & target & " = " &
        leaving(call, check))))
    elif reads.lines.len == 0:
      result.put.add((check.last, fitted(pad & "discard " &
        leaving(call, check))))
    elif first == h.first:
      result.put.add((h.last, fitted(spaces(indentOf(M[h.first])) &
        (if M[h.first].strip().startsWith("var "): "var " else: "") & name &
        ": " & inner & " = " & leaving(call, check))))
    else:
      result.put.add((check.last, fitted(pad & name & " = " &
        leaving(call, check))))
  for j in h.first .. h.last:
    result.drop.incl(j)
  if inner.len > 0 and target.len == 0 and reads.lines.len > 0 and not atOnce:
    result.put.add((h.last, spaces(indentOf(M[h.first])) &
      (if M[h.first].strip().startsWith("var "): "var " else: "") & name &
      ": " & inner & " = " & startValue(inner)))
  if target.len == 0:
    for j in reads.lines:
      if j notin result.drop:
        result.drop.incl(j)
        result.put.add((j, withoutValue(L[j], M[j], name)))

proc rebuilt(L, M: seq[string], P: Merge): seq[string] {.role: helper,
    tag: "fix".} =
  ## L/M/P: the file with one plan carried out. A `var` line left with nothing
  ## under it goes as well.
  var
    put: string = ""
    keyword: int = -1
    entries: int = 0
    O: seq[string] = @[]
  result = @[]
  for k in 0 ..< L.len:
    put = ""
    for (at, s) in P.put:
      if at == k and s.len > 0:
        put = s
    if keyword >= 0 and not empty(M[k]) and
        indentOf(M[k]) <= indentOf(M[keyword]) and k > keyword:
      if entries > 0:
        result.add(O)
      keyword = -1
      O = @[]
    if M[k].strip() == "var" and keyword < 0:
      keyword = k
      entries = 0
      O = @[L[k]]
      continue
    if keyword >= 0:
      if put.len > 0:
        O.add(put.split('\n'))
        entries = entries + 1
      elif k notin P.drop:
        O.add(L[k])
        entries = entries + ord(L[k].strip().len > 0)
      continue
    if put.len > 0:
      result.add(put.split('\n'))
    elif k notin P.drop:
      result.add(L[k])
  if keyword >= 0 and entries > 0:
    result.add(O)

proc nextPlan(L, M: seq[string], N: HashSet[string]): Merge {.
    role: truthBuilder, tag: "fix".} =
  ## L/M/N: the first variable of the file whose checks can all go.
  var
    R: seq[Region] = regionsOf(L, M)
    at: int = 0
    seen: HashSet[string] = initHashSet[string]()
    key: string = ""
  result = Merge(ok: false)
  for k in 0 ..< M.len:
    if askedName(M[k]).len == 0:
      continue
    at = regionAt(R, k)
    key = $at & ":" & askedName(M[k])
    if at < 0 or R[at].isTemplate or key in seen:
      continue
    seen.incl(key)
    result = planFor(L, M, R, at, askedName(M[k]), N)
    if result.ok:
      return

# ------------------------------------------------------ the short forms

proc headFitted(l: string): string {.role: helper, tag: "fix".} =
  ## l: a line. A routine's first line that became too wide is broken behind the
  ## `{.` its pragmas begin with.
  var
    at: int = l.find(": Outcome {.") + ": Outcome {.".len
  result = l
  if l.len > widest and at >= ": Outcome {.".len and at <= widest and at < l.len:
    result = l[0 ..< at] & "\n" & spaces(indentOf(l) + 4) & l[at .. ^1]

proc pairNames(text: string, named: var int): string {.role: parser,
    tag: "fix".} =
  ## text: a file. Every hand-made pair of ok and err, also one broken over
  ## two lines, as Outcome.
  var
    m: string = maskCode(text)
    at: int = m.find("tuple[")
    close: int = 0
    E: seq[FixEdit] = @[]
  while at >= 0:
    close = closeOf(m, at + 5)
    if close < 0:
      break
    if oneLine(m[at .. close]) == handPair and
        not m[max(0, at - 12) ..< at].endsWith("Outcome* = "):
      E.add(FixEdit(first: at, last: close + 1, by: "Outcome"))
    at = m.find("tuple[", close)
  named = E.len
  result = applyEdits(text, E).text
  if E.len > 0:
    result = result.split('\n').mapIt(headFitted(it)).join("\n")

proc statementEnd(M: seq[string], k: int): int {.role: parser, inline,
    tag: "fix".} =
  ## M/k: a statement's first line. Its last.
  result = lastUnder(M, k)

proc shortReturn(t, gives: string): string {.role: parser, tag: "fix".} =
  ## t/gives: a statement that begins with `return ` or `result = `, and what
  ## its routine hands back. The short form, "" when there is none.
  var
    head: string = if t.startsWith("return "): "return " else: "result = "
    rest: string = t[head.len .. ^1].strip()
    f: tuple[ok: bool, text: string] = (false, "")
  result = ""
  if isPair(gives) and rest in ["(true, \"\")", "(ok: true, err: \"\")"]:
    return head & "succeeded()"
  if rest.startsWith("failed("):
    return
  f = failurePart(rest)
  if f.ok and (rest.startsWith("refuse[") or
      (rest.startsWith("(") and isPair(gives))):
    result = head & "failed(" & f.text & ")"

proc errThenReturn(L, M: seq[string], k: int): int {.role: parser,
    tag: "fix".} =
  ## L/M/k: a line that begins `result.err = `. The line of the bare `return`
  ## that follows it at the same indent, -1 when something else does.
  var
    last: int = statementEnd(M, k)
    next: int = nextCode(M, last)
  result = -1
  if next < M.len and M[next].strip() == "return" and
      indentOf(M[next]) == indentOf(M[k]):
    result = next
  for j in k .. (if result < 0: last else: result):
    if hasComment(L[j], M[j]):
      return -1

proc shorten(L: seq[string], N: HashSet[string], F: var ExitFix):
    seq[string] {.role: truthBuilder, tag: "fix".} =
  ## L/N: a file, line by line. Every exit that is only a longer way to write
  ## `failed` or `succeeded`, and `result.err = ..` + `return` where `result`
  ## is still empty. What had to stay is noted in F.kept.
  var
    M: seq[string] = maskCode(L.join("\n")).split('\n')
    R: seq[Region] = regionsOf(L, M)
    at: int = 0
    k: int = 0
    stop: int = 0
    s: string = ""
    t: string = ""
    pad: string = ""
  result = @[]
  while k < L.len:
    s = M[k].strip()
    at = regionAt(R, k)
    if at < 0 or R[at].isTemplate or not (s.startsWith("return ") or
        s.startsWith("result = ") or s.startsWith("result.err = ")):
      result.add(L[k])
      k = k + 1
      continue
    pad = spaces(indentOf(M[k]))
    stop = statementEnd(M, k)
    t = ""
    if s.startsWith("result.err = "):
      stop = errThenReturn(L, M, k)
      if stop >= 0 and canFail(R[at].gives, N) and cleanUntil(M, R[at], k):
        t = "return failed(" & joined(L, k,
          statementEnd(M, k)).strip()[13 .. ^1] & ")"
      elif stop >= 0:
        F.kept.add(k + 1)
    elif not hasComment(L[stop], M[stop]):
      t = shortReturn(joined(L, k, stop).strip(), R[at].gives)
    if t.len == 0:
      result.add(L[k])
      k = k + 1
      continue
    F.shorter = F.shorter + 1
    result.add(fitted(pad & t).split('\n'))
    k = stop + 1

proc fixExits*(text: string, N: HashSet[string]): ExitFix {.role: orchestrator,
    tag: "fix".} =
  ## text: one Nim file. N: names of types that have both `ok: bool` and
  ## `err: string` (failableTypes, over the whole repository). The file with
  ## every exit of Def. 1 rewritten, and the lines of those kept (Def. 2).
  var
    L: seq[string] = @[]
    M: seq[string] = @[]
    p: Merge = Merge(ok: true)
  result = ExitFix(text: text)
  L = pairNames(text, result.named).split('\n')
  while p.ok:
    M = maskCode(L.join("\n")).split('\n')
    p = nextPlan(L, M, N)
    if p.ok:
      L = rebuilt(L, M, p)
      result.merged = result.merged + p.checks
  L = shorten(L, N, result)
  M = maskCode(L.join("\n")).split('\n')
  for k in 0 ..< M.len:
    if askedName(M[k]).len > 0 and checkAt(L, M, k).found:
      result.kept.add(k + 1)
  result.text = L.join("\n")

proc failableTypes*(text: string): HashSet[string] {.role: parser,
    tag: "fix".} =
  ## text: one Nim file. The names of its object types that have a field
  ## `ok: bool` and a field `err: string`: what `failed` can build.
  var
    M: seq[string] = maskCode(text).split('\n')
    name: string = ""
    own: int = 0
    hasOk: bool = false
    hasErr: bool = false
    t: string = ""
  result = initHashSet[string]()
  for m in M:
    if empty(m):
      continue
    t = m.strip().replace("*", "")
    if name.len > 0 and indentOf(m) <= own:
      name = ""
    if t.endsWith("= object") and "ref object" notin t:
      name = t.split({' ', '{', '['})[0]
      own = indentOf(m)
      hasOk = false
      hasErr = false
      continue
    if name.len == 0 or ": " notin t:
      continue
    hasOk = hasOk or (t.split(": ")[^1] == "bool" and
      "ok" in t.split(": ")[0].split(", "))
    hasErr = hasErr or (t.split(": ")[^1] == "string" and
      "err" in t.split(": ")[0].split(", "))
    if hasOk and hasErr:
      result.incl(name)

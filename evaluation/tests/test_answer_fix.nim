## ------------------------------------------------------------------
## answer_fix tests <- (ok, X, err) tuples rewritten into Answer[T]
## ------------------------------------------------------------------
## Each test hands answer_fix.nim a small piece of Nim and checks the
## text that comes back, so the rules of its header (Def. 1 to 4) are
## held down one by one.

import std/[strutils, tables, unittest]

import protocols/code_stats/answer_fix

proc fixed(s: string): string =
  ## s: one file. The file after fixAnswersInText, with no aliases known.
  result = fixAnswersInText(s, initTable[string, AnswerShape]()).text

suite "answer_fix: routines":
  # {.testKind: tkUnit, covers: "fixAnswersInText".}
  test "return type, named and positional constructors, result.X":
    var
      src: string = """
proc load(p: string): tuple[ok: bool, rows: seq[int], err: string] =
  if p.len == 0:
    return (ok: false, rows: @[], err: "empty")
  if p == "x":
    return (false, @[], "")
  result.rows = @[1]
  result = (ok: true, rows: result.rows, err: "")
"""
      got: string = fixed(src)
    check "proc load(p: string): Answer[seq[int]] =" in got
    check "return refuse[seq[int]](\"empty\")" in got
    check "return default(Answer[seq[int]])" in got
    check "result.value = @[1]" in got
    check "result = answer(result.value)" in got
    check "tuple[" notin got

  # {.testKind: tkEdgeCase, covers: "constructorText".}
  test "a failure that keeps a value keeps the long form":
    var
      got: string = fixed("""
proc f(): tuple[ok: bool, n: int, err: string] =
  result = (ok: false, n: 7, err: "partial")
""")
    check "Answer[int](ok: false, value: 7, err: \"partial\")" in got

  # {.testKind: tkEdgeCase, covers: "constructorText".}
  test "a literal value names its type: answer[T](v)":
    var
      got: string = fixed("""
proc f(): tuple[ok: bool, n: uint16, err: string] =
  result = (ok: true, n: 5, err: "")
""")
    check "answer[uint16](5)" in got

  # {.testKind: tkEdgeCase, covers: "typeEdit".}
  test "a signature over two lines keeps its pragma on the second":
    var
      got: string = fixed("""
proc f(a: int): tuple[ok: bool, n: int,
    err: string] {.role: parser.} =
  result = (ok: true, n: a, err: "")
""")
    check "proc f(a: int): Answer[int] {.\n    role: parser.} =" in got

suite "answer_fix: other sites":
  # {.testKind: tkUnit, covers: "fixAnswersInText".}
  test "a variable, its constructor and its readers":
    var
      got: string = fixed("""
proc g() =
  var
    r: tuple[ok: bool, key: string, err: string] = (false, "", "")
  r = (ok: true, key: "k", err: "")
  echo r.key
""")
    check "r: Answer[string] = default(Answer[string])" in got
    check "r = answer[string](\"k\")" in got
    check "echo r.value" in got

  # {.testKind: tkUnit, covers: "fixAnswersInText".}
  test "a parameter: its readers in the body":
    var
      got: string = fixed("""
proc use(ec: tuple[ok: bool, scalar: seq[byte], err: string]): int =
  result = ec.scalar.len
""")
    check "proc use(ec: Answer[seq[byte]]): int =" in got
    check "result = ec.value.len" in got

  # {.testKind: tkUnit, covers: "collectAliases".}
  test "an alias and the routines that return it":
    var
      src: string = """
type
  Got* = tuple[ok: bool, text: string, err: string]

proc read(): Got =
  result = (ok: true, text: "a", err: "")
"""
      A: Table[string, AnswerShape] = collectAliases(src)
      got: string = fixAnswersInText(src, A).text
    check "Got" in A
    check "Got* = Answer[string]" in got
    check "result = answer[string](\"a\")" in got

  # {.testKind: tkEdgeCase, covers: "shapeOf".}
  test "two values, the (ok, err) pair and iterators are left alone":
    var
      src: string = """
proc two(): tuple[ok: bool, a: int, b: int, err: string] = discard
proc pair(): tuple[ok: bool, err: string] = discard
iterator it(): tuple[ok: bool, a: int, err: string] = discard
"""
      f: AnswerFileFix = fixAnswersInText(src, initTable[string, AnswerShape]())
    check f.text == src
    check f.skips.len == 2

  # {.testKind: tkEdgeCase, covers: "maskCode".}
  test "strings and comments are never read as code":
    var
      src: string = "var s = \"tuple[ok: bool, a: int, err: string]\" # (ok: true)\n"
    check fixed(src) == src
    check maskCode(src).len == src.len

suite "answer_fix: readers and compiler answers":
  # {.testKind: tkUnit, covers: "callerEdits".}
  test "a reader in another file is found by the routine's name":
    var
      R: Table[string, AnswerShape] = {"load": AnswerShape(field: "rows",
        valueType: "seq[int]", order: @["ok", "rows", "err"])}.toTable
      src: string = """
proc main() =
  var
    r = load("a")
  echo r.rows.len, load("b").rows
"""
      got: string = applyEdits(src, callerEdits(src, R)).text
    check "echo r.value.len, load(\"b\").value" in got

  # {.testKind: tkUnit, covers: "holderAt".}
  test "a holder declared above the line the compiler named":
    var
      src: string = """
proc t() =
  var
    h: tuple[ok: bool, state: int, err: string] = (false, 0, "")
  h = make()
  echo h.state
"""
      got: tuple[text: string, ok: bool] = holderAt(src, 4)
    check got.ok
    check "h: Answer[int]" in got.text
    check "echo h.value" in got.text

  # {.testKind: tkUnit, covers: "wrapCallAt".}
  test "a foreign tuple handed where an Answer is wanted: fromTuple":
    var
      got: tuple[text: string, ok: bool] = wrapCallAt(
        "  result = tyr.parseKey(A, 2)\n", 1, "parseKey")
    check got.ok
    check got.text == "  result = fromTuple(tyr.parseKey(A, 2))\n"

  # {.testKind: tkUnit, covers: "constructorAt".}
  test "a constructor the compiler named, with the type it wanted":
    var
      got: tuple[text: string, ok: bool] = constructorAt(
        "  C = (false, @[], \"bad\")\n", 1, 7, "seq[Der]", "")
    check got.ok
    check got.text == "  C = refuse[seq[Der]](\"bad\")\n"

  # {.testKind: tkUnit, covers: "retypeAt".}
  test "an answer of the wrong type gets the wanted one":
    check retypeAt("  result = answer(x)\n", 1, "Cfg").text ==
      "  result = answer[Cfg](x)\n"
    check retypeAt("  r = refuse[string](\"no\")\n", 1, "Cfg").text ==
      "  r = refuse[Cfg](\"no\")\n"

suite "answer_fix: more compiler answers":
  # {.testKind: tkUnit, covers: "constructorsOn".}
  test "both constructors of an if-expression":
    var
      got: tuple[text: string, ok: bool] = constructorsOn(
        "  result = if a: (true, s, \"\") else: (false, \"\", \"no\")\n", 1, 12,
        "string", "")
    check got.ok
    check got.text == "  result = if a: answer(s) else: refuse[string](\"no\")\n"

  # {.testKind: tkUnit, covers: "constructorsOn".}
  test "a positional constructor the compiler named, ok not a literal":
    check constructorsOn("  result = (r.ok, text(r.value), r.err)\n", 1, 12,
      "string", "").text ==
      "  result = Answer[string](ok: r.ok, value: text(r.value), err: r.err)\n"

  # {.testKind: tkUnit, covers: "routineNamed".}
  test "a callback handed by name gets the Answer its proc type wants":
    var
      got: tuple[text: string, ok: bool] = routineNamed("""
proc fake(h: int): tuple[ok: bool, data: seq[byte], err: string] =
  result = (true, @[1'u8], "")
""", "fake")
    check got.ok
    check "proc fake(h: int): Answer[seq[byte]] =" in got.text
    check "result = answer[seq[byte]](@[1'u8])" in got.text

  # {.testKind: tkUnit, covers: "lambdaAt".}
  test "a proc written in place gets the Answer too":
    var
      got: tuple[text: string, ok: bool] = lambdaAt("""
proc provider(): Provider =
  result = proc (h: int): tuple[ok: bool, data: seq[byte], err: string] {.closure.} =
    result = (false, @[], "none")
""", 2)
    check got.ok
    check "Answer[seq[byte]] {.closure.}" in got.text
    check "result = refuse[seq[byte]](\"none\")" in got.text

suite "answer_fix: regressions":
  # {.testKind: tkRegression, covers: "regionEdits", pins: "a variable's region took the routine's positional return (Nebel attack_live_hop)".}
  test "a positional return belongs to the routine, not to a variable":
    var
      got: string = fixed("""
proc links(): Timed =
  var
    dir: tuple[ok: bool, entries: seq[int], err: string] = (false, @[], "")
  if bad:
    return (false, 5'i64, "x")
  dir = (true, @[1], "")
  result = (dir.ok, 7'i64, dir.err)
""")
    check "return (false, 5'i64, \"x\")" in got
    check "dir = answer[seq[int]](@[1])" in got
    check "dir: Answer[seq[int]] = default(Answer[seq[int]])" in got

  # {.testKind: tkRegression, covers: "constructorStart", pins: "a second pass wrote Answer[T]Answer[T](..)".}
  test "an Answer form that stands already is replaced, not written twice":
    check constructorsOn("  result = Answer[seq[byte]](ok: a.ok, value: x(b), err: a.err)\n",
      1, 12, "seq[uint8]", "").text ==
      "  result = Answer[seq[uint8]](ok: a.ok, value: x(b), err: a.err)\n"

  # {.testKind: tkEdgeCase, covers: "constructorStart".}
  test "a call with three values is no constructor":
    check not constructorsOn("  result = pick(true, x, \"\")\n", 1, 12,
      "string", "").ok
    check not constructorsOn("  result = Row[int](ok: true, value: x, err: \"\")\n",
      1, 12, "string", "").ok

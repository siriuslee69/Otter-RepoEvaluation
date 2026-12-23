## ------------------------------------------------------------------
## Exit fix tests <- a hand-made exit becomes orReturn / orRaise / failed,
##                   and one that would change its meaning is left alone
## ------------------------------------------------------------------

import std/[sets, strutils, unittest]

import ../../src/protocols/code_stats/exit_fix
import runePragmas

proc fixed(s: string): string {.role: helper.} =
  ## s: a small file. The same after the fix.
  result = fixExits(s.strip() & "\n", toHashSet(["Reply"])).text.strip()

proc untouched(s: string): bool {.role: helper.} =
  ## s: a small file. True when the fix changes nothing.
  result = fixed(s) == s.strip()

suite "a check becomes orReturn":
  # {.testKind: tkUnit, covers: "fixExits".}
  test "an Answer read once into another name: the helper variable goes":
    check fixed("""
proc load(A: string): Answer[Doc] =
  ## A: bytes.
  var
    got: Answer[Row] = refuse[Row]("")
    row: Row = Row()
  got = readRow(A)
  if not got.ok:
    return refuse[Doc](got.err)
  row = got.value
  result = answer(toDoc(row))
""") == """
proc load(A: string): Answer[Doc] =
  ## A: bytes.
  var
    row: Row = Row()
  row = readRow(A).orReturn
  result = answer(toDoc(row))
""".strip()

  # {.testKind: tkUnit, covers: "fixExits".}
  test "an Answer read in several places: the variable becomes the value":
    check fixed("""
proc load(A: string): Answer[Doc] =
  var
    got: Answer[seq[int]] = refuse[seq[int]]("")
  got = readRow(A)
  if not got.ok:
    return refuse[Doc]("row: " & got.err)
  echo got.value.len
  result = answer(toDoc(got.value))
""") == """
proc load(A: string): Answer[Doc] =
  var
    got: seq[int] = @[]
  got = readRow(A).orReturn("row: ")
  echo got.len
  result = answer(toDoc(got))
""".strip()

  # {.testKind: tkUnit, covers: "fixExits".}
  test "an Answer asked for in the var block, checked right after it":
    check fixed("""
proc load(A: string): Answer[Doc] =
  var
    got: Answer[Row] = readRow(A)
    n: int = 0
  if not got.ok:
    return refuse[Doc](got.err)
  n = got.value.n
  result = answer(toDoc(got.value, n))
""") == """
proc load(A: string): Answer[Doc] =
  var
    got: Row = readRow(A).orReturn
    n: int = 0
  n = got.n
  result = answer(toDoc(got, n))
""".strip()

  # {.testKind: tkUnit, covers: "fixExits".}
  test "a pair without a value, used twice: no variable is left":
    check fixed("""
proc save(A: string): tuple[ok: bool, err: string] =
  var
    r: tuple[ok: bool, err: string] = (false, "")
  r = first(A)
  if not r.ok:
    return r
  r = second(A, 5)
  if not r.ok:
    return (false, "second: " & r.err)
  result = (true, "")
""") == """
proc save(A: string): Outcome =
  first(A).orReturn
  second(A, 5).orReturn("second: ")
  result = succeeded()
""".strip()

  # {.testKind: tkUnit, covers: "fixExits".}
  test "an Answer nobody reads is discarded":
    check "  discard readRow(A).orReturn" in fixed("""
proc probe(A: string): Outcome =
  var
    got: Answer[Row] = readRow(A)
  if not got.ok:
    return failed(got.err)
  result = succeeded()
""")

  # {.testKind: tkUnit, covers: "fixExits".}
  test "raise newException becomes orRaise":
    check fixed("""
proc must(A: string): Row =
  var
    got: Answer[Row] = readRow(A)
  if not got.ok:
    raise newException(IOError, "row: " & got.err)
  result = got.value
""") == """
proc must(A: string): Row =
  result = readRow(A).orRaise(IOError, "row: ")
""".strip()

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "a call over two lines, and an expression that needs brackets":
    check fixed("""
proc load(A: string): Reply =
  var
    got: Answer[Row] = refuse[Row]("")
  got = readRow(A,
    7)
  if not got.ok:
    return Reply(ok: false, err: got.err)
  result.row = got.value
  got = A or7 5
  if not got.ok:
    return Reply(ok: false, err: got.err)
  result.row = got.value
""") == """
proc load(A: string): Reply =
  var
    got: Row = default(Row)
  got = readRow(A,
    7).orReturn
  result.row = got
  got = (A or7 5).orReturn
  result.row = got
""".strip()

suite "a longer way to say failed":
  # {.testKind: tkUnit, covers: "fixExits".}
  test "refuse with a type, result.err and return":
    check fixed("""
proc load(A: string): Answer[seq[Row]] =
  if A.len == 0:
    return refuse[seq[Row]]("empty")
  if A.len > 9:
    result.err = "too long: " &
      $A.len
    return
  result = answer(rows(A))
""") == """
proc load(A: string): Answer[seq[Row]] =
  if A.len == 0:
    return failed("empty")
  if A.len > 9:
    return failed("too long: " &
      $A.len)
  result = answer(rows(A))
""".strip()

suite "what is left alone":
  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "result already holds something":
    check untouched("""
proc load(A: string): Reply =
  result.n = 5
  if A.len == 0:
    result.err = "empty"
    return
""")

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "result may hold something from an earlier turn of the loop":
    check untouched("""
proc load(A: string): Answer[seq[int]] =
  for c in A:
    if c == 'x':
      result.err = "x"
      return
    result.value.add(1)
""")
    check fixExits("""
proc load(A: string): Answer[seq[int]] =
  for c in A:
    if c == 'x':
      result.err = "x"
      return
    result.value.add(1)
""", initHashSet[string]()).kept == @[4]

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "a comment inside the exit":
    check untouched("""
proc load(A: string): Outcome =
  var
    r: Outcome = first(A)
  if not r.ok:
    # the peer sees this text
    return failed(r.err)
  result = succeeded()
""")

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "the variable is asked again later, or the exit does more":
    check untouched("""
proc load(A: string): Outcome =
  var
    r: Outcome = first(A)
  if not r.ok:
    return failed(r.err)
  note(r)
  result = succeeded()
""")
    check untouched("""
proc load(A: string): Outcome =
  var
    r: Outcome = first(A)
  if not r.ok:
    close(A)
    return failed(r.err)
  result = succeeded()
""")
    check untouched("""
proc load(A: string): Outcome =
  var
    r: Outcome = first(A)
  if not r.ok:
    return failed(r.err)
  else:
    note(A)
  result = succeeded()
""")

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "something happens between the call and the check":
    check untouched("""
proc load(A: string): Outcome =
  var
    r: Outcome = first(A)
    n: int = count(A)
  if not r.ok:
    return failed(r.err)
  result = second(n)
""")

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "a type whose fields are not known, and a routine that gives a bool":
    check untouched("""
proc load(A: string): Stranger =
  if A.len == 0:
    result.err = "empty"
    return
""")
    check untouched("""
proc load(A: string): bool =
  var
    r: Outcome = first(A)
  if not r.ok:
    return false
  result = true
""")

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "words in strings and comments are not code":
    check untouched("""
proc load(A: string): Outcome =
  ## return refuse[int]("x")
  echo "if not r.ok: tuple[ok: bool, err: string]"
  result = succeeded()
""")

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "a result that was only set to its start value holds nothing":
    check fixed("""
proc load(A: string): Answer[Doc] =
  result = default(Answer[Doc])
  result.ok = false
  if A.len == 0:
    result.err = "empty"
    return
  result = answer(toDoc(A))
""") == """
proc load(A: string): Answer[Doc] =
  result = default(Answer[Doc])
  result.ok = false
  if A.len == 0:
    return failed("empty")
  result = answer(toDoc(A))
""".strip()

  # {.testKind: tkEdgeCase, covers: "fixExits".}
  test "a first line that became too wide is broken behind {.":
    check fixed("""
proc appendRecords(S: BoxShelf, B: BoxFile, C: BoxCopyChunk): tuple[ok: bool,
    err: string] {.role: dataWriter, tag: "boxes|storageIo|write".} =
  result = B.write(C)
""") == """
proc appendRecords(S: BoxShelf, B: BoxFile, C: BoxCopyChunk): Outcome {.
    role: dataWriter, tag: "boxes|storageIo|write".} =
  result = B.write(C)
""".strip()

suite "types that can fail":
  # {.testKind: tkUnit, covers: "failableTypes".}
  test "an object with ok and err, not one with only one of them":
    check failableTypes("""
type
  Reply* {.role: preparedData.} = object
    ok*: bool
    err*: string
  Half = object
    ok: bool
  Both = object
    done, ok: bool
    why, err: string
  Far = ref object
    ok: bool
    err: string
""") == toHashSet(["Reply", "Both"])

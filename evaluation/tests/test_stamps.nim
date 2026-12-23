## ------------------------------------------------------------------
## Stamp tests <- routines that differ in a few words are found, named
##                rightly, and written by one template; routines whose
##                empty text means success are found, pure checks are not
## ------------------------------------------------------------------

import std/[strutils, unittest]

import ../../src/protocols/code_stats/empty_ok
import ../../src/protocols/code_stats/stamp_fix
import ../../src/protocols/code_stats/stamps
import runePragmas

const
  folders: string = """
const
  peersDirName: string = "peers"
  spoolDirName: string = "spool"
  logDirName: string = "log"

proc peersDir*(base: string, deep: bool): string {.role: helper.} =
  ## base: where the peers are.
  result = base & "/" & peersDirName
  if deep:
    result.add("/deep")
  if base.len == 0:
    result = "."

proc spoolDir*(base: string, deep: bool): string {.role: helper.} =
  ## base: where mail waits.
  result = base & "/" & spoolDirName
  if deep:
    result.add("/deep")
  if base.len == 0:
    result = "."

proc logDir*(base: string, deep: bool): string {.role: helper.} =
  ## base: where the log is.
  result = base & "/" & logDirName
  if deep:
    result.add("/deep")
  if base.len == 0:
    result = "."

proc other(): int = 5
"""

proc threeOf(head, tail: string, A: array[3, string]): string {.role: helper.} =
  ## head/tail/A: a file with three routines, `$1` and `$2` filled from A
  ## ("name word").
  for a in A:
    result.add(head % a.split(' ') & "\n" & tail % a.split(' ') & "\n\n")

proc firstSays(text: string): string {.role: helper.} =
  ## text: a file. What its first stamp says; "" when there is none.
  var
    S: StampReport = stampsIn(routinesOf("a.nim", text))
  if S.total > 0:
    result = S.items[0].says

suite "stamps":
  # {.testKind: tkUnit, covers: "stampsIn".}
  test "routines that differ in names want a template":
    var
      S: StampReport = stampsIn(routinesOf("a.nim", folders))
    check S.total == 1
    check S.items[0].members.len == 3
    check S.items[0].says == "template"
    check S.items[0].holes == @[@["peersDir", "spoolDir", "logDir"],
      @["peersDirName", "spoolDirName", "logDirName"]]

  # {.testKind: tkUnit, covers: "saysOf".}
  test "only values differ: a parameter; only types: a generic; nothing: one routine":
    const
      body: string = "  var\n    n: int = 0\n  n = a + a\n  n = n * n\n  result = n + "
    check firstSays(threeOf("proc $1(a: int): int =", body & "$2",
      ["one 1", "two 2", "three 3"])) == "parameter"
    check firstSays(threeOf("proc $1(a: $2): int =", body & "1",
      ["one Cat", "two Dog", "three Cow"])) == "generic"
    check firstSays(threeOf("proc $1(a: var $2): int =", body & "1",
      ["one Cat", "two Dog", "three Cow"])) == "generic"
    check firstSays(threeOf("proc $1(a: int): int =", body & "7",
      ["one 1", "two 2", "three 3"])) == "same"

  # {.testKind: tkEdgeCase, covers: "stampsIn".}
  test "a sign that differs, or a text against a name, is no stamp":
    const
      body: string = "  var\n    n: int = 0\n  n = a + a\n  n = n * n\n  result = n "
    check firstSays(threeOf("proc $1(a: int): int =", body & "$2 1",
      ["one +", "two -", "three *"])) == ""
    check firstSays(threeOf("proc $1(a: int): int =", body & "+ $2",
      ["one 1", "two b", "three 3"])) == ""

  # {.testKind: tkEdgeCase, covers: "saysOf".}
  test "another name for a parameter or another tag does not make it a template":
    const
      body: string = "  var\n    n: int = 0\n  n = $2.size + $2.size\n  n = n * n\n  result = n + 1"
    check firstSays(threeOf("proc $1($2: Cat): int {.tag: \"$2\".} =", body,
      ["one cat", "two dog", "three cow"])) == "same"

  # {.testKind: tkEdgeCase, covers: "worthIt".}
  test "routines that only happen to be equally long are not a stamp":
    check firstSays("""
proc a1*(S: Link): Row {.role: helper, tag: "x|y".} =
  ## one
  ## two
  ## three
  result = copyRow(S.state.row)

proc b1*(S: Link): int {.role: parser, tag: "x".} =
  ## one
  ## two
  ## three
  result = countAll(S.table.seen)

proc c1*(S: Link): Bytes {.role: math, tag: "z".} =
  ## one
  ## two
  ## three
  result = keyFrom(S.keys.root)
""") == ""

  # {.testKind: tkUnit, covers: "fixStamps".}
  test "the template pastes the shared word into every name":
    var
      f: StampFix = fixStamps(folders)
    check f.groups == 1 and f.routines == 3
    check "template stampDir(word: untyped) {.role: helper.} =" in f.text
    check "  proc `word Dir`*(base: string, deep: bool): string" in f.text
    check "& `word DirName`" in f.text
    check "## base: where mail waits.\nstampDir(spool)\n" in f.text
    check "proc spoolDir" notin f.text
    check f.text.endsWith("proc other(): int = 5\n")
    # a second run finds nothing more
    check fixStamps(f.text).text == f.text

  # {.testKind: tkEdgeCase, covers: "fixStamps".}
  test "a hole that is not made of the name becomes a parameter":
    var
      f: StampFix = fixStamps(folders.replace("spoolDirName", "mailFolder"))
    check "(word, part1: untyped)" in f.text
    check "stampDir(spool, mailFolder)" in f.text

  # {.testKind: tkEdgeCase, covers: "fixStamps".}
  test "a plain comment that only one member has keeps the group as it is":
    var
      s: string = folders.replace("& spoolDirName", "& spoolDirName # not a queue")
    check fixStamps(s).text == s

  # {.testKind: tkUnit, covers: "stemsOf".}
  test "a stem starts and ends where a word of the name does":
    check stemsOf(@["nebelHashSlots", "nebelHostSlots"]) == @["Hash", "Host"]
    check stemsOf(@["readU32", "readU64"]) == @["U32", "U64"]
    check stemsOf(@["dir", "dirOf"]) == newSeq[string]()

suite "empty means ok":
  # {.testKind: tkUnit, covers: "emptyOkIn".}
  test "a routine that does something is found, a pure check is not":
    check emptyOkIn("a.nim", """
proc saveRow*(r: Row): string {.role: dataWriter.} =
  ## r: kept on the disk. "" or what is wrong.
  result = ""
""") == @["a.nim:1  saveRow"]
    check emptyOkIn("a.nim", """
proc fill(s: string, S: var Row): string {.role: parser.} =
  ## s/S: the row filled. Returns the complaint, empty when there is none.
  result = ""
""") == @["a.nim:1  fill"]
    check emptyOkIn("a.nim", """
proc labelProblem*(s: string): string {.role: sanitizer.} =
  ## s: "" when it is a label, else what is wrong.
  result = ""
""").len == 0
    check emptyOkIn("a.nim", """
proc follow*(S: var Slot): string {.role: orchestrator.} =
  ## S: read again. Returns a line worth showing ("" when nothing happened), or
  ## what is wrong.
  result = ""
""").len == 0

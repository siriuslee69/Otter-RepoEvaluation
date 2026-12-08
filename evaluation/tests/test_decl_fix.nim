## ------------------------------------------------------------------
## decl_fix tests <- the declaration findings of nim-check.sh, fixed
## ------------------------------------------------------------------

import std/[strutils, unittest]

import protocols/code_stats/decl_fix

suite "decl_fix":
  # {.testKind: tkUnit, covers: "startValue".}
  test "each kind of type gets its start value":
    check startValue("int") == "0"
    check startValue("float64") == "0.0"
    check startValue("seq[Frame]") == "@[]"
    check startValue("ref Node") == "nil"
    check startValue("Frame") == "default(Frame)"
    check startValue("Positive") == ""

  # {.testKind: tkUnit, covers: "fixDecls".}
  test "a var block, a single var and a let inside a routine":
    var
      got: DeclFix = fixDecls("""
proc f() =
  var
    a: int
    b: seq[int] = @[1]
    c: Frame
  var d: string
  let e = 5
""")
    check "    a: int = 0\n" in got.text
    check "    c: Frame = default(Frame)\n" in got.text
    check "    b: seq[int] = @[1]\n" in got.text
    check "  var\n    d: string = \"\"\n    e = 5\n" in got.text
    check got.values == 3
    check got.lets == 1
    check got.merged == 2

  # {.testKind: tkEdgeCase, covers: "fixDecls".}
  test "a module-level let, a field and a string stay as they are":
    var
      src: string = "let g = 1\ntype\n  O = object\n    a: int\nvar s = \"var x: int\"\n"
    check fixDecls(src).text == src

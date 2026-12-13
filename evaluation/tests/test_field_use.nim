## Field use <- is a setting really dead, or only read where a simple look misses it?

import std/[os, sets, unittest]

import ../../src/protocols/code_stats/field_use
import runePragmas

proc useOf(text: string): FieldUse =
  ## text: one file's source.
  var
    path: string = getTempDir() / "otter_field_use_sample.nim"
  writeFile(path, text)
  result = fieldUseOf(@[path])
  removeFile(path)

suite "field use":
  # {.testKind: tkRegression, covers: "fieldUseOf|noteDotted|isWrite", pins: "250 settings called dead that were read behind an index".}
  test "a field is read whatever stands in front of the dot":
    var
      U: FieldUse = useOf("if S.peers[i].rights == {}:\n  echo loaded.value.listen\n")
    check "rights" in U.read and "listen" in U.read
    check "rights" notin U.set

  # {.testKind: tkUnit, covers: "isWrite|indexEnd".}
  test "assigning, filling one place and adding are writes":
    var
      U: FieldUse = useOf("a.x = 1\nm.n.o = 2\nb.y[i + t[0]] = 2\nc.z.add(3)\n")
    check "x" in U.set and "y" in U.set and "z" in U.set
    check "n" in U.set and "o" in U.set
    check "x" notin U.read and "y" notin U.read

  # {.testKind: tkUnit, covers: "noteBuilt".}
  test "an object built in one go sets its fields, over several lines too":
    var
      U: FieldUse = useOf("const d = Limits(a: 1, b: 2)\nvar e = Limits(\n  c: 3,\n  d: 4)\n")
    check "a" in U.set and "b" in U.set and "c" in U.set and "d" in U.set

  # {.testKind: tkEdgeCase, covers: "noteBuilt|noteKept".}
  test "declaring a field sets nothing, unless its line says who uses it":
    var
      U: FieldUse = useOf("type T = object\n  dead*: int\n" &
        "  blind*: bool  # otter: field keep Nebel seals by it\n# x.comment\n")
    check "dead" notin U.set and "dead" notin U.read
    check "blind" in U.set and "blind" in U.read
    check "comment" notin U.read

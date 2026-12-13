## ============================================================
## | Otter MIRRORS, ANSWER SHAPES, KINDS across, WORDS tests  |
## ============================================================
##
## `examples/mirrors/carrier_shape`: two carriers walking the same steps.
## `examples/across/{lower,upper}_repo`: a type and a routine written in
## both. The answer shapes are written into a temporary folder.

import std/[os, strutils, unittest]

import ../../src/protocols/repo_graph
import ../../src/protocols/code_stats/shape
import ../../src/protocols/code_stats/kinds
import ../../src/protocols/code_stats/mirrors
import ../../src/protocols/code_stats/answer_shapes
import ../../src/protocols/code_stats/kinds_across
import ../../src/protocols/code_stats/name_words
import ../../src/protocols/code_stats/type_decls
import runePragmas

proc examples(): string {.testKind: tkUnit, covers: "mirrorsOf".} =
  ## The examples folder, found from this file.
  result = parentDir(parentDir(parentDir(currentSourcePath()))) / "examples"

suite "mirrors":
  # {.testKind: tkIntegration, covers: "mirrorsOf".}
  test "two carriers walking the same steps are one walk over a link":
    var
      root: string = examples() / "mirrors" / "carrier_shape"
      g: RepoGraph = analyzeRepo(root)
      r: MirrorReport = mirrorsOf(sourceShapes(root,
        shapeReport(g.functions, root).shapes))
    check r.total == 1
    check r.mirrors[0].swap == "dac|tcp"
    check r.mirrors[0].paired.len == 4
    check "one walk over a link" in r.mirrors[0].remedy

suite "answer shapes":
  # {.testKind: tkUnit, covers: "answerShapesOf".}
  test "inline (ok, X, err) and declared ones are found, the pair is not":
    var
      dir: string = getTempDir() / "otter_answer_shapes"
      p: string = dir / "a.nim"
      r: AnswerReport = AnswerReport()
    createDir(dir)
    writeFile(p, "type\n  R* = object\n    ok*: bool\n    err*: string\n" &
      "proc a(): tuple[ok: bool, link: int, err: string] = discard\n" &
      "proc b(): tuple[ok: bool, err: string] = discard\n" &
      "# proc c(): tuple[ok: bool, x: int, err: string]\n" &
      "proc d(): tuple[\n    ok: bool,\n    a, b: seq[(int, int)],\n    err: string] = discard\n" &
      "proc e(): tuple[ok: bool, a, b: seq[(int, int)], err: string] = discard\n" &
      "proc f(): tuple[ok: bool, only: int, once: int, err: string] = discard\n" &
      "type\n  S* = object\n    ok*: bool\n    hello*: int\n    rest*: int\n    err*: string\n")
    r = answerShapesOf(dir, @[p], scanTypeDecls(dir, @[p]))
    check r.inline == 3
    check r.declared == 1
    check r.sites[0].remedy == "Answer[int]"
    check r.sites[0].line == 5
    check "one name for it" in r.sites[1].remedy
    check r.sites[1].values.len == 2
    check "(ok, err) pair" in r.sites[3].remedy
    removeDir(dir)

suite "kinds across repositories":
  # {.testKind: tkIntegration, covers: "kindsAcross".}
  test "a type and a routine written in two repositories are found":
    var
      r: AcrossReport = kindsAcross(@[examples() / "across" / "lower_repo"],
        @[examples() / "across" / "upper_repo"])
      hit: bool = false
    check r.repos == @["lower_repo", "upper_repo"]
    check r.sides == @[0, 1]
    for g in r.kinds.groups:
      hit = hit or ("PeerAddress" in g.members and "PeerAddr" in g.members)
    check hit
    check r.twins.len == 1
    check r.twins[0].nameA == "readU32LE"
    check r.twins[0].nameB == "takeU32LE"

  # {.testKind: tkEdgeCase, covers: "kindsAcross".}
  test "pairs inside one side are not compared":
    var
      r: AcrossReport = kindsAcross(@[examples() / "across" / "lower_repo",
        examples() / "across" / "upper_repo"], @[examples() / "kinds" /
        "ame_dac_shape"])
    for t in r.twins:
      check not (t.nameA == "readU32LE" and t.nameB == "takeU32LE")

suite "words":
  # {.testKind: tkUnit, covers: "wordCounts".}
  test "name words are counted and given their kin group":
    var
      W: seq[WordCount] = wordCounts(@[examples() / "kinds" / "ame_dac_shape"])
      chunk: int = 0
      payload: string = ""
    for w in W:
      if w.word == "chunk":
        chunk = w.uses
      if w.word == "payload":
        payload = w.group
    check chunk >= 4
    check payload == "data"

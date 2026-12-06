## ============================================================
## | Otter KINDS Tests                                        |
## | -> Types that are one type with a kind                   |
## ============================================================
##
## `examples/kinds/ame_dac_shape` holds one block per finding, shaped after
## AME and DAC. This file keeps Otter able to see each of them, and keeps
## it quiet about the two hellos (wire records) and the two kept types.

import std/[os, sets, strutils, tables, unittest]

import ../../src/protocols/repo_graph
import ../../src/protocols/code_stats/shape
import ../../src/protocols/code_stats/type_decls
import ../../src/protocols/code_stats/kinds
import runePragmas

proc sampleRoot(): string {.testKind: tkUnit, covers: "kindsForRepo".} =
  ## Where the shaped repository lives, found from this file.
  result = parentDir(parentDir(parentDir(currentSourcePath()))) /
    "examples" / "kinds" / "ame_dac_shape"

proc sampleReport(withLayout: bool = false): KindReport {.testKind: tkUnit,
    covers: "kindsForRepo".} =
  ## withLayout: also list same-width types. The KINDS report of the
  ## shaped repository.
  var
    root: string = sampleRoot()
    g: RepoGraph = analyzeRepo(root)
    files: seq[string] = @[]
  for f in walkDirRec(root):
    files.add(f)
  result = kindsForRepo(root, files, shapeReport(g.functions, root).shapes,
    withLayout)

proc groupWith(r: KindReport, name: string): KindGroup {.testKind: tkUnit,
    covers: "kindsOf".} =
  ## r: a report. name: a type. The group it is in; empty when none.
  result = KindGroup()
  for g in r.groups:
    if name in g.members:
      return g

suite "type_decls":
  # {.testKind: tkUnit, covers: "scanTypeDecls".}
  test "fields, pragmas over two lines, multi-line tuples, aliases, enums":
    var
      dir: string = getTempDir() / "otter_kinds_decls"
      p: string = dir / "a.nim"
      s: TypeScan = TypeScan()
    createDir(dir)
    writeFile(p, "type\n  Bytes* = seq[uint8]\n  K* = enum\n    kA = 1,\n" &
      "    kB = 2\n  F* {.role: preparedData,\n    expectedCount: 1.} = object\n" &
      "    a, b*: int = 3  ## two\n    case kind*: K\n    of kA: x*: Bytes\n" &
      "    else: discard\n  T* = tuple[\n    ok: bool,\n    err: string\n  ]\n")
    s = scanTypeDecls(dir, @[p])
    check s.decls.len == 2
    check s.decls[0].name == "F"
    check s.decls[0].role == "preparedData"
    check s.decls[0].fields.len == 3
    check s.decls[0].fields[2].name == "kind"
    check s.decls[1].fields.len == 2
    check s.aliases["Bytes"] == "seq[uint8]"
    check "K" in s.enums
    check "kA" notin s.aliases

suite "kinds":
  var
    r: KindReport = sampleReport()

  # {.testKind: tkUnit, covers: "kindsOf".}
  test "the chunks are one type with a kind":
    check groupWith(r, "DacPackageChunk").shape == "kind"
    check "DacRepairChunk" in groupWith(r, "DacPackageChunk").members

  # {.testKind: tkUnit, covers: "genericGroups".}
  test "{ok, X, err} is one generic, and so are the algorithm lists":
    check groupWith(r, "AmeOpenResult").shape == "generic"
    check groupWith(r, "DacFrameResult").members.len == 3
    check groupWith(r, "AmeKemAlgorithms").shape == "generic"
    check groupWith(r, "AmeKemAlgorithms").members.len == 3

  # {.testKind: tkUnit, covers: "arrayGroups".}
  test "masks named after the kinds of a group want array[Enum, T]":
    check groupWith(r, "AmeTierMasks").shape == "array"

  # {.testKind: tkUnit, covers: "viewGroups".}
  test "a type minus its secrets is a view of the other":
    check groupWith(r, "AmePinnedPeer").shape == "view"
    check "AmeIdentityKey" in groupWith(r, "AmePinnedPeer").members

  # {.testKind: tkRegression, covers: "kindsOf", pins: "wire records reported as one type"}
  test "two hellos with their own fields are not a group":
    check groupWith(r, "AmeClientHello").members.len == 0
    check groupWith(r, "AmeServerHello").members.len == 0

  # {.testKind: tkUnit, covers: "addLinks".}
  test "two types one routine takes side by side are two roles, not one type":
    check "AmeAuthorityKey" notin groupWith(r, "AmeIdentityKey").members

  # {.testKind: tkEdgeCase, covers: "kindsOf".}
  test "a kept type is counted and never reported":
    check r.kept == 2
    check groupWith(r, "RouteAsk").members.len == 0

  # {.testKind: tkUnit, covers: "normType".}
  test "field types are read the same way however they are written":
    var
      s: TypeScan = TypeScan(enums: toHashSet(["Mode"]),
        aliases: {"ByteSeq": "seq[uint8]", "TcpAddress": "Address"}.toTable)
    check normType("ByteSeq", s) == "bytes"
    check normType("seq[ byte ]", s) == "bytes"
    check normType("dac_types.TcpAddress", s) == "Address"
    check normType("Mode", s) == "enum"
    check camelWords("DacParityShard") == @["Dac", "Parity", "Shard"]

suite "kinds: word kin and byte widths":
  var
    r: KindReport = sampleReport()

  # {.testKind: tkRegression, covers: "pairScore", pins: "Tls13ClientHello/Tls13ServerHello grouped (Bifrost, 2026-12-06)"}
  test "two wire records with alike decoders but other fields stay apart":
    check groupWith(r, "TlsClientHello").members.len == 0

  # {.testKind: tkUnit, covers: "fieldShare".}
  test "kin field names are one name: addr is address":
    check groupWith(r, "PeerNote").shape == "same"
    check "PeerLetter" in groupWith(r, "PeerNote").members

  # {.testKind: tkUnit, covers: "joinedGroups".}
  test "6 x int8 and 6 x uint8 with the same names are one generic":
    check groupWith(r, "PixelSteps").shape == "retyped"
    check "PixelOffsets" in groupWith(r, "PixelSteps").members
    check "dx: int8/uint8" in groupWith(r, "PixelSteps").varying or
      "dx: uint8/int8" in groupWith(r, "PixelSteps").varying

  # {.testKind: tkUnit, covers: "layoutGroups".}
  test "same widths with unrelated names are listed only on request":
    var
      L: KindReport = sampleReport(true)
      hit: bool = false
    check groupWith(r, "DiskCounters").members.len == 0
    check r.layouts.len == 0
    for g in L.layouts:
      hit = hit or ("DiskCounters" in g.members and "WindowBox" in g.members)
    check hit

  # {.testKind: tkUnit, covers: "remedyOf".}
  test "an {ok, X, err} group is told to use Answer[T]":
    check "Answer[T]" in groupWith(r, "AmeOpenResult").remedy

  # {.testKind: tkUnit, covers: "nearLines".}
  test "the closest type to a chunk is the other chunk":
    var
      root: string = sampleRoot()
      g: RepoGraph = analyzeRepo(root)
      files: seq[string] = @[]
      L: seq[string] = @[]
    for f in walkDirRec(root):
      files.add(f)
    L = nearLines(viewsOfRepo(sourceTypes(root, files),
      shapeReport(g.functions, root).shapes).V, "DacPackageChunk")
    check L.len >= 2
    check "DacRepairChunk" in L[1]

## ==============================================================
## | kinds_across.nim  <-  KINDS and MIRRORS over several repos   |
## |------------------------------------------------------------|
## | One repository at a time cannot see that Nebel wrote a type |
## | Bifrost already has, or that two daemons carry the same     |
## | walk. This file reads several, each on its own thread, and  |
## | compares only what crosses a border:                        |
## |                                                             |
## |   kinds A B C              every pair from two repositories |
## |   kinds A B --against C D  only pairs with one side in A, B |
## |                              and the other in C, D          |
## |                                                             |
## |   reading     A   B   C   D      one thread each (Fylgia's   |
## |                \  |   |  /        parallelMap)              |
## |   comparing    types   -> KINDS (crossing pairs only)       |
## |                files   -> MIRRORS (one walk, two repos)     |
## |                routines-> TWINS ACROSS (one body, two repos) |
## ==============================================================

import std/[os, strutils]

import ./shape
import ./type_decls
import ./inventory
import ./kinds
import ./mirrors
import ./answer_shapes
import ../repo_graph
import ../fylgia_threads
import runePragmas

type
  RepoRead* {.role: preparedData, tag: "stats".} = object
    ## One repository, read. name: its folder name, put before each path.
    ## types/shapes: its source types and routines. answers: its
    ## hand-made (ok, X, err) shapes.
    name*: string
    root*: string
    types*: TypeScan
    shapes*: seq[FunctionShape]
    answers*: AnswerReport
    error*: string

  AcrossReport* {.role: truthState, tag: "stats".} = object
    ## repos: the folder names, in the order given. sides: each one's side
    ## (0, or 1 for the `--against` ones; all 0 without it).
    repos*: seq[string]
    sides*: seq[int]
    kinds*: KindReport
    mirrors*: MirrorReport
    twins*: seq[RoutineTwin]
    answers*: seq[(string, int)]
    routinesSeen*: int
    error*: string

proc readRepo*(root: string): RepoRead {.role: dataFetcher, tag: "stats".} =
  ## root: a repository folder. Its source types and routines, with every
  ## path starting with the folder's name ("Nebel-DecentralizedDB/src/...").
  var
    files: seq[string] = @[]
    g: RepoGraph = RepoGraph()
    name: string = lastPathPart(root.strip(chars = {'/'}, leading = false))
  result = RepoRead(name: name, root: root, shapes: @[], error: "")
  try:
    files = listAllSourceFiles(root)
    g = analyzeRepo(root)
    result.types = sourceTypes(root, files)
    result.shapes = sourceShapes(root, shapeReport(g.functions, root).shapes)
    result.answers = answerShapesOf(root, sourceOnly(root, files),
      result.types)
  except CatchableError as e:
    result.error = name & ": " & e.msg
  for s in result.shapes.mitems:
    s.path = name & "/" & s.path

proc kindsAcross*(roots: seq[string], against: seq[string] = @[],
    withLayout: bool = false): AcrossReport {.role: metaOrchestrator,
    tag: "stats".} =
  ## roots: the repositories on side 0. against: those on side 1; when
  ## empty every pair of repositories is compared. withLayout: also list
  ## same-width types. KINDS, MIRRORS and TWINS ACROSS, crossing pairs only.
  var
    all: seq[string] = roots & against
    R: seq[RepoRead] = parallelMap(all, readRepo)
    V: seq[TypeView] = @[]
    shapes: seq[FunctionShape] = @[]
    repoOf: seq[int] = @[]
    kept: int = 0
    seen: int = 0
    got: tuple[V: seq[TypeView], kept: int] = (V: @[], kept: 0)
    G: tuple[groups, layouts: seq[KindGroup]] = (groups: @[], layouts: @[])
    ks: KindScope = KindScope(crossOnly: true, sides: @[],
      withLayout: withLayout)
    i: int = 0
  result = AcrossReport(repos: @[], sides: @[], twins: @[], answers: @[])
  while i < R.len:
    result.repos.add(R[i].name)
    result.sides.add(if i < roots.len: 0 else: 1)
    if R[i].error.len > 0:
      result.error.add(R[i].error & "; ")
    got = viewsOfRepo(R[i].types, R[i].shapes, i, R[i].name & "/")
    V.add(got.V)
    kept = kept + got.kept
    seen = seen + R[i].types.decls.len
    for s in R[i].shapes:
      shapes.add(s)
      repoOf.add(i)
    result.answers.add((R[i].name, R[i].answers.total))
    i = i + 1
  if against.len > 0:
    ks.sides = result.sides
  G = groupsOf(V, ks)
  result.kinds = KindReport(groups: G.groups, total: G.groups.len,
    typesSeen: seen, kept: kept, error: "", layouts: G.layouts)
  result.mirrors = mirrorsOf(shapes, MirrorScope(repos: repoOf,
    crossOnly: true, sides: ks.sides))
  result.twins = twinsAcross(shapes, MirrorScope(repos: repoOf,
    crossOnly: true, sides: ks.sides))
  result.routinesSeen = shapes.len

proc acrossLines*(r: AcrossReport): seq[string] {.role: helper,
    tag: "stats".} =
  ## r: the findings. KINDS, MIRRORS, TWINS ACROSS and the answer counts.
  var
    names: seq[string] = @[]
    i: int = 0
  while i < r.repos.len:
    names.add(r.repos[i] & (if r.sides[i] == 1: " (against)" else: ""))
    i = i + 1
  result = @["ACROSS - " & $r.repos.len & " repositories: " &
    names.join(", ") & "; " & $r.kinds.typesSeen & " types, " &
    $r.routinesSeen & " routines; only pairs that cross are compared"]
  if r.error.len > 0:
    result.add("  could not read: " & r.error)
  result.add(kindsLines(r.kinds))
  result.add(mirrorLines(r.mirrors))
  result.add(twinLines(r.twins))
  result.add("ANSWER SHAPES per repository (hand-made (ok, X, err)):")
  for (n, c) in r.answers:
    result.add("  " & align($c, 5) & "  " & n)

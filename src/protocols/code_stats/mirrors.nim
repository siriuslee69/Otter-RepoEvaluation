## ==============================================================
## | mirrors.nim  <-  two files that are one walk written twice   |
## |------------------------------------------------------------|
## | Bifrost had two handshake files, one per carrier:           |
## |                                                             |
## |   handshake_tcp.nim            handshake_dac.nim            |
## |     sendTcpRecord        <->     sendDacRecord              |
## |     awaitTcpStep         <->     awaitDacStep               |
## |     tcpClientHandshake   <->     dacClientHandshake         |
## |     ...                          ...                        |
## |                                                             |
## | Same steps, same order, one word swapped (Tcp / Dac). The    |
## | fix was ONE walk that takes a "link" (two routines: send one |
## | record, wait for one record); each carrier kept only its     |
## | link. FAMILIES cannot see this: it looks inside one module.  |
## ==============================================================
##
## How a mirror is found:
##
##   1. Every routine name is split into words. Two routines in two
##      files are PAIRED when their names are equal, or equal but for
##      one word (sendTcpRecord / sendDacRecord: tcp|dac).
##   2. Per pair of files, the most common swapped word pair is THE
##      swap; pairs with another swap are dropped (one word, one axis).
##   3. A pair counts when its bodies agree (skeletonAgreement,
##      families.nim) at `minPairAgreement` or more.
##   4. Two files are a mirror when `minPairs` pairs count and they
##      cover `minCoverage` of the lines of both files.
##
##   score = coverage x mean agreement, 0..100
##
## What it says:
##
##   swapped word   fix
##   -------------  ------------------------------------------------------
##   yes            one walk over a link: the shared steps become one
##                  generic routine; each side keeps what differs
##   no             one module both import: the same routines twice

import std/[algorithm, os, sets, strutils, tables]

import ./shape
import ./families
import ./word_kin
import runePragmas

type
  MirrorPair* {.role: preparedData, tag: "stats".} = object
    ## Two files that mirror each other.
    ## swap: the word pair that tells them apart ("tcp|dac"), "" for none.
    ## paired: "nameA ~ nameB (agreement %)" for every pair that counted.
    ## unpairedA/B: routines of each file left without a twin.
    pathA*: string
    pathB*: string
    swap*: string
    paired*: seq[string]
    unpairedA*: int
    unpairedB*: int
    coverage*: int
    agreement*: int
    score*: int
    remedy*: string

  MirrorReport* {.role: truthState, tag: "stats".} = object
    mirrors*: seq[MirrorPair]
    total*: int
    error*: string

  MirrorScope* {.role: configurator, tag: "stats".} = object
    ## repos: per routine, the number of its repository (empty: one repo).
    ## crossOnly: only files from two different repositories.
    ## sides: per repository number, its side; when given, only files from
    ##   two different sides.
    repos*: seq[int]
    crossOnly*: bool
    sides*: seq[int]

  Candidate = tuple[x, y: int, swap: string]

const
  minPairs*: int = 3
    ## Fewer paired routines than this is a coincidence of names.
  minPairAgreement*: float = 0.6
    ## Bodies that agree less are two routines that share a name.
  minNamedAgreement*: float = 0.35
    ## The same, when the FILE names differ in one alternative word and the
    ## routines swap that same word (handshake_tcp / handshake_dac with
    ## ameTcpServerHandshake / ameDacServerHandshake). Two walks of one
    ## protocol written by hand agree less line by line (Bifrost's agreed
    ## 38 and 45 %: DAC had split its steps into helpers); the names are
    ## the author saying they are one thing.
  minCoverage*: float = 0.35
    ## The paired routines hold at least this share of both files' lines.
  minMirrorLines*: int = 3
    ## Routines shorter than this are left out: every one-liner is alike.
  maxBucket*: int = 40
    ## A name key shared by more routines than this (`close`, `init`) says
    ## nothing about two files; it is skipped.
  mirrorsShown*: int = 15

proc nameKeys(name: string): seq[string] {.role: parser, tag: "stats".} =
  ## name: a routine name. Its exact key, and one key per word with that
  ## word blanked: sendTcpRecord -> "=send tcp record", "~* tcp record#0",
  ## "~send * record#1", "~send tcp *#2".
  var
    W: seq[string] = nameWords(name)
    B: seq[string] = @[]
    i: int = 0
  result = @["=" & W.join(" ")]
  if W.len < 2:
    return
  while i < W.len:
    B = W
    B[i] = "*"
    result.add("~" & B.join(" ") & "#" & $i)
    i = i + 1

proc swapBetween(a, b: string): string {.role: parser, tag: "stats".} =
  ## a, b: two routine names equal but for at most one word. That word
  ## pair, "tcp|dac"; "" when the names are equal.
  var
    A: seq[string] = nameWords(a)
    B: seq[string] = nameWords(b)
    i: int = 0
  result = ""
  if A.len != B.len:
    return
  while i < A.len:
    if A[i] != B[i]:
      return A[i] & "|" & B[i]
    i = i + 1

proc filePairAllowed(sc: MirrorScope, x, y: int): bool {.role: parser,
    inline, tag: "stats".} =
  ## sc: the scope. x, y: two routine numbers. True when their files may
  ## be compared.
  var
    rx: int = (if sc.repos.len > 0: sc.repos[x] else: 0)
    ry: int = (if sc.repos.len > 0: sc.repos[y] else: 0)
  result = true
  if sc.crossOnly:
    result = rx != ry
  if result and sc.sides.len > 0:
    result = sc.sides[rx] != sc.sides[ry]

proc addBucketPairs(A: seq[FunctionShape], B: seq[int], sc: MirrorScope,
    seen: var HashSet[(int, int)],
    R: var Table[(string, string), seq[Candidate]]) {.role: truthBuilder,
    tag: "stats".} =
  ## A: every routine. B: the routines sharing one name key. Each pair
  ## from two files the scope allows, once, into R by file pair.
  var
    x: int = 0
    y: int = 0
  for p in 0 ..< B.len:
    for q in p + 1 ..< B.len:
      x = min(B[p], B[q])
      y = max(B[p], B[q])
      if A[x].path > A[y].path:
        swap(x, y)
      if A[x].path == A[y].path or (x, y) in seen or
          not filePairAllowed(sc, x, y):
        continue
      seen.incl((x, y))
      R.mgetOrPut((A[x].path, A[y].path), @[]).add(
        (x: x, y: y, swap: swapBetween(A[x].name, A[y].name)))

proc candidatesOf(A: seq[FunctionShape], sc: MirrorScope):
    Table[(string, string), seq[Candidate]] {.role: truthBuilder,
    tag: "stats".} =
  ## A: every routine. For each pair of files (smaller path first), the
  ## routine pairs whose names are equal or differ in one word.
  var
    buckets: Table[string, seq[int]] = initTable[string, seq[int]]()
    seen: HashSet[(int, int)] = initHashSet[(int, int)]()
    i: int = 0
  result = initTable[(string, string), seq[Candidate]]()
  while i < A.len:
    if not A[i].isTest and A[i].skeleton.len >= minMirrorLines:
      for k in nameKeys(A[i].name):
        buckets.mgetOrPut(k, @[]).add(i)
    i = i + 1
  for k, B in buckets:
    if B.len >= 2 and B.len <= maxBucket:
      addBucketPairs(A, B, sc, seen, result)

proc callShare*(a, b: FunctionShape): float {.role: math, tag: "stats".} =
  ## a, b: two routines. 0..1: the routines both call, over the routines
  ## either calls; -1 when one of them calls fewer than two.
  var
    A: HashSet[string] = toHashSet(a.callNames)
    B: HashSet[string] = toHashSet(b.callNames)
  result = -1.0
  if card(A) < 2 or card(B) < 2:
    return
  result = card(A * B).float / card(A + B).float

proc bodyAgreement(a, b: FunctionShape): float {.role: math, inline,
    tag: "stats".} =
  ## a, b: two routines. How alike their bodies are: line by line
  ## (skeletonAgreement) or by what they call, whichever is higher.
  result = max(skeletonAgreement(a.skeleton, b.skeleton), callShare(a, b))

proc relatedSwap(swap: string): bool {.role: parser, tag: "stats".} =
  ## swap: "a|b" from swapBetween, "" for equal names. True when the
  ## names are equal, or the two words are kin (0.5+) or alternatives.
  var
    W: seq[string] = swap.split('|')
  result = swap.len == 0 or (W.len == 2 and (kin(W[0], W[1]) >= 0.5 or
    areAlternatives(W[0], W[1])))

proc dominantSwap(C: seq[Candidate]): string {.role: parser,
    tag: "stats".} =
  ## C: the candidate pairs of two files. The swapped word pair most of
  ## them share; "" when no swap is shared by two pairs.
  var
    count: CountTable[string] = initCountTable[string]()
    best: int = 1
  result = ""
  for c in C:
    if c.swap.len > 0:
      count.inc(c.swap)
  for s, n in count:
    if n > best or (n == best and n > 1 and s < result):
      best = n
      result = s

proc fileSwap(a, b: string): string {.role: parser, tag: "stats".} =
  ## a, b: two file paths. The word pair their names differ in, when it
  ## is ONE word and the two words are alternatives (word_kin.nim):
  ## handshake_dac.nim / handshake_tcp.nim -> "dac|tcp". "" otherwise.
  var
    s: string = swapBetween(splitFile(a).name, splitFile(b).name)
  result = ""
  if s.len > 0 and areAlternatives(s.split('|')[0], s.split('|')[1]):
    result = s

proc fileLines(A: seq[FunctionShape]): CountTable[string] {.role: math,
    tag: "stats".} =
  ## A: every routine. Lines of routines per file.
  result = initCountTable[string]()
  for s in A:
    if not s.isTest:
      result.inc(s.path, s.lines)

proc fileRoutines(A: seq[FunctionShape]): CountTable[string] {.role: math,
    tag: "stats".} =
  ## A: every routine. Routines (long enough to pair) per file.
  result = initCountTable[string]()
  for s in A:
    if not s.isTest and s.skeleton.len >= minMirrorLines:
      result.inc(s.path)

proc mirrorOf(A: seq[FunctionShape], files: (string, string),
    C: seq[Candidate], L, N: CountTable[string]): tuple[ok: bool,
    m: MirrorPair] {.role: truthBuilder, tag: "stats".} =
  ## A: every routine. files/C: two files and their candidate pairs.
  ## L/N: lines and routines per file. The mirror, when it is one.
  var
    swap: string = dominantSwap(C)
    named: bool = swap.len > 0 and swap == fileSwap(files[0], files[1])
    floor: float = (if named: minNamedAgreement else: minPairAgreement)
    usedX: HashSet[int] = initHashSet[int]()
    usedY: HashSet[int] = initHashSet[int]()
    ag: float = 0.0
    sumAg: float = 0.0
    lines: int = 0
    n: int = 0
    cov: float = 0.0
  result = (ok: false, m: MirrorPair(pathA: files[0], pathB: files[1],
    swap: swap, paired: @[]))
  for c in C:
    if (c.swap.len > 0 and c.swap != swap) or c.x in usedX or c.y in usedY:
      continue
    ag = bodyAgreement(A[c.x], A[c.y])
    if ag < floor:
      continue
    usedX.incl(c.x)
    usedY.incl(c.y)
    sumAg = sumAg + ag
    lines = lines + A[c.x].lines + A[c.y].lines
    n = n + 1
    result.m.paired.add(A[c.x].name & " ~ " & A[c.y].name & " (" &
      $int(100.0 * ag + 0.5) & "%)")
  if n < minPairs:
    return
  cov = lines.float / max(1, L[files[0]] + L[files[1]]).float
  if cov < minCoverage:
    return
  result.m.coverage = int(100.0 * cov + 0.5)
  result.m.agreement = int(100.0 * sumAg / n.float + 0.5)
  result.m.score = int(100.0 * cov * sumAg / n.float + 0.5)
  result.m.unpairedA = max(0, N[files[0]] - n)
  result.m.unpairedB = max(0, N[files[1]] - n)
  result.m.remedy = (if swap.len > 0:
    (if named: "named after one swap, files and routines alike; " else: "") &
    "one walk over a link: the " & $n & " shared steps become one generic " &
    "routine; each side keeps what differs (" & swap & ") as the link's " &
    "routines (" & $result.m.unpairedA & " and " & $result.m.unpairedB &
    " routines without a twin)"
    else: "one module both import: " & $n & " routines are written in both")
  result.ok = true

proc byMirrorScore(a, b: MirrorPair): int {.role: helper, tag: "stats".} =
  ## a, b: two mirrors. Higher score first, then more pairs, then path.
  result = cmp(b.score, a.score)
  if result == 0:
    result = cmp(b.paired.len, a.paired.len)
  if result == 0:
    result = cmp(a.pathA, b.pathA)

proc mirrorsOf*(A: seq[FunctionShape],
    sc: MirrorScope = MirrorScope()): MirrorReport {.role: orchestrator,
    tag: "stats".} =
  ## A: every measured routine (tests are skipped). sc: which files may be
  ## compared. Pairs of files that are one walk written twice, best first.
  var
    C: Table[(string, string), seq[Candidate]] = candidatesOf(A, sc)
    L: CountTable[string] = fileLines(A)
    N: CountTable[string] = fileRoutines(A)
    got: tuple[ok: bool, m: MirrorPair] = (ok: false, m: MirrorPair())
  result = MirrorReport(mirrors: @[], total: 0, error: "")
  for files, cands in C:
    if cands.len < minPairs:
      continue
    got = mirrorOf(A, files, cands, L, N)
    if got.ok:
      result.mirrors.add(got.m)
  result.mirrors.sort(byMirrorScore)
  result.total = result.mirrors.len

proc mirrorLines*(r: MirrorReport): seq[string] {.role: helper,
    tag: "stats".} =
  ## r: the findings. Three lines per mirror, for a terminal.
  result = @[]
  if r.total == 0:
    return
  result.add("MIRRORS - " & $r.total & " pair(s) of files that are one walk " &
    "written twice")
  for m in r.mirrors[0 ..< min(mirrorsShown, r.mirrors.len)]:
    result.add("  " & $m.score & "  " & m.pathA & "  <->  " & m.pathB &
      (if m.swap.len > 0: "   swap " & m.swap else: ""))
    result.add("      " & $m.paired.len & " paired, coverage " &
      $m.coverage & "%, agreement " & $m.agreement & "%: " &
      m.paired[0 ..< min(4, m.paired.len)].join(", ") &
      (if m.paired.len > 4: ", ..." else: ""))
    result.add("      -> " & m.remedy)

# ---- single routines written in two repositories ------------------------

type
  RoutineTwin* {.role: preparedData, tag: "stats".} = object
    ## One routine written in two repositories. nameA/nameB: equal, or
    ## equal but for one word. agreement: how alike the bodies are, 0..100.
    nameA*: string
    nameB*: string
    pathA*: string
    pathB*: string
    lineA*: int
    lineB*: int
    lines*: int
    agreement*: int

const
  minTwinAgreement*: float = 0.85
    ## Bodies across repositories must agree this much to be one routine.
  minTwinSteps*: int = 5
    ## Shorter bodies are left out: five-line helpers are alike everywhere.
  twinsShown*: int = 20

proc isTwin(a, b: FunctionShape, swap: string, ag: float): bool {.
    role: parser, tag: "stats".} =
  ## a, b: two routines from two repositories whose names are equal or
  ## differ in one word (swap). ag: their line-by-line agreement.
  ## True when they are one routine written twice:
  ##   bodies agree `minTwinAgreement`+, both `minTwinSteps`+ lines, and
  ##   they call mostly the same routines (60%+), or
  ##   the names are related (relatedSwap) and the calls overlap a third,
  ##   or neither calls two routines and the lines agree 95%+.
  ## The line letters alone are too coarse: every short lookup loop looks
  ## like every other one (countHeader / tomlHeader agreed 86%).
  var
    cs: float = callShare(a, b)
  result = false
  if min(a.skeleton.len, b.skeleton.len) < minTwinSteps or
      ag < minTwinAgreement:
    return
  if cs >= 0.6:
    return true
  if not relatedSwap(swap):
    return
  result = cs >= 0.34 or (cs < 0.0 and ag >= 0.95)

proc twinsAcross*(A: seq[FunctionShape], sc: MirrorScope): seq[RoutineTwin]
    {.role: orchestrator, tag: "stats".} =
  ## A: every routine of several repositories. sc: the scope (crossOnly,
  ## sides). Routines written in two repositories, the longest first.
  var
    C: Table[(string, string), seq[Candidate]] = candidatesOf(A, sc)
    ag: float = 0.0
  result = @[]
  for files, cands in C:
    for c in cands:
      ag = skeletonAgreement(A[c.x].skeleton, A[c.y].skeleton)
      if isTwin(A[c.x], A[c.y], c.swap, ag):
        result.add(RoutineTwin(nameA: A[c.x].name, nameB: A[c.y].name,
          pathA: A[c.x].path, pathB: A[c.y].path, lineA: A[c.x].line,
          lineB: A[c.y].line, lines: max(A[c.x].lines, A[c.y].lines),
          agreement: int(100.0 * ag + 0.5)))
  result.sort(proc (a, b: RoutineTwin): int =
    result = cmp(b.lines, a.lines)
    if result == 0:
      result = cmp(a.nameA, b.nameA))

proc twinLines*(T: seq[RoutineTwin]): seq[string] {.role: helper,
    tag: "stats".} =
  ## T: the twins. One line each, for a terminal.
  result = @[]
  if T.len == 0:
    return
  result.add("TWINS ACROSS - " & $T.len & " routine(s) written in two " &
    "repositories -> one copy in the lower repository (or Fylgia-Utils); " &
    "the other imports it")
  for t in T[0 ..< min(twinsShown, T.len)]:
    result.add("  " & align($t.lines, 4) & " lines  " & $t.agreement & "%  " &
      t.nameA & " " & t.pathA & ":" & $t.lineA & "  <->  " & t.nameB & " " &
      t.pathB & ":" & $t.lineB)

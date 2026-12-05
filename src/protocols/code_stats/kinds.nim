## ==============================================================
## | kinds.nim  <-  types that are one type with a kind          |
## |------------------------------------------------------------|
## | `families.nim` finds routines that are one routine with a   |
## | knob. This file asks the same of TYPES:                     |
## |                                                             |
## |   DacParityShard  {packageId, groupId, shardId, mode, payload}
## |   DacRepairChunk  {packageId, groupId, chunkId, source, payload}
## |   DacPackageChunk {packageId, groupId, chunkId, offset, payload}
## |     -> one type + a kind: Parity | Repair | Package         |
## ==============================================================
##
## Step 1, the score (0 to 100) of two types:
##
##   signal  weight  counted as
##   ------  ------  -------------------------------------------------
##   fields   0.5    shared (name, type) pairs, or shared types alone
##                   (renamed fields), over the fields of the larger
##   name     0.2    shared words of the names, the repo prefix left out;
##                   a shared LAST word (Result, Step, Shard) counts more
##   use      0.2    the same verbs in the routines named after them
##                   (encodeX/encodeY, initX/initY); two decoders that
##                   look alike (80%+) count as that much use
##   role     0.1    the same role pragma
##
##   A signal that cannot be measured (no routines, no role) is left out
##   and the others are weighed up, never counted as 0.
##   Two types that each have a decoder, and the decoders do not look
##   alike, have their own byte layout: the score is halved.
##
## Step 2, how the group differs decides the recommendation:
##
##   shape     how the members differ                write instead
##   --------  ------------------------------------  ----------------------
##   same      nothing                               one type
##   renamed   field names only                      one type
##   generic   one field's type, the rest shared     a generic, X[T]
##   kind      a shared core, each adds 0 to 2       one type + kind enum
##   case      a shared core, each adds 3 or more    a `case kind` object
##   view      one is the other minus its secrets    one type + a routine
##                                                     that strips them
##   array     3+ fields of one type, named after    array[Enum, T]
##               the kinds of another group
##
## A type that is deliberately its own: `# otter: kind keep <reason>`.

import std/[algorithm, sets, strutils, tables]

import ./shape
import ./type_decls
import ./families
import runePragmas

type
  KindGroup* {.role: preparedData, tag: "stats".} = object
    ## One group of types that want to be one.
    ## useScore is -1 when no routine is named after the members.
    shape*: string
    members*: seq[string]
    paths*: seq[string]
    lines*: seq[int]
    score*: int
    fieldScore*: int
    nameScore*: int
    useScore*: int
    core*: seq[string]
    varying*: seq[string]
    kinds*: seq[string]
      ## each member's own name words: Parity, Repair, Package
    proposal*: string
    remedy*: string
    evidence*: string

  KindReport* {.role: truthState, tag: "stats".} = object
    ## groups: best first. typesSeen: object and tuple types read.
    ## kept: types skipped by a `# otter: kind keep` line.
    groups*: seq[KindGroup]
    total*: int
    typesSeen*: int
    kept*: int
    error*: string

  TypeView {.role: preparedData, tag: "stats".} = object
    ## One type, prepared for comparing: normalized fields, name words,
    ## the verbs of the routines named after it, its decoder's skeleton.
    decl: TypeDecl
    pairs: seq[string]
    names: seq[string]
    types: seq[string]
    words: seq[string]
    prefix: string
    verbs: HashSet[string]
    decoder: string
    partners: HashSet[string]
      ## types one routine takes in beside this one: two roles, not two kinds
    strips: HashSet[string]
      ## types a routine turns this one into (param this, returns that)

  PairScore {.role: preparedData, tag: "stats".} = object
    ## total and its parts, 0..100; use is -1 when unknown.
    total: int
    fields: int
    name: int
    use: int
    ownLayout: bool
    roles: bool

const
  minScore*: int = 60
    ## A pair below this is not joined into a group.
  minGroupScore*: int = 55
    ## A group is shown when the mean of its pairs reaches this. A generic
    ## group (core + one varying field) needs only this: its shape alone is
    ## strong evidence. A joined group is held together by pairs at
    ## `minScore`; a long chain of them can still average below this.
  minArrayFields*: int = 3
    ## Fields of one type named after kinds before array[Enum, T] is said.
  prefixUses*: int = 5
    ## A first name word on this many types is the repo's prefix (Ame, Dac).
  secretWords*: array[5, string] = ["secret", "private", "psk", "password",
    "seed"]
    ## Field names that make "one is the other minus its secrets".
  scalarTypes*: array[16, string] = ["int", "int8", "int16", "int32", "int64",
    "uint", "uint8", "uint16", "uint32", "uint64", "bool", "float", "float32",
    "float64", "string", "enum"]
    ## Plain values. A field that varies only among these marks a kind.
  minDecoderSteps*: int = 6
    ## Decoders shorter than this (one letter per line) are not compared:
    ## four lines alike or not says nothing about a byte layout.
  decoderVerbs*: array[4, string] = ["decode", "read", "parse", "open"]
    ## A routine verb that reads a type from bytes.

# ---- reading a type -------------------------------------------------

proc camelWords*(s: string): seq[string] {.role: parser, tag: "stats".} =
  ## s: `DacParityShard` -> Dac, Parity, Shard.
  var
    w: string = ""
  result = @[]
  for c in s:
    if c.isUpperAscii() and w.len > 0 and not w[^1].isUpperAscii():
      result.add(w)
      w = ""
    if c.isAlphaNumeric():
      w.add(c)
  if w.len > 0:
    result.add(w)

proc prefixesOf(S: TypeScan): HashSet[string] {.role: truthBuilder,
    tag: "stats".} =
  ## S: every type. The first name words used by `prefixUses` or more types.
  var
    count: CountTable[string] = initCountTable[string]()
    w: seq[string] = @[]
  result = initHashSet[string]()
  for d in S.decls:
    w = camelWords(d.name)
    if w.len >= 2:
      count.inc(w[0])
  for k, n in count:
    if n >= prefixUses and k.len <= 6:
      result.incl(k)

proc normType*(t: string, S: TypeScan): string {.role: parser,
    tag: "stats".} =
  ## t: a field type as written. The same text for the same type:
  ##   dac_types.DacAddress -> DacAddress      TcpAddress -> TransportAddress
  ##   ByteSeq, seq[byte]   -> bytes           AnyEnum    -> enum
  var
    i: int = 0
  result = t.replace(" ", "")
  if '.' in result and '[' notin result:
    result = result[result.rfind('.') + 1 .. ^1]
  while i < 3 and S.aliases.hasKey(result):
    result = S.aliases[result].replace(" ", "")
    i = i + 1
  if result in ["seq[uint8]", "seq[byte]", "ByteSeq"]:
    return "bytes"
  if result in S.enums:
    return "enum"

proc verbOf(routine, typeName: string): string {.role: parser,
    tag: "stats".} =
  ## routine: `encodeDacParityShard`. typeName: `DacParityShard`.
  ## What is left of the routine's name: `encode`. "" when it is not there.
  var
    at: int = routine.toLowerAscii().find(typeName.toLowerAscii())
  result = ""
  if at < 0:
    return
  result = (routine[0 ..< at] & routine[at + typeName.len .. ^1]).toLowerAscii()

proc isDecoder(verb: string): bool {.role: parser, inline, tag: "stats".} =
  ## verb: what is left of a routine name. True for decode/read/parse/open.
  result = false
  for v in decoderVerbs:
    if verb.startsWith(v):
      return true

proc bareName(name: string, prefixes: HashSet[string]): string {.role: parser,
    tag: "stats".} =
  ## name: `AmeClientHello`. The name without the repo prefix: `ClientHello`.
  var
    w: seq[string] = camelWords(name)
  result = name
  if w.len >= 2 and w[0] in prefixes:
    result = name[w[0].len .. ^1]

proc ownerOf(routine: string, S: TypeScan, prefixes: HashSet[string]):
    tuple[owner, verb: string] {.role: parser, tag: "stats".} =
  ## routine: a routine name. The type it is named after, and what is left
  ## of the name (the verb). The longest full type name wins; the bare name
  ## (prefix left out, 8+ letters) only when no full name fits, so
  ## `decodeAmeClientHello` is never counted for `Tls13ClientHello`.
  var
    low: string = routine.toLowerAscii()
    best: string = ""
    cut: string = ""
    bare: string = ""
  result = (owner: "", verb: "")
  for d in S.decls:
    if d.name.len > best.len and d.name.toLowerAscii() in low:
      best = d.name
      cut = d.name
  for d in S.decls:
    bare = bareName(d.name, prefixes)
    if best.len == 0 and bare.len >= 8 and bare.len > cut.len and
        bare.toLowerAscii() in low:
      cut = bare
      result.owner = d.name
  if best.len > 0:
    result.owner = best
  if result.owner.len == 0:
    return
  result.verb = verbOf(routine, cut)

proc ownersOf(S: TypeScan, prefixes: HashSet[string], R: seq[FunctionShape]):
    Table[string, seq[(string, string)]] {.role: truthBuilder, tag: "stats".} =
  ## S/R: the repository. For each type: (verb, skeleton) of every routine
  ## named after it.
  var
    o: tuple[owner, verb: string] = (owner: "", verb: "")
  result = initTable[string, seq[(string, string)]]()
  for r in R:
    o = ownerOf(r.name, S, prefixes)
    if o.owner.len > 0 and o.verb.len > 0:
      result.mgetOrPut(o.owner, @[]).add((o.verb, r.skeleton))

proc viewOf(d: TypeDecl, S: TypeScan, prefixes: HashSet[string],
    O: Table[string, seq[(string, string)]]): TypeView {.role: truthBuilder,
    tag: "stats".} =
  ## d: one type. Its fields normalized, its name in words, its verbs.
  var
    w: seq[string] = camelWords(d.name)
  result = TypeView(decl: d, pairs: @[], names: @[], types: @[], words: @[],
    prefix: "", verbs: initHashSet[string](), decoder: "",
    partners: initHashSet[string](), strips: initHashSet[string]())
  if w.len >= 2 and w[0] in prefixes:
    result.prefix = w[0]
    w = w[1 .. ^1]
  for x in w:
    result.words.add(x.toLowerAscii())
  for f in d.fields:
    result.names.add(f.name)
    result.types.add(normType(f.typeText, S))
    result.pairs.add(f.name & ":" & result.types[^1])
  for (v, sk) in O.getOrDefault(d.name):
    result.verbs.incl(v)
    if isDecoder(v) and result.decoder.len == 0:
      result.decoder = sk

# ---- the score of two types -----------------------------------------

proc sharedCount(A, B: seq[string]): int {.role: math, tag: "stats".} =
  ## A, B: two lists that may repeat items. How many items both hold.
  var
    left: CountTable[string] = initCountTable[string]()
  result = 0
  for x in A:
    left.inc(x)
  for x in B:
    if left.getOrDefault(x) > 0:
      left.inc(x, -1)
      result = result + 1

proc fieldShare(a, b: TypeView): float {.role: math, tag: "stats".} =
  ## a, b: two types. 0..1: how much of the larger one the other holds.
  ## A field with the same name and another type counts half.
  var
    both: int = sharedCount(a.pairs, b.pairs)
    sameName: int = sharedCount(a.names, b.names) - both
    byType: int = sharedCount(a.types, b.types)
    larger: int = max(a.pairs.len, b.pairs.len)
  result = 0.0
  if larger == 0:
    return
  if byType < 3 or both + sameName == 0:
    byType = 0
  result = max(both.float + 0.5 * sameName.float, 0.85 * byType.float) /
    larger.float

proc nameShare(a, b: TypeView): float {.role: math, tag: "stats".} =
  ## a, b: two types. 0..1: shared name words; a shared last word lifts it.
  var
    A: HashSet[string] = toHashSet(a.words)
    B: HashSet[string] = toHashSet(b.words)
    all: int = card(A + B)
  result = 0.0
  if all == 0:
    return
  result = card(A * B).float / all.float
  if a.words.len > 0 and b.words.len > 0 and a.words[^1] == b.words[^1]:
    result = (result + 1.0) / 2.0

proc useShare(a, b: TypeView): float {.role: math, tag: "stats".} =
  ## a, b: two types. 0..1: shared verbs; -1 when either has none.
  result = -1.0
  if card(a.verbs) == 0 or card(b.verbs) == 0:
    return
  result = card(a.verbs * b.verbs).float / card(a.verbs + b.verbs).float

proc typeWordsIn(s: string, byLow: Table[string, string]): seq[string] {.
    role: parser, tag: "stats".} =
  ## s: a signature text. The declared types it names, in order, once each.
  var
    w: string = ""
  result = @[]
  for c in s & " ":
    if c.isAlphaNumeric() or c == '_':
      w.add(c.toLowerAscii())
      continue
    if byLow.hasKey(w) and byLow[w] notin result:
      result.add(byLow[w])
    w = ""

proc addLinks(V: var seq[TypeView], R: seq[FunctionShape]) {.
    role: truthBuilder, tag: "stats".} =
  ## V: the types. R: the routines. Fills each type's partners (taken in
  ## beside it by one routine) and strips (what a routine turns it into).
  var
    byLow: Table[string, string] = initTable[string, string]()
    at: Table[string, int] = initTable[string, int]()
    ins: seq[string] = @[]
    outs: seq[string] = @[]
    i: int = 0
  while i < V.len:
    byLow[V[i].decl.name.toLowerAscii()] = V[i].decl.name
    at[V[i].decl.name] = i
    i = i + 1
  for r in R:
    ins = typeWordsIn(r.paramSig, byLow)
    outs = typeWordsIn(r.returnType, byLow)
    for a in ins:
      for b in ins:
        if a != b:
          V[at[a]].partners.incl(b)
      for b in outs:
        V[at[a]].strips.incl(b)

proc pairScore(a, b: TypeView): PairScore {.role: math, tag: "stats".} =
  ## a, b: two types. The weighted score of step 1, 0..100.
  var
    f: float = fieldShare(a, b)
    n: float = nameShare(a, b)
    u: float = useShare(a, b)
    ag: float = -1.0
    sum: float = 0.5 * f + 0.2 * n
    weight: float = 0.7
  if min(a.decoder.len, b.decoder.len) >= minDecoderSteps:
    ag = skeletonAgreement(a.decoder, b.decoder)
  if ag >= 0.8:
    u = max(u, ag)
  if u >= 0.0:
    sum = sum + 0.2 * u
    weight = weight + 0.2
  if a.decl.role.len > 0 and b.decl.role.len > 0:
    sum = sum + (if a.decl.role == b.decl.role: 0.1 else: 0.0)
    weight = weight + 0.1
  result = PairScore(total: int(100.0 * sum / weight + 0.5),
    fields: int(100.0 * f + 0.5), name: int(100.0 * n + 0.5),
    use: (if u < 0.0: -1 else: int(100.0 * u + 0.5)), ownLayout: false)
  if ag >= 0.0 and ag < 0.6:
    result.total = result.total div 2
    result.ownLayout = true
  if b.decl.name in a.partners:
    result.total = result.total div 2
    result.roles = true

# ---- naming the merged type -----------------------------------------

proc commonWords(V: seq[TypeView]): seq[string] {.role: parser,
    tag: "stats".} =
  ## V: a group. The name words every member holds, in the first one's order.
  var
    ok: bool = true
  result = @[]
  for w in V[0].words:
    ok = true
    for x in V:
      ok = ok and w in x.words
    if ok and w notin result:
      result.add(w)

proc capital(s: string): string {.role: helper, inline, tag: "stats".} =
  ## s: `parity` -> `Parity`.
  result = s
  if result.len > 0:
    result[0] = result[0].toUpperAscii()

proc proposedName(V: seq[TypeView]): string {.role: parser, tag: "stats".} =
  ## V: a group. The shared prefix and the shared words; when no word is
  ## shared, the most common last word.
  var
    words: seq[string] = commonWords(V)
    last: CountTable[string] = initCountTable[string]()
    samePrefix: bool = true
  result = ""
  for x in V:
    samePrefix = samePrefix and x.prefix == V[0].prefix
    if x.words.len > 0:
      last.inc(x.words[^1])
  if samePrefix:
    result = V[0].prefix
  if words.len == 0 and last.len > 0:
    last.sort()
    for k, n in last:
      words = @[k]
      break
  for w in words:
    result.add(capital(w))

proc kindNames(V: seq[TypeView], name: string): seq[string] {.role: parser,
    tag: "stats".} =
  ## V: a group. name: the proposed name. Each member's own words: its kind.
  var
    k: string = ""
  result = @[]
  for x in V:
    k = ""
    for w in x.words:
      if capital(w) notin name:
        k.add(capital(w))
    result.add(if k.len > 0: k else: x.decl.name)

# ---- step 2: what shape a group has ---------------------------------

proc corePairs(V: seq[TypeView]): seq[string] {.role: parser,
    tag: "stats".} =
  ## V: a group. The (name, type) pairs every member holds.
  var
    ok: bool = true
  result = @[]
  for p in V[0].pairs:
    ok = true
    for x in V:
      ok = ok and p in x.pairs
    if ok and p notin result:
      result.add(p)

proc onlySecrets(A: seq[string]): bool {.role: parser, tag: "stats".} =
  ## A: field pairs. True when every one is named like a secret.
  var
    hit: bool = false
  result = A.len > 0
  for p in A:
    hit = false
    for w in secretWords:
      hit = hit or w in p.toLowerAscii()
    result = result and hit

proc minusCore(x: TypeView, core: seq[string]): seq[string] {.role: parser,
    tag: "stats".} =
  ## x: a member. core: the shared pairs. What x holds beyond them.
  result = @[]
  for p in x.pairs:
    if p notin core:
      result.add(p)

proc shapeOf(V: seq[TypeView], core: seq[string]): string {.role: parser,
    tag: "stats".} =
  ## V: a group of two or more. core: the shared pairs. Its shape (step 2).
  var
    extra: int = 0
    sameTypes: bool = true
    sorted0: seq[string] = V[0].types.sorted()
  for x in V:
    extra = max(extra, x.pairs.len - core.len)
    sameTypes = sameTypes and x.types.sorted() == sorted0
  result = "case"
  if extra == 0:
    return "same"
  if sameTypes:
    return "renamed"
  if V.len == 2 and core.len == min(V[0].pairs.len, V[1].pairs.len) and
      onlySecrets(minusCore(V[0], core) & minusCore(V[1], core)):
    return "view"
  if extra <= 2:
    return "kind"

proc remedyOf(shape, name: string, kinds, varying: seq[string]): string {.
    role: helper, tag: "stats".} =
  ## shape: from shapeOf. name: the proposed name. The one-line fix.
  case shape
  of "same": result = "one type " & name & "; the others go"
  of "renamed": result = "one type " & name & "; only the field names differ"
  of "generic": result = "one generic " & name & "[T]; varies in " &
    varying.join(", ")
  of "kind": result = "one type + a kind enum: " & name & " {kind: " &
    kinds.join("|") & ", ...}"
  of "view": result = "keep both: the public half cannot hold a secret; " &
    "add one routine that turns the full one into it, stripping " &
    varying.join(", ")
  of "array": result = "array[Enum, T] for " & varying.join(", ")
  else: result = "one `case kind` object " & name & ": " & kinds.join("|")

# ---- building the groups --------------------------------------------

proc groupOf(V: seq[TypeView], shape: string, score: PairScore,
    varying: seq[string]): KindGroup {.role: truthBuilder, tag: "stats".} =
  ## V: the members. shape/score/varying: what was measured. One finding.
  var
    core: seq[string] = corePairs(V)
    name: string = proposedName(V)
    kinds: seq[string] = kindNames(V, name)
  result = KindGroup(shape: shape, members: @[], paths: @[], lines: @[],
    score: score.total, fieldScore: score.fields, nameScore: score.name,
    useScore: score.use, core: @[], varying: varying, kinds: kinds,
    proposal: name,
    remedy: "", evidence: "")
  for x in V:
    result.members.add(x.decl.name)
    result.paths.add(x.decl.path)
    result.lines.add(x.decl.line)
  for p in core:
    result.core.add(p.split(':')[0])
  if result.varying.len == 0:
    for x in V:
      result.varying.add(minusCore(x, core))
  result.remedy = remedyOf(shape, name, kinds, result.varying)
  result.evidence = "core " & $core.len & " of " & $V[0].pairs.len &
    " field(s)" & (if core.len > 0: " (" & result.core.join(", ") & ")" else: "") &
    "; fields " & $score.fields & ", name " & $score.name &
    ", use " & (if score.use < 0: "-" else: $score.use)
  if score.ownLayout:
    result.evidence.add("; own byte layout (decoders differ): halved")
  if score.roles:
    result.evidence.add("; taken side by side by one routine (two roles): halved")

proc meanScore(V: seq[TypeView]): PairScore {.role: math, tag: "stats".} =
  ## V: a group. The mean of its pair scores (first 12 members).
  var
    i: int = 0
    j: int = 0
    n: int = 0
    p: PairScore = PairScore()
    useN: int = 0
    m: int = min(V.len, 12)
  result = PairScore(total: 0, fields: 0, name: 0, use: 0, ownLayout: false)
  while i < m:
    j = i + 1
    while j < m:
      p = pairScore(V[i], V[j])
      result.total += p.total
      result.fields += p.fields
      result.name += p.name
      result.ownLayout = result.ownLayout or p.ownLayout
      result.roles = result.roles or p.roles
      if p.use >= 0:
        result.use += p.use
        useN += 1
      n += 1
      j += 1
    i += 1
  n = max(n, 1)
  result.total = result.total div n
  result.fields = result.fields div n
  result.name = result.name div n
  result.use = (if useN == 0: -1 else: result.use div useN)

proc genericKeys(x: TypeView, k: int): seq[string] {.role: parser,
    tag: "stats".} =
  ## x: a type. k: the field that may vary. The keys of "everything but
  ## field k": by core when the core has 2+ fields, and by core plus the
  ## varying field's name when it has 1+.
  var
    rest: seq[string] = @[]
    i: int = 0
  result = @[]
  while i < x.pairs.len:
    if i != k:
      rest.add(x.pairs[i])
    i = i + 1
  rest.sort()
  if rest.len >= 2:
    result.add(rest.join(","))
  if rest.len >= 1:
    result.add(rest.join(",") & "|" & x.names[k])

proc allScalar(T: HashSet[string]): bool {.role: parser, tag: "stats".} =
  ## T: normalized field types. True when each is a plain number, flag,
  ## text or enum: a field like that marks a kind, not a type parameter.
  result = true
  for t in T:
    result = result and t in scalarTypes

proc genericGroups(V: seq[TypeView], used: var HashSet[int]): seq[KindGroup]
    {.role: truthBuilder, tag: "stats".} =
  ## V: every type. used: indexes already placed; filled here. Groups whose
  ## members share all fields but one, and that one differs in type.
  var
    byKey: Table[string, seq[(int, int)]] = initTable[string, seq[(int, int)]]()
    keys: seq[string] = @[]
    members: seq[TypeView] = @[]
    varying: seq[string] = @[]
    types: HashSet[string] = initHashSet[string]()
    i: int = 0
    k: int = 0
    sc: PairScore = PairScore()
  result = @[]
  while i < V.len:
    k = 0
    while k < V[i].pairs.len and V[i].pairs.len <= 8:
      for key in genericKeys(V[i], k):
        byKey.mgetOrPut(key, @[]).add((i, k))
      k = k + 1
    i = i + 1
  for key in byKey.keys:
    keys.add(key)
  keys.sort(proc (a, b: string): int = cmp(byKey[b].len, byKey[a].len) * 2 +
    cmp(a, b))
  for key in keys:
    members = @[]
    varying = @[]
    types = initHashSet[string]()
    for (t, f) in byKey[key]:
      if t in used:
        continue
      members.add(V[t])
      types.incl(V[t].types[f])
      varying.add(V[t].names[f] & ": " & V[t].decl.fields[f].typeText)
    if members.len < 2 or card(types) < 2 or allScalar(types):
      continue
    sc = meanScore(members)
    if sc.total < minGroupScore:
      continue
    for (t, f) in byKey[key]:
      used.incl(t)
    result.add(groupOf(members, "generic", sc, varying))

proc crossMean(M: seq[seq[int]], A, B: seq[int]): int {.role: math,
    tag: "stats".} =
  ## M: every pair's score. A, B: two groups. The mean score across them.
  var
    sum: int = 0
  result = 0
  for a in A:
    for b in B:
      sum = sum + M[a][b]
  result = sum div max(1, A.len * B.len)

proc scoreMatrix(V: seq[TypeView]): seq[seq[int]] {.role: math,
    tag: "stats".} =
  ## V: every type. The score of every pair, both ways.
  var
    i: int = 0
    j: int = 0
  result = newSeq[seq[int]](V.len)
  while i < V.len:
    result[i] = newSeq[int](V.len)
    i = i + 1
  i = 0
  while i < V.len:
    j = i + 1
    while j < V.len:
      result[i][j] = pairScore(V[i], V[j]).total
      result[j][i] = result[i][j]
      j = j + 1
    i = i + 1

proc joinedGroups(V: seq[TypeView], used: HashSet[int]): seq[KindGroup]
    {.role: truthBuilder, tag: "stats".} =
  ## V: every type. used: indexes in a generic group already.
  ## Pairs at `minScore` or more, best first. Two groups are joined only
  ## when their mean cross score still reaches `minScore`, so one weak link
  ## cannot chain unrelated types together.
  var
    M: seq[seq[int]] = scoreMatrix(V)
    pairs: seq[(int, int, int)] = @[]
    owner: seq[int] = @[]
    G: seq[seq[int]] = @[]
    members: seq[TypeView] = @[]
    core: seq[string] = @[]
    shp: string = ""
    i: int = 0
    j: int = 0
    a: int = 0
    b: int = 0
  result = @[]
  while i < V.len:
    G.add(@[i])
    owner.add(i)
    j = i + 1
    while j < V.len:
      if i notin used and j notin used and M[i][j] >= minScore:
        pairs.add((M[i][j], i, j))
      j = j + 1
    i = i + 1
  pairs.sort(proc (x, y: (int, int, int)): int = cmp(y, x))
  for (s, x, y) in pairs:
    a = owner[x]
    b = owner[y]
    if a == b or crossMean(M, G[a], G[b]) < minScore:
      continue
    for m in G[b]:
      owner[m] = a
    G[a].add(G[b])
    G[b] = @[]
  for g in G:
    if g.len < 2:
      continue
    members = @[]
    for m in g.sorted():
      members.add(V[m])
    core = corePairs(members)
    shp = shapeOf(members, core)
    if core.len * 2 < min(members[0].pairs.len, members[^1].pairs.len) and
        shp notin ["same", "renamed"]:
      continue
    result.add(groupOf(members, shp, meanScore(members), @[]))

proc singular(s: string): seq[string] {.role: parser, tag: "stats".} =
  ## s: a field name. It and its singular forms: `hashes` -> hash, hashe.
  result = @[s.toLowerAscii()]
  if s.endsWith("es"):
    result.add(s[0 ..< s.len - 2].toLowerAscii())
  if s.endsWith("s"):
    result.add(s[0 ..< s.len - 1].toLowerAscii())

proc arrayGroups(V: seq[TypeView], G: seq[KindGroup]): seq[KindGroup] {.
    role: truthBuilder, tag: "stats".} =
  ## V: every type. G: the groups found so far. A type with
  ## `minArrayFields`+ fields of one type, named after the kinds of a group.
  var
    kinds: HashSet[string] = initHashSet[string]()
    hits: CountTable[string] = initCountTable[string]()
    named: Table[string, seq[string]] = initTable[string, seq[string]]()
    hit: bool = false
    i: int = 0
  result = @[]
  for g in G:
    for k in g.kinds:
      for w in camelWords(k):
        kinds.incl(w.toLowerAscii())
  for x in V:
    hits = initCountTable[string]()
    named = initTable[string, seq[string]]()
    i = 0
    while i < x.pairs.len:
      hit = false
      for s in singular(x.names[i]):
        hit = hit or s in kinds
      if hit:
        hits.inc(x.types[i])
        named.mgetOrPut(x.types[i], @[]).add(x.names[i])
      i = i + 1
    for t, n in hits:
      if n >= minArrayFields:
        result.add(groupOf(@[x], "array", PairScore(total: 60 + 5 * n,
          fields: 100, name: 0, use: -1, ownLayout: false), named[t]))

proc isSecretView(a, b: TypeView): bool {.role: parser, tag: "stats".} =
  ## a, b: two types. True when a holds every field of b plus only secrets.
  var
    extra: seq[string] = @[]
  result = b.pairs.len >= 2 and a.pairs.len > b.pairs.len and
    b.decl.name notin a.strips
  for p in b.pairs:
    result = result and p in a.pairs
  if not result:
    return
  for p in a.pairs:
    if p notin b.pairs:
      extra.add(p)
  result = onlySecrets(extra)

proc attachView(G: var seq[KindGroup], holder: string, x: TypeView) {.
    role: truthBuilder, tag: "stats".} =
  ## G: the groups. holder: a member that holds secrets. x: that member
  ## minus its secrets; added to the holder's group, said in its remedy.
  var
    i: int = 0
  while i < G.len:
    if holder in G[i].members:
      G[i].members.add(x.decl.name)
      G[i].paths.add(x.decl.path)
      G[i].lines.add(x.decl.line)
      G[i].remedy.add("; " & x.decl.name & " is " & holder &
        " minus its secrets: a routine that strips them")
      return
    i = i + 1

proc viewGroups(V: seq[TypeView], used: var HashSet[int],
    G: var seq[KindGroup]) {.role: truthBuilder, tag: "stats".} =
  ## V: every type. used: indexes already placed; filled here. G: the
  ## groups so far; a view joins its holder's group when it has one.
  ## Pairs where one is the other minus its secrets (a key and its
  ## public half).
  var
    i: int = 0
    j: int = 0
    sc: PairScore = PairScore()
  while i < V.len:
    j = 0
    while j < V.len:
      if i == j or j in used or not isSecretView(V[i], V[j]):
        j = j + 1
        continue
      if i in used:
        attachView(G, V[i].decl.name, V[j])
      else:
        sc = pairScore(V[i], V[j])
        sc.total = max(sc.total, minScore)
        G.add(groupOf(@[V[i], V[j]], "view", sc, @[]))
        used.incl(i)
      used.incl(j)
      j = j + 1
    i = i + 1

proc explainPair*(S: TypeScan, R: seq[FunctionShape], a, b: string): string
    {.role: parser, tag: "stats".} =
  ## S/R: the repository. a, b: two type names. Their score and its parts,
  ## for a person asking "why (not) these two?".
  var
    prefixes: HashSet[string] = prefixesOf(S)
    A: seq[TypeView] = @[]
    p: PairScore = PairScore()
    O: Table[string, seq[(string, string)]] = ownersOf(S, prefixes, R)
  for d in S.decls:
    if d.name == a or d.name == b:
      A.add(viewOf(d, S, prefixes, O))
  if A.len != 2:
    return "not found: need both of " & a & ", " & b
  addLinks(A, R)
  p = pairScore(A[0], A[1])
  result = a & " / " & b & ": " & $p.total & " (fields " & $p.fields &
    ", name " & $p.name & ", use " & (if p.use < 0: "-" else: $p.use) &
    (if p.ownLayout: ", own byte layout: halved" else: "") &
    (if p.roles: ", taken side by side by one routine (two roles): halved" else: "") & ")"

proc byScore(a, b: KindGroup): int {.role: helper, tag: "stats".} =
  ## a, b: two findings. Higher score first, then more members, then name.
  result = cmp(b.score, a.score)
  if result == 0:
    result = cmp(b.members.len, a.members.len)
  if result == 0:
    result = cmp(a.members[0], b.members[0])

proc markUsed(V: seq[TypeView], G: seq[KindGroup], used: var HashSet[int]) {.
    role: truthBuilder, tag: "stats".} =
  ## V: every type. G: the groups. used: every index that is a member.
  var
    names: HashSet[string] = initHashSet[string]()
    i: int = 0
  for g in G:
    for m in g.members:
      names.incl(m)
  while i < V.len:
    if V[i].decl.name in names:
      used.incl(i)
    i = i + 1

proc kindsOf*(S: TypeScan, R: seq[FunctionShape]): KindReport {.
    role: orchestrator, tag: "stats".} =
  ## S: every type of the repository's source (tests left out by the
  ## caller). R: its routines. The KINDS findings, best first.
  var
    prefixes: HashSet[string] = prefixesOf(S)
    V: seq[TypeView] = @[]
    O: Table[string, seq[(string, string)]] = ownersOf(S, prefixes, R)
    used: HashSet[int] = initHashSet[int]()
  result = KindReport(groups: @[], total: 0, typesSeen: S.decls.len, kept: 0,
    error: "")
  for d in S.decls:
    if d.keep.len > 0:
      result.kept = result.kept + 1
      continue
    if d.fields.len >= 2:
      V.add(viewOf(d, S, prefixes, O))
  addLinks(V, R)
  result.groups = genericGroups(V, used)
  result.groups.add(joinedGroups(V, used))
  markUsed(V, result.groups, used)
  viewGroups(V, used, result.groups)
  result.groups.add(arrayGroups(V, result.groups))
  result.groups.sort(byScore)
  result.total = result.groups.len

proc isSourceFile(rootDir, path: string): bool {.role: parser, tag: "stats".} =
  ## rootDir: the repository. path: one file in it. True for library and
  ## program source; false for tests, examples, tools, submodules and build
  ## output. Judged inside the repository, so a repository that itself sits
  ## in an `examples/` folder is still read.
  var
    root: string = rootDir.replace('\\', '/').strip(chars = {'/'}, leading = false)
    p: string = path.replace('\\', '/')
  if root.len > 0 and p.startsWith(root):
    p = p[root.len .. ^1]
  if not p.startsWith("/"):
    p = "/" & p
  result = p.endsWith(".nim")
  for part in ["/evaluation/", "/tests/", "/examples/", "/tools/",
      "/submodules/", "/nimcache/", "/build/"]:
    result = result and part notin p

proc kindsForRepo*(rootDir: string, files: seq[string],
    R: seq[FunctionShape]): KindReport {.role: orchestrator, tag: "stats".} =
  ## rootDir: the repository. files: every file in it. R: the routines of
  ## its source. The KINDS findings of its source files only.
  var
    src: seq[string] = @[]
  for f in files:
    if isSourceFile(rootDir, f):
      src.add(f)
  result = kindsOf(scanTypeDecls(rootDir, src), R)

proc kindsLines*(r: KindReport): seq[string] {.role: helper, tag: "stats".} =
  ## r: the findings. One block of three lines per group, for a terminal.
  result = @["KINDS - " & $r.total & " group(s) of types that are one type " &
    "(" & $r.typesSeen & " types read, " & $r.kept & " kept on purpose)"]
  for g in r.groups:
    result.add("  " & $g.score & "  " & g.shape & "  " & g.members.join(", "))
    result.add("      " & g.paths[0] & ":" & $g.lines[0] & "  " & g.evidence)
    result.add("      -> " & g.remedy)

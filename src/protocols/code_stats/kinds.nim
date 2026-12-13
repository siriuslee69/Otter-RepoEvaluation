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
##   fields   0.6    shared (name, type) pairs, or shared types alone
##                   (renamed fields), over the fields of the larger.
##                   Names are read in canonical words (word_kin.nim):
##                   `addr` and `address` are one name. The same name with
##                   another type of the same byte width (uint8 / int8)
##                   counts 0.8, with any other type 0.5.
##   name     0.15   kin of the name words, the repo prefix left out
##                   (word_kin.nim: `Reply` and `Response` are kin); a kin
##                   LAST word (Result, Shard) counts more; two names that
##                   differ in ONE word naming alternatives (Client/Server,
##                   Encrypt/Decrypt) are at least 0.9
##   use      0.15   the same verbs in the routines named after them
##                   (encodeX/encodeY, initX/initY); two decoders that
##                   look alike (80%+) count as that much use
##   role     0.1    the same role pragma
##
##   A signal that cannot be measured (no routines, no role) is left out
##   and the others are weighed up, never counted as 0.
##   Two types that each have a decoder, and the decoders do not look
##   alike, have their own byte layout: the score is halved. So are two
##   wire records (each has its own encoder AND decoder) whose fields are
##   share less than 3 in 4 fields: two byte layouts, two types.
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
import ./word_kin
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
    ## layouts: same byte widths, unrelated names (`--layout` only).
    groups*: seq[KindGroup]
    total*: int
    typesSeen*: int
    kept*: int
    error*: string
    layouts*: seq[KindGroup]

  KindScope* {.role: configurator, tag: "stats".} = object
    ## Which pairs may be compared.
    ## crossOnly: only pairs from two different repositories.
    ## sides: per repository number, its side (0 or 1); when given, only
    ##   pairs from two different sides (`kinds A B --against C D`).
    ## withLayout: also list same-byte-width types (`--layout`).
    crossOnly*: bool
    sides*: seq[int]
    withLayout*: bool

  TypeView* {.role: preparedData, tag: "stats".} = object
    ## One type, prepared for comparing: normalized fields, name words,
    ## the verbs of the routines named after it, its decoder's skeleton.
    decl: TypeDecl
    repo: int
      ## which repository it came from (0 when only one is read)
    pairs: seq[string]
    names: seq[string]
    canon: seq[string]
      ## field names in canonical words (word_kin): addr -> address
    widths: seq[int]
      ## each field's width in bytes, -1 when it has none (a seq, an object)
    types: seq[string]
    words: seq[string]
    prefix: string
    verbs: HashSet[string]
    decoder: string
    encodes: bool
      ## a routine named after it writes it to bytes (encode, write, pack)
    partners: HashSet[string]
      ## types one routine takes in beside this one: two roles, not two kinds
    strips: HashSet[string]
      ## types a routine turns this one into (param this, returns that)

  PairScore {.role: preparedData, tag: "stats".} = object
    ## total and its parts, 0..100; use is -1 when unknown.
    ## swapped: the one word two names differ in, "encrypt|decrypt", or "".
    total: int
    fields: int
    name: int
    use: int
    ownLayout: bool
    roles: bool
    swapped: string

const
  minScore*: int = 60
    ## A pair below this is not joined into a group.
  minGroupScore*: int = 55
    ## A generic group (core + one varying field) is shown from here on: its
    ## shape alone is strong evidence.
  minJoinedScore*: int = 70
    ## Any other group is shown from here on. Under it the types share a host
    ## and a port, or a name and a time; one type with a kind would be more to
    ## read than the two were.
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
  encoderVerbs*: array[5, string] = ["encode", "write", "pack", "serialize",
    "seal"]
    ## A routine verb that writes a type to bytes.
  fieldWeight*: float = 0.6
  nameWeight*: float = 0.15
  useWeight*: float = 0.15
  roleWeight*: float = 0.1
    ## Step 1 weights. Fields decide; the rest only tip a close call.
  minLayoutFields*: int = 3
    ## `--layout`: types with fewer fixed-width fields are not listed;
    ## two (uint64, uint64) pairs say nothing.
  nearShown*: int = 10
    ## `--near`: how many neighbours are listed.
  wireShare*: float = 0.75
    ## Two wire records (each with an encoder and a decoder) that share
    ## less of their fields than this have two byte layouts: halved.
    ## Above it they are one record with a kind (DacPackageChunk and
    ## DacRepairChunk share 4 of 5 fields and became one).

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

proc isEncoder(verb: string): bool {.role: parser, inline, tag: "stats".} =
  ## verb: what is left of a routine name. True for encode/write/pack/...
  result = false
  for v in encoderVerbs:
    if verb.startsWith(v):
      return true

proc widthOf*(t: string): int {.role: parser, tag: "stats".} =
  ## t: a normalized field type. Its width in bytes; -1 when it has none
  ## of its own (a seq, a string, an object, an enum).
  case t
  of "uint8", "int8", "byte", "char", "bool": result = 1
  of "uint16", "int16": result = 2
  of "uint32", "int32", "float32": result = 4
  of "uint64", "int64", "float64", "float", "int", "uint": result = 8
  else: result = -1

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
  result = TypeView(decl: d, pairs: @[], names: @[], canon: @[], widths: @[],
    types: @[], words: @[], prefix: "", verbs: initHashSet[string](),
    decoder: "", encodes: false, partners: initHashSet[string](),
    strips: initHashSet[string]())
  if w.len >= 2 and w[0] in prefixes:
    result.prefix = w[0]
  result.words = nameWords(bareName(d.name, prefixes))
  for f in d.fields:
    result.names.add(f.name)
    result.canon.add(canonName(f.name))
    result.types.add(normType(f.typeText, S))
    result.widths.add(widthOf(result.types[^1]))
    result.pairs.add(result.canon[^1] & ":" & result.types[^1])
  for (v, sk) in O.getOrDefault(d.name):
    result.verbs.incl(v)
    result.encodes = result.encodes or isEncoder(v)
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

proc sameNameOtherType(a, b: TypeView): float {.role: math, tag: "stats".} =
  ## a, b: two types. Fields named alike in both whose types differ:
  ## 0.8 each when the byte widths match, 0.5 each otherwise.
  var
    left: Table[string, seq[int]] = initTable[string, seq[int]]()
    i: int = 0
    j: int = 0
  result = 0.0
  while i < a.canon.len:
    left.mgetOrPut(a.canon[i], @[]).add(i)
    i = i + 1
  while j < b.canon.len:
    if left.getOrDefault(b.canon[j]).len == 0:
      j = j + 1
      continue
    i = left[b.canon[j]].pop()
    if a.types[i] != b.types[j]:
      result = result + (if a.widths[i] > 0 and a.widths[i] == b.widths[j]:
        0.8 else: 0.5)
    j = j + 1

proc fieldShare(a, b: TypeView): float {.role: math, tag: "stats".} =
  ## a, b: two types. 0..1: how much of the larger one the other holds.
  ## A field with the same (canonical) name and another type counts 0.8
  ## when both types have the same byte width (uint8 / int8), else half.
  var
    both: int = sharedCount(a.pairs, b.pairs)
    sameName: float = sameNameOtherType(a, b)
    byType: int = sharedCount(a.types, b.types)
    larger: int = max(a.pairs.len, b.pairs.len)
  result = 0.0
  if larger == 0:
    return
  if byType < 3 or both.float + sameName == 0.0:
    byType = 0
  result = max(both.float + sameName, 0.85 * byType.float) / larger.float

proc nameShare(a, b: TypeView): NameKin {.role: math, tag: "stats".} =
  ## a, b: two types. 0..1: kin of the name words (word_kin.nameKin).
  result = nameKin(a.words, b.words)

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
    k: NameKin = nameShare(a, b)
    u: float = useShare(a, b)
    ag: float = -1.0
    sum: float = fieldWeight * f + nameWeight * k.share
    weight: float = fieldWeight + nameWeight
    wire: bool = a.encodes and b.encodes and a.decoder.len > 0 and
      b.decoder.len > 0 and f < wireShare
  if min(a.decoder.len, b.decoder.len) >= minDecoderSteps:
    ag = skeletonAgreement(a.decoder, b.decoder)
  if ag >= 0.8:
    u = max(u, ag)
  if u >= 0.0:
    sum = sum + useWeight * u
    weight = weight + useWeight
  if a.decl.role.len > 0 and b.decl.role.len > 0:
    sum = sum + (if a.decl.role == b.decl.role: roleWeight else: 0.0)
    weight = weight + roleWeight
  result = PairScore(total: int(100.0 * sum / weight + 0.5),
    fields: int(100.0 * f + 0.5), name: int(100.0 * k.share + 0.5),
    use: (if u < 0.0: -1 else: int(100.0 * u + 0.5)), ownLayout: false,
    swapped: k.swapped)
  if (ag >= 0.0 and ag < 0.6) or wire:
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

proc isAnswerCore*(core: seq[string]): bool {.role: parser, tag: "stats".} =
  ## core: shared (canonical name, type) pairs. True when they hold the
  ## `ok: bool` and `err: string` of a did-it-work answer (WORKFLOW 4).
  result = "ok:bool" in core and "error:string" in core

proc answerRemedy(shape, name: string, core, varying: seq[string]): string {.
    role: helper, tag: "stats".} =
  ## shape: from shapeOf. core: an answer core (isAnswerCore). The fix in
  ## the workspace's own words: Answer[T] from Fylgia, or the (ok, err) pair.
  result = ""
  if shape == "generic":
    return "one Answer[T] (Fylgia protocols/containers/answer); the value " &
      "goes in `value`; today it is " & varying.join(", ")
  if shape in ["same", "renamed"] and core.len == 2:
    return "the (ok, err) pair: tuple[ok: bool, err: string]; the others go"
  if shape in ["same", "renamed"] and core.len == 3:
    return "one Answer[T] (Fylgia protocols/containers/answer); the others go"
  if shape == "kind" and core.len == 2:
    return "each is the (ok, err) pair plus at most two fields: the (ok, err) " &
      "pair where nothing else is handed back, Answer[T] where one value is"

proc remedyOf(shape, name: string, kinds, varying, core: seq[string]): string {.
    role: helper, tag: "stats".} =
  ## shape: from shapeOf. name: the proposed name. core: the shared
  ## (canonical name, type) pairs. The one-line fix.
  if isAnswerCore(core):
    result = answerRemedy(shape, name, core, varying)
    if result.len > 0:
      return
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
  of "retyped": result = "one generic " & name & "[T]: the same fields, " &
    "only their number type differs (" & varying.join(", ") & "); a " &
    "routine that converts when both are needed"
  of "layout": result = "same byte widths in the same order, unrelated " &
    "names: keep apart (the bytes agree, the meaning does not); one " &
    "generic only if the fields mean the same"
  else: result = "one `case kind` object " & name & ": " & kinds.join("|")

# ---- building the groups --------------------------------------------

proc originalName(x: TypeView, pair: string): string {.role: parser,
    tag: "stats".} =
  ## x: a member. pair: one of its (canonical name, type) pairs. The field
  ## name as the member writes it: `address:bytes` -> `addr`.
  var
    i: int = x.pairs.find(pair)
  result = pair.split(':')[0]
  if i >= 0:
    result = x.names[i]


proc largest(V: seq[TypeView]): int {.role: parser, tag: "stats".} =
  ## V: a group. The field count of its largest member.
  result = 0
  for x in V:
    result = max(result, x.pairs.len)

proc groupOf(V: seq[TypeView], shape: string, score: PairScore,
    varying: seq[string]): KindGroup {.role: truthBuilder, tag: "stats".} =
  ## V: the members. shape/score/varying: what was measured. One finding.
  var
    core: seq[string] = corePairs(V)
    name: string = proposedName(V)
    kinds: seq[string] = kindNames(V, name)
  if isAnswerCore(core) and largest(V) <= 3:
    name = "Answer"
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
    result.core.add(originalName(V[0], p))
  if result.varying.len == 0:
    for x in V:
      result.varying.add(minusCore(x, core))
  result.remedy = remedyOf(shape, name, kinds, result.varying, core)
  result.evidence = "core " & $core.len & " of " & $V[0].pairs.len &
    " field(s)" & (if core.len > 0: " (" & result.core.join(", ") & ")" else: "") &
    "; fields " & $score.fields & ", name " & $score.name &
    ", use " & (if score.use < 0: "-" else: $score.use)
  if score.ownLayout:
    result.evidence.add("; own byte layout (decoders differ, or two wire records): halved")
  if score.swapped.len > 0:
    result.evidence.add("; names differ in one word: " & score.swapped)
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
      if V.len == 2:
        result.swapped = p.swapped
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

proc allowed(sc: KindScope, a, b: TypeView): bool {.role: parser, inline,
    tag: "stats".} =
  ## sc: the scope. a, b: two types. True when this pair may be compared.
  result = true
  if sc.crossOnly:
    result = a.repo != b.repo
  if result and sc.sides.len > 0:
    result = sc.sides[a.repo] != sc.sides[b.repo]

proc spans(sc: KindScope, V: seq[TypeView]): bool {.role: parser,
    tag: "stats".} =
  ## sc: the scope. V: a group. True when at least one pair in it may be
  ## compared: two repositories (crossOnly), or both sides (sides).
  var
    i: int = 0
    j: int = 0
  result = not sc.crossOnly and sc.sides.len == 0
  while i < V.len and not result:
    j = i + 1
    while j < V.len and not result:
      result = allowed(sc, V[i], V[j])
      j = j + 1
    i = i + 1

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

proc genericGroups(V: seq[TypeView], used: var HashSet[int],
    sc: KindScope): seq[KindGroup]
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
    ms: PairScore = PairScore()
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
    if members.len < 2 or card(types) < 2 or allScalar(types) or
        not spans(sc, members):
      continue
    ms = meanScore(members)
    if ms.total < minGroupScore:
      continue
    for (t, f) in byKey[key]:
      used.incl(t)
    result.add(groupOf(members, "generic", ms, varying))

proc sameNames(V: seq[TypeView]): bool {.role: parser, tag: "stats".} =
  ## V: a group. True when every member has the same field names, in
  ## canonical words, and the same byte widths: only the types differ.
  var
    n0: seq[string] = V[0].canon.sorted()
    w0: seq[int] = V[0].widths.sorted()
  result = n0.len >= 2
  for x in V:
    result = result and x.canon.sorted() == n0 and x.widths.sorted() == w0
  for w in w0:
    result = result and w > 0

proc retypedFields(V: seq[TypeView]): seq[string] {.role: parser,
    tag: "stats".} =
  ## V: a group with the same names (sameNames). Each field whose type
  ## differs, as `name: t0/t1`.
  var
    i: int = 0
    j: int = 0
    T: seq[string] = @[]
  result = @[]
  while i < V[0].canon.len:
    T = @[V[0].types[i]]
    for x in V[1 .. ^1]:
      j = x.canon.find(V[0].canon[i])
      if j >= 0 and x.types[j] notin T:
        T.add(x.types[j])
    if T.len > 1:
      result.add(V[0].names[i] & ": " & T.join("/"))
    i = i + 1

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

proc scoreMatrix(V: seq[TypeView], sc: KindScope): seq[seq[int]] {.
    role: math, tag: "stats".} =
  ## V: every type. sc: which pairs may be compared. The score of every
  ## pair, both ways; 0 for a pair the scope leaves out.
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
      if allowed(sc, V[i], V[j]):
        result[i][j] = pairScore(V[i], V[j]).total
      result[j][i] = result[i][j]
      j = j + 1
    i = i + 1

proc weakGroup(V: seq[TypeView], core: seq[string], shape: string): bool {.
    role: parser, tag: "stats".} =
  ## V: a joined group. core/shape: what it shares and how it differs.
  ## True when the evidence is too thin to report:
  ##   a kind or case with one shared field     one field is not a core
  ##   small types that share only field types  (string, int, string) is
  ##     (renamed, under 4 fields) and names      in every repository
  ##     that are not kin
  var
    ms: PairScore = PairScore()
  result = false
  if shape in ["kind", "case"] and core.len < 2:
    return true
  if shape == "renamed" and largest(V) < 4:
    ms = meanScore(V)
    result = ms.name < 30

proc joinedGroups(V: seq[TypeView], used: HashSet[int],
    sc: KindScope): seq[KindGroup]
    {.role: truthBuilder, tag: "stats".} =
  ## V: every type. used: indexes in a generic group already.
  ## Pairs at `minScore` or more, best first. Two groups are joined only
  ## when their mean cross score still reaches `minScore`, so one weak link
  ## cannot chain unrelated types together.
  var
    M: seq[seq[int]] = scoreMatrix(V, sc)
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
    if shp notin ["same", "renamed"] and sameNames(members):
      result.add(groupOf(members, "retyped", meanScore(members),
        retypedFields(members)))
      continue
    if core.len * 2 < min(members[0].pairs.len, members[^1].pairs.len) and
        shp notin ["same", "renamed"]:
      continue
    if weakGroup(members, core, shp) or
        (shp != "view" and meanScore(members).total < minJoinedScore):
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
    G: var seq[KindGroup], sc: KindScope) {.role: truthBuilder, tag: "stats".} =
  ## V: every type. used: indexes already placed; filled here. G: the
  ## groups so far; a view joins its holder's group when it has one.
  ## Pairs where one is the other minus its secrets (a key and its
  ## public half).
  var
    i: int = 0
    j: int = 0
    ms: PairScore = PairScore()
  while i < V.len:
    j = 0
    while j < V.len:
      if i == j or j in used or not allowed(sc, V[i], V[j]) or
          not isSecretView(V[i], V[j]):
        j = j + 1
        continue
      if i in used:
        attachView(G, V[i].decl.name, V[j])
      else:
        ms = pairScore(V[i], V[j])
        ms.total = max(ms.total, minScore)
        G.add(groupOf(@[V[i], V[j]], "view", ms, @[]))
        used.incl(i)
      used.incl(j)
      j = j + 1
    i = i + 1

proc layoutKey(x: TypeView): string {.role: parser, tag: "stats".} =
  ## x: a type. Its byte widths in field order, "1,1,4,8"; "" when it has
  ## fewer than `minLayoutFields` fields or one without a width.
  var
    W: seq[string] = @[]
  result = ""
  if x.widths.len < minLayoutFields:
    return
  for w in x.widths:
    if w <= 0:
      return
    W.add($w)
  result = W.join(",")

proc layoutGroups(V: seq[TypeView], used: HashSet[int], sc: KindScope):
    seq[KindGroup] {.role: truthBuilder, tag: "stats".} =
  ## V: every type. used: types already in a group. Types whose fields have
  ## the same byte widths in the same order, and nothing else in common
  ## that put them in a group. Shown only on request (`--layout`).
  var
    byKey: Table[string, seq[int]] = initTable[string, seq[int]]()
    members: seq[TypeView] = @[]
    k: string = ""
    i: int = 0
  result = @[]
  while i < V.len:
    k = layoutKey(V[i])
    if k.len > 0 and i notin used:
      byKey.mgetOrPut(k, @[]).add(i)
    i = i + 1
  for key, idx in byKey:
    members = @[]
    for m in idx:
      members.add(V[m])
    if members.len >= 2 and spans(sc, members):
      result.add(groupOf(members, "layout", meanScore(members),
        @["widths " & key]))

proc viewsOfRepo*(S: TypeScan, R: seq[FunctionShape], repo: int = 0,
    pathPrefix: string = ""): tuple[V: seq[TypeView], kept: int] {.
    role: truthBuilder, tag: "stats".} =
  ## S/R: one repository's types and routines. repo: its number.
  ## pathPrefix: put before each path ("Nebel/") when several are read.
  ## Every type with two or more fields, prepared for comparing.
  var
    prefixes: HashSet[string] = prefixesOf(S)
    O: Table[string, seq[(string, string)]] = ownersOf(S, prefixes, R)
    d: TypeDecl = TypeDecl()
  result = (V: @[], kept: 0)
  for decl in S.decls:
    if decl.keep.len > 0:
      result.kept = result.kept + 1
      continue
    if decl.fields.len < 2:
      continue
    d = decl
    d.path = pathPrefix & d.path
    result.V.add(viewOf(d, S, prefixes, O))
    result.V[^1].repo = repo
  addLinks(result.V, R)

proc memberKey(path, name: string): string {.role: parser, inline,
    tag: "stats".} =
  ## path/name: where a type is and what it is called. One key per type,
  ## even when two repositories each have a `Config`.
  result = path & ":" & name

proc markUsed(V: seq[TypeView], G: seq[KindGroup], used: var HashSet[int]) {.
    role: truthBuilder, tag: "stats".} =
  ## V: every type. G: the groups. used: every index that is a member.
  var
    keys: HashSet[string] = initHashSet[string]()
    i: int = 0
  for g in G:
    for j, m in g.members:
      keys.incl(memberKey(g.paths[j], m))
  while i < V.len:
    if memberKey(V[i].decl.path, V[i].decl.name) in keys:
      used.incl(i)
    i = i + 1

proc byScore(a, b: KindGroup): int {.role: helper, tag: "stats".} =
  ## a, b: two findings. Higher score first, then more members, then name.
  result = cmp(b.score, a.score)
  if result == 0:
    result = cmp(b.members.len, a.members.len)
  if result == 0:
    result = cmp(a.members[0], b.members[0])

proc groupsOf*(V: seq[TypeView], sc: KindScope): tuple[groups,
    layouts: seq[KindGroup]] {.role: orchestrator, tag: "stats".} =
  ## V: every type, from one repository or several. sc: which pairs may be
  ## compared. The groups, best first; same-layout types when asked for.
  var
    used: HashSet[int] = initHashSet[int]()
  result = (groups: genericGroups(V, used, sc), layouts: @[])
  result.groups.add(joinedGroups(V, used, sc))
  markUsed(V, result.groups, used)
  viewGroups(V, used, result.groups, sc)
  if not sc.crossOnly:
    result.groups.add(arrayGroups(V, result.groups))
  result.groups.sort(byScore)
  if sc.withLayout:
    markUsed(V, result.groups, used)
    result.layouts = layoutGroups(V, used, sc)
    result.layouts.sort(byScore)

proc pairLine(a, b: TypeView): string {.role: helper, tag: "stats".} =
  ## a, b: two types. Their score and its parts, on one line.
  var
    p: PairScore = pairScore(a, b)
  result = $p.total & " (fields " & $p.fields & ", name " & $p.name &
    ", use " & (if p.use < 0: "-" else: $p.use) &
    (if p.swapped.len > 0: ", one word swapped: " & p.swapped else: "") &
    (if p.ownLayout: ", own byte layout: halved" else: "") &
    (if p.roles: ", taken side by side by one routine (two roles): halved"
      else: "") & ")"

proc explainPair*(S: TypeScan, R: seq[FunctionShape], a, b: string): string
    {.role: parser, tag: "stats".} =
  ## S/R: the repository. a, b: two type names. Their score and its parts,
  ## for a person asking "why (not) these two?".
  var
    V: seq[TypeView] = viewsOfRepo(S, R).V
    A: seq[TypeView] = @[]
  for x in V:
    if x.decl.name == a or x.decl.name == b:
      A.add(x)
  if A.len != 2:
    return "not found: need both of " & a & ", " & b &
      " (types with two or more fields)"
  result = a & " / " & b & ": " & pairLine(A[0], A[1])

proc nearLines*(V: seq[TypeView], name: string, n: int = nearShown):
    seq[string] {.role: helper, tag: "stats".} =
  ## V: every type. name: one of them. Its `n` closest types, best first,
  ## one line each with the parts of the score.
  var
    me: seq[int] = @[]
    S: seq[(int, int)] = @[]
    i: int = 0
  result = @[]
  while i < V.len:
    if V[i].decl.name == name:
      me.add(i)
    i = i + 1
  if me.len == 0:
    return @["not found: " & name & " (types with two or more fields)"]
  i = 0
  while i < V.len:
    if i != me[0]:
      S.add((pairScore(V[me[0]], V[i]).total, i))
    i = i + 1
  S.sort(proc (x, y: (int, int)): int = cmp(y[0], x[0]))
  result.add("NEAR - the " & $min(n, S.len) & " types closest to " & name &
    " (" & V[me[0]].decl.path & ":" & $V[me[0]].decl.line & ")")
  for (s, j) in S[0 ..< min(n, S.len)]:
    result.add("  " & V[j].decl.name & "  " & V[j].decl.path & ":" &
      $V[j].decl.line & "  " & pairLine(V[me[0]], V[j]))

proc kindsOf*(S: TypeScan, R: seq[FunctionShape],
    withLayout: bool = false): KindReport {.role: orchestrator,
    tag: "stats".} =
  ## S: every type of the repository's source (tests left out by the
  ## caller). R: its routines. withLayout: also list same-width types.
  ## The KINDS findings, best first.
  var
    got: tuple[V: seq[TypeView], kept: int] = viewsOfRepo(S, R)
    G: tuple[groups, layouts: seq[KindGroup]] = groupsOf(got.V,
      KindScope(crossOnly: false, sides: @[], withLayout: withLayout))
  result = KindReport(groups: G.groups, total: G.groups.len,
    typesSeen: S.decls.len, kept: got.kept, error: "", layouts: G.layouts)

proc isSourceFile*(rootDir, path: string): bool {.role: parser, tag: "stats".} =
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

proc sourceOnly*(rootDir: string, files: seq[string]): seq[string] {.
    role: parser, tag: "stats".} =
  ## rootDir: the repository. files: every file in it. Its source files
  ## (isSourceFile): no tests, examples, tools or submodules.
  result = @[]
  for f in files:
    if isSourceFile(rootDir, f):
      result.add(f)

proc sourceShapes*(rootDir: string, A: seq[FunctionShape]):
    seq[FunctionShape] {.role: parser, tag: "stats".} =
  ## rootDir: the repository. A: its measured routines. Those in source
  ## files (isSourceFile).
  result = @[]
  for s in A:
    if not s.isTest and isSourceFile(rootDir, s.path):
      result.add(s)

proc sourceTypes*(rootDir: string, files: seq[string]): TypeScan {.
    role: orchestrator, tag: "stats".} =
  ## rootDir: the repository. files: every file in it. The types of its
  ## source files only (isSourceFile).
  var
    src: seq[string] = @[]
  for f in files:
    if isSourceFile(rootDir, f):
      src.add(f)
  result = scanTypeDecls(rootDir, src)

proc kindsForRepo*(rootDir: string, files: seq[string],
    R: seq[FunctionShape], withLayout: bool = false): KindReport {.
    role: orchestrator, tag: "stats".} =
  ## rootDir: the repository. files: every file in it. R: the routines of
  ## its source. withLayout: also list same-width types. The KINDS
  ## findings of its source files only.
  var
    src: seq[string] = @[]
  for f in files:
    if isSourceFile(rootDir, f):
      src.add(f)
  result = kindsOf(scanTypeDecls(rootDir, src), R, withLayout)

proc kindsLines*(r: KindReport): seq[string] {.role: helper, tag: "stats".} =
  ## r: the findings. One block of three lines per group, for a terminal.
  result = @["KINDS - " & $r.total & " group(s) of types that are one type " &
    "(" & $r.typesSeen & " types read, " & $r.kept & " kept on purpose)"]
  for g in r.groups:
    result.add("  " & $g.score & "  " & g.shape & "  " & g.members.join(", "))
    result.add("      " & g.paths[0] & ":" & $g.lines[0] & "  " & g.evidence)
    result.add("      -> " & g.remedy)
  if r.layouts.len > 0:
    result.add("LAYOUT - " & $r.layouts.len & " group(s) with the same " &
      "byte widths in the same order (shown on request; not a finding)")
  for g in r.layouts:
    result.add("  " & g.members.join(", ") & "  (" & g.varying.join("") & ")")
    result.add("      " & g.paths[0] & ":" & $g.lines[0] & "  " & g.evidence)
    result.add("      -> " & g.remedy)

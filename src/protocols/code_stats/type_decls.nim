## ==============================================================
## | type_decls.nim  <-  every object and tuple type, with fields |
## |------------------------------------------------------------|
## | Read from the source text, the way the compiler reads it:   |
## | indentation decides where a type ends.                      |
## |                                                             |
## |   type                                                      |
## |     Frame* {.role: preparedData.} = object   <- one decl    |
## |       sessionId*: uint64                     <- one field   |
## |       a, b*: int                             <- two fields  |
## |       case kind*: FrameKind                  <- field `kind`|
## |     ByteSeq* = seq[uint8]                    <- an alias    |
## |     FrameKind* = enum                        <- an enum     |
## |                                                             |
## | Used by config_touch (settings objects) and kinds (types    |
## | that are one type with a kind).                             |
## ==============================================================

import std/[sets, strutils, tables]

import ../repo_graph/io_utils
import runePragmas

type
  TypeField* {.role: preparedData, tag: "stats".} = object
    ## name: the field. typeText: its type as written. line: 1-based.
    name*: string
    typeText*: string
    line*: int
    hasDefault*: bool

  TypeDecl* {.role: preparedData, tag: "stats",
    expectedCount: [0, 20000], lifeCycle: lcJob.} = object
    ## One object or tuple type.
    ## declText: the declaration, pragma lines joined into one.
    ## role: the `role:` pragma value, "" when none.
    ## keep: the reason of a `# otter: kind keep <reason>` line, "" when none.
    name*: string
    path*: string
    line*: int
    declText*: string
    role*: string
    keep*: string
    fields*: seq[TypeField]

  TypeScan* {.role: truthState, tag: "stats".} = object
    ## decls: object and tuple types. enums: names of enum types.
    ## aliases: `X = Y` lines, X -> Y as written.
    decls*: seq[TypeDecl]
    enums*: HashSet[string]
    aliases*: Table[string, string]

const
  keepMark*: string = "# otter: kind keep"
    ## A type that is deliberately its own says so on its line or above it.

proc indentOf(s: string): int {.role: parser, inline, tag: "stats".} =
  ## s: one line. How many spaces it starts with.
  result = s.len - s.strip(leading = true, trailing = false).len

proc withoutComment(s: string): string {.role: sanitizer, tag: "stats".} =
  ## s: one stripped line. The part before a `#` that is not inside quotes.
  var
    i: int = 0
    quoted: bool = false
  result = s
  while i < s.len:
    if s[i] == '"':
      quoted = not quoted
    if s[i] == '#' and not quoted:
      return s[0 ..< i].strip()
    i = i + 1

proc declName(head: string): string {.role: parser, tag: "stats".} =
  ## head: the text before `=`. The bare name, without `*` or pragmas.
  result = head
  if '{' in result:
    result = result[0 ..< result.find('{')]
  if '[' in result:
    result = result[0 ..< result.find('[')]
  result = result.replace("*", "").strip()

proc roleIn(decl: string): string {.role: parser, tag: "stats".} =
  ## decl: a declaration with its pragmas. The word after `role:`.
  var
    at: int = decl.find("role:")
  result = ""
  if at < 0:
    return
  at = at + 5
  while at < decl.len and decl[at] in {' ', '{'}:
    at = at + 1
  while at < decl.len and (decl[at].isAlphaNumeric() or decl[at] == '_'):
    result.add(decl[at])
    at = at + 1

proc keepReason(L: seq[string], i: int): string {.role: parser,
    tag: "stats".} =
  ## L: the file. i: the 0-based declaration line. The keep reason on that
  ## line or on the one above, "" when there is none.
  var
    t: string = ""
    j: int = i
  result = ""
  while j >= max(0, i - 1):
    t = L[j]
    if keepMark in t:
      return t[t.find(keepMark) + keepMark.len .. ^1].strip()
    j = j - 1

proc fieldsOfLine(t: string, line: int): seq[TypeField] {.role: parser,
    tag: "stats".} =
  ## t: one stripped field line, comment removed. line: its 1-based number.
  ##   `a, b*: int = 3`  ->  a: int, b: int (both with a default)
  ##   `case kind*: K`   ->  kind: K
  var
    s: string = t
    names: string = ""
    typ: string = ""
    def: bool = false
  result = @[]
  if s.startsWith("case "):
    s = s[5 .. ^1].strip()
  if ':' notin s or s.startsWith("of ") or s.startsWith("else"):
    return
  names = s[0 ..< s.find(':')]
  typ = s[s.find(':') + 1 .. ^1].strip(chars = {' ', ','})
  if '=' in typ and not typ.startsWith("proc"):
    def = true
    typ = typ[0 ..< typ.find('=')].strip()
  for n in names.split(','):
    result.add(TypeField(name: declName(n), typeText: typ, line: line,
      hasDefault: def))
  for f in result:
    if f.name.len == 0 or not (f.name[0].isAlphaAscii() or f.name[0] == '_'):
      return @[]

proc inlineTupleFields(rhs: string, line: int): seq[TypeField] {.
    role: parser, tag: "stats".} =
  ## rhs: `tuple[a: int, b: string]`. Its fields.
  var
    inner: string = ""
  result = @[]
  if '[' notin rhs or not rhs.endsWith("]"):
    return
  inner = rhs[rhs.find('[') + 1 ..< rhs.len - 1]
  for part in inner.split(','):
    result.add(fieldsOfLine(part.strip(), line))

proc joinPragma(L: seq[string], i: var int): string {.role: parser,
    tag: "stats".} =
  ## L: the file. i: the line a declaration starts on; moved to its last
  ## line when the pragma spans several.
  result = L[i].strip()
  # A pragma ends at `.}` or at a bare `}` (Nim takes both).
  while "{." in result and '}' notin result[result.find("{.") .. ^1] and
      i + 1 < L.len:
    i = i + 1
    result = result & " " & L[i].strip()

proc addDecl(S: var TypeScan, L: seq[string], i: var int, rel: string,
    typeIndent: int) {.role: truthBuilder, tag: "stats".} =
  ## S: the scan. L: the file. i: a line inside a type block; moved past
  ## the declaration and its fields. rel: the file's path for the report.
  var
    start: int = i
    decl: string = joinPragma(L, i)
    head: string = ""
    rhs: string = ""
    d: TypeDecl = TypeDecl()
    bodyIndent: int = indentOf(L[start])
    t: string = ""
  i = i + 1
  if '=' notin decl:
    return
  head = decl[0 ..< decl.find('=')]
  if " = " in decl:
    head = decl[0 ..< decl.find(" = ")]
  rhs = withoutComment(decl[head.len .. ^1].strip(chars = {' ', '='}))
  d = TypeDecl(name: declName(head), path: rel, line: start + 1,
    declText: decl, role: roleIn(decl), keep: keepReason(L, start), fields: @[])
  # The lines below a declaration that sit deeper belong to it: fields,
  # enum members, doc comments. Only an object or a tuple keeps them.
  while i < L.len and (L[i].strip().len == 0 or indentOf(L[i]) > bodyIndent):
    t = withoutComment(L[i].strip())
    if t.len > 0 and (rhs.startsWith("object") or
        rhs.startsWith("ref object") or rhs.startsWith("tuple")):
      d.fields.add(fieldsOfLine(t, i + 1))
    i = i + 1
  if rhs.startsWith("enum"):
    S.enums.incl(d.name)
    return
  if rhs.startsWith("tuple[") and rhs.endsWith("]"):
    d.fields = inlineTupleFields(rhs, start + 1)
  if rhs.startsWith("tuple") or rhs.startsWith("object") or
      rhs.startsWith("ref object"):
    S.decls.add(d)
    return
  if rhs.len > 0 and ' ' notin rhs and d.name.len > 0:
    S.aliases[d.name] = rhs

proc scanFile(S: var TypeScan, L: seq[string], rel: string) {.
    role: truthBuilder, tag: "stats".} =
  ## S: the scan. L: one file's lines. rel: its path for the report.
  var
    i: int = 0
    t: string = ""
    typeIndent: int = -1
  while i < L.len:
    t = L[i].strip()
    if t.len == 0 or t.startsWith("#"):
      i = i + 1
      continue
    if typeIndent >= 0 and indentOf(L[i]) <= typeIndent:
      typeIndent = -1
    if t == "type" or (t.startsWith("type ") and not t.endsWith(")")):
      typeIndent = indentOf(L[i])
      i = i + 1
      continue
    if typeIndent < 0:
      i = i + 1
      continue
    addDecl(S, L, i, rel, typeIndent)

proc scanTypeDecls*(rootDir: string, files: seq[string]): TypeScan {.
    role: orchestrator, tag: "stats".} =
  ## rootDir: the repository. files: the source files to read; anything
  ## that is not .nim or .nims is skipped.
  var
    rel: string = ""
    root: string = normalizeSlashes(rootDir)
  result = TypeScan(decls: @[], enums: initHashSet[string](),
    aliases: initTable[string, string]())
  for path in files:
    if not (path.endsWith(".nim") or path.endsWith(".nims")):
      continue
    rel = normalizeSlashes(path)
    if root.len > 0 and rel.startsWith(root):
      rel = rel[root.len .. ^1].strip(chars = {'/'}, trailing = false)
    scanFile(result, readLinesSafe(path), rel)

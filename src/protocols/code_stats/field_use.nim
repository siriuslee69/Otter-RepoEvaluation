## ==============================================================
## | field_use.nim  <-  is a field read or set ANYWHERE?          |
## |------------------------------------------------------------|
## | `config_touch.nim` follows the variables it can tell hold    |
## | settings. It cannot follow them everywhere:                  |
## |                                                             |
## |   S.peers[i].rights         behind an index                  |
## |   loaded.value.listen       inside an answer                 |
## |   const d = Limits(a: 1)    outside every routine            |
## |                                                             |
## | So before it calls a setting dead, it asks here, where only  |
## | the NAME counts and whatever stands in front of the dot does |
## | not. A name that two types share is then never called dead:  |
## | said too little, but what is said is true.                   |
## ==============================================================

import std/[sets, strutils]

import runePragmas

const
  nameChars = {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}
  keepMarker* = "otter: field keep"
    ## written on a field's line, with a reason, when only another repository reads it
    ## or sets it
  growers: array[6, string] = [".add", ".incl", ".setLen", ".inc", ".del",
    ".delete"]

type
  FieldUse* {.role: truthState, tag: "stats",
      expectedCount: 1, lifeCycle: lcJob.} = object
    ## Every name that is read, and every name that is set.
    read*: HashSet[string]
    set*: HashSet[string]

proc nameAt(line: string, at: int): string {.role: parser, tag: "stats".} =
  ## line/at: the name that starts there, or "".
  var
    i: int = at
  while i < line.len and line[i] in nameChars:
    i = i + 1
  result = line[at ..< i]

proc indexEnd(line: string, at: int): int {.role: parser, tag: "stats".} =
  ## line/at: one past a `[...]` that opens there; at itself when none does.
  var
    depth: int = 0
    i: int = at
  if at >= line.len or line[at] != '[':
    return at
  while i < line.len:
    if line[i] == '[': depth = depth + 1
    if line[i] == ']': depth = depth - 1
    i = i + 1
    if depth == 0:
      return i
  result = line.len

proc isWrite(line: string, after: int): bool {.role: parser, tag: "stats".} =
  ## line/after: what follows `.name`. `= x`, `[i] = x` and `.add(x)` change it.
  var
    tail: string = line[indexEnd(line, after) .. ^1]
  for g in growers:
    if tail.startsWith(g & "(") or tail.startsWith(g & " "):
      return true
  if tail.len > 1 and tail[0] == '.' and tail[1] in nameChars:
    # `a.b.c = x` changes b as well as c
    return isWrite(tail, 1 + nameAt(tail, 1).len)
  tail = tail.strip()
  result = tail.startsWith("=") and not tail.startsWith("==")

proc noteDotted(line: string, S: var FieldUse) {.role: truthBuilder, tag: "stats".} =
  ## line: `x.name`, wherever it stands.
  var
    i: int = line.find('.')
    name: string = ""
  while i >= 0:
    name = nameAt(line, i + 1)
    if name.len > 0 and isWrite(line, i + 1 + name.len):
      S.set.incl(name)
    elif name.len > 0:
      S.read.incl(name)
    i = line.find('.', i + 1)

proc noteBuilt(line: string, S: var FieldUse) {.role: truthBuilder, tag: "stats".} =
  ## line: `T(name: x, other: y)`, also when it runs over several lines. A line of a
  ## type's own declaration (`name: int`) sets nothing: it does not end in a comma or
  ## a closing bracket.
  var
    i: int = line.find(':')
    a: int = 0
    b: int = 0
    opener: bool = false
  while i > 0:
    a = i
    while a > 0 and line[a - 1] in nameChars:
      a = a - 1
    b = a - 1
    while b >= 0 and line[b] == ' ':
      b = b - 1
    opener = (b >= 0 and line[b] in {'(', ','}) or
      (b < 0 and line.strip()[^1] in {',', ')'})
    if a < i and opener:
      S.set.incl(line[a ..< i])
    i = line.find(':', i + 1)

proc noteKept(line: string, S: var FieldUse) {.role: truthBuilder, tag: "stats".} =
  ## line: `blind*: bool  # otter: field keep Nebel seals by it` is used, by its word.
  var
    name: string = nameAt(line.strip(), 0)
  if keepMarker notin line:
    return
  S.read.incl(name)
  S.set.incl(name)

proc fieldUseOf*(files: seq[string]): FieldUse {.role: orchestrator,
    input: thirdParty, tag: "stats".} =
  ## files: every source file of the tree. A file that cannot be read adds nothing.
  var
    text: string = ""
  for path in files:
    if not path.endsWith(".nim"):
      continue
    try:
      text = readFile(path)
    except OSError, IOError:
      continue
    for line in text.splitLines():
      if line.strip().len == 0 or line.strip().startsWith("#"):
        continue
      noteDotted(line, result)
      noteBuilt(line, result)
      noteKept(line, result)

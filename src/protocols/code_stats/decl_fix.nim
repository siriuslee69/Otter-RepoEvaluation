## ==============================================================
## | decl_fix.nim  <-  the declaration findings of nim-check.sh, fixed |
## |------------------------------------------------------------|
## | nim-check.sh reports three declaration habits on every edit. |
## | Each has one mechanical answer, so this file gives it        |
## | instead of an agent typing it line by line:                  |
## |                                                             |
## |   finding                          answer                    |
## |   ---------------------------      ------------------------  |
## |   `var x: T` with no value          `var x: T = <start>`      |
## |   `let` inside a routine            `var`                     |
## |   `var a..` `var b..` in a row      one `var` block           |
## ==============================================================
##
## Def. 1 (start value): what a declaration gets when it had none.
##
##   type                                start value
##   ----------------------------------  -----------------
##   int, uint8 .. uint64, int8 .. int64, 0
##     byte, Natural
##   float, float32, float64             0.0
##   bool                                false
##   string                              ""
##   char                                '\0'
##   seq[..]                             @[]
##   ref .., ptr .., pointer, cstring    nil
##   Positive, a `not nil` type          left alone (0 / nil is wrong)
##   anything else                       default(T)
##
## A `let` at the top of a module stays: a module-level `var` is not
## gcsafe, and a thread that reads it would stop compiling.
## Declarations that run over several lines are left alone.

import std/strutils

import ./answer_fix
import runePragmas

type
  DeclFix* {.role: truthState, tag: "fix".} = object
    ## text: the file after the fix. values/lets/merged: how many of each.
    text*: string
    values*: int
    lets*: int
    merged*: int

const
  zeroTypes: array[14, string] = ["int", "int8", "int16", "int32", "int64",
    "uint", "uint8", "uint16", "uint32", "uint64", "byte", "Natural", "csize_t",
    "cint"]

proc startValue*(t: string): string {.role: parser, tag: "fix".} =
  ## t: a type as written. Its start value (Def. 1); "" to leave it alone.
  var
    s: string = t.strip()
  if s in zeroTypes:
    return "0"
  if s in ["float", "float32", "float64"]:
    return "0.0"
  if s == "bool":
    return "false"
  if s == "string":
    return "\"\""
  if s == "char":
    return "'\\0'"
  if s.startsWith("seq["):
    return "@[]"
  if s.startsWith("ref ") or s.startsWith("ptr ") or s in ["pointer",
      "cstring"]:
    return "nil"
  if s == "Positive" or "not nil" in s or s.len == 0:
    return ""
  result = "default(" & s & ")"

proc openCount(m: string): int {.role: parser, tag: "fix".} =
  ## m: one masked line. Brackets it opens minus brackets it closes.
  result = m.count({'(', '[', '{'}) - m.count({')', ']', '}'})

proc withValue(line, mline: string): string {.role: parser, tag: "fix".} =
  ## line/mline: one declaration `names: T` (masked twin). The line with
  ## its start value, or "" when it has one already or cannot get one.
  var
    colon: int = mline.find(':')
    stop: int = mline.len
    v: string = ""
  result = ""
  if colon < 0 or '=' in mline or openCount(mline) != 0:
    return
  if "{." in mline:
    return
  while stop > 0 and mline[stop - 1] in Whitespace:
    stop = stop - 1
  v = startValue(line[colon + 1 ..< stop])
  if v.len > 0:
    result = line[0 ..< stop] & " = " & v & line[stop .. ^1]

proc mergeVarLines*(text: string, merged: var int): string {.role: parser,
    tag: "fix".} =
  ## text: one Nim file. Runs of single-line `var x..` (or `const x..`)
  ## at one indent, one right after the other, become one block:
  ##   var a: int = 0          var
  ##   var b: int = 0    ->      a: int = 0
  ##                             b: int = 0
  ## merged: counts the lines that lost their keyword.
  var
    L: seq[string] = text.split('\n')
    M: seq[string] = maskCode(text).split('\n')
    O: seq[string] = @[]
    i: int = 0
    j: int = 0
    ind: int = 0
    kw: string = ""
  while i < L.len:
    kw = M[i].strip().split(' ')[0]
    ind = M[i].len - M[i].strip(trailing = false).len
    j = i
    while kw in ["var", "const"] and j < L.len and M[j].strip().startsWith(
        kw & " ") and M[j].len - M[j].strip(trailing = false).len == ind and
        openCount(M[j]) == 0:
      j = j + 1
    if j - i < 2:
      O.add(L[i])
      i = i + 1
      continue
    O.add(spaces(ind) & kw)
    for k in i ..< j:
      O.add(spaces(ind + 2) & L[k].strip(trailing = false)[kw.len + 1 .. ^1].strip(
        trailing = false))
    merged = merged + (j - i)
    i = j
  result = O.join("\n")

proc fixDecls*(text: string): DeclFix {.role: orchestrator, tag: "fix".} =
  ## text: one Nim file. The three answers of the header, line by line.
  var
    L: seq[string] = text.split('\n')
    M: seq[string] = maskCode(text).split('\n')
    i: int = 0
    blockIndent: int = -1
    blockKw: string = ""
    t: string = ""
    ind: int = 0
    got: string = ""
    entryIndent: int = -1
    depth: int = 0
  result = DeclFix(text: text)
  while i < L.len:
    t = M[i].strip()
    ind = M[i].len - M[i].strip(trailing = false).len
    if t.len == 0:
      i = i + 1
      continue
    if blockIndent >= 0 and ind <= blockIndent:
      blockIndent = -1
    if t in ["var", "let"]:
      blockIndent = ind
      blockKw = t
      entryIndent = -1
      depth = 0
      if t == "let" and ind > 0:
        L[i] = L[i].replace("let", "var")
        M[i] = M[i].replace("let", "var")
        blockKw = "var"
        result.lets = result.lets + 1
      i = i + 1
      continue
    if blockIndent >= 0 and entryIndent < 0:
      entryIndent = ind
    if blockIndent >= 0 and (depth > 0 or ind > entryIndent):
      depth = depth + openCount(M[i])
      i = i + 1
      continue
    if blockIndent >= 0:
      depth = openCount(M[i])
    if blockIndent >= 0 and blockKw == "var":
      got = withValue(L[i], M[i])
      if got.len > 0:
        L[i] = got
        result.values = result.values + 1
      i = i + 1
      continue
    if t.startsWith("let ") and ind > 0:
      L[i] = L[i][0 ..< ind] & "var" & L[i][ind + 3 .. ^1]
      M[i] = M[i][0 ..< ind] & "var" & M[i][ind + 3 .. ^1]
      t = M[i].strip()
      result.lets = result.lets + 1
    if t.startsWith("var "):
      got = withValue(L[i], M[i])
      if got.len > 0:
        L[i] = got
        M[i] = got
        result.values = result.values + 1
    i = i + 1
  result.text = mergeVarLines(L.join("\n"), result.merged)

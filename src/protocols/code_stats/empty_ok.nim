## ==============================================================
## | empty_ok.nim  <-  routines whose empty text means "it worked" |
## |------------------------------------------------------------|
## |   proc saveRow(r: Row): string {.role: dataWriter.} =        |
## |     ## r: "" or what is wrong.                               |
## |          ^^ success is the ABSENCE of something              |
## ==============================================================
##
## Why it is a finding: a failure whose reason happens to be empty (an exception
## without a message) counts as success, a caller that ignores the text gets no
## warning, and each caller needs a variable and an `if why.len > 0`.
##
##   written                                becomes
##   -------------------------------------  -------------------------------------
##   proc saveRow(r: Row): string           proc saveRow(r: Row): Outcome
##   return "disk full"                     return failed("disk full")
##   result = ""                            result = succeeded()
##   why = saveRow(r)                       saveRow(r).orReturn
##   if why.len > 0: return failed(why)
##
## Def. 1 (does something): the role is actor, orchestrator, dataWriter,
## truthBuilder or encryptor, or a parameter is `var`.
##
## Not reported: a pure check (`labelProblem`, `ruleError`). There the text IS
## the answer: "what is wrong with this?" - nothing. It is known by its name (ends in
## Error or Problem, starts with check). Nor a routine that hands back a line to show,
## "" when nothing happened.

import std/strutils

import ./answer_fix
import ../repo_graph/io_utils
import runePragmas

type
  EmptyOkReport* {.role: truthState, tag: "stats".} = object
    ## sites: `path:line  name`.
    sites*: seq[string]
    total*: int

const
  doers: array[5, string] = ["role: actor", "role: orchestrator",
    "role: dataWriter", "role: truthBuilder", "role: encryptor"]
  emptyOkShown*: int = 12

proc doesSomething(head: string): bool {.role: parser, tag: "stats".} =
  ## head: a routine's masked head, up to its `=`. Def. 1.
  result = ": var " in head
  for d in doers:
    result = result or d in head

proc saysEmptyIsOk(body: string): bool {.role: parser, tag: "stats".} =
  ## body: a routine as written. Its comment says that "" is the good case, or
  ## that the complaint is empty.
  result = false
  for l in body.split('\n'):
    if not l.strip().startsWith("##"):
      continue
    result = result or "\"\" or " in l or "\"\" when " in l or "\"\" on " in l or
      "empty when there is none" in l or "\"\" if " in l
  result = result and "nothing happened" notin body and "or \"\"" notin body and
    ("wrong" in body or "why" in body or "fail" in body or
    "complaint" in body or "problem" in body or "stored" in body)

proc isCheck(name: string): bool {.role: parser, tag: "stats", inline.} =
  ## name: a routine's name. A pure check (header, last paragraph).
  result = name.endsWith("Error") or name.endsWith("Problem") or
    name.startsWith("check")

proc emptyOkIn*(path, text: string): seq[string] {.role: parser, tag: "stats".} =
  ## path/text: one Nim file. Its routines whose empty text means success.
  var
    L: seq[string] = text.split('\n')
    M: seq[string] = maskCode(text).split('\n')
    j: int = 0
    e: int = 0
    head: string = ""
    name: string = ""
  result = @[]
  for i in 0 ..< M.len:
    if not M[i].startsWith("proc "):
      continue
    j = i
    while j < M.len - 1 and not M[j].strip().endsWith("="):
      j = j + 1
    head = M[i .. j].join(" ")
    e = j + 1
    while e < M.len and (L[e].len == 0 or L[e][0] == ' '):
      e = e + 1
    name = head[5 .. ^1].split({'*', '(', '['})[0]
    if "): string {" in head and doesSomething(head) and not isCheck(name) and
        saysEmptyIsOk(L[j ..< e].join("\n")):
      result.add(path & ":" & $(i + 1) & "  " & name)

proc emptyOkOf*(root: string, files: seq[string]): EmptyOkReport {.
    role: orchestrator, tag: "stats".} =
  ## root/files: a repository and its source files.
  result = EmptyOkReport()
  for p in files:
    if p.endsWith(".nim"):
      result.sites.add(emptyOkIn(relTo(root, p), readFile(p)))
  result.total = result.sites.len

proc emptyOkLines*(E: EmptyOkReport): seq[string] {.role: helper, tag: "stats".} =
  ## E: the report for a person.
  result = @["EMPTY MEANS OK - " & $E.total & " routine(s) that do something " &
    "and hand back \"\" for success. Outcome says it: succeeded() / failed(why)."]
  for i in 0 ..< min(E.sites.len, emptyOkShown):
    result.add("  " & E.sites[i])

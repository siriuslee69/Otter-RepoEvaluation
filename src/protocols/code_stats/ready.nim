## ==============================================================
## | ready.nim  <-  may a stranger have this repository?         |
## |------------------------------------------------------------|
## | One report over everything PROJECTS.md, "Production         |
## | Readiness", asks for and a script can see. What other       |
## | checks say already (keys, dead code, nesting, leftovers,    |
## | borders) is not said again here.                            |
## |                                                             |
## |   tracked files ─┬─► user_words   whose words are these     |
## |                  ├─► ready_files  licences, private things  |
## |                  └─► ready_docs   commands, links, versions |
## |                         │                                   |
## |                         ▼                                   |
## |   heading - rule - HOW TO CLEAR IT - places                 |
## |                                                             |
## | Every heading says how it is cleared, because a finding     |
## | that only complains is read once and then ignored.          |
## ==============================================================

import std/[json, os, strutils, tables]

import runePragmas

import ../repo_graph/io_utils
import ./prompt_store
import ./ready_docs
import ./ready_files
import ./ready_types
import ./secret_words
import ./user_words

const
  shownPerRule: int = 12
    ## Places printed below one heading. The JSON holds all of them.
  shownText: int = 90
    ## How much of a quote is printed: enough to find it.
  messagesRead: int = 400
    ## How many commit messages are looked through.
  noteNames: array[4, string] = ["agents.md", "claude.md", "gemini.md", "progress.md"]
  rules: array[ReadyKind, tuple[name, rule, clear: string]] = [
    rdUserWords: ("USER WORDS",
      "text the user typed, still word for word. How somebody writes is personal data.",
      "1. otter-repo-graph prompts keep .   (originals go to a private store outside the repo)\n" &
      "     2. reword the place in your own words: what was wanted and why, no quote. Name the id: Asked (p-...): ...\n" &
      "     stays on purpose: <!-- otter: prompt keep <reason> --> on the line or above it"),
    rdPersonal: ("PERSONAL", "a path or an address that belongs to one person or one machine.",
      "a relative path, an option in configs/, or a made-up name (/home/user, anna@example.org); right as it is: otter:allow <reason> on the line"),
    rdPrivateFile: ("PRIVATE FILE", "a file only its owner should have.",
      "git rm --cached <file>, a line in .gitignore, and a *.template beside it; a key that was pushed is replaced by a new one"),
    rdLicence: ("LICENCE", "what others may do with this is not clear.",
      "ONE licence file at the root, and its short name in configs/default.toml, [project] license"),
    rdThirdParty: ("THIRD PARTY", "somebody else's work without its licence.",
      "put the licence file beside it, or name it with its licence in THIRD_PARTY_LICENSES.md"),
    rdBuildFile: ("BUILD FILE", "what a compiler makes is not kept in git.",
      "git rm -r --cached <folder>, and the folder in .gitignore"),
    rdDependency: ("DEPENDENCY", "a fresh clone must build without the folders beside it.",
      "git submodule add <url> submodules/<Name>, and look there in config.nims too"),
    rdCommand: ("COMMAND", "a document names a task that does not exist.",
      "the name `nimble tasks` prints, or the missing task; right as it is: otter:allow <reason> on the line"),
    rdLink: ("LINK", "a document points to a file that is not there.",
      "the new place of the file, or no link"),
    rdDocs: ("DOCS", "PROJECTS.md, \"Production Readiness\", asks for these.",
      "write them; templates: Proto-RepoTemplate"),
    rdVersion: ("VERSION", "the version stands in one place only: configs/default.toml.",
      ".nimble: version = projectValue(\"version\"); nix: builtins.fromTOML"),
    rdDebug: ("DEBUG", "left over from looking for a fault.",
      "remove it; git keeps the old version")]

type
  ReadyReport* {.role: truthState, tag: "ready".} = object
    ## finds: everything but the quotes. words: the quotes. allowed: quotes that
    ## stay for a written reason. messages: commits whose message holds one.
    ## kept: for each quote whether its original is in the store.
    finds*: seq[ReadyFind]
    words*: seq[WordsFind]
    kept*: seq[bool]
    messages*: seq[string]
    allowed*: int
    files*: int
    error*: string

proc isNote*(path: string): bool {.role: parser, tag: "ready".} =
  ## path: from the root. Whether agents write their notes there.
  result = path.startsWith("agents/") or
    extractFilename(path).toLowerAscii() in noteNames

proc wordsFinds*(dir: string, files: seq[string]): seq[WordsFind]
    {.role: orchestrator, tag: "ready".} =
  ## Every quote in the documents and the comments. Tests and foreign code are
  ## passed over: a test makes its sentences up.
  var
    F: seq[WordsFind] = @[]
  result = @[]
  for p in files:
    if not isText(p) or isOthers(p) or (sampleFile(p) and not p.endsWith(".md")):
      continue
    F = userWordsIn(readSmall(dir, p), extensionOf(p) in ["md", "txt"], isNote(p))
    for f in F.mitems:
      f.path = p
    result.add(F)

proc messageFinds*(dir: string): seq[string] {.role: orchestrator, tag: "ready".} =
  ## The newest commit messages. The short name of each that holds a quote.
  var
    at: int = 0
  result = @[]
  for part in gitText(dir, "log --format=%x01%h%n%B --max-count=" & $messagesRead).split('\x01'):
    at = part.find('\n')
    if at > 0 and userWordsIn(part[at + 1 .. ^1], true).len > 0:
      result.add(part[0 ..< at])

proc readyReport*(dir: string): ReadyReport {.role: metaOrchestrator,
    input: thirdParty, speed: spLong, tag: "ready".} =
  ## dir: the root of a repository. Nothing in it is changed.
  var
    files: seq[string] = trackedFiles(dir)
    have: OrderedTable[string, KeptPrompt] = initOrderedTable[string, KeptPrompt]()
  result = ReadyReport(files: files.len)
  if files.len == 0:
    result.error = "no tracked files in " & dir
    return
  have = keptIn(storeFile(repoName(dir)))
  for f in wordsFinds(dir, files):
    result.allowed = result.allowed + ord(f.kept)
    if not f.kept:
      result.words.add(f)
      result.kept.add(have.hasKey(promptId(f.text)))
  result.messages = messageFinds(dir)
  personalFinds(dir, files, result.finds)
  privateFinds(dir, files, result.finds)
  licenceFinds(dir, files, result.finds)
  thirdPartyFinds(dir, files, result.finds)
  buildFinds(dir, files, result.finds)
  dependencyFinds(dir, files, result.finds)
  documentFinds(dir, files, result.finds)
  docFinds(dir, files, result.finds)
  versionFinds(dir, files, result.finds)
  debugFinds(dir, files, result.finds)

proc total*(r: ReadyReport): int {.role: parser, tag: "ready".} =
  ## r: a report. How many places there are to look at.
  result = r.finds.len + r.words.len

proc shortText(s: string): string {.role: helper, tag: "ready".} =
  ## s: a quote. Its beginning, never cut inside a letter.
  var
    n: int = min(s.len, shownText)
  while n > 0 and n < s.len and (ord(s[n]) and 0xC0) == 0x80:
    n = n - 1
  result = s[0 ..< n] & (if n < s.len: "..." else: "")

proc headLines(k: ReadyKind, n: int): seq[string] {.role: dataWriter, tag: "ready".} =
  ## k: a rule   n: how many places broke it.
  result = @[rules[k].name & " — " & $n & " place(s): " & rules[k].rule,
    "  -> " & rules[k].clear]

proc moreLine(n: int): seq[string] {.role: dataWriter, tag: "ready".} =
  ## n: places below one heading. The line that says how many were not printed.
  result = @[]
  if n > shownPerRule:
    result.add("  ... and " & $(n - shownPerRule) & " more (--json holds all)")

proc wordLines(r: ReadyReport): seq[string] {.role: dataWriter, tag: "ready".} =
  ## The part about the user's words.
  result = @[]
  if r.words.len > 0:
    result.add(headLines(rdUserWords, r.words.len))
  for i, f in r.words:
    if i < shownPerRule:
      result.add("  " & f.path & ":" & $f.line & "  " & $min(f.score, 99) & "%  " &
        promptId(f.text) & (if r.kept[i]: " (original kept)" else: "") & "  \"" &
        shortText(f.text) & "\"")
      result.add("      " & f.reasons.join("; "))
  result.add(moreLine(r.words.len))

proc readyLines*(r: ReadyReport): seq[string] {.role: dataWriter, tag: "ready".} =
  ## r: a report, for a person or an agent. Empty when there is nothing to do.
  var
    R: seq[ReadyFind] = @[]
  result = wordLines(r)
  for kind in ReadyKind:
    R = @[]
    for f in r.finds:
      if f.kind == kind:
        R.add(f)
    if R.len > 0:
      result.add(headLines(kind, R.len))
    for f in R[0 ..< min(R.len, shownPerRule)]:
      result.add("  " & (if f.path.len > 0: f.path else: ".") &
        (if f.line > 0: ":" & $f.line else: "") & "  " & f.detail)
    result.add(moreLine(R.len))
  if r.messages.len > 0:
    result.add("HINT (not a fault) — " & $r.messages.len & " commit message(s) seem to hold the user's words: " &
      r.messages[0 ..< min(6, r.messages.len)].join(" ") &
      ". Rewording a file changes neither these nor the older versions of the file.")
  if r.allowed > 0:
    result.add("(" & $r.allowed & " quote(s) stay for a written reason: `otter: prompt keep <reason>`)")

proc readyJson*(r: ReadyReport): string {.role: dataWriter, tag: "ready".} =
  ## r: a report, all of it, the quotes in full.
  var
    F: JsonNode = newJArray()
    W: JsonNode = newJArray()
  for f in r.finds:
    F.add(%*{"rule": rules[f.kind].name, "path": f.path, "line": f.line,
      "detail": f.detail})
  for i, f in r.words:
    W.add(%*{"id": promptId(f.text), "path": f.path, "line": f.line,
      "score": f.score, "heading": f.heading, "text": f.text,
      "reasons": f.reasons, "kept": r.kept[i]})
  result = pretty(%*{"finds": F, "userWords": W, "messages": r.messages,
    "allowed": r.allowed, "files": r.files, "total": r.total(), "error": r.error})

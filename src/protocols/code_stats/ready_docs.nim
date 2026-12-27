## ==============================================================
## | ready_docs.nim  <-  does what the documents say still hold? |
## |------------------------------------------------------------|
## |   COMMAND  `nimble x` in a document, and no task x          |
## |   LINK     a link to a file that is not there               |
## |   DOCS     a document PROJECTS.md asks for is missing       |
## |   VERSION  the version is written in two places             |
## |   DEBUG    debugEcho or `when false:` left in src/          |
## ==============================================================

import std/[os, sets, strutils]

import runePragmas

import ../repo_graph/io_utils
import ./ready_files
import ./ready_types
import ./secrets
import ./user_words

const
  nimbleOwn: array[29, string] = ["install", "build", "check", "develop",
    "init", "refresh", "search", "list", "tasks", "test", "run", "uninstall",
    "path", "dump", "lock", "shell", "shellenv", "setup", "c", "cc", "cpp",
    "js", "doc", "doc2", "sync", "deps", "add", "upgrade", "publish"]
    ## What nimble can do without any task.
  docSubjects: array[4, (string, string)] = [
    ("tests", "test|evaluation|testing"), ("benchmarks", "bench|speed|perf"),
    ("statistics", "stat|measure|evaluation"),
    ("code layout", "layout|structure|architecture|modules")]
    ## What docs/ has to tell, and the words a file name may say it with.

# ---- COMMAND ---------------------------------------------------------------------

proc plainName(s: string): string {.inline, role: helper, tag: "ready".} =
  ## Nim reads runTests and run_tests as one name.
  result = s.toLowerAscii().replace("_", "")

proc wordFrom*(s: string, at: int): string {.role: parser, tag: "ready".} =
  ## s: text   at: a place in it. The name that begins there.
  var
    i: int = at
  result = ""
  while i < s.len and (s[i].isAlphaNumeric() or s[i] == '_'):
    result.add(s[i])
    i = i + 1

proc tasksIn(text, keyword: string, S: var HashSet[string]) {.role: parser, tag: "ready".} =
  ## text: a .nimble or .nims file   keyword: "task " or "sharedTask ".
  ## S: the names found so far.
  var
    t: string = ""
    name: string = ""
  for line in text.splitLines():
    t = line.strip()
    name = ""
    if t.startsWith(keyword):
      name = wordFrom(t, keyword.len)
    if name.len > 0:
      S.incl(plainName(name))

proc sharedFolder(dir: string): string {.role: dataFetcher, tag: "ready".} =
  ## Where the shared tasks lie: the neighbour first, then the submodule.
  for d in [dir / ".." / "Nimble-Tasks", dir / "submodules" / "Nimble-Tasks"]:
    if dirExists(d / "src"):
      return d / "src"
  result = ""

proc tasksOf*(dir: string, files: seq[string]): tuple[known: bool, names: HashSet[string]]
    {.role: truthBuilder, tag: "ready".} =
  ## Every name `nimble <name>` answers to here. known: false when the repo uses
  ## the shared tasks and they are not on this machine; then nobody can tell.
  var
    own: string = ""
    shared: string = sharedFolder(dir)
  result = (known: true, names: toHashSet(nimbleOwn))
  for p in files:
    if '/' notin p and extensionOf(p) in ["nimble", "nims"]:
      own.add(readSmall(dir, p) & "\n")
  tasksIn(own, "task ", result.names)
  if "nimbleTasks" notin own:
    return
  result.known = shared.len > 0
  if shared.len == 0:
    return
  for p in walkDirRec(shared):
    if p.endsWith(".nims"):
      tasksIn(readFile(p), "sharedTask ", result.names)
      tasksIn(readFile(p), "task ", result.names)

proc commandsIn*(line: string): seq[string] {.role: parser, tag: "ready".} =
  ## line: one line of a document. The x of every `nimble x` that is written as a
  ## command: behind a `, a $ or at the start of the line. "The nimble file" is none.
  var
    at: int = line.find("nimble ")
    name: string = ""
    before: string = ""
  result = @[]
  while at >= 0:
    before = line[0 ..< at].strip()
    name = wordFrom(line, at + 7)
    if name.len > 0 and (before.len == 0 or before[^1] in {'`', '$', '&', ';'}):
      result.add(name)
    at = line.find("nimble ", at + 7)

proc commandFinds(p, text: string, names: HashSet[string], S: var seq[ReadyFind])
    {.role: actor, tag: "ready".} =
  ## p: a document   text: what it says   names: `tasksOf`.
  ## Only what stands in a code box or between ` is a command; a line that goes
  ## to another folder first speaks of another repository.
  var
    n: int = 0
    inBox: bool = false
  for line in text.splitLines():
    n = n + 1
    if line.strip().startsWith("```"):
      inBox = not inBox
    if (not inBox and '`' notin line) or "cd " in line or allowMarker in line:
      continue
    for c in commandsIn(line):
      if plainName(c) notin names:
        S.add(ReadyFind(kind: rdCommand, path: p, line: n,
          detail: "`nimble " & c & "`: no such task"))

# ---- LINK ---------------------------------------------------------------------------

proc linksIn*(line: string): seq[string] {.role: parser, tag: "ready".} =
  ## line: one line of a document. Where its [text](target) links point, those
  ## that name a file of the repository.
  var
    at: int = line.find("](")
    stop: int = 0
    t: string = ""
  result = @[]
  while at >= 0:
    stop = line.find(')', at)
    if stop < 0:
      return
    t = line[at + 2 ..< stop].strip(chars = {'<', '>', ' '}).split(' ')[0].split('#')[0]
    if t.len > 0 and ':' notin t and not t.startsWith("submodules/"):
      result.add(t.replace("%20", " "))
    at = line.find("](", stop)

proc linkFinds(dir, p, text: string, S: var seq[ReadyFind]) {.role: actor, tag: "ready".} =
  ## p: a document   text: what it says.
  var
    n: int = 0
    base: string = parentDir(dir / p)
    inBox: bool = false
  for line in text.splitLines():
    n = n + 1
    if line.strip().startsWith("```"):
      inBox = not inBox
    if inBox or allowMarker in line:
      continue
    for t in linksIn(withoutCode(line)):
      if not (fileExists(base / t) or dirExists(base / t) or
          (t.startsWith("/") and fileExists(dir / t))):
        S.add(ReadyFind(kind: rdLink, path: p, line: n, detail: t & " is not there"))

proc documentFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## README, CONTRIBUTING and docs/: do their commands and links still hold?
  var
    tasks: tuple[known: bool, names: HashSet[string]] = tasksOf(dir, files)
    text: string = ""
  for p in files:
    if extensionOf(p) != "md" or ('/' in p and not p.startsWith("docs/")):
      continue
    text = readSmall(dir, p)
    if tasks.known:
      commandFinds(p, text, tasks.names, S)
    linkFinds(dir, p, text, S)

# ---- DOCS ------------------------------------------------------------------------------

proc toldBy(files: seq[string], words: string): bool {.role: parser, tag: "ready".} =
  ## words: `a|b|c`. Whether a document or folder below docs/ has one in its name.
  result = false
  for p in files:
    for w in words.split('|'):
      if p.startsWith("docs/") and w in p.toLowerAscii():
        return true

proc docFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## What PROJECTS.md, "Production Readiness", asks for and is not there.
  var
    missing: seq[string] = @[]
    readme: string = readSmall(dir, "README.md").toLowerAscii()
  for row in docSubjects:
    if not toldBy(files, row[1]):
      missing.add(row[0])
  if missing.len > 0:
    S.add(ReadyFind(kind: rdDocs, path: "docs/", detail: "no document about " & missing.join(", ")))
  if "CONTRIBUTING.md" notin files:
    S.add(ReadyFind(kind: rdDocs, path: "CONTRIBUTING.md", detail: "is missing"))
  if "configs/default.toml" notin files:
    S.add(ReadyFind(kind: rdDocs, path: "configs/default.toml",
      detail: "is missing: nobody can see what may be changed"))
  if readme.len > 0 and "config" notin readme:
    S.add(ReadyFind(kind: rdDocs, path: "README.md", detail: "does not say where the settings are"))
  if readme.len > 0 and "convention" notin readme:
    S.add(ReadyFind(kind: rdDocs, path: "README.md", detail: "has no short version of the conventions at its end"))

# ---- VERSION and DEBUG --------------------------------------------------------------------

proc versionFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## configs/default.toml holds the version. A typed copy in the .nimble file or
  ## below nix/ goes out of date on the first release.
  var
    said: string = settingOf(readSmall(dir, "configs/default.toml"), "project", "version")
    t: string = ""
    n: int = 0
  if said.len == 0:
    return
  for p in files:
    if not (p.endsWith(".nimble") and '/' notin p) and
        not (p.startsWith("nix/") and p.endsWith(".nix")):
      continue
    n = 0
    for line in readSmall(dir, p).splitLines():
      n = n + 1
      t = line.strip()
      if t.split('=')[0].strip() == "version" and t.count('"') == 2 and
          t.split('=', maxsplit = 1)[1].strip().startsWith('"'):
        S.add(ReadyFind(kind: rdVersion, path: p, line: n, detail: "types " &
          t.split('"')[1] & "; configs/default.toml says " & said))

proc debugFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## What a person puts in to look at something, and forgets.
  var
    n: int = 0
    t: string = ""
  for p in files:
    if not p.startsWith("src/") or extensionOf(p) != "nim":
      continue
    n = 0
    for line in readSmall(dir, p).splitLines():
      n = n + 1
      t = line.strip()
      if t.startsWith("debugEcho") or t == "when false:":
        S.add(ReadyFind(kind: rdDebug, path: p, line: n, detail: t[0 ..< min(t.len, 60)]))

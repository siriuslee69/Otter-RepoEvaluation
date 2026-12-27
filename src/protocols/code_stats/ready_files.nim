## ==============================================================
## | ready_files.nim  <-  what a repository hands out with itself |
## |------------------------------------------------------------|
## | Everything git tracks is what a stranger gets. So the list  |
## | of tracked files is the only thing walked here, never the   |
## | folder: an ignored build folder harms nobody.               |
## |                                                             |
## |   PERSONAL      a home folder, an address, this machine's   |
## |                 own folders                                 |
## |   PRIVATE FILE  a private key, a .env, a database, a log    |
## |   LICENCE       none, two, or another than default.toml says|
## |   THIRD PARTY   somebody else's work without its licence    |
## |   BUILD FILE    compiler output that was committed          |
## |   DEPENDENCY    a neighbour folder needed, but not pinned   |
## ==============================================================

import std/[algorithm, os, sets, strutils, tables]

import runePragmas

import ../fylgia_threads
import ../repo_graph/io_utils
import ./ready_types
import ./secret_words
import ./secrets

const
  maxRead*: int = 2_000_000
    ## Larger files are data; no line of them was typed.
  textExts: array[20, string] = ["nix", "yml", "yaml", "xml", "txt", "kt",
    "kts", "gradle", "service", "desktop", "nims", "nimble", "cfg", "ini",
    "conf", "properties", "java", "rs", "tex", "svg"]
    ## Read besides `sourceExts` of io_utils.
  buildExts: array[14, string] = ["exe", "o", "obj", "so", "dll", "dylib", "a",
    "lib", "pyc", "class", "apk", "aab", "pdb", "stackdump"]
  buildFolders: array[4, string] = ["build", "builds", "dist", "bin"]
  otherFolders: array[5, string] = ["third_party", "third-party", "thirdparty",
    "vendor", "vendored"]
  privateExts: array[10, string] = ["p12", "pfx", "jks", "keystore", "kdbx",
    "sqlite", "sqlite3", "db", "log", "netrc"]
  privateNames: array[7, string] = [".env", ".netrc", "id_rsa", "id_ed25519",
    "id_ecdsa", "credentials.json", "userconfig.toml"]
  fontExts: array[4, string] = ["ttf", "otf", "woff", "woff2"]
  ignoreSamples: array[4, string] = ["build/x", "nimcache/x", "x.exe",
    "x.trash"]
    ## Made-up paths every .gitignore should refuse.
  licenceTexts: array[7, (string, string)] = [
    ("free and unencumbered software", "unlicense"),
    ("permission is hereby granted, free of charge", "mit"),
    ("apache license", "apache"), ("mozilla public license", "mpl"),
    ("gnu affero general public", "agpl"), ("gnu lesser general", "lgpl"),
    ("gnu general public license", "gpl")]
    ## A piece of the text, and the word its short name holds.

proc gitText*(dir, args: string): string {.role: dataFetcher, risk: rkLow, tag: "ready".} =
  ## dir: a repository   args: what git is asked, quoted already.
  ## What it answered, "" when it refused.
  var
    got: tuple[output: string, exitCode: int] = (output: "", exitCode: 0)
  result = ""
  try:
    got = execCmdShared("git -C " & quoteShell(dir) & " " & args)
  except OSError, IOError:
    return
  if got.exitCode == 0:
    result = got.output

proc trackedFiles*(dir: string): seq[string] {.role: dataFetcher, tag: "ready".} =
  ## dir: a repository. Every file git tracks, from the root, that still exists.
  result = @[]
  for p in gitText(dir, "ls-files -z").split('\0'):
    if p.len > 0 and fileExists(dir / p):
      result.add(p)

proc readSmall*(dir, path: string): string {.role: dataFetcher, input: thirdParty,
    tag: "ready".} =
  ## A text file of at most `maxRead` bytes, "" for everything else.
  result = ""
  try:
    if getFileSize(dir / path) > maxRead:
      return
    result = readFile(dir / path)
  except OSError, IOError:
    return ""
  if '\0' in result:
    result = ""

proc isText*(path: string): bool {.role: parser, tag: "ready".} =
  ## path: from the root. Whether a person writes files of this kind.
  var
    ext: string = extensionOf(path)
  result = ext in sourceExts or ext in textExts

proc isOthers*(path: string): bool {.role: parser, tag: "ready".} =
  ## path: from the root. Somebody else's work, or a licence that names people
  ## on purpose.
  var
    low: string = path.toLowerAscii()
    name: string = extractFilename(low)
  for part in low.split('/'):
    if part in otherFolders:
      return true
  result = name.startsWith("license") or name.startsWith("licence") or
    name.startsWith("unlicense") or name.startsWith("copying") or
    name.startsWith("notice") or name.startsWith("third_party") or
    name.startsWith("authors") or name.startsWith("ofl")

proc buildGroup*(path: string): string {.role: parser, tag: "ready".} =
  ## path: from the root. The folder or the ending that says "a compiler made
  ## this", or "".
  var
    parts: seq[string] = path.toLowerAscii().split('/')
  result = ""
  for i in 0 ..< parts.high:
    if "nimcache" in parts[i] or parts[i] == "__pycache__" or parts[i] == "node_modules":
      return path.split('/')[0 .. i].join("/") & "/"
  if parts.len > 1 and parts[0] in buildFolders:
    return parts[0] & "/"
  if extensionOf(path) in buildExts:
    result = "*." & extensionOf(path)

# ---- PERSONAL ----------------------------------------------------------------

proc machineFolder*(dir: string): string {.role: parser, tag: "ready".} =
  ## dir: the repository. The folder all projects of this machine lie in, such as
  ## /srv/code. "" when it is too short to belong to one machine only.
  result = normalizeSlashes(parentDir(normalizedPath(absolutePath(dir))))
  if result.count('/') < 2:
    result = ""

proc isService(line: string): bool {.role: parser, tag: "ready".} =
  ## line: a line with an address in it. git@github.com and noreply@... are
  ## machines, and `this@Screen.toInt()` is a label of Kotlin, not people.
  result = "git@" in line or "noreply@" in line or "no-reply@" in line or
    "this@" in line or "return@" in line or "super@" in line

proc personalLine*(line, folder, login: string): string {.role: parser, tag: "ready".} =
  ## line: one line   folder: `machineFolder`   login: who is logged in here.
  ## What is personal about it, in words that do not repeat it, or "".
  var
    S: seq[SecretFind] = @[]
  result = ""
  if allowMarker in line:
    return
  if folder.len > 0 and folder in line.replace('\\', '/'):
    return "the folder the projects lie in on this machine"
  if login.len >= 4 and ("/home/" & login) in line:
    return "the home folder of whoever is logged in here"
  scanLine(line, "", "", 1, S)
  for row in S:
    if row.kind == "user path":
      return "a home folder with a name in it (" & row.preview & ")"
    if row.kind == "email" and not isService(line):
      return "an email address (" & row.preview & ")"

proc personalFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## Every tracked text file, line by line; the first three places of each file.
  var
    folder: string = machineFolder(dir)
    login: string = getEnv("USER", getEnv("USERNAME"))
    why: string = ""
    n: int = 0
    hits: int = 0
  for p in files:
    if not isText(p) or isOthers(p) or sampleFile(p) or buildGroup(p).len > 0:
      continue
    n = 0
    hits = 0
    for line in readSmall(dir, p).splitLines():
      n = n + 1
      why = personalLine(line, folder, login)
      hits = hits + ord(why.len > 0)
      if why.len > 0 and hits <= 3:
        S.add(ReadyFind(kind: rdPersonal, path: p, line: n, detail: why))

# ---- PRIVATE FILE --------------------------------------------------------------

proc privateReason*(path, text: string): string {.role: parser, tag: "ready".} =
  ## path: from the root   text: what the file holds ("" when it is no text).
  ## Why nobody else should get it, or "".
  var
    name: string = extractFilename(path).toLowerAscii()
    ext: string = extensionOf(path)
  result = ""
  if ext in ["pem", "key"] and "PRIVATE KEY" in text:
    return "a private key"
  if name in privateNames or (name.startsWith(".env.") and
      not name.contains("example") and not name.contains("template")):
    return "settings or keys of one person"
  if ext in privateExts:
    return "a store or a log of one machine (." & ext & ")"

proc privateFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  var
    why: string = ""
  for p in files:
    if sampleFile(p) or isOthers(p):
      continue
    why = privateReason(p, (if extensionOf(p) in ["pem", "key"]: readSmall(dir, p) else: ""))
    if why.len > 0:
      S.add(ReadyFind(kind: rdPrivateFile, path: p, detail: why))

# ---- BUILD FILE ------------------------------------------------------------------

proc startsLikeProgram(dir, path: string): bool {.role: dataFetcher, tag: "ready".} =
  ## A file without an ending whose first bytes are a program's (ELF).
  var
    f: File = nil
    head: array[4, char] = ['\0', '\0', '\0', '\0']
  result = false
  if '.' in extractFilename(path) or not open(f, dir / path):
    return
  result = f.readChars(head) == 4 and head == ['\x7f', 'E', 'L', 'F']
  close(f)

proc buildFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## One find per folder or ending, with the number of files behind it.
  var
    groups: OrderedTable[string, seq[string]] = initOrderedTable[string, seq[string]]()
    key: string = ""
    refused: HashSet[string] = initHashSet[string]()
    open: seq[string] = @[]
  for p in files:
    if isOthers(p):
      continue
    key = buildGroup(p)
    if key.len == 0 and startsLikeProgram(dir, p):
      key = "a compiled program"
    if key.len > 0:
      groups.mgetOrPut(key, @[]).add(p)
  for name, P in groups.pairs:
    S.add(ReadyFind(kind: rdBuildFile, path: P[0],
      detail: $P.len & " tracked file(s) of " & name))
  refused = toHashSet(gitText(dir, "check-ignore --no-index " &
    ignoreSamples.join(" ")).splitLines())
  for p in ignoreSamples:
    if p notin refused:
      open.add(p.replace("/x", "/").replace("x.", "*."))
  if open.len > 0:
    S.add(ReadyFind(kind: rdBuildFile, path: ".gitignore",
      detail: "does not refuse " & open.join(", ")))

# ---- LICENCE and THIRD PARTY -------------------------------------------------------

proc licenceKind*(text: string): string {.role: parser, tag: "ready".} =
  ## text: a licence. The word its short name holds ("mit"), "" when unknown.
  ## The name that stands FIRST counts: the GPL speaks of the Affero GPL further down.
  var
    low: string = text.toLowerAscii().splitWhitespace().join(" ")
    first: int = low.len
    at: int = 0
  result = ""
  for row in licenceTexts:
    at = low.find(row[0])
    if at >= 0 and at < first:
      first = at
      result = row[1]

proc settingOf*(text, section, name: string): string {.role: parser, tag: "ready".} =
  ## text: a .toml file. The quoted value of `name` below `[section]`, or "".
  var
    here: string = ""
    t: string = ""
  result = ""
  for line in text.splitLines():
    t = line.strip()
    if t.startsWith("[") and t.endsWith("]"):
      here = t.strip(chars = {'[', ']'})
    if here == section and t.split('=')[0].strip() == name and t.count('"') >= 2:
      return t.split('"')[1]

proc untrackedLicence(dir: string): string {.role: dataFetcher, tag: "ready".} =
  ## What to say when git tracks no licence: there may be one that was never added.
  result = "no licence at the root: nobody may use this"
  for p in walkDir(dir, relative = true):
    if p.kind == pcFile and isOthers(p.path) and "licen" in p.path.toLowerAscii():
      return p.path & " is there, but git does not track it"

proc licenceFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## The licence at the root, against the one configs/default.toml names.
  var
    found: seq[string] = @[]
    said: string = settingOf(readSmall(dir, "configs/default.toml"), "project",
      "license").toLowerAscii()
    kind: string = ""
  for p in files:
    if '/' notin p and isOthers(p) and not p.toLowerAscii().startsWith("notice") and
        not p.toLowerAscii().startsWith("third_party"):
      found.add(p)
  if found.len == 0:
    S.add(ReadyFind(kind: rdLicence, detail: untrackedLicence(dir)))
    return
  if found.len > 1:
    S.add(ReadyFind(kind: rdLicence, path: found[1],
      detail: "a second licence beside " & found[0] & "; which one holds?"))
  kind = licenceKind(readSmall(dir, found[0]))
  if kind.len > 0 and said.len > 0 and kind notin said:
    S.add(ReadyFind(kind: rdLicence, path: "configs/default.toml",
      detail: "says \"" & said & "\", but " & found[0] & " holds the text of " & kind))

proc besideAbove(path, folder: string): bool {.role: parser, tag: "ready".} =
  ## path: a file   folder: with its last slash. Whether the file lies in a folder
  ## that holds this one, the root left out: fonts/mono/OFL.txt speaks for
  ## fonts/mono/variable/ too, the repository's own licence does not.
  var
    at: int = path.rfind('/')
  result = at > 0 and folder.startsWith(path[0 .. at])

proc hasLicence(files: seq[string], folder: string): bool {.role: parser, tag: "ready".} =
  ## folder: with its last slash. Whether a licence stands anywhere below it.
  var
    name: string = ""
  result = false
  for p in files:
    name = extractFilename(p).toLowerAscii()
    if (p.startsWith(folder) or besideAbove(p, folder)) and (name.startsWith("licen") or
        name.startsWith("copying") or name.startsWith("unlicen") or
        name.startsWith("ofl") or name.startsWith("notice")):
      return true

proc foreignUnits*(files: seq[string]): seq[string] {.role: parser, tag: "ready".} =
  ## files: all tracked. The folders that hold one foreign work each:
  ## `third_party/harfbuzz/`, and every folder with a font in it.
  var
    seen: HashSet[string] = initHashSet[string]()
    parts: seq[string] = @[]
    unit: string = ""
  result = @[]
  for p in files:
    parts = p.split('/')
    unit = ""
    for i in 0 ..< parts.high - 1:
      if unit.len == 0 and parts[i].toLowerAscii() in otherFolders:
        unit = parts[0 .. i + 1].join("/") & "/"
    if unit.len == 0 and parts.len > 1 and extensionOf(p) in fontExts:
      unit = parts[0 ..< parts.high].join("/") & "/"
    if unit.len > 0 and not seen.containsOrIncl(unit):
      result.add(unit)
  result.sort()

proc ownerOf*(url: string): string {.role: parser, tag: "ready".} =
  ## url: https://github.com/anna/thing.git or git@github.com:anna/thing. -> anna.
  ## "" for a relative address: that is the owner's own neighbour.
  var
    parts: seq[string] = url.replace(':', '/').strip(chars = {'/', ' '}).split('/')
  result = ""
  if url.startsWith(".") or parts.len < 3:
    return
  result = parts[^2].toLowerAscii()

proc submodulesOf*(dir: string): seq[tuple[path, url: string]] {.role: dataFetcher,
    tag: "ready".} =
  ## What .gitmodules lists.
  var
    t: string = ""
  result = @[]
  for line in readSmall(dir, ".gitmodules").splitLines():
    t = line.strip()
    if t.startsWith("[submodule"):
      result.add((path: "", url: ""))
    if result.len > 0 and t.startsWith("path") and '=' in t:
      result[^1].path = t.split('=', maxsplit = 1)[1].strip()
    if result.len > 0 and t.startsWith("url") and '=' in t:
      result[^1].url = t.split('=', maxsplit = 1)[1].strip()

proc thirdPartyFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## Every foreign folder and foreign submodule needs its licence: beside it, or
  ## named in THIRD_PARTY*, NOTICE* or a licences file.
  var
    named: string = ""
    own: string = ownerOf(gitText(dir, "remote get-url origin").strip())
    unit: string = ""
    low: string = ""
  for p in files:
    low = extractFilename(p).toLowerAscii()
    if low.startsWith("third") or low.startsWith("notice") or "licenses" in low:
      named.add(readSmall(dir, p).toLowerAscii())
  for u in foreignUnits(files):
    unit = u[0 ..< u.high].split('/')[^1].toLowerAscii()
    if not hasLicence(files, u) and u.toLowerAscii() notin named and
        not (unit.len > 5 and unit in named):
      S.add(ReadyFind(kind: rdThirdParty, path: u, detail: "no licence in it, and no THIRD_PARTY file names it"))
  for m in submodulesOf(dir):
    unit = m.url.strip(chars = {'/'}).split('/')[^1].toLowerAscii().replace(".git", "")
    if own.len > 0 and ownerOf(m.url).len > 0 and ownerOf(m.url) != own and unit notin named:
      S.add(ReadyFind(kind: rdThirdParty, path: m.path,
        detail: "a submodule of " & ownerOf(m.url) & " that no THIRD_PARTY file names"))

# ---- DEPENDENCY ----------------------------------------------------------------------

proc neighboursNamed*(text: string): seq[string] {.role: parser, tag: "ready".} =
  ## text: a build file. The names behind every `../Name/`: folders it expects
  ## beside the repository.
  var
    at: int = text.find("../")
    name: string = ""
    i: int = 0
  result = @[]
  while at >= 0:
    name = ""
    i = at + 3
    while i < text.len and (text[i].isAlphaNumeric() or text[i] in {'-', '_'}):
      name.add(text[i])
      i = i + 1
    if name.len > 2 and name[0].isUpperAscii() and i < text.len and
        text[i] in {'/', '"'} and name notin result:
      result.add(name)
    at = text.find("../", at + 3)

proc dependencyFinds*(dir: string, files: seq[string], S: var seq[ReadyFind])
    {.role: orchestrator, tag: "ready".} =
  ## A fresh clone has no neighbours. What the build files expect beside the
  ## repository must also be pinned below submodules/.
  var
    pinned: HashSet[string] = initHashSet[string]()
    own: string = extractFilename(normalizedPath(absolutePath(dir)))
  for m in submodulesOf(dir):
    pinned.incl(extractFilename(m.path).toLowerAscii())
    if m.url.startsWith("/") or m.url.startsWith("file:"):
      S.add(ReadyFind(kind: rdDependency, path: ".gitmodules",
        detail: m.path & " is fetched from a folder of this machine"))
  for p in files:
    if '/' in p or extensionOf(p) notin ["nims", "nimble", "cfg"]:
      continue
    for name in neighboursNamed(readSmall(dir, p)):
      if name.toLowerAscii() notin pinned and name != own:
        S.add(ReadyFind(kind: rdDependency, path: p,
          detail: "looks for ../" & name & ", which is no submodule: a fresh clone lacks it"))

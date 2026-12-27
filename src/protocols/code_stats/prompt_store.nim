## ==============================================================
## | prompt_store.nim  <-  the original, kept outside every repo |
## |------------------------------------------------------------|
## | A note should not hold the user's own words. But the words  |
## | are worth something: with them another agent can be given   |
## | the same task, and its work laid beside the first one's.    |
## |                                                             |
## |   note in the repo         the store (this machine only)    |
## |   Asked (p-1f0c9a3e55):    {"id": "p-1f0c9a3e55",           |
## |   one list instead    ◄──►  "text": "make it so that ...",  |
## |   of three                  "before": the tree at the start,|
## |                             "after":  the tree with the work}|
## |                                                             |
## | One file per repository, one line per prompt (JSON Lines).  |
## | The folder is ~/.local/share/otter/prompts, readable by its |
## | owner only; OTTER_PROMPTS names another. A folder inside    |
## | the measured repository is refused: there it would be       |
## | committed one day.                                          |
## ==============================================================

import std/[json, os, strutils, tables, times]

import runePragmas

import ../repo_graph/io_utils
import ./ready_files
import ./ready_types

type
  KeptPrompt* {.role: preparedData, tag: "ready".} = object
    ## One original.
    ##
    ##   before  the commit to start from when the task is given again
    ##   after   the commit that first held the text, which is mostly the one
    ##           that holds the work. "" when the text never reached a commit;
    ##           then the work is whatever followed `before`.
    id*, repo*, path*, heading*, text*: string
    before*, after*, day*, keptOn*: string
    line*: int

proc promptId*(text: string): string {.role: MetaRole.math, tag: "ready".} =
  ## text: a prompt. A short name computed from its words alone, so the same
  ## prompt has the same name wherever it stands and however its lines are broken.
  ## (FNV-1a, 64 bits, the first ten hex digits. It hides nothing: whoever has the
  ## text can compute it.)
  var
    h: uint64 = 14695981039346656037'u64
  for ch in text.toLowerAscii().splitWhitespace().join(" "):
    h = (h xor uint64(ord(ch))) * 1099511628211'u64
  result = "p-" & toHex(h)[0 ..< 10].toLowerAscii()

proc storeFolder*(): string {.role: dataFetcher, tag: "ready".} =
  ## Where the originals lie on this machine.
  result = getEnv("OTTER_PROMPTS")
  if result.len == 0:
    result = getDataDir() / "otter" / "prompts"
  result = normalizedPath(absolutePath(result))

proc fileNameOf*(s: string): string {.role: sanitizer, tag: "ready".} =
  ## s: an address or a folder. Its last part, with only letters, digits and - _ .
  ## left and no dot in front, so that it can be a file's name. May be "".
  var
    t: string = s.strip(chars = {'/', '\\', ' ', '\n', '\r'}).multiReplace((":", "/"), ("\\", "/")).split('/')[^1]
  result = ""
  t.removeSuffix(".git")
  for ch in t:
    result.add(if ch.isAlphaNumeric() or ch in {'-', '_', '.'}: ch else: '_')
  result = result.strip(trailing = false, chars = {'.'})

proc repoName*(dir: string): string {.role: parser, tag: "ready".} =
  ## dir: a repository. The name in its remote address; its folder's name when it
  ## has no remote, or one that names nothing (a clone of `.`).
  result = fileNameOf(gitText(dir, "remote get-url origin"))
  if result.len == 0:
    result = fileNameOf(normalizedPath(absolutePath(dir)))
  if result.len == 0:
    result = "unnamed"

proc fromLine(line: string): tuple[ok: bool, value: KeptPrompt] {.role: sanitizer,
    input: thirdParty, tag: "ready".} =
  ## line: one line of a store file, which anybody may have edited.
  var
    j: JsonNode = nil
  result = (ok: false, value: KeptPrompt())
  try:
    j = parseJson(line)
  except ValueError, IOError, OSError:
    return
  if j.kind != JObject:
    return
  result.value = KeptPrompt(id: j{"id"}.getStr(), repo: j{"repo"}.getStr(),
    path: j{"path"}.getStr(), heading: j{"heading"}.getStr(),
    text: j{"text"}.getStr(), before: j{"before"}.getStr(),
    after: j{"after"}.getStr(), day: j{"day"}.getStr(),
    keptOn: j{"keptOn"}.getStr(), line: j{"line"}.getInt())
  result.ok = result.value.id.len > 0 and result.value.text.len > 0

proc promptJson*(p: KeptPrompt): JsonNode {.role: dataWriter, tag: "ready".} =
  ## p: one original, as it stands in the store.
  result = %*{"id": p.id, "repo": p.repo, "path": p.path, "line": p.line,
    "heading": p.heading, "text": p.text, "before": p.before, "after": p.after,
    "day": p.day, "keptOn": p.keptOn}

proc keptIn*(file: string): OrderedTable[string, KeptPrompt] {.role: dataFetcher,
    tag: "ready".} =
  ## file: one store file. Its prompts by id. A line that cannot be read is passed over.
  var
    got: tuple[ok: bool, value: KeptPrompt] = (ok: false, value: KeptPrompt())
  result = initOrderedTable[string, KeptPrompt]()
  for line in readLinesSafe(file):
    got = fromLine(line)
    if got.ok:
      result[got.value.id] = got.value

proc storeFile*(repo: string): string {.role: helper, tag: "ready".} =
  ## repo: `repoName`.
  result = storeFolder() / (repo & ".jsonl")

proc keptPrompts*(repo: string = ""): seq[KeptPrompt] {.role: dataFetcher, tag: "ready".} =
  ## repo: one repository's name, or "" for all of them.
  result = @[]
  for file in walkFiles(storeFolder() / "*.jsonl"):
    if repo.len > 0 and file != storeFile(repo):
      continue
    for p in keptIn(file).values:
      result.add(p)

proc snippetOf*(text, line: string): string {.role: parser, tag: "ready".} =
  ## text: a prompt, its lines joined   line: the file's line it begins on.
  ## As much of its beginning as stands on that line, for git to look for.
  var
    n: int = min(text.len, line.len)
  while n > 0 and text[0 ..< n] notin line:
    n = n - 1
  result = text[0 ..< n].strip()

proc placeInHistory(dir: string, f: WordsFind): tuple[before, after, day: string]
    {.role: dataFetcher, tag: "ready".} =
  ## f: a find. The first commit that held its text, and the one before it. A text
  ## that was never committed starts from the commit that is checked out now.
  var
    L: seq[string] = readSmall(dir, f.path).splitLines()
    piece: string = ""
    first: seq[string] = @[]
  result = (before: gitText(dir, "rev-parse HEAD").strip(), after: "",
    day: now().format("yyyy-MM-dd"))
  if f.line >= 1 and f.line <= L.len:
    piece = snippetOf(f.text, L[f.line - 1])
  if piece.len < 8:
    return
  first = gitText(dir, "log --reverse --format=%H%x20%cs -S" & quoteShell(piece) &
    " -- " & quoteShell("*" & splitFile(f.path).ext)).splitLines()
  if first.len == 0 or first[0].split(' ').len != 2:
    return
  result.after = first[0].split(' ')[0]
  result.day = first[0].split(' ')[1]
  result.before = gitText(dir, "rev-parse --verify --quiet " & result.after & "^").strip()

proc folderRefused*(store, dir: string): bool {.role: parser, tag: "ready".} =
  ## Whether the store would lie inside the repository itself.
  var
    root: string = normalizedPath(absolutePath(dir))
  result = store == root or store.startsWith(root & DirSep)

proc appendPrivately(file, text: string): string {.role: dataWriter, risk: rkLow,
    tag: "ready".} =
  ## Adds text to a file only its owner can read. Hands back what went wrong as text.
  var
    f: File = nil
  result = ""
  try:
    createDir(parentDir(file))
    setFilePermissions(parentDir(file), {fpUserRead, fpUserWrite, fpUserExec})
    f = open(file, fmAppend)
    defer: f.close()
    setFilePermissions(file, {fpUserRead, fpUserWrite})
    f.write(text)
  except OSError, IOError:
    result = getCurrentExceptionMsg()

proc keepPrompts*(dir: string, F: seq[WordsFind]):
    tuple[ok: bool, added: seq[KeptPrompt], known: int, err: string]
    {.role: orchestrator, tag: "ready".} =
  ## dir: the repository   F: the finds whose originals are to be kept.
  ## Each goes into the store once; a second call adds nothing.
  var
    repo: string = repoName(dir)
    have: OrderedTable[string, KeptPrompt] = initOrderedTable[string, KeptPrompt]()
    p: KeptPrompt = KeptPrompt()
    at: tuple[before, after, day: string] = (before: "", after: "", day: "")
    text: string = ""
  result = (ok: false, added: @[], known: 0, err: "")
  if folderRefused(storeFolder(), dir):
    result.err = "the store " & storeFolder() & " lies inside the repository; set OTTER_PROMPTS to a folder outside"
    return
  have = keptIn(storeFile(repo))
  for f in F:
    if have.hasKey(promptId(f.text)):
      result.known = result.known + 1
      continue
    at = placeInHistory(dir, f)
    p = KeptPrompt(id: promptId(f.text), repo: repo, path: f.path, line: f.line,
      heading: f.heading, text: f.text, before: at.before, after: at.after,
      day: at.day, keptOn: now().format("yyyy-MM-dd"))
    have[p.id] = p
    result.added.add(p)
    text.add($promptJson(p) & "\n")
  if text.len > 0:
    result.err = appendPrivately(storeFile(repo), text)
  result.ok = result.err.len == 0

proc promptLines*(p: KeptPrompt): seq[string] {.role: dataWriter, tag: "ready".} =
  ## p: one original, for a person: the text, and how to give the task again.
  result = @[p.id & "  " & p.repo & "  " & p.day,
    "from    " & p.path & ":" & $p.line,
    "under   " & p.heading, "", p.text, ""]
  if p.before.len > 0:
    result.add("start   git worktree add ../" & p.repo & "-" & p.id & " " & p.before)
  if p.before.len > 0 and p.after.len > 0:
    result.add("compare git diff " & p.before[0 ..< min(12, p.before.len)] & " " &
      p.after[0 ..< min(12, p.after.len)])
  if p.after.len == 0:
    result.add("compare the commits that followed; the text itself was never committed")

## ==============================================================
## | neighbours.nim  <-  does the repository next door call it?  |
## |------------------------------------------------------------|
## | A library's routines are called by other repositories. When  |
## | those stand in the same folder, their calls can be read, so  |
## | "nothing calls this" need not be a guess:                    |
## |                                                             |
## |   CodingMain/                                                |
## |     Geist-Database/       the one being measured             |
## |     Nebel-.../            .gitmodules or config.nims names it  |
## |       src/*.nim           <- read                            |
## |     Atlas-.../            does not name it: not read         |
## ==============================================================

import std/[os, sets, strutils]

import ../repo_graph/io_utils
import runePragmas

const
  nameChars = {'a' .. 'z', 'A' .. 'Z', '0' .. '9', '_'}
  wirings: array[2, string] = [".gitmodules", "config.nims"]
    ## where a repository says what it is built on
  readFolders: array[3, string] = ["src", "examples", "evaluation"]

proc usersOf*(dir: string): seq[string] {.role: dataFetcher, input: thirdParty,
    tag: "stats".} =
  ## dir: a repository. The folders beside it that say they are built on it.
  var
    name: string = lastPathPart(dir.strip(leading = false, chars = {'/', '\\'}))
    text: string = ""
  for kind, path in walkDir(parentDir(dir)):
    if kind != pcDir or lastPathPart(path) == name:
      continue
    text = ""
    for file in wirings:
      text.add(readLinesSafe(path / file).join("\n") & "\n")
    if ("/" & name) in text or ("\"" & name & "\"") in text:
      result.add(path)

proc addWords(lines: seq[string], wanted: HashSet[string], S: var HashSet[string]) {.
    role: truthBuilder, tag: "stats".} =
  ## lines: one file. wanted: lowered names. S: those of them it mentions in code.
  var
    i: int = 0
    a: int = 0
    word: string = ""
  for line in lines:
    if line.strip().startsWith("#"):
      continue
    i = 0
    while i < line.len:
      a = i
      while i < line.len and line[i] in nameChars:
        i = i + 1
      word = line[a ..< i].toLowerAscii()
      if word in wanted:
        S.incl(word)
      i = i + 1

proc namesUsedBeside*(dir: string, wanted: HashSet[string]): HashSet[string] {.
    role: orchestrator, input: thirdParty, tag: "stats".} =
  ## dir: a repository. wanted: names of its routines, lowered. Those that some
  ## repository built on it mentions. A name two repositories both made up counts as
  ## used: said too little rather than something false.
  if wanted.len == 0:
    return
  for repo in usersOf(dir):
    for folder in readFolders:
      if not dirExists(repo / folder):
        continue
      for path in listNimFiles(repo / folder, b = true):
        addWords(readLinesSafe(path), wanted, result)

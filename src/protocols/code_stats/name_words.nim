## ==============================================================
## | name_words.nim  <-  which words names are made of            |
## |------------------------------------------------------------|
## | Counts the words in every type name, field name and routine |
## | name of the repositories given, and says which kin group    |
## | (word_kin.nim) each word belongs to. This is how the kin    |
## | table was made, and how it is kept up to date:              |
## |                                                             |
## |   otter-repo-graph words ../*/            the top words     |
## |   otter-repo-graph words ../*/ --unknown  frequent words in |
## |                                           no group yet      |
## ==============================================================

import std/[algorithm, os, strutils, tables]

import ./inventory
import ./kinds
import ./type_decls
import ./word_kin
import ../fylgia_threads
import ../repo_graph/io_utils
import runePragmas

type
  WordCount* {.role: preparedData, tag: "stats".} = object
    ## word: plural cut off. uses: how often. repos: in how many
    ## repositories. group: the head of its kin group, "" when none.
    word*: string
    uses*: int
    repos*: int
    group*: string

  RepoWords {.role: preparedData, tag: "stats".} = object
    ## One repository's word counts.
    counts: CountTable[string]

const
  routineHeads: array[5, string] = ["proc ", "func ", "template ",
    "iterator ", "method "]
    ## A line that starts with one of these declares a routine.

proc groupOf(w: string): string {.role: parser, tag: "stats".} =
  ## w: a word. The head of its first kin group, "" when it has none.
  var
    E: seq[KinEntry] = kinIndex.words.getOrDefault(stemOf(w))
  result = ""
  if E.len > 0:
    result = kinIndex.heads[E[0].group]

proc routineName(line: string): string {.role: parser, tag: "stats".} =
  ## line: one stripped source line. The routine it declares, "" if none.
  var
    i: int = 0
  result = ""
  for h in routineHeads:
    if line.startsWith(h):
      i = h.len
      while i < line.len and (line[i].isAlphaNumeric() or line[i] == '_'):
        result.add(line[i])
        i = i + 1
      return

proc wordsOfRepo(root: string): RepoWords {.role: dataFetcher,
    tag: "stats".} =
  ## root: a repository. The words of its source names, counted.
  var
    files: seq[string] = sourceOnly(root, listAllSourceFiles(root))
    S: TypeScan = scanTypeDecls(root, files)
    n: string = ""
  result = RepoWords(counts: initCountTable[string]())
  for d in S.decls:
    for w in nameWords(d.name):
      result.counts.inc(stemOf(w))
    for f in d.fields:
      for w in nameWords(f.name):
        result.counts.inc(stemOf(w))
  for path in files:
    for line in readLinesSafe(path):
      n = routineName(line.strip())
      for w in nameWords(n):
        result.counts.inc(stemOf(w))

proc wordCounts*(roots: seq[string]): seq[WordCount] {.role: orchestrator,
    tag: "stats".} =
  ## roots: repositories, read in parallel. Every word of two letters or
  ## more, most used first.
  var
    R: seq[RepoWords] = parallelMap(roots, wordsOfRepo)
    uses: CountTable[string] = initCountTable[string]()
    repos: CountTable[string] = initCountTable[string]()
  result = @[]
  for r in R:
    for w, n in r.counts:
      uses.inc(w, n)
      repos.inc(w)
  for w, n in uses:
    if w.len >= 2 and not w[0].isDigit():
      result.add(WordCount(word: w, uses: n, repos: repos[w],
        group: groupOf(w)))
  result.sort(proc (a, b: WordCount): int =
    result = cmp(b.uses, a.uses)
    if result == 0:
      result = cmp(a.word, b.word))

proc wordLines*(W: seq[WordCount], top: int, unknownOnly: bool):
    seq[string] {.role: helper, tag: "stats".} =
  ## W: the counts. top: how many lines. unknownOnly: only words in no
  ## kin group. One line per word: uses, repos, word, group.
  var
    n: int = 0
  result = @["WORDS - uses  repos  word  -> kin group" &
    (if unknownOnly: " (only words in no group)" else: "")]
  for w in W:
    if n >= top:
      break
    if unknownOnly and w.group.len > 0:
      continue
    result.add("  " & align($w.uses, 6) & "  " & align($w.repos, 4) & "  " &
      alignLeft(w.word, 16) & (if w.group.len > 0: "-> " & w.group else: ""))
    n = n + 1

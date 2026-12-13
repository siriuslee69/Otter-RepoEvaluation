## Neighbours <- a library's routine is used when the repository next door calls it.

import std/[os, sets, unittest]

import ../../src/protocols/code_stats/neighbours
import runePragmas

proc put(path, text: string) =
  ## path/text: one file, its folders made.
  createDir(parentDir(path))
  writeFile(path, text)

suite "neighbours":
  # {.testKind: tkRegression, covers: "usersOf|namesUsedBeside|addWords", pins: "a library's routines reported as unused while other repositories call them".}
  test "only a repository built on this one counts, and only its code":
    var
      root: string = getTempDir() / "otter_neighbours"
      used: HashSet[string] = initHashSet[string]()
    removeDir(root)
    put(root / "Lib/src/lib.nim", "proc openIt*() = discard\n")
    put(root / "App/.gitmodules", "url = https://example.org/x/Lib\n")
    put(root / "App/src/app.nim", "# closeIt is not called\nopenIt()\n")
    put(root / "App2/config.nims", "switch(\"path\", thisDir() & \"/../Lib/src\")\n")
    put(root / "Other/src/other.nim", "closeIt()\n")
    check usersOf(root / "Lib").len == 2
    used = namesUsedBeside(root / "Lib", ["openit", "closeit"].toHashSet())
    check used == ["openit"].toHashSet()
    removeDir(root)

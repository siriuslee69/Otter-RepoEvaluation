## ============================================================
## | Readiness tests                                           |
## | -> the user's words, the kept originals, and one bad and  |
## |    one good sample for every other rule of `ready`        |
## ============================================================
##
##   the cycle that matters most:
##
##   note with a quote ─► USER WORDS ─► keep ─► the original is outside
##          ▲                                   │
##          └──── reworded, with the id ◄───────┘ ─► no finding any more

import std/[json, os, osproc, random, sequtils, strutils, tables, unittest]

import otter_repo_evaluation
import ../../src/protocols/code_stats/[prompt_store, ready, ready_docs, ready_files,
  ready_types, user_words]

const
  flagged: array[13, string] = [
    "## Ports (user: \"make it so that there is one list\")",
    "Asked: \"please dont resize the menus ever\".",
    "Asked: \"baue den viewer bitte neu\", \"im eris stil\".",
    "- why: user: “maybe even with colours for each row”",
    "The user said *i want the whole bar in one colour*.",
    "Original request:\n\n> can you add a button that does this\n> and one that does not",
    "## Prompt\n\n```\nbuild me a small server that answers pings, pls\n```",
    "Asked for by the user:\n\n- \"the wheel starts fast\"\n- \"it stops too late for me\"",
    "\"i dont like the green one, make sure it goes\" - so it went.",
    "Asked: please make my bar thinner, i cant see the clock",
    "The user wants „alles auf einer Seite sehen“.",
    "Done as asked (\"put the clock on the left side\n  and keep the date\"), user: \"and keep the old one too\".",
    "Prompt: 'write me a parser that can read this'"]
    ## Somebody's own words: quotes, cursive, > blocks, code boxes, two languages.
  silent: array[12, string] = [
    "Asked: one list of ports instead of three, and a test for it.",
    "What was asked: the sync must survive a restart.",
    "The user wants the bar on the left, so the bar moved.",
    "The button says \"Measure this package now\" at the start.",
    "Asked: UI.md now has \"Continuity: nothing teleports\"; make it a check.",
    "Run `echo \"user: please make my bed\"` to see it.",
    "- `ui`: keyed lists, modal, prompt, toast and menu helpers",
    "Asked:\n\n```text\n  part    where     why\n  ------  --------  ----\n  a       b         c\n```",
    "A (username \"has to be at least four letters\") is refused.",
    "user: \"push\"",
    "Asked (p-1f0c9a3e55): menus keep their size, whatever is in them.",
    "| prompt | tokens | time |\n|---|---|---|\n| a | 12 | 3 s |"]
    ## The agent's own words, names of things, commands and tables.

proc finds(s: string): int =
  ## How many quotes a note with this text holds.
  result = userWordsIn(s, true).len

proc sh(dir, cmd: string) =
  ## Runs git in the sample repository; a failure ends the test.
  var
    got: tuple[output: string, exitCode: int] = execCmdEx("git -C " &
      quoteShell(dir) & " -c user.name=t -c user.email=t@example.org " & cmd)
  doAssert got.exitCode == 0, got.output

proc put(dir, path, text: string) =
  createDir(parentDir(dir / path))
  writeFile(dir / path, text)

proc sampleRepo(name: string): string =
  ## An empty git repository below its own workspace folder.
  result = getTempDir() / "otter-ready-tests" / name / "Demo-Repo"
  removeDir(parentDir(result))
  createDir(result)
  sh(result, "init -q .")

proc kindsOf(dir: string): seq[ReadyKind] =
  result = readyReport(dir).finds.mapIt(it.kind).deduplicate()

suite "whose words are these":
  # {.testKind: tkUnit, covers: "userWordsIn".}
  test "somebody's own words are named":
    for s in flagged:
      checkpoint(s)
      check finds(s) >= 1

  # {.testKind: tkEdgeCase, covers: "userWordsIn".}
  test "an agent's own words, titles, commands and tables are not":
    for s in silent:
      checkpoint(s)
      check finds(s) == 0

  # {.testKind: tkUnit, covers: "userWordsIn".}
  test "a quote over two lines is one find, on the line it begins on":
    var
      F: seq[WordsFind] = userWordsIn("# A\n\ntext\nuser: \"make the list\nshorter for me\"\n", true)
    check F.len == 1
    check F[0].line == 4
    check F[0].text == "make the list shorter for me"
    check F[0].heading == "A"

  # {.testKind: tkUnit, covers: "userWordsIn".}
  test "a keep mark needs a reason":
    check userWordsIn("<!-- otter: prompt keep sample for training -->\nuser: \"make it blue for me\"", true)[0].kept
    check not userWordsIn("<!-- otter: prompt keep -->\nuser: \"make it blue for me\"", true)[0].kept
    # It speaks for the block behind it, not for the whole file.
    check not userWordsIn("<!-- otter: prompt keep sample -->\nuser: \"make it blue for me\"\n\nuser: \"and make it round too\"", true)[1].kept

  # {.testKind: tkUnit, covers: "userWordsIn|commentText".}
  test "in source only comments count, and only with a speaker":
    check userWordsIn("# user: \"make sure i see all rows\"\nvar a = 1\n", false, false).len == 1
    check userWordsIn("var s = \"user: 'make sure i see all rows'\"\n", false, false).len == 0
    check userWordsIn("## the socket says \"give me these n bytes\"\n", false, false).len == 0

  # {.testKind: tkFuzz, covers: "userWordsIn|commandsIn|linksIn|settingOf|neighboursNamed".}
  test "garbage is read without a crash":
    var
      r: Rand = initRand(7)
      s: string = ""
    const
      signs: string = "\"'*_`>#-|:( )\n[]user: promt\xc3\xa4\xe2\x80\x9c\xff\x00=./~"
    for i in 0 ..< 3000:
      s = newStringOfCap(80)
      for j in 0 ..< r.rand(80):
        s.add(signs[r.rand(signs.high)])
      discard userWordsIn(s, true)
      discard userWordsIn(s, false, false)
      discard commandsIn(s)
      discard linksIn(s)
      discard settingOf(s, "project", "version")
      discard neighboursNamed(s)
      discard snippetOf(s, s)
      discard ownerOf(s)

suite "the originals":
  # {.testKind: tkUnit, covers: "promptId|snippetOf".}
  test "the id belongs to the words, not to the line breaks":
    check promptId("make it  blue\nplease") == promptId("Make it blue please")
    check promptId("make it blue") != promptId("make it red")
    check snippetOf("make it blue please", "user: \"make it blue") == "make it blue"

  # {.testKind: tkBugfix, covers: "fileNameOf|repoName", pins: "a clone of `.` got a store file without a name, and its prompts were never listed".}
  test "a store file always has a name, and never a path":
    check fileNameOf("https://github.com/anna/Demo-Repo.git\n") == "Demo-Repo"
    check fileNameOf("git@github.com:anna/Demo-Repo") == "Demo-Repo"
    check fileNameOf("/a/b/.") == ""
    check fileNameOf("..\\..") == ""
    check fileNameOf("a b;c") == "a_b_c"
    check repoName("/no/such/Folder-Name") == "Folder-Name"

  # {.testKind: tkIntegration, covers: "keepPrompts|keptPrompts|readyReport".}
  test "found, kept outside, reworded, silent":
    var
      dir: string = sampleRepo("cycle")
      store: string = parentDir(dir) / "store"
      F: seq[WordsFind] = @[]
      r: ReadyReport = ReadyReport()
      P: seq[KeptPrompt] = @[]
    putEnv("OTTER_PROMPTS", store)
    dir.put("a.txt", "1\n")
    dir.sh("add -A .")
    dir.sh("commit -qm first")
    dir.put("agents/PROGRESS.md", "# Progress\n\n## Bar\n\nAsked: \"make my bar blue please\".\n")
    dir.sh("add -A .")
    dir.sh("commit -qm second")
    r = readyReport(dir)
    check r.words.len == 1
    check r.kept == @[false]
    F = r.words
    check keepPrompts(dir, F).added.len == 1
    check keepPrompts(dir, F).known == 1        # a second time adds nothing
    P = keptPrompts("Demo-Repo")
    check P.len == 1
    check P[0].text == "make my bar blue please"
    check P[0].heading == "Bar"
    check P[0].before.len == 40 and P[0].after.len == 40
    check P[0].before != P[0].after
    check readyReport(dir).kept == @[true]
    when defined(posix):
      check getFilePermissions(storeFile("Demo-Repo")) == {fpUserRead, fpUserWrite}
    dir.put("agents/PROGRESS.md", "# Progress\n\n## Bar\n\nAsked (" & P[0].id & "): the bar gets a blue ground.\n")
    check readyReport(dir).words.len == 0

  # {.testKind: tkEdgeCase, covers: "keepPrompts".}
  test "a quote no commit holds yet starts from the commit that is out":
    var
      dir: string = sampleRepo("fresh")
    putEnv("OTTER_PROMPTS", parentDir(dir) / "store")
    dir.put("agents/PROGRESS.md", "# Progress\n")
    dir.sh("add -A .")
    dir.sh("commit -qm first")
    dir.put("agents/PROGRESS.md", "# Progress\n\nuser: \"make my bar blue please\"\n")
    discard keepPrompts(dir, readyReport(dir).words)
    check keptPrompts()[0].after == ""
    check keptPrompts()[0].before.len == 40

  # {.testKind: tkEdgeCase, covers: "folderRefused|keepPrompts".}
  test "a store inside the repository is refused":
    var
      dir: string = sampleRepo("inside")
    putEnv("OTTER_PROMPTS", dir / "agents" / "prompts")
    check not keepPrompts(dir, @[WordsFind(path: "a", line: 1, text: "make it blue for me")]).ok
    check not dirExists(dir / "agents" / "prompts")
    check not folderRefused("/a/Demo-Repo-prompts", "/a/Demo-Repo")

  # {.testKind: tkFuzz, covers: "keptIn".}
  test "a damaged store loses the damaged lines only":
    var
      file: string = getTempDir() / "otter-ready-tests" / "damaged.jsonl"
    writeFile(file, "{\"id\":\"p-1\",\"text\":\"a b c\"}\n{broken\n[]\n12\n{\"id\":5}\n\n{\"id\":\"p-2\",\"text\":\"d e f\",\"line\":\"x\"}\n")
    check keptIn(file).len == 2

suite "files and documents":
  # {.testKind: tkIntegration, covers: "readyReport".}
  test "every rule finds its bad sample":
    var
      dir: string = sampleRepo("bad")
    putEnv("OTTER_PROMPTS", parentDir(dir) / "store")
    dir.put("demo.nimble", "version = \"0.2.0\"\ntask hello, \"x\":\n  echo 1\n")
    dir.put("configs/default.toml", "[project]\nversion = \"0.1.0\"\nlicense = \"MIT\"\n")
    dir.put("config.nims", "switch(\"path\", thisDir() & \"/../Fylgia-Utils/src\")\n")
    dir.put("src/a.nim", "debugEcho 1\nconst p = \"" & machineFolder(dir) & "/x\"\n")
    dir.put("build/nimcache/a.nim.c", "int a;\n")
    dir.put("assets/fonts/x.ttf", "font")
    dir.put("userconfig.toml", "a = 1\n")
    dir.put("README.md", "Run `nimble hallo`, see [it](docs/none.md).\n")
    dir.sh("add -A .")
    check kindsOf(dir) == @[rdPersonal, rdPrivateFile, rdLicence, rdThirdParty,
      rdBuildFile, rdDependency, rdCommand, rdLink, rdDocs, rdVersion, rdDebug]

  # {.testKind: tkIntegration, covers: "readyReport".}
  test "a repository in order gives an empty report":
    var
      dir: string = sampleRepo("good")
      r: ReadyReport = ReadyReport()
    putEnv("OTTER_PROMPTS", parentDir(dir) / "store")
    dir.put("demo.nimble", "version = projectValue(\"version\")\ntask runTests, \"x\":\n  echo 1\n")
    dir.put("configs/default.toml", "[project]\nversion = \"0.1.0\"\nlicense = \"GPL-3.0\"\n")
    dir.put("config.nims", "switch(\"path\", thisDir() & \"/../Fylgia-Utils/src\")\n")
    dir.put(".gitmodules", "[submodule \"f\"]\n\tpath = submodules/Fylgia-Utils\n\turl = ../Fylgia-Utils.git\n")
    # The GPL names the Affero GPL further down; it is the GPL all the same.
    dir.put("LICENSE", "GNU GENERAL PUBLIC LICENSE\nVersion 3\n\n13. Use with the GNU Affero General Public License.\n")
    dir.put("CONTRIBUTING.md", "Run `nimble run_tests` first. The nimble file has more.\n")
    dir.put("README.md", "Settings: configs/default.toml. See [tests](docs/tests.md).\n\n## Conventions\n")
    for name in ["tests", "benchmarks", "statistics", "layout"]:
      dir.put("docs/" & name & ".md", "text\n")
    dir.put("assets/mono/OFL.txt", "licence")
    dir.put("assets/mono/wide/x.ttf", "font")
    dir.put(".gitignore", "build/\nnimcache/\n*.exe\n*.trash\n")
    dir.put("src/a.kt", "x = this@Screen.toInt()\n")
    dir.sh("add -A .")
    r = readyReport(dir)
    check readyLines(r) == newSeq[string]()
    check r.total() == 0

  # {.testKind: tkUnit, covers: "readyJson|readyLines".}
  test "the report says how each heading is cleared, and the JSON holds it all":
    var
      r: ReadyReport = ReadyReport(words: @[WordsFind(path: "a.md", line: 3,
        text: "make it blue ä" & "ä".repeat(80), score: 80)], kept: @[true])
      j: JsonNode = parseJson(readyJson(r))
    check "prompts keep" in readyLines(r).join("\n")
    check "(original kept)" in readyLines(r).join("\n")
    check j["userWords"][0]["kept"].getBool()
    check j["total"].getInt() == 1

  # {.testKind: tkUnit, covers: "commandsIn|linksIn".}
  test "a sentence about nimble is no command, a web address no file":
    check commandsIn("The nimble file, `nimble runCli -d:x` and $ nimble test") == @["runCli", "test"]
    check linksIn("[a](docs/a.md#top) [b](https://x.org) [c](#here)") == @["docs/a.md"]
    check ownerOf("https://github.com/Anna/thing.git") == "anna"
    check ownerOf("../thing.git") == ""

removeDir(getTempDir() / "otter-ready-tests")

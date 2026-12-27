## ==============================================================
## | user_words.nim  <-  text the user typed, still word for word |
## |------------------------------------------------------------|
## | Agents write down what they were asked. That is useful, and |
## | it is personal data all the same: how somebody writes says  |
## | who they are. So a quote is NAMED here. What happens to it  |
## | is decided by whoever reads the report (prompt_store.nim).  |
## |                                                             |
## |   flagged   (user: "make it so that i only see one list")   |
## |   silent    Asked: one list instead of three                |
## |                                                             |
## | The second line says the same in the agent's words. That is |
## | the wanted end state, so it must never be flagged.          |
## |                                                             |
## | Nothing here is certain. Signs are added up, and only what  |
## | reaches `wordsFloor` is reported:                           |
## |                                                             |
## |   somebody is named      user: / asked: / prompt:       45  |
## |   the heading names them ## Original prompt             30  |
## |   the word prompt nearby                                15  |
## |   set apart              "..."  or a > block            35  |
## |                          a code box                   30  |
## |                          *cursive*                    25  |
## |   sounds typed           i, dont, pls, make sure        20  |
## |                          two signs 35, three 45           |
## |                                                             |
## |   text ─► blocks (paragraph, list item, comment)            |
## |        ─► spans (what is set apart in a block)              |
## |        ─► signs ─► score ─► finds                           |
## ==============================================================

import std/[algorithm, strutils]

import runePragmas

import ./ready_types

const
  wordsFloor*: int = 60
    ## A quote alone (35) and a name alone (45) both stay under it:
    ## most quotes are button labels, most names stand in an agent's sentence.
  keepMarker*: string = "otter: prompt keep"
    ## Beside a quote that stays on purpose. A reason must follow.
  speakerMarks: array[38, string] = [
    "user:", "(user", "user (", "user wrote", "user said", "user says",
    "user asked", "user asks", "user wants", "user wanted", "user told",
    "user's words", "user request", "user's request", "asked by the user",
    "from the user", "asked for by", "what was asked", "asked:", "request:",
    "requested:", "original request", "prompt:", "original prompt",
    "user prompt", "user's prompt", "initial prompt", "prompt was",
    "verbatim", "word for word", "nutzer:", "der nutzer", "vom nutzer",
    "gefragt:", "gewünscht:", "auftrag:", "wörtlich", "wunsch:"]
    ## Words that say: what comes next is somebody's own text.
  ownWords: array[43, string] = [
    "i", "im", "i'm", "i'd", "i'll", "i've", "ive", "my", "me", "myself",
    "dont", "didnt", "doesnt", "cant", "wont", "isnt", "shouldnt", "wouldnt",
    "couldnt", "thats", "whats", "pls", "plz", "please", "btw", "wanna",
    "gonna", "thx", "u", "ur", "tho", "kinda", "smth", "lol", "ich", "mir",
    "mich", "mein", "meine", "bitte", "mach", "kannst", "nich"]
    ## Single words a person types in a chat and a note does not hold.
  ownPhrases: array[9, string] = ["make sure", "can you", "could you",
    "would you", "let me", "make it so", "i want", "kannst du", "ich will"]
  orderWords: array[32, string] = [
    "do", "make", "add", "fix", "build", "create", "remove", "change", "use",
    "start", "push", "merge", "check", "look", "give", "show", "keep", "put",
    "write", "let", "move", "try", "tell", "stop", "find", "test", "baue",
    "mache", "schau", "nimm", "zeig", "lass"]
    ## First words of a request.
  quotePairs: array[6, (string, string)] = [("“", "”"), ("„", "“"),
    ("„", "”"), ("«", "»"), ("»", "«"), ("‘", "’")]
  frontEdge: set[char] = {' ', '\t', '(', '[', '{', ':', ',', '*', '_', '>',
    '-', '/', '='}
  backEdge: set[char] = {' ', '\t', ')', ']', '}', ':', ',', '.', ';', '!',
    '?', '*', '_', '<', '-', '/'}
  codeMarks: set[char] = {'=', '(', ')', '{', '}', '<', '>', '\\', '$', '|',
    ';', '_', '@', '#', '/'}
  reachBefore: int = 200
    ## How far before a quote the name of the speaker may stand, in bytes.
  reachAfter: int = 60
    ## The same behind it: "make it blue" (user, 2026-12-01).

type
  SpanKind = enum
    spQuote, spCursive, spBlock, spBox, spPlain

  Span = object
    ## A piece of one block: text[a .. b].
    kind: SpanKind
    a, b: int

  Block = object
    ## Lines that belong together, joined by one blank each.
    ##
    ##   offsets[i]   where line i begins inside `text`
    ##   lines[i]     which line of the file that is
    text: string
    heading: string
    offsets: seq[int]
    lines: seq[int]
    isHeading, isItem, isQuoted, isBox, isKept: bool

  Walk = object
    ## Where the reader stands in the file.
    now: Block
    done: seq[Block]
    heading: string
    inBox, keepNext: bool

  Voice = object
    ## own: signs only a person's own text has.  form: signs a short note
    ## shares with it (an order, a small first letter).
    own, form: int
    reasons: seq[string]

# ---- blocks: which lines belong together ------------------------------------

proc closeBlock(S: var Walk) {.role: truthBuilder, tag: "ready".} =
  ## S: the walk. Files the block being built away and opens an empty one.
  ## A keep mark waits over blank lines for the next block, and ends with it.
  if S.now.text.strip().len > 0:
    S.done.add(S.now)
    S.keepNext = false
  S.now = Block(heading: S.heading, isKept: S.keepNext)

proc addLine(S: var Walk, t: string, n: int) {.role: truthBuilder, tag: "ready".} =
  ## S: the walk   t: one line, its marks taken off   n: its number.
  if S.now.text.len > 0:
    S.now.text.add(' ')
  S.now.offsets.add(S.now.text.len)
  S.now.lines.add(n)
  S.now.text.add(t)

proc keepReason(line: string): bool {.role: parser, tag: "ready".} =
  ## line: one line. Whether it carries the keep mark AND says why.
  var
    at: int = line.find(keepMarker)
    why: string = ""
  if at < 0:
    return false
  why = line[at + keepMarker.len .. ^1].replace("-->", "").strip()
  result = why.len >= 3

proc isListItem(t: string): bool {.role: parser, tag: "ready".} =
  ## t: a line without its indent. `- x`, `* x`, `+ x`, `12. x`.
  var
    i: int = 0
  if t.len > 1 and t[0] in {'-', '*', '+'} and t[1] == ' ':
    return true
  while i < t.len and t[i].isDigit():
    i = i + 1
  result = i > 0 and i + 1 < t.len and t[i] in {'.', ')'} and t[i + 1] == ' '

proc openBox(S: var Walk) {.role: truthBuilder, tag: "ready".} =
  ## S: the walk, at a ``` line. Opens a code box, or closes the open one.
  S.closeBlock()
  S.inBox = not S.inBox
  S.now.isBox = S.inBox

proc headingLine(S: var Walk, t: string, n: int) {.role: truthBuilder, tag: "ready".} =
  ## t: a `## ...` line. It is a block of its own, and names what follows.
  S.closeBlock()
  S.heading = t.strip(chars = {'#', ' '})
  S.now.heading = S.heading
  S.now.isHeading = true
  S.addLine(S.heading, n)
  S.closeBlock()

proc quotedLine(S: var Walk, t: string, n: int) {.role: truthBuilder, tag: "ready".} =
  ## t: a `> ...` line.
  if not S.now.isQuoted:
    S.closeBlock()
  S.now.isQuoted = true
  S.addLine(t[1 .. ^1].strip(), n)

proc plainLine(S: var Walk, t: string, n: int) {.role: truthBuilder, tag: "ready".} =
  ## t: any other line. A list item, a table row or the end of a `>` part
  ## begins a new block; everything else goes on with the one that is open.
  if isListItem(t) or t[0] == '|' or S.now.isQuoted:
    S.closeBlock()
    S.now.isItem = isListItem(t)
  S.addLine(t, n)

proc markdownLine(S: var Walk, line: string, n: int) {.role: truthBuilder, tag: "ready".} =
  ## line: one line of a document   n: its number.
  var
    t: string = line.strip()
  if t.startsWith("```") or t.startsWith("~~~"):
    S.openBox()
  elif S.inBox:
    S.addLine(line, n)
  elif keepReason(t) and t.startsWith("<!--"):
    S.closeBlock()
    S.now.isKept = true
    S.keepNext = true
  elif t.len == 0:
    S.closeBlock()
  elif t[0] == '#':
    S.headingLine(t, n)
  elif t[0] == '>':
    S.quotedLine(t, n)
  else:
    S.plainLine(t, n)
  if keepReason(t):
    S.now.isKept = true

proc commentText*(line: string): string {.role: parser, tag: "ready".} =
  ## line: one line of source. What its comment says when the line holds nothing
  ## else, "" otherwise. Nim, shell, TOML `#`; C, JavaScript, Kotlin `//` and `*`.
  var
    t: string = line.strip()
  if t.startsWith("#!") or t.len < 2:
    return ""
  if t[0] == '#' or t.startsWith("//"):
    return t.strip(trailing = false, chars = {'#', '/', '!', ' ', '|'})
  if t.startsWith("/*") or t.startsWith("* "):
    return t.strip(chars = {'/', '*', ' '})
  result = ""

proc commentLine(S: var Walk, line: string, n: int) {.role: truthBuilder, tag: "ready".} =
  ## line: one line of source. Comments that follow each other are one block.
  var
    t: string = commentText(line)
  if t.len == 0:
    S.closeBlock()
    return
  if keepReason(t):
    S.now.isKept = true
    return
  S.addLine(t, n)

proc blocksOf(text: string, bMarkdown: bool): seq[Block] {.role: truthBuilder, tag: "ready".} =
  ## text: a whole file   bMarkdown: a document, or source with comments.
  var
    S: Walk = Walk()
    n: int = 0
  for line in text.splitLines():
    n = n + 1
    if bMarkdown:
      S.markdownLine(line, n)
    else:
      S.commentLine(line, n)
  S.closeBlock()
  result = S.done

proc lineAt(B: Block, at: int): int {.role: parser, tag: "ready".} =
  ## at: a place inside the block's text. The line of the file it came from.
  result = 0
  for i, start in B.offsets:
    if start <= at:
      result = B.lines[i]

# ---- spans: what is set apart inside a block --------------------------------

proc withoutCode*(s: string): string {.role: sanitizer, tag: "ready".} =
  ## s: text. The same length, with everything between two ` turned into blanks:
  ## a command is not a sentence, and its quotes belong to the shell.
  var
    a: int = s.find('`')
    b: int = 0
  result = s
  while a >= 0:
    b = s.find('`', a + 1)
    if b < 0:
      return
    for i in a .. b:
      result[i] = ' '
    a = s.find('`', b + 1)

proc opensAt(s: string, i: int): bool {.inline, role: parser, tag: "ready".} =
  ## Whether the mark at s[i] can open: an edge before it, a word behind it.
  result = (i == 0 or s[i - 1] in frontEdge) and i + 1 < s.len and
    s[i + 1] notin {' ', '\t', s[i]}

proc closesAt(s: string, i: int): bool {.inline, role: parser, tag: "ready".} =
  ## Whether the mark at s[i] can close: a word before it, an edge behind it.
  result = i > 0 and s[i - 1] notin {' ', '\t'} and
    (i + 1 >= s.len or s[i + 1] in backEdge + {'"', '\''})

proc closerOf(s: string, i: int): int {.role: parser, tag: "ready".} =
  ## s[i] opens. Where the same mark closes again, or -1.
  result = i + 1
  while result < s.len:
    if s[result] == s[i] and closesAt(s, result):
      return
    result = result + 1
  result = -1

proc sameMarkSpans(s: string, mark: char, kind: SpanKind, S: var seq[Span])
    {.role: parser, tag: "ready".} =
  ## s: a block   mark: a sign that opens and closes alike (" ' * _).
  ## S: the list being grown.
  var
    i: int = 0
    b: int = 0
  while i < s.len:
    b = -1
    if s[i] == mark and opensAt(s, i):
      b = closerOf(s, i)
    if b > i + 1:
      S.add(Span(kind: kind, a: i + 1, b: b - 1))
      i = b
    i = i + 1

proc pairSpans(s, front, back: string, kind: SpanKind, S: var seq[Span])
    {.role: parser, tag: "ready".} =
  ## s: a block   front, back: two different signs, such as « and ».
  var
    a: int = s.find(front)
    b: int = 0
  while a >= 0:
    b = s.find(back, a + front.len)
    if b < 0:
      return
    if b > a + front.len:
      S.add(Span(kind: kind, a: a + front.len, b: b - 1))
    a = s.find(front, b + back.len)

proc byPlace(x, y: Span): int {.role: helper, tag: "ready".} =
  ## Earlier first; of two that begin together the longer one first.
  result = cmp(x.a, y.a)
  if result == 0:
    result = cmp(y.b, x.b)

proc spansOf(B: Block, code: string): seq[Span] {.role: parser, tag: "ready".} =
  ## B: a block   code: its text without inline code.
  ## Everything set apart in it, or the whole block when it is a `>` part or a box.
  result = @[]
  if B.isQuoted or B.isBox:
    result.add(Span(kind: (if B.isBox: spBox else: spBlock), a: 0,
      b: code.len - 1))
    return
  sameMarkSpans(code, '"', spQuote, result)
  sameMarkSpans(code, '\'', spQuote, result)
  sameMarkSpans(code, '*', spCursive, result)
  sameMarkSpans(code, '_', spCursive, result)
  for pair in quotePairs:
    pairSpans(code, pair[0], pair[1], spQuote, result)
  pairSpans(code, "<em>", "</em>", spCursive, result)
  pairSpans(code, "<i>", "</i>", spCursive, result)
  result.sort(byPlace)

# ---- signs: does it read like somebody typing a request? --------------------

proc bareWords(s: string): seq[string] {.role: parser, tag: "ready".} =
  ## s: text. Its words in small letters, the punctuation round them removed.
  var
    t: string = ""
  result = @[]
  for w in s.toLowerAscii().replace("’", "'").splitWhitespace():
    t = w.strip(chars = {'.', ',', ';', ':', '!', '?', '(', ')', '"', '\'',
      '*', '-'})
    if t.len > 0:
      result.add(t)

proc isSentence*(s: string): bool {.role: parser, tag: "ready".} =
  ## s: text. Prose, or something else that happens to stand in quotes: a
  ## command, a path, a table drawn with characters. One word in four may look
  ## like code; more is no sentence.
  var
    odd: int = 0
    total: int = 0
  if "   " in s.strip() or "──" in s or "--" & "-" in s:
    return false
  for w in s.splitWhitespace():
    total = total + 1
    if w.contains(codeMarks - {'(', ')', '/'}) or not w.contains(Letters) or
        (w.len > 1 and w[0] == '-') or ('/' in w and w.contains({'.', '~'})):
      odd = odd + 1
  result = total > 0 and odd * 4 <= total

proc voiceOf*(s: string): tuple[own, form: int, reasons: seq[string]]
    {.role: parser, tag: "ready".} =
  ## s: text. How much it sounds like a person typing to an agent.
  ##
  ##   "i dont want that, make sure it stays"  own 3   (i, dont, make sure)
  ##   "measure it as a number"                own 0, form 1
  var
    W: seq[string] = bareWords(s)
    joined: string = " " & W.join(" ") & " "
    seen: seq[string] = @[]
  result = (own: 0, form: 0, reasons: @[])
  for w in W:
    if w in ownWords and w notin seen:
      seen.add(w)
  for p in ownPhrases:
    if (" " & p & " ") in joined:
      seen.add(p)
  result.own = seen.len
  if seen.len > 0:
    result.reasons.add("sounds typed: " & seen[0 ..< min(seen.len, 3)].join(", "))
  if W.len >= 4 and W[0] in orderWords:
    result.form = result.form + 1
    result.reasons.add("gives an order")
  if W.len >= 6 and s.strip()[0] in {'a' .. 'z'}:
    result.form = result.form + 1
    result.reasons.add("begins with a small letter")

proc markEdge(low, mark: string, at: int): bool {.inline, role: parser, tag: "ready".} =
  ## Whether the mark found at low[at] is a word of its own: `task:` is not
  ## `ask:`, and `(username` is not `(user`.
  var
    after: int = at + mark.len
  result = (at == 0 or not low[at].isAlphaAscii() or
    not low[at - 1].isAlphaNumeric()) and
    (after >= low.len or not low[after - 1].isAlphaAscii() or
    low[after] notin {'a' .. 'z', '0' .. '9', '-', '_', '\''})

proc speakerIn*(s: string): string {.role: parser, tag: "ready".} =
  ## s: text. The first mark in it that names whose words follow, or "".
  var
    low: string = s.toLowerAscii()
    at: int = 0
  result = ""
  for m in speakerMarks:
    at = low.find(m)
    if at >= 0 and markEdge(low, m, at):
      return m

proc promptIn(s: string): bool {.role: parser, tag: "ready".} =
  ## s: text. Whether the word prompt stands in it.
  for w in bareWords(s):
    if w == "prompt" or w == "prompts":
      return true

proc around(code: string, p: Span): string {.role: parser, tag: "ready".} =
  ## code: a block   p: one span of it. The words near it, without its own:
  ## a quote that talks ABOUT a user does not name its speaker.
  var
    a: int = max(0, p.a - reachBefore)
    b: int = min(code.len - 1, p.b + reachAfter)
  result = ""
  if p.a > 0:
    result = code[a ..< p.a]
  result.add(" | ")
  if p.b + 1 <= b:
    result.add(code[p.b + 1 .. b])

proc soundOf(n: int): int {.role: MetaRole.math, tag: "ready".} =
  ## n: how many signs of a typed text were seen. What they add.
  result = [0, 20, 35, 45][min(n, 3)]

proc apartOf(k: SpanKind): tuple[score: int, why: string] {.role: parser, tag: "ready".} =
  ## k: how the text is set apart. What that adds, and the reason in words.
  case k
  of spQuote: result = (35, "in quotation marks")
  of spBlock: result = (35, "a > block")
  of spCursive: result = (25, "cursive")
  of spBox: result = (30, "in a code box")
  of spPlain: result = (0, "")

proc headingAnnounces(s: string): bool {.role: parser, tag: "ready".} =
  ## s: a heading. "Original prompt" announces what stands below it. One that
  ## quotes somebody itself ("One port (user: "...")") says nothing about the rest.
  result = not s.contains({'"', '\''}) and "“" notin s and "„" notin s and
    (speakerIn(s & ":").len > 0 or
    s.toLowerAscii().strip(chars = {':', ' '}) in ["prompt", "prompts", "request"])

proc nameSign(near, heading: string, bCarried: bool):
    tuple[score: int, why: string] {.role: parser, tag: "ready".} =
  ## near: the words round a span   heading: what it stands under
  ## bCarried: the block before it ended in "Asked:" or alike.
  ## Who is said to be speaking, and how sure that is.
  var
    mark: string = speakerIn(near)
  result = (0, "")
  if mark.len > 0:
    return (45, "said to be somebody's words: " & mark.strip(chars = {'(', ' '}))
  if bCarried:
    return (45, "the line above announces somebody's words")
  if headingAnnounces(heading):
    return (30, "the heading announces somebody's words")
  if promptIn(near) or promptIn(heading):
    return (15, "the word prompt stands nearby")

proc isCitation(code: string, p: Span): bool {.role: parser, tag: "ready".} =
  ## code: a block   p: a quote in it. The title of a chapter, as in
  ## `UI.md 7 "Back is one routine"`: a document is named shortly before, and the
  ## quote begins with a capital letter.
  result = code[p.a] in {'A' .. 'Z'} and ".md" in code[max(0, p.a - 60) ..< p.a]

proc weigh(B: Block, code: string, p: Span, bCarried, bNote: bool): WordsFind
    {.role: truthBuilder, tag: "ready".} =
  ## B: a block   code: its text without inline code   p: one span of it
  ## bNote: an agent's note, where a quote counts without a named speaker.
  ## The find with its score; score 0 when the span is no sentence or too short.
  var
    own: string = code[p.a .. p.b]
    near: string = around(code, p)
    who: tuple[score: int, why: string] = (0, "")
    apart: tuple[score: int, why: string] = apartOf(p.kind)
    voice: tuple[own, form: int, reasons: seq[string]] = voiceOf(own)
    least: int = 5
  if p.kind in {spBlock, spBox}:
    near = own
  result = WordsFind(line: B.lineAt(p.a), text: B.text[p.a .. p.b].strip(),
    heading: B.heading, reasons: @[], kept: B.isKept)
  who = nameSign(near, (if B.isHeading: "" else: B.heading), bCarried)
  if who.score >= 30:
    least = 3
  if bareWords(own).len < least or not isSentence(own) or
      (not bNote and (who.score < 30 or voice.own + voice.form == 0)) or
      (voice.own == 0 and isCitation(code, p)):
    return
  result.score = who.score + apart.score + soundOf(voice.own + voice.form)
  # An agent's own short note also begins small and gives an order ("Asked:
  # measure it as a number"). Without a quote round it, only signs that no
  # note has count.
  if p.kind == spPlain:
    result.score = who.score + soundOf(voice.own)
  for why in [who.why, apart.why]:
    if why.len > 0:
      result.reasons.add(why)
  result.reasons.add(voice.reasons)

proc plainSpan(code: string): Span {.role: parser, tag: "ready".} =
  ## code: a block with nothing set apart. What stands behind the first name of a
  ## speaker up to the end, or an empty span (b < a) when nobody is named.
  var
    low: string = code.toLowerAscii()
    mark: string = speakerIn(code)
    at: int = 0
  result = Span(kind: spPlain, a: 0, b: -1)
  if mark.len == 0 or not mark.endsWith(":"):
    return
  at = low.find(mark) + mark.len
  if at < code.len:
    result = Span(kind: spPlain, a: at, b: code.len - 1)

proc blockFinds(B: Block, bCarried, bNote: bool, S: var seq[WordsFind])
    {.role: orchestrator, tag: "ready".} =
  ## B: one block   bCarried: the block before announced it
  ## S: the list being grown.
  var
    code: string = withoutCode(B.text)
    f: WordsFind = WordsFind()
    last: int = -1
    before: int = S.len
    rest: Span = Span()
  if B.isBox and not bCarried and not headingAnnounces(B.heading):
    return
  for p in spansOf(B, code):
    if p.b <= last:
      continue
    f = weigh(B, code, p, bCarried, bNote)
    if f.score >= wordsFloor:
      S.add(f)
      last = p.b
  if S.len > before or B.isBox or B.isQuoted:
    return
  rest = plainSpan(code)
  if rest.b < rest.a:
    return
  f = weigh(B, code, rest, false, bNote)
  # `near` of a plain span is the mark itself, so the name always counts here.
  if f.score >= wordsFloor:
    S.add(f)

proc announces(B: Block): bool {.role: parser, tag: "ready".} =
  ## B: a block. Whether it ends in a colon and names a speaker: "Asked for by
  ## the user:" and then a list.
  result = B.text.strip().endsWith(":") and speakerIn(B.text).len > 0

proc userWordsIn*(text: string, bMarkdown: bool, bNote: bool = true): seq[WordsFind]
    {.role: metaOrchestrator, input: thirdParty, tag: "ready".} =
  ## text: a whole file   bMarkdown: true for a document, false for source,
  ## of which only the comments are read.   bNote: an agent's note. Anywhere else
  ## ("the socket says: give me n bytes") a quote counts only when a speaker is named.
  ## Every place that reaches the floor, in the order of the file. `path` is
  ## left empty; the caller knows it.
  var
    carried: bool = false
    inList: bool = false
  result = @[]
  for b in blocksOf(text, bMarkdown):
    # An announcement reaches the block behind it, and a whole list if that
    # block is the first item of one.
    carried = carried and (not inList or b.isItem)
    b.blockFinds(carried, bNote, result)
    inList = b.isItem
    carried = b.announces() or (carried and b.isItem)

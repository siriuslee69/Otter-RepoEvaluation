## ============================================================
## | Otter Repo Graph Nim Parser                              |
## | -> Lightweight Nim parser for graph and socket data      |
## ============================================================

import std/[sets, strutils]

import ./io_utils
import ./sample_values
import ./types
import ../fylgia_threads
import runePragmas

const
  NimFunctionKinds = [
    "proc",
    "func",
    "method",
    "iterator",
    "template",
    "macro",
    "converter"
  ]
  NimCallStopWords = [
    "if", "elif", "else", "for", "while", "case", "of", "when", "block",
    "let", "var", "const", "type", "proc", "func", "template", "macro",
    "method", "iterator", "converter", "return", "discard", "echo", "defer",
    "do", "try", "except", "finally", "raise", "result", "not", "and", "or"
  ]
  NimUserInputCallHints = [
    "readline",
    "readchar",
    "readpasswordfromstdin",
    "getch",
    "getkey",
    "getkeywithtimeout",
    "commandlineparams",
    "paramstr",
    "recv",
    "recvfrom",
    "recvline",
    "receive",
    "readall"
  ]
  NimUserInputBodyHints = [
    "stdin.read",
    "stdin.readline(",
    "stdin.readchar(",
    "readline(stdin",
    "readlinefromstdin(",
    "readpasswordfromstdin(",
    "commandlineparams(",
    "paramstr(",
    "recv(",
    "recvfrom(",
    "recvline(",
    "receive(",
    "getch(",
    "getkey("
  ]

proc countIndent(s: string): int {.role: helper, tag: "graph|parsing".} =
  var
    i: int = 0
  while i < s.len and s[i] == ' ':
    i = i + 1
  result = i


proc trimQuotes(s: string): string {.role: helper, tag: "graph|parsing".} =
  var
    t: string = ""
  t = s.strip()
  if t.len >= 2 and ((t[0] == '"' and t[^1] == '"') or (t[0] == '\'' and t[^1] == '\'')):
    t = t[1 .. ^2]
  result = t.strip()


proc tagItemName(s: string): string {.role: parser,
    tag: "graph|parsing".} =
  ## s: one item out of a tag list, in whichever shape it was written.
  ##
  ##   ` "ame" `      -> ame        a quoted string
  ##   ` ["ame"  `    -> ame        the first item of a list
  ##   ` {tagAme `    -> ame        the enum-set form, prefix and brace gone
  ##
  ## The `tag` prefix only ever existed because Nim enum values share one
  ## namespace, so it is dropped: `tagAme` and `"ame"` are the same tag
  ## written two ways, and a chart that showed them apart would be lying.
  var
    t: string = s.strip()
    i: int = 0
  while i < t.len and t[i] in {'[', ']', '{', '}', '"', '\'', '(', ')', ' '}:
    i = i + 1
  t = t[i .. ^1]
  i = t.len
  while i > 0 and t[i - 1] in {'[', ']', '{', '}', '"', '\'', '(', ')', ' '}:
    i = i - 1
  t = t[0 ..< i]
  if t.len > 3 and t.startsWith("tag") and t[3] in {'A' .. 'Z'}:
    t = toLowerAscii(t[3]) & t[4 .. ^1]
  result = t.strip()

proc stripComment(s: string): string {.role: helper, tag: "graph|parsing".} =
  var
    i: int = -1
  i = s.find('#')
  if i < 0:
    result = s
    return
  result = s[0 ..< i]


proc commentPayload(s: string): string {.role: helper, tag: "graph|parsing".} =
  var
    i: int = -1
  i = s.find('#')
  if i < 0:
    result = ""
    return
  result = s[i + 1 .. ^1].strip()
  while result.startsWith("#"):
    result = result[1 .. ^1].strip()


proc isFunctionStartLine(s: string): bool {.role: parser, tag: "graph|parsing".} =
  var
    t: string = ""
  t = s.strip()
  if t.len == 0:
    result = false
    return
  if t[0] == '#':
    result = false
    return
  for k in NimFunctionKinds:
    if t.startsWith(k & " ") or t.startsWith(k & "`"):
      result = true
      return


proc detectFunctionKind(s: string): string {.role: parser, tag: "graph|parsing".} =
  var
    t: string = ""
  t = s.strip()
  for k in NimFunctionKinds:
    if t.startsWith(k & " ") or t.startsWith(k & "`"):
      result = k
      return


proc extractFunctionNameData(line: string): tuple[name: string, isExported: bool] {.role: parser, tag: "graph|parsing".} =
  var
    t: string = ""
    i: int = 0
    k: string = ""
    j: int = -1
    start: int = 0
  t = line.strip()
  for c in NimFunctionKinds:
    if t.startsWith(c & " ") or t.startsWith(c & "`"):
      k = c
      break
  if k.len == 0:
    return
  i = k.len
  while i < t.len and t[i].isSpaceAscii():
    i = i + 1
  if i >= t.len:
    return
  if t[i] == '`':
    i = i + 1
    j = t.find('`', i)
    if j > i:
      result.name = t[i ..< j]
      if result.name.endsWith("*"):
        result.isExported = true
        result.name = result.name[0 .. ^2]
      return
    return
  start = i
  while i < t.len and (t[i].isAlphaNumeric() or t[i] == '_' or t[i] == '*'):
    i = i + 1
  if i <= start:
    return
  result.name = t[start ..< i]
  if result.name.endsWith("*"):
    result.isExported = true
    result.name = result.name[0 .. ^2]


proc openBrackets(s: string): int {.role: parser, tag: "graph|parsing".} =
  ## s: header text so far -> how many ( and [ are still open. A line ending
  ## in `=` inside them is a default value (`L: Limits =`), not the body.
  var
    inDouble: bool = false
    i: int = 0
  result = 0
  while i < s.len:
    if s[i] == '"':
      inDouble = not inDouble
    if not inDouble and s[i] in {'(', '['}:
      result = result + 1
    if not inDouble and s[i] in {')', ']'}:
      result = result - 1
    i = i + 1


proc parseHeader(ls: seq[string], iStart: int): tuple[sHeader: string, iEnd: int] {.role: helper, tag: "graph|parsing".} =
  var
    i: int = iStart
    baseIndent: int = countIndent(ls[iStart])
    parts: seq[string] = @[]
    raw: string = ""
    t: string = ""
  while i < ls.len:
    raw = ls[i]
    t = stripComment(raw).strip()
    if t.len > 0:
      parts.add(t)
    if t.endsWith("=") and openBrackets(parts.join(" ")) <= 0:
      break
    if i > iStart and t.len == 0:
      break
    if i + 1 >= ls.len:
      break
    if ls[i + 1].strip().len > 0 and countIndent(ls[i + 1]) <= baseIndent and isFunctionStartLine(ls[i + 1]):
      break
    i = i + 1
  result = (parts.join(" "), i)


proc splitTopLevel(s: string, sep: char): seq[string] {.role: helper, tag: "graph|parsing".} =
  var
    depthParen: int = 0
    depthBracket: int = 0
    depthBrace: int = 0
    inSingle: bool = false
    inDouble: bool = false
    start: int = 0
    i: int = 0
    part: string = ""
  result = @[]
  while i < s.len:
    if s[i] == '\'' and not inDouble:
      inSingle = not inSingle
    elif s[i] == '"' and not inSingle:
      inDouble = not inDouble
    elif not inSingle and not inDouble:
      case s[i]
      of '(':
        depthParen = depthParen + 1
      of ')':
        depthParen = depthParen - 1
      of '[':
        depthBracket = depthBracket + 1
      of ']':
        depthBracket = depthBracket - 1
      of '{':
        depthBrace = depthBrace + 1
      of '}':
        depthBrace = depthBrace - 1
      else:
        discard
      if s[i] == sep and depthParen == 0 and depthBracket == 0 and depthBrace == 0:
        part = s[start ..< i].strip()
        if part.len > 0:
          result.add(part)
        start = i + 1
    i = i + 1
  part = s[start .. ^1].strip()
  if part.len > 0:
    result.add(part)


proc findTopLevelChar(s: string, target: char): int {.role: helper, tag: "graph|parsing".} =
  var
    depthParen: int = 0
    depthBracket: int = 0
    depthBrace: int = 0
    inSingle: bool = false
    inDouble: bool = false
    i: int = 0
  while i < s.len:
    if s[i] == '\'' and not inDouble:
      inSingle = not inSingle
    elif s[i] == '"' and not inSingle:
      inDouble = not inDouble
    elif not inSingle and not inDouble:
      case s[i]
      of '(':
        depthParen = depthParen + 1
      of ')':
        depthParen = depthParen - 1
      of '[':
        depthBracket = depthBracket + 1
      of ']':
        depthBracket = depthBracket - 1
      of '{':
        depthBrace = depthBrace + 1
      of '}':
        depthBrace = depthBrace - 1
      else:
        discard
      if s[i] == target and depthParen == 0 and depthBracket == 0 and depthBrace == 0:
        result = i
        return
    i = i + 1
  result = -1


proc pragmaEnd(s: string, at: int): tuple[last, past: int] {.role: parser, tag: "graph|parsing".} =
  ## s/at: text right after a `{.`. last: where the pragma's own text stops; past: the
  ## first place behind it. Both -1 when it never closes. Nim takes `.}` and `}` alike,
  ## and a set (`x in {1, 2}`) or a text inside may hold a `}` of its own.
  var
    i: int = at
    depth: int = 0
    quoted: bool = false
  result = (-1, -1)
  while i < s.len:
    if s[i] == '"' and s[i - 1] != '\\':
      quoted = not quoted
    elif not quoted and s[i] == '{':
      depth = depth + 1
    elif not quoted and s[i] == '}' and depth > 0:
      depth = depth - 1
    elif not quoted and s[i] == '}':
      return ((if i > at and s[i - 1] == '.': i - 1 else: i), i + 1)
    i = i + 1

proc stripPragmaBlocks(s: string): string {.role: helper, tag: "graph|parsing".} =
  var
    i: int = 0
    a: int = -1
    b: tuple[last, past: int] = (-1, -1)
  result = ""
  while i < s.len:
    a = s.find("{.", i)
    if a < 0:
      result.add(s[i .. ^1])
      break
    result.add(s[i ..< a])
    b = pragmaEnd(s, a + 2)
    if b.past < 0:
      break
    i = b.past


proc parseReturnType(sHeader, funcName: string): string {.role: parser, tag: "graph|parsing".} =
  var
    header: string = ""
    start: int = -1
    i: int = 0
    endIdx: int = -1
  header = stripPragmaBlocks(sHeader)
  if header.endsWith("="):
    header = header[0 .. ^2].strip()
  start = findTopLevelChar(header, ')')
  if start >= 0:
    i = start + 1
  else:
    start = header.find(funcName)
    if start < 0:
      result = ""
      return
    i = start + funcName.len
  while i < header.len and header[i].isSpaceAscii():
    i = i + 1
  if i >= header.len or header[i] != ':':
    result = ""
    return
  i = i + 1
  while i < header.len and header[i].isSpaceAscii():
    i = i + 1
  endIdx = findTopLevelChar(header[i .. ^1], '=')
  if endIdx >= 0:
    result = header[i ..< i + endIdx].strip()
  else:
    result = header[i .. ^1].strip()


proc parseParamSockets(sHeader: string): tuple[params: seq[string], sockets: seq[FunctionSocket]] {.role: parser, tag: "graph|parsing".} =
  var
    i0: int = -1
    i1: int = -1
    depth: int = 0
    i: int = 0
    inner: string = ""
    segments: seq[string] = @[]
    pendingNames: seq[string] = @[]
    segment: string = ""
    splitIdx: int = -1
    left: string = ""
    right: string = ""
    names: seq[string] = @[]
    cleanName: string = ""
    cleanType: string = ""
    dir: SocketDirection = sdInput
    eqIdx: int = -1
    socket: FunctionSocket = default(FunctionSocket)

  proc splitParamSegments(s: string): seq[string] =
    result = @[]
    for part in splitTopLevel(s, ';'):
      for item in splitTopLevel(part, ','):
        if item.strip().len > 0:
          result.add(item.strip())

  i0 = sHeader.find('(')
  result.params = @[]
  result.sockets = @[]
  if i0 < 0:
    return
  i = i0
  while i < sHeader.len:
    if sHeader[i] == '(':
      depth = depth + 1
    elif sHeader[i] == ')':
      depth = depth - 1
      if depth == 0:
        i1 = i
        break
    i = i + 1
  if i1 <= i0 + 1:
    return
  inner = sHeader[i0 + 1 ..< i1]
  segments = splitParamSegments(inner)
  for item in segments:
    segment = item.strip()
    if segment.len == 0:
      continue
    splitIdx = findTopLevelChar(segment, ':')
    if splitIdx < 0:
      pendingNames.add(segment)
      continue
    left = segment[0 ..< splitIdx].strip()
    right = segment[splitIdx + 1 .. ^1].strip()
    names = @[]
    for p in pendingNames:
      if p.strip().len > 0:
        names.add(p.strip())
    pendingNames = @[]
    for p in splitTopLevel(left, ','):
      if p.strip().len > 0:
        names.add(p.strip())
    eqIdx = findTopLevelChar(right, '=')
    if eqIdx >= 0:
      right = right[0 ..< eqIdx].strip()
    cleanType = right
    dir = sdInput
    if cleanType.startsWith("var "):
      dir = sdVarInput
      cleanType = cleanType[4 .. ^1].strip()
    elif cleanType.startsWith("sink "):
      cleanType = cleanType[5 .. ^1].strip()
    elif cleanType.startsWith("lent "):
      cleanType = cleanType[5 .. ^1].strip()
    for rawName in names:
      cleanName = rawName.strip()
      if cleanName.startsWith("var "):
        cleanName = cleanName[4 .. ^1].strip()
      elif cleanName.startsWith("let "):
        cleanName = cleanName[4 .. ^1].strip()
      elif cleanName.startsWith("const "):
        cleanName = cleanName[6 .. ^1].strip()
      if cleanName.endsWith("*"):
        cleanName = cleanName[0 .. ^2]
      if cleanName.len == 0:
        continue
      result.params.add(cleanName)
      socket = default(FunctionSocket)
      socket.name = cleanName
      socket.typeName = cleanType
      socket.direction = dir
      socket.sampleExpr = guessSampleExpr(cleanType)
      result.sockets.add(socket)

proc addRiskTag(f: var FunctionInfo, k, v: string) {.role: helper, tag: "graph|parsing".} =
  var
    rk: RiskTag = default(RiskTag)
  rk.key = k.strip()
  rk.value = v.strip()
  if rk.key.len == 0:
    return
  f.riskTags.add(rk)


proc addParsedText(S: var seq[string], v: string, b: bool = false)
    {.inline, role: actor, tag: "graph|parsing".} =
  ## S: unique parsed values; v: next value; b: lower-case it for pragma keys.
  var
    t: string = v.strip()
  if b:
    t = t.toLowerAscii()
  if t.len == 0 or t in S:
    return
  S.add(t)


proc markUserInputDeclared(f: var FunctionInfo, reason: string) {.role: helper, tag: "graph|parsing".} =
  f.userInputDeclared = true
  f.handlesUserInput = true
  if reason.len > 0:
    if f.userInputReason.len == 0:
      f.userInputReason = reason
    elif f.userInputReason != reason and reason notin f.userInputReason:
      f.userInputReason = f.userInputReason & "; " & reason


proc parseBoolLike(s: string, bDefault: bool = true): bool {.role: helper, tag: "graph|parsing".} =
  var
    t: string = ""
  t = s.strip().toLowerAscii()
  if t.len == 0:
    result = bDefault
    return
  if t in ["1", "true", "yes", "on", "y"]:
    result = true
    return
  if t in ["0", "false", "no", "off", "n"]:
    result = false
    return
  result = bDefault


proc parsePragmaToken(tok: string, f: var FunctionInfo) {.role: parser, tag: "graph|parsing".} =
  var
    t: string = ""
    key: string = ""
    rawValue: string = ""
    kv: seq[string] = @[]
    r: FunctionRole = frUnknown
  t = tok.strip()
  if t.len == 0:
    return
  if ":" notin t:
    key = trimQuotes(t).strip().toLowerAscii()
    if key.len == 0:
      return
    r = parseRole(key)
    if r != frUnknown:
      f.declaredRole = r
      f.role = r
      f.roleConfidence = 1.0
      f.roleReason = "pragma role"
      addParsedText(f.pragmaTags, "role:" & roleToString(r), true)
      return
    if key == "user_input" or key == "userinput" or key == "input_handler":
      markUserInputDeclared(f, "pragma user_input")
      addParsedText(f.pragmaTags, "user_input", true)
      return
    addParsedText(f.pragmaTags, key, true)
    return
  kv = t.split(":", maxsplit = 1)
  if kv.len != 2:
    return
  key = kv[0].strip().toLowerAscii()
  rawValue = trimQuotes(kv[1])
  if key == "role":
    r = parseRole(rawValue)
    if r != frUnknown:
      f.declaredRole = r
      f.role = r
      f.roleConfidence = 1.0
      f.roleReason = "pragma role"
      addParsedText(f.pragmaTags, "role:" & roleToString(r), true)
    else:
      addParsedText(f.pragmaTags, "role:" & rawValue.strip(), true)
  elif key == "risk":
    for item in rawValue.split('|'):
      if item.strip().len > 0:
        addRiskTag(f, item.strip(), "")
        addParsedText(f.pragmaTags, "risk:" & item.strip().toLowerAscii(), true)
  elif key == "issue" or key == "issueref":
    addParsedText(f.issueRefs, rawValue)
    addParsedText(f.pragmaTags, "issue:" & rawValue.toLowerAscii(), true)
  elif key == "tag" or key == "tags" or key == "metatags":
    ## A tag list arrives in one of three shapes, and all three mean the same
    ## thing:
    ##
    ##   tag: "ame|kdf"              one string, split on | , or ;
    ##   tag: ["ame", "kdf"]         a list
    ##   tag: "ame|kdf"  the older per-repo enum-set form
    ##
    ## Only the first was reaching the charts as separate tags. The second
    ## kept its brackets and quotes; the third was not matched here at all
    ## and fell through as one blob. `tagItemName` strips the punctuation and
    ## the `tag` prefix the enum form carried, so every shape lands as the
    ## same bare names.
    addParsedText(f.pragmaTags, "tag", true)
    for item in rawValue.split({'|', ',', ';'}):
      if tagItemName(item).len > 0:
        addParsedText(f.pragmaTags, tagItemName(item), true)
  elif key == "user_input" or key == "userinput" or key == "input_handler":
    if parseBoolLike(rawValue, true):
      markUserInputDeclared(f, "pragma user_input")
      addParsedText(f.pragmaTags, "user_input", true)
    else:
      addParsedText(f.pragmaTags, "user_input:false", true)
  elif key.startsWith("risk_"):
    addRiskTag(f, key, rawValue)
    addParsedText(f.pragmaTags, key.toLowerAscii() & ":" & rawValue.toLowerAscii(), true)
  elif key.startsWith("tag_"):
    key = key["tag_".len .. ^1]
    if rawValue.len > 0:
      addParsedText(f.pragmaTags, key & ":" & rawValue, true)
    else:
      addParsedText(f.pragmaTags, key, true)
  else:
    if rawValue.len > 0:
      addParsedText(f.pragmaTags, key & ":" & rawValue, true)
    else:
      addParsedText(f.pragmaTags, key, true)


proc parsePragmas(sHeader: string, f: var FunctionInfo) {.role: parser, tag: "graph|parsing".} =
  var
    i: int = 0
    a: int = -1
    b: tuple[last, past: int] = (-1, -1)
    body: string = ""
  while true:
    a = sHeader.find("{.", i)
    if a < 0:
      break
    b = pragmaEnd(sHeader, a + 2)
    if b.past < 0:
      break
    body = sHeader[a + 2 ..< b.last]
    for token in splitTopLevel(body, ','):
      parsePragmaToken(token, f)
    i = b.past


proc docDirective(t: string): string {.role: parser, tag: "graph|parsing".} =
  ## t: one stripped line. The word after `## @`, so `## @tags a|b` gives
  ## `tags`. Empty when the line is not a doc directive. Whole words only:
  ## `tag` is never taken from `tags`.
  var
    body: string = ""
    k: int = 0
  result = ""
  if not t.startsWith("## @"):
    return
  body = t["## @".len .. ^1]
  while k < body.len and not body[k].isSpaceAscii:
    k = k + 1
  result = body[0 ..< k]

proc docValue(t, directive: string): string {.role: parser, tag: "graph|parsing".} =
  ## t: one stripped line; directive: its word from docDirective.
  ## Returns the text after that word.
  result = t["## @".len + directive.len .. ^1].strip()

proc addTagList(f: var FunctionInfo, v: string) {.role: helper, tag: "graph|parsing".} =
  ## f: the routine; v: names split by |, comma or semicolon.
  for s in v.split({'|', ',', ';'}):
    if s.strip().len > 0:
      addParsedText(f.pragmaTags, s.strip(), true)

proc addRiskList(f: var FunctionInfo, v: string) {.role: helper, tag: "graph|parsing".} =
  ## f: the routine; v: risk names split by | or comma.
  for s in v.split({'|', ','}):
    if s.strip().len > 0:
      addRiskTag(f, s.strip(), "")
      addParsedText(f.pragmaTags, "risk:" & s.strip().toLowerAscii(), true)

proc parseDocTags(ls: seq[string], iStart: int, f: var FunctionInfo) {.role: parser, tag: "graph|parsing".} =
  ## ls: file lines; iStart: the routine's first line; f: the routine.
  ## Reads the doc directives above the routine, going up until a line that is
  ## neither a directive nor a plain comment.
  var
    i: int = iStart - 1
    t: string = ""
    directive: string = ""
    v: string = ""
    r: FunctionRole = frUnknown
  while i >= 0:
    t = ls[i].strip()
    if t.len == 0:
      i = i - 1
      continue
    directive = docDirective(t)
    if directive.len == 0:
      if not t.startsWith("#"):
        break
      i = i - 1
      continue
    v = docValue(t, directive)
    case directive
    of "role":
      r = parseRole(v)
      if r != frUnknown and f.declaredRole == frUnknown:
        f.declaredRole = r
        f.role = r
        f.roleConfidence = 1.0
        f.roleReason = "doc role"
        addParsedText(f.pragmaTags, "role:" & roleToString(r), true)
    of "risk":
      addRiskList(f, v)
    of "issue":
      addParsedText(f.issueRefs, v)
      addParsedText(f.pragmaTags, "issue:" & v.toLowerAscii(), true)
    of "tag", "tags":
      addTagList(f, v)
    of "user_input", "input_handler":
      if parseBoolLike(v, true):
        markUserInputDeclared(f, "doc user_input")
        addParsedText(f.pragmaTags, "user_input", true)
      else:
        addParsedText(f.pragmaTags, "user_input:false", true)
    else:
      discard
    i = i - 1


proc collectLeadingComments(ls: seq[string], iStart: int): tuple[docLines: seq[string], commentLines: seq[string]] {.role: parser, tag: "graph|parsing".} =
  var
    i: int = iStart - 1
    docLines: seq[string] = @[]
    commentLines: seq[string] = @[]
    t: string = ""
    payload: string = ""
  while i >= 0:
    t = ls[i].strip()
    if t.len == 0:
      i = i - 1
      continue
    if not t.startsWith("#"):
      break
    payload = commentPayload(ls[i])
    if ls[i].strip().startsWith("##"):
      docLines.insert(payload, 0)
    else:
      commentLines.insert(payload, 0)
    i = i - 1
  result = (docLines, commentLines)


proc collectInnerComments(bodyLines: seq[string]): seq[string] {.role: parser, tag: "graph|parsing".} =
  var
    payload: string = ""
  result = @[]
  for line in bodyLines:
    payload = commentPayload(line)
    if payload.len > 0:
      result.add(payload)


proc buildTooltipText(f: FunctionInfo): string {.role: helper, tag: "graph".} =
  var
    lines: seq[string] = @[]
  lines.add(f.signature)
  if f.docCommentLines.len > 0:
    lines.add("")
    lines.add("Docs:")
    for line in f.docCommentLines:
      lines.add("  " & line)
  if f.leadingCommentLines.len > 0:
    lines.add("")
    lines.add("Comments:")
    for line in f.leadingCommentLines:
      lines.add("  " & line)
  if f.innerCommentLines.len > 0:
    lines.add("")
    lines.add("Inner Notes:")
    for line in f.innerCommentLines:
      lines.add("  " & line)
  result = lines.join("\n")


proc moduleDir(modulePath: string): string {.role: helper, tag: "graph|importContext".} =
  var
    i: int = -1
  i = modulePath.rfind('/')
  if i < 0:
    result = ""
    return
  result = modulePath[0 ..< i]


proc moduleTail(modulePath: string): string {.role: helper, tag: "graph|importContext".} =
  var
    i: int = -1
  i = modulePath.rfind('/')
  if i < 0:
    result = modulePath
    return
  result = modulePath[i + 1 .. ^1]


proc normalizeImportModule(currentModulePath, raw: string): string {.role: helper, tag: "graph|importContext".} =
  var
    t: string = ""
    base: seq[string] = @[]
    token: string = ""
    dir: string = ""
  t = raw.strip()
  if t.len == 0:
    result = ""
    return
  if t.contains("/") or t.contains("\\"):
    t = t.replace('\\', '/')
  else:
    t = t.replace('.', '/')
  if t.endsWith(".nim"):
    t = t[0 .. ^5]
  if t.startsWith("src/") or t.startsWith("tests/") or t.startsWith("tools/") or
      t.startsWith("evaluation/"):
    base = @[]
  else:
    dir = moduleDir(currentModulePath)
    if dir.len > 0:
      base = dir.split('/')
    else:
      base = @[]
  for part in t.split('/'):
    token = part.strip()
    case token
    of "", ".":
      discard
    of "..":
      if base.len > 0:
        base.setLen(base.len - 1)
    else:
      base.add(token)
  result = base.join("/")


proc addImportBinding(bs: var seq[ImportBinding], b: ImportBinding) {.role: helper, tag: "graph|importContext".} =
  for existing in bs:
    if existing.kind == b.kind and
        existing.modulePath == b.modulePath and
        existing.localName == b.localName and
        existing.remoteName == b.remoteName:
      return
  bs.add(b)


proc parseAliasSpec(raw: string): tuple[name: string, alias: string] {.role: parser, tag: "graph|importContext".} =
  var
    parts: seq[string] = @[]
  parts = raw.strip().split(" as ", maxsplit = 1)
  result.name = parts[0].strip()
  if parts.len == 2:
    result.alias = parts[1].strip()


proc parseImportBindings*(ls: seq[string], currentModulePath: string): seq[ImportBinding] {.role: parser, tag: "graph|importContext".} =
  ## ls: module lines; currentModulePath: repository-relative module name.
  ## The call graph and import statistics share this interpretation. Grouped
  ## bracket imports are not resolved yet and are deliberately skipped.
  var
    line: string = ""
    body: string = ""
    moduleSpec: tuple[name: string, alias: string] = default(tuple[name: string, alias: string])
    modulePath: string = ""
    item: string = ""
    symbolSpec: tuple[name: string, alias: string] = default(tuple[name: string, alias: string])
    splitIdx: int = -1
  result = @[]
  for raw in ls:
    line = stripComment(raw).strip()
    if line.len == 0:
      continue
    if line.startsWith("import "):
      body = line["import ".len .. ^1].strip()
      if '[' in body or ']' in body:
        continue
      for rawItem in splitTopLevel(body, ','):
        moduleSpec = parseAliasSpec(rawItem)
        modulePath = normalizeImportModule(currentModulePath, moduleSpec.name)
        if modulePath.len == 0:
          continue
        item = if moduleSpec.alias.len > 0: moduleSpec.alias else: moduleTail(modulePath)
        addImportBinding(result, ImportBinding(
          kind: ikModule,
          modulePath: modulePath,
          localName: item,
          remoteName: ""
        ))
    elif line.startsWith("from "):
      body = line["from ".len .. ^1].strip()
      splitIdx = body.find(" import ")
      if splitIdx < 0:
        continue
      modulePath = normalizeImportModule(currentModulePath, body[0 ..< splitIdx].strip())
      if modulePath.len == 0:
        continue
      body = body[splitIdx + " import ".len .. ^1].strip()
      if '[' in body or ']' in body:
        continue
      for rawItem in splitTopLevel(body, ','):
        symbolSpec = parseAliasSpec(rawItem)
        if symbolSpec.name.len == 0:
          continue
        item = if symbolSpec.alias.len > 0: symbolSpec.alias else: symbolSpec.name
        addImportBinding(result, ImportBinding(
          kind: ikSymbol,
          modulePath: modulePath,
          localName: item,
          remoteName: symbolSpec.name
        ))


proc addCall(cs: var seq[string], hs: var HashSet[string], name: string) {.role: helper, tag: "graph|parsing".} =
  var
    t: string = ""
  t = name.strip()
  if t.len == 0:
    return
  if t.toLowerAscii() in NimCallStopWords:
    return
  if t notin hs:
    hs.incl(t)
    cs.add(t)


proc genericCallAt(line: string, j: int): bool {.role: parser,
    tag: "graph|parsing".} =
  ## line/j: whether `[` at j opens type arguments of a call:
  ##   decode[FomkeRole](v)   -> true      rows[i]   -> false
  var
    d: int = 0
    k: int = j
  result = false
  if j >= line.len or line[j] != '[':
    return
  while k < line.len:
    if line[k] == '[':
      d = d + 1
    if line[k] == ']':
      d = d - 1
    if d == 0:
      return k + 1 < line.len and line[k + 1] == '('
    k = k + 1

proc nameAfterDot(line: string, i: int): tuple[name: string, next: int,
    called: bool] {.role: parser, tag: "graph|parsing".} =
  ## line: one comment-free line of Nim; i: index of the character to read.
  ## Only a `.` starts a name. Any other character gives an empty name and next = i + 1.
  ## name: the identifier after the dot (spaces may come first);
  ## next: index to continue from; called: true when a `(` follows the name.
  ## With no identifier after the dot, name is empty and next is i + 1.
  var
    j: int = i + 1
    k: int = 0
  result = (name: "", next: i + 1, called: false)
  if line[i] != '.':
    return
  while j < line.len and line[j].isSpaceAscii():
    j = j + 1
  if j >= line.len or not (line[j].isAlphaAscii() or line[j] == '_'):
    return
  k = j + 1
  while k < line.len and (line[k].isAlphaNumeric() or line[k] == '_'):
    k = k + 1
  result.name = line[j ..< k]
  result.next = k
  while k < line.len and line[k].isSpaceAscii():
    k = k + 1
  result.called = k < line.len and line[k] == '('

proc namesAfterDots(line: string, known: HashSet[string]): seq[string]
    {.role: parser, tag: "graph|parsing".} =
  ## line: one comment-free line of Nim; known: lowered names of this repository's routines.
  ## The names written after a dot in the line that belong to a routine here.
  var
    i: int = 0
    dotted: tuple[name: string, next: int, called: bool] = (name: "", next: 0, called: false)
  result = @[]
  while i < line.len:
    dotted = nameAfterDot(line, i)
    if dotted.name.toLowerAscii() in known:
      result.add(dotted.name)
    i = dotted.next

proc dottedNamesIn*(lines: seq[string], known: HashSet[string]): seq[string]
    {.role: parser, tag: "graph|parsing".} =
  ## lines: one file's lines; known: lowered names of this repository's routines.
  ## Names written after a dot with no bracket, such as `c.isDigit` used as a
  ## method. The call graph records only `.name(`, so these were missed.
  ## Only names that belong to a routine here are returned.
  result = @[]
  for raw in lines:
    result.add(namesAfterDots(stripComment(raw), known))

proc extractCalls*(bodyLines: seq[string]): seq[string] {.role: parser, tag: "graph|parsing".} =
  ## bodyLines: any lines of Nim. Every name written with a bracket
  ## after it. Exported because the diff review reads the lines a
  ## change removed, which belong to no routine at all.
  var
    seen: HashSet[string] = default(HashSet[string])
    line: string = ""
    i: int = 0
    i0: int = 0
    j: int = 0
    name: string = ""
    dotted: tuple[name: string, next: int, called: bool] = (name: "", next: 0, called: false)
  result = @[]
  seen = initHashSet[string]()
  for raw in bodyLines:
    line = stripComment(raw)
    i = 0
    while i < line.len:
      if line[i].isAlphaAscii() or line[i] == '_':
        i0 = i
        i = i + 1
        while i < line.len and (line[i].isAlphaNumeric() or line[i] == '_'):
          i = i + 1
        name = line[i0 ..< i]
        j = i
        while j < line.len and line[j].isSpaceAscii():
          j = j + 1
        if j < line.len and (line[j] == '(' or genericCallAt(line, j)):
          addCall(result, seen, name)
      elif line[i] == '.':
        dotted = nameAfterDot(line, i)
        if dotted.called:
          addCall(result, seen, dotted.name)
        i = dotted.next
      else:
        i = i + 1


proc detectUserInputSignals(calls: seq[string], bodyLines: seq[string]): seq[string] {.role: parser, tag: "graph|parsing".} =
  var
    seen: HashSet[string] = default(HashSet[string])
    t: string = ""
    lc: string = ""
  result = @[]
  seen = initHashSet[string]()
  for c in calls:
    lc = c.strip().toLowerAscii()
    if lc.len == 0:
      continue
    for hint in NimUserInputCallHints:
      if lc == hint:
        if c notin seen:
          seen.incl(c)
          result.add(c)
        break
  for raw in bodyLines:
    t = stripComment(raw).toLowerAscii().replace(" ", "")
    if t.len == 0:
      continue
    for hint in NimUserInputBodyHints:
      if hint in t:
        if hint notin seen:
          seen.incl(hint)
          result.add(hint)
        break


proc parseFunctionBlock(ls: seq[string], modulePath, sourcePath: string,
    fileBindings: seq[ImportBinding], iStart: int): tuple[ok: bool, f: FunctionInfo,
    iNext: int] {.role: parser, tag: "graph|parsing".} =
  var
    f: FunctionInfo = default(FunctionInfo)
    i: int = 0
    baseIndent: int = 0
    header: tuple[sHeader: string, iEnd: int] = default(tuple[sHeader: string, iEnd: int])
    nameData: tuple[name: string, isExported: bool] = default(tuple[name: string, isExported: bool])
    leading: tuple[docLines: seq[string], commentLines: seq[string]] = default(tuple[docLines: seq[string], commentLines: seq[string]])
    parsedParams: tuple[params: seq[string], sockets: seq[FunctionSocket]] = default(tuple[params: seq[string], sockets: seq[FunctionSocket]])
  if not isFunctionStartLine(ls[iStart]):
    result = (false, f, iStart + 1)
    return
  f = default(FunctionInfo)
  f.modulePath = modulePath
  f.importModulePath = toImportModulePath(modulePath)
  f.sourcePath = normalizeSlashes(sourcePath)
  f.declKind = detectFunctionKind(ls[iStart])
  nameData = extractFunctionNameData(ls[iStart])
  f.name = nameData.name
  f.isExported = nameData.isExported
  if f.name.len == 0:
    result = (false, f, iStart + 1)
    return
  f.lineStart = iStart + 1
  f.declaredRole = frUnknown
  f.role = frUnknown
  f.roleConfidence = 0.0
  f.roleReason = ""
  f.pragmaTags = @[]
  f.riskTags = @[]
  f.issueRefs = @[]
  f.importBindings = fileBindings
  f.userInputDeclared = false
  f.handlesUserInput = false
  f.userInputSignals = @[]
  f.userInputReason = ""
  header = parseHeader(ls, iStart)
  f.signature = header.sHeader
  parsedParams = parseParamSockets(header.sHeader)
  f.params = parsedParams.params
  f.sockets = parsedParams.sockets
  f.returnType = parseReturnType(header.sHeader, f.name)
  if f.returnType.len > 0:
    var
      resultSocket: FunctionSocket = default(FunctionSocket)
    resultSocket.name = "result"
    resultSocket.typeName = f.returnType
    resultSocket.direction = sdOutput
    resultSocket.sampleExpr = ""
    f.sockets.add(resultSocket)
  leading = collectLeadingComments(ls, iStart)
  f.docCommentLines = leading.docLines
  f.leadingCommentLines = leading.commentLines
  parseDocTags(ls, iStart, f)
  parsePragmas(header.sHeader, f)
  baseIndent = countIndent(ls[iStart])
  i = header.iEnd + 1
  f.bodyLines = @[]
  # A routine's body is what is indented under it. Anything at the
  # routine's own indentation, or further left, has ended it - not
  # only the next routine:
  #
  #   proc stream(n: int): seq[byte] =    <- indent 0, the body opens
  #     result = @[]                      <- indent 2, body
  #                                       <- blank, still body
  #   when isMainModule:                  <- indent 0. NOT this body.
  #     doAssert stream(1).len == 1
  #
  # Reading only the next routine as the end handed every trailing
  # `when isMainModule` block, and every `type` or `const` section
  # written after the last routine of a file, to whoever came last.
  # That routine then appeared to raise, to assert, to nest, and to
  # be far longer than it is, and every count drawn from a body was
  # wrong by however much sat below it.
  while i < ls.len:
    if ls[i].strip().len > 0 and countIndent(ls[i]) <= baseIndent:
      break
    f.bodyLines.add(ls[i])
    i = i + 1
  # Blank lines between the body and whatever follows belong to
  # neither, and counting them would put `lineEnd` past the routine.
  while f.bodyLines.len > 0 and f.bodyLines[^1].strip().len == 0:
    f.bodyLines.setLen(f.bodyLines.len - 1)
    i = i - 1
  f.lineEnd = i
  f.id = f.modulePath & "::" & f.name & ":" & $f.lineStart
  f.calls = extractCalls(f.bodyLines)
  f.innerCommentLines = collectInnerComments(f.bodyLines)
  for signal in detectUserInputSignals(f.calls, f.bodyLines):
    addParsedText(f.userInputSignals, signal)
  if f.userInputDeclared:
    f.handlesUserInput = true
    if f.userInputSignals.len > 0:
      f.userInputReason = "declared + io detection: " & f.userInputSignals.join(", ")
    elif f.userInputReason.len == 0:
      f.userInputReason = "declared user_input"
  elif f.userInputSignals.len > 0:
    f.handlesUserInput = true
    f.userInputReason = "io detection: " & f.userInputSignals.join(", ")
  if f.role == frUnknown and f.declaredRole != frUnknown:
    f.role = f.declaredRole
    f.roleConfidence = 1.0
    f.roleReason = "declared role"
  f.tooltipText = buildTooltipText(f)
  result = (true, f, i)


proc blankTripleQuoted(L: seq[string]): seq[string] {.role: parser, tag: "graph|parsing".} =
  ## L: one file's lines. Lines inside a """ string are blanked, so Nim text kept
  ## in a string (a test fixture, for example) is not read as code.
  ## Line count and line numbers stay the same.
  var
    inside: bool = false
  result = L
  for i in 0 ..< L.len:
    if inside:
      result[i] = ""
    if L[i].count("\"\"\"") mod 2 == 1:
      inside = not inside

proc parseNimFile*(rootDir, filePath: string): seq[FunctionInfo] {.role: parser, tag: "graph|parsing".} =
  var
    lines: seq[string] = @[]
    i: int = 0
    parsed: tuple[ok: bool, f: FunctionInfo, iNext: int] = default(tuple[ok: bool, f: FunctionInfo, iNext: int])
    modulePath: string = ""
    fileBindings: seq[ImportBinding] = @[]
  result = @[]
  lines = blankTripleQuoted(readLinesSafe(filePath))
  if lines.len == 0:
    return
  modulePath = toModulePath(rootDir, filePath)
  fileBindings = parseImportBindings(lines, modulePath)
  while i < lines.len:
    if isFunctionStartLine(lines[i]):
      parsed = parseFunctionBlock(lines, modulePath, filePath, fileBindings, i)
      if parsed.ok:
        result.add(parsed.f)
        if parsed.iNext <= i:
          i = i + 1
        else:
          i = parsed.iNext
        continue
    i = i + 1

proc parseFileAt(R: tuple[rootDir: string, files: seq[string]], i: int):
    seq[FunctionInfo] {.role: parser, tag: "graph|parsing".} =
  ## R: the tree and its files   i: one file. One file is one job.
  result = parseNimFile(R.rootDir, R.files[i])

proc parseNimFiles*(rootDir: string, files: seq[string]): seq[FunctionInfo]
    {.role: orchestrator, tag: "graph|parsing".} =
  ## rootDir: the tree   files: the Nim files in it.
  ## Every file parsed at once; the routines come back file by file, in
  ## the order the files were given, exactly as one loop would give them.
  result = @[]
  for part in parallelRange(files.len, (rootDir: rootDir, files: files),
      parseFileAt):
    result.add(part)

proc pragmaNamesIn*(lines: seq[string]): seq[string] {.role: parser,
    tag: "graph|parsing".} =
  ## lines: one file.
  ##
  ## Every name written in a pragma anywhere in it. A macro used as a
  ## pragma is applied by name and never called, so without this it
  ## reads as a routine nothing uses:
  ##
  ##   proc withdraw(a, b: int): int {.needs: b <= a.} =
  ##                                   ^^^^^ used here, called nowhere
  ##
  ## Only the leading name of each entry is taken. `{.needs: b <= a.}`
  ## yields `needs`, not `b` - what follows the colon is the argument
  ## and is read as ordinary code elsewhere.
  ##
  ## The whole file is read as one piece rather than a line at a time,
  ## because a pragma is often written across two:
  ##
  ##   proc withdraw(a, b: int): int {.needs: b <= a,
  ##       gives: result >= 0.} =
  ##
  ## Line by line, the opening brace never meets its closing one and
  ## both names are missed - which is how the very macros this was
  ## written for went on reading as dead.
  var
    stripped: seq[string] = @[]
    text: string = ""
    at: int = 0
    close: tuple[last, past: int] = (-1, -1)
    inside: string = ""
    name: string = ""
    k: int = 0
  result = @[]
  for raw in lines:
    stripped.add(stripComment(raw))
  text = stripped.join("\n")
  block:
    at = 0
    while at < text.len:
      at = text.find("{.", at)
      if at < 0:
        break
      close = pragmaEnd(text, at + 2)
      if close.past < 0:
        break
      inside = text[at + 2 ..< close.last]
      at = close.past
      for piece in splitTopLevel(inside, ','):
        name = piece.strip()
        k = 0
        while k < name.len and (name[k].isAlphaNumeric() or name[k] == '_'):
          k = k + 1
        name = name[0 ..< k]
        if name.len > 0 and name notin result:
          result.add(name)

proc topLevelCalls*(lines: seq[string], A: seq[FunctionInfo]): seq[string]
    {.role: parser, tag: "graph|parsing".} =
  ## lines: one file   A: the routines declared in it.
  ##
  ## What is called from the parts of the file that belong to no
  ## routine - a `when isMainModule` block, a module-level `var`
  ## initialised by a call, a `static:` section at the foot. A call is
  ## a call whoever makes it, and leaving these out made every routine
  ## only ever called from such a place look like dead weight.
  var
    covered: HashSet[int] = initHashSet[int]()
    rest: seq[string] = @[]
    i: int = 0
  result = @[]
  for f in A:
    i = f.lineStart - 1
    while i < f.lineEnd and i < lines.len:
      covered.incl(i)
      i = i + 1
  i = 0
  while i < lines.len:
    if i notin covered:
      rest.add(lines[i])
    i = i + 1
  result = extractCalls(rest)

proc nameEndsAt(s: string, start: int): int {.role: parser,
    tag: "graph|parsing".} =
  ## s: one line   start: where a name begins. The index just past it.
  result = start
  while result < s.len and (s[result].isAlphaNumeric() or s[result] == '_'):
    result = result + 1

proc edgeBefore(s: string, i: int): char {.role: parser,
    tag: "graph|parsing".} =
  ## s/i: the first non-space character left of `i`, or ' ' at the start.
  var
    k: int = i - 1
  result = ' '
  while k >= 0 and s[k] == ' ':
    k = k - 1
  if k >= 0:
    result = s[k]

proc edgeAfter(s: string, i: int): char {.role: parser,
    tag: "graph|parsing".} =
  ## s/i: the first non-space character from `i` on, or ' ' at the end.
  var
    k: int = i
  result = ' '
  while k < s.len and s[k] == ' ':
    k = k + 1
  if k < s.len:
    result = s[k]

proc addPassedNames(s: string, known: HashSet[string], prevEnd: char,
    R: var seq[string]) {.role: truthBuilder, tag: "graph|parsing".} =
  ## s: one line, comments gone   known: routine names, lowered
  ## prevEnd: last character of the line before, which stands in for the
  ##   edge when a name opens a continuation line:  f(a, "x",\n    check)
  ## R: names found so far, added to.
  var
    i: int = 0
    stop: int = 0
    name: string = ""
    before: char = ' '
  while i < s.len:
    stop = nameEndsAt(s, i)
    if stop == i:
      i = i + 1
      continue
    name = s[i ..< stop]
    before = edgeBefore(s, i)
    if before == ' ':
      before = prevEnd
    if before in {'(', ',', '[', ':', '='} and
        (edgeAfter(s, stop) in {',', ')', ']', ' '} or
          (before == '=' and edgeAfter(s, stop) == '(')) and
        (known.len == 0 or name.toLowerAscii() in known) and name notin R:
      R.add(name)
    i = stop

proc passedNames*(lines: seq[string], known: HashSet[string]): seq[string]
    {.role: parser, tag: "graph|parsing".} =
  ## lines: one file   known: every routine name in the tree, lowered.
  ##
  ## Routines handed over by name instead of called. The name sits alone
  ## between two argument edges or after `:` and `=`, so nothing reads it as a call:
  ##
  ##   createThread(t, serveThread, args)    <- serveThread runs, on a thread
  ##   rows.sort(cmpRows)                    <- cmpRows runs, inside sort
  ##   Command(name: "info", run: cmdInfo)   <- cmdInfo runs, from a table
  ##
  ## Only names of real routines count, so an ordinary variable passed
  ## the same way is never mistaken for one. An empty `known` keeps every
  ## name, for a caller that resolves them itself later.
  var
    s: string = ""
    prevEnd: char = ' '
  result = @[]
  for raw in lines:
    s = stripComment(raw)
    addPassedNames(s, known, prevEnd, result)
    if s.strip().len > 0:
      prevEnd = s.strip()[^1]

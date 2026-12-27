## ================================================================
## | big_regions.nim  <-  big-region interaction opportunities      |
## |---------------------------------------------------------------|
## | Where is there room on the screen for one more quick gesture?  |
## | A large place where the wheel, the middle button or a swipe    |
## | does nothing can take one, instead of another hotkey or one    |
## | more button.                                                   |
## |                                                                |
## |   otter-repo-graph regions .            text                   |
## |   otter-repo-graph regions . --json                            |
## ================================================================
##
##   build/**/<state>.json   where every thing stands (nimble testWindow) ──┐
##   build/**/*.uix          the same of a phone (uiautomator dump)        ──┼─▶ cells of 8 px ─▶ regions
##   src/**/*.xml            which class answers which gesture (Sindri)    ──┘
##
## Def. 1 (gesture).  mouse: press, middle, right, wheel, back, forward.
##                    finger: press, hold, swipe left, right, up, down.
## Def. 2 (free).     A cell is free for a gesture when neither the topmost thing on it nor anything
##                    that thing sits in answers the gesture.
## Def. 3 (region).   A box with a name (a class) that covers a good part of the screen, or lies along
##                    one of its edges. An edge is hit without aiming, so it counts twice.
##
## Def. 4 (everywhere). Back and forward are heard by a window as a whole, never by one place of it: they get
##                    one line for the program (`onBack` in the xml, KeyMouseForward in the code).
##
## Limits: a thing with a gesture but no class cannot be found in the pictures (counted in the report).
## A place that is right as it is says so in any .xml or .nim file:   otter: region <class> <reason>

import std/[algorithm, json, math, os, sets, strutils, tables]

import runePragmas

type
  Gesture* = enum
    geLeft = "press", geMiddle = "middle button", geRight = "right button", geWheel = "wheel",
    geBack = "back button", geForward = "forward button", geHold = "hold",
    geSwipeLeft = "swipe left", geSwipeRight = "swipe right", geSwipeUp = "swipe up", geSwipeDown = "swipe down"
  Gestures* = set[Gesture]
  RegionNode* {.role: preparedData.} = object
    ## one thing that is seen
    classes*: seq[string]
    x*, y*, w*, h*: float
    wide*, high*: float        ## what is inside of it
    does*: Gestures
  BigRegion* {.role: preparedData.} = object
    name*, state*: string
    w*, h*: float
    edges*: seq[string]
    free*: array[Gesture, float]          ## 0 .. 1
    score*: float
  RegionReport* {.role: preparedData.} = object
    regions*: seq[BigRegion]
    states*, nameless*: int
    finger*: bool
    nowhere*: Gestures         ## Def. 4: heard by no window of the program
    error*: string

const
  MouseGestures* = {geLeft .. geWheel}
  WholeWindow = {geBack, geForward}
  FingerGestures* = {geLeft, geHold .. geSwipeDown}
  Swipes = {geSwipeLeft .. geSwipeDown}
  Cell = 8.0
  ThinBar = 120.0              ## px: a window this flat lies along an edge of the screen; which one is not known
  MostStates = 400
  MostBytes = 8_000_000
  MostNodes = 20_000
  MostSide = 20_000.0
  LeastPart = 0.08             ## of the screen
  LeastEdgePart = 0.012
  FreeEnough* = 0.6
  Shown = 8

# ───────────────────────────────────────────────────────────── which class answers what

proc gesturesOf(name: string): Gestures {.role: parser, tag: "stats".} =
  case name.toLowerAscii
  of "onclick", "onpress": {geLeft}
  of "onmenu": {geRight, geHold}
  of "onhold": {geHold}
  of "onmiddle": {geMiddle}
  of "onwheel": {geWheel, geSwipeUp, geSwipeDown}
  of "onslide", "ondrag", "sortable", "takes", "slot", "grip": Swipes
  of "onback": {geBack}
  else: {}

proc gesturesOfTag(tag: string): Gestures {.role: parser, tag: "stats".} =
  case tag
  of "Button", "Select", "CheckBox", "Switch": {geLeft}
  of "TextInput", "TextArea": {geLeft, geRight, geMiddle, geHold}
  of "Range", "Slider": {geLeft} + Swipes
  else: {}

proc attributesOf(s: string; i: var int): seq[(string, string)] {.role: parser, tag: "stats".} =
  ## i: just behind the name of a tag; afterwards on its ">".
  var name = ""
  while i < s.len and s[i] != '>':
    if s[i] == '"':
      let e = s.find('"', i + 1)
      if e < 0:
        i = s.len
        return
      result.add (name.strip(chars = {'=', ' ', '\n', '\t', '/', '\r'}), s[i + 1 ..< e])
      name = ""
      i = e
    else: name.add s[i]
    inc i

proc readXml*(text: string; T: var Table[string, Gestures]; nameless: var int) {.role: truthBuilder, input: thirdParty, tag: "stats".} =
  ## text: a Sindri file. Adds to T what each class in it answers.
  var i = 0
  while i < text.len:
    if text.continuesWith("<!--", i):
      let e = text.find("-->", i)
      if e < 0: return
      i = e + 3
      continue
    if text[i] != '<' or i + 1 >= text.len or text[i + 1] notin Letters:
      inc i
      continue
    var
      j = i + 1
      does: Gestures = {}
      classes: seq[string] = @[]
    while j < text.len and text[j] in IdentChars: inc j
    does = gesturesOfTag(text[i + 1 ..< j])
    i = j
    for (key, value) in attributesOf(text, i):
      does = does + gesturesOf(key)
      if key == "class":
        for c in value.splitWhitespace:
          if '{' notin c and '}' notin c: classes.add c
    if does == {}: continue
    if classes.len == 0: inc nameless
    else: T.mgetOrPut(classes[0], {}).incl does

# ───────────────────────────────────────────────────────────── what stands where

proc num(n: JsonNode; key: string): float {.role: sanitizer, tag: "stats".} =
  result = n{key}.getFloat()
  if result.classify in {fcNan, fcInf, fcNegInf}: result = 0
  result = clamp(result, -MostSide, MostSide)

proc nodesOf*(root: JsonNode; T: Table[string, Gestures]): seq[RegionNode] {.role: parser, input: thirdParty, tag: "stats".} =
  ## root: what the window test wrote. Empty when it is another kind of json.
  if root == nil or root.kind != JArray: return
  for n in root:
    if n.kind != JObject or not n.hasKey("classes") or not n.hasKey("w"): return @[]
    if result.len >= MostNodes: return
    if n{"opacity"}.getFloat(1.0) <= 0.01: continue
    var r = RegionNode(classes: n["classes"].getStr.splitWhitespace, x: n.num("x"), y: n.num("y"), w: n.num("w"), h: n.num("h"))
    let c = n{"content"}
    if c != nil and c.kind == JArray and c.len == 2: (r.wide, r.high) = (c[0].getFloat, c[1].getFloat)
    for k in r.classes: r.does = r.does + T.getOrDefault(k)
    result.add r

proc bounds(s: string): tuple[x, y, w, h: float] {.role: parser, input: thirdParty, tag: "stats".} =
  ## "[0,63][1080,210]"
  var N: seq[float] = @[]
  for p in s.split({'[', ']', ','}):
    if p.len in 1 .. 6 and p.allCharsInSet(Digits + {'-'}) and p != "-": N.add clamp(try: parseFloat(p) except ValueError: 0.0, -MostSide, MostSide)
  if N.len == 4: result = (N[0], N[1], N[2] - N[0], N[3] - N[1])

proc phoneNodes*(text: string): seq[RegionNode] {.role: parser, input: thirdParty, tag: "stats".} =
  ## text: what `uiautomator dump` wrote.
  var i = text.find("<node")
  while i >= 0 and result.len < MostNodes:
    i += 5
    var
      r = RegionNode()
      id, kind = ""
    for (key, value) in attributesOf(text, i):
      case key
      of "bounds": (r.x, r.y, r.w, r.h) = bounds(value)
      of "resource-id": id = value.rsplit('/', 1)[^1]
      of "class": kind = value.rsplit('.', 1)[^1]
      of "clickable": (if value == "true": r.does.incl geLeft)
      of "long-clickable": (if value == "true": r.does.incl geHold)
      of "scrollable": (if value == "true": r.does = r.does + {geSwipeUp, geSwipeDown})
      else: discard
    if "Horizontal" in kind or "Pager" in kind:
      if geSwipeUp in r.does: r.does = r.does - {geSwipeUp, geSwipeDown} + {geSwipeLeft, geSwipeRight}
    r.classes = @[if id.len > 0: id else: kind]
    result.add r
    i = text.find("<node", i)

# ───────────────────────────────────────────────────────────── cells and regions

proc holds(a, b: RegionNode): bool {.role: math, tag: "stats".} =
  b.x >= a.x - 1 and b.y >= a.y - 1 and b.x + b.w <= a.x + a.w + 1 and b.y + b.h <= a.y + a.h + 1

proc scrolls(n: RegionNode): Gestures {.role: parser, tag: "stats".} =
  ## A list that is longer than its room already uses the wheel.
  if n.high > n.h + 2 and n.h > 40: result = {geWheel, geSwipeUp, geSwipeDown}
  if n.wide > n.w + 2 and n.w > 80: result = result + {geSwipeLeft, geSwipeRight}

proc edgesOf(n, window: RegionNode; x0, y0, x1, y1: float): seq[string] {.role: parser, tag: "stats".} =
  ## An open menu may reach further than the window: its outer side is no edge of the screen.
  if window.h <= ThinBar and y1 - y0 <= ThinBar and window.holds(n): return @["screen's"]
  if n.y <= y0 + 1 and window.y <= y0 + 1: result.add "top"
  if n.y + n.h >= y1 - 1 and window.y + window.h >= y1 - 1: result.add "bottom"
  if n.x <= x0 + 1 and window.x <= x0 + 1: result.add "left"
  if n.x + n.w >= x1 - 1 and window.x + window.w >= x1 - 1: result.add "right"

proc regionsOf*(N: seq[RegionNode]; state: string): seq[BigRegion] {.role: truthBuilder, tag: "stats".} =
  ## N: in the order they are painted; a thing comes after the one it sits in.
  if N.len == 0: return
  var
    (x0, y0, x1, y1) = (Inf, Inf, -Inf, -Inf)
    up = newSeq[int](N.len)               # the thing it sits in, -1 = none
    does = newSeq[Gestures](N.len)
    stack: seq[int] = @[]
  for n in N:
    if n.w < 1 or n.h < 1: continue
    (x0, y0, x1, y1) = (min(x0, n.x), min(y0, n.y), max(x1, n.x + n.w), max(y1, n.y + n.h))
  if x1 <= x0 or y1 <= y0: return
  let
    cols = int(ceil((x1 - x0) / Cell))
    rows = int(ceil((y1 - y0) / Cell))
    whole = (x1 - x0) * (y1 - y0)
  if cols * rows > 4_000_000: return
  var top = newSeq[int](cols * rows)
  for c in top.mitems: c = -1
  for i, n in N:
    while stack.len > 0 and not N[stack[^1]].holds(n): discard stack.pop
    up[i] = (if stack.len > 0: stack[^1] else: -1)
    does[i] = n.does + n.scrolls + (if up[i] >= 0: does[up[i]] else: {})
    stack.add i
    if n.w < 1 or n.h < 1: continue
    # a cell belongs to a thing when its middle does
    let
      (a, b) = (max(0, int(ceil((n.x - x0) / Cell - 0.5))), min(cols, int(ceil((n.x + n.w - x0) / Cell - 0.5))))
      (c, d) = (max(0, int(ceil((n.y - y0) / Cell - 0.5))), min(rows, int(ceil((n.y + n.h - y0) / Cell - 0.5))))
    for r in c ..< d:
      for k in a ..< b: top[r * cols + k] = i
  # every cell is counted for the topmost thing on it and for all it sits in
  var
    total = newSeq[int](N.len)
    free = newSeq[array[Gesture, int]](N.len)
  for t in top:
    var at = t
    while at >= 0:
      inc total[at]
      for g in Gesture:
        if g notin does[t]: inc free[at][g]
      at = up[at]
  for i, n in N:
    if n.classes.len == 0 or total[i] == 0: continue
    let
      part = float(total[i]) * Cell * Cell / whole
      edges = n.edgesOf(N[0], x0, y0, x1, y1)
    if part < (if edges.len > 0: LeastEdgePart else: LeastPart): continue
    var b = BigRegion(name: n.classes[0], state: state, w: n.w, h: n.h, edges: edges)
    for g in Gesture: b.free[g] = float(free[i][g]) / float(total[i])
    b.score = part * (if edges.len > 0: 2.0 else: 1.0)
    result.add b

proc offered*(b: BigRegion; finger: bool): Gestures {.role: parser, tag: "stats".} =
  ## What the region still has room for.
  for g in (if finger: FingerGestures else: MouseGestures):
    if b.free[g] >= FreeEnough: result.incl g

proc merged*(R: seq[BigRegion]; finger: bool): seq[BigRegion] {.role: truthBuilder, tag: "stats".} =
  ## One line per name: the state in which it is largest. A gesture is free only when it is free in every state.
  var T = initOrderedTable[string, BigRegion]()
  for r in R:
    if r.name notin T:
      T[r.name] = r
      continue
    var a = T[r.name]
    let least = a.free
    if r.score > a.score: a = r
    for g in Gesture: a.free[g] = min(least[g], r.free[g])
    T[r.name] = a
  for r in T.values:
    if r.offered(finger) - {geLeft} != {}: result.add r
  result.sort(proc(a, b: BigRegion): int = cmp(b.score, a.score))
  # a box that only wraps another one says the same thing twice
  var K: seq[BigRegion] = @[]
  for r in result:
    var twice = false
    for k in K: twice = twice or (abs(k.w * k.h - r.w * r.h) < 0.1 * k.w * k.h and abs(k.w - r.w) < 0.1 * k.w and k.offered(finger) == r.offered(finger))
    if not twice: K.add r
  result = K

# ───────────────────────────────────────────────────────────── the repository

proc partFiles(dir, text: string): seq[string] {.role: parser, input: thirdParty, tag: "stats".} =
  ## parts="Atlas-UIKit:src/x.xml mine.xml": the files of other repositories, beside this one or below submodules.
  let i = text.find("parts=\"")
  if i < 0: return
  let e = text.find('"', i + 7)
  if e < 0: return
  for w in text[i + 7 ..< e].splitWhitespace:
    let p = w.split(':', 1)
    if p.len != 2 or ".." in w or not p[1].endsWith(".xml") or p[0].contains('/') or p[1].startsWith("/"): continue
    for at in [dir.parentDir / p[0] / p[1], dir / "submodules" / p[0] / p[1]]:
      if fileExists(at):
        result.add at
        break

proc textOf(path: string): string {.role: dataFetcher, tag: "stats".} =
  try:
    if getFileSize(path) <= MostBytes: result = readFile(path)
  except CatchableError: discard

proc wordsKept(text: string; K: var HashSet[string]) {.role: parser, tag: "stats".} =
  ## "otter: region <class> <reason>"; without a reason it does not count.
  var i = text.find("otter: region ")
  while i >= 0:
    let e = text.find('\n', i)
    let W = text[i + 14 ..< (if e < 0: text.len else: e)].replace("-->", "").splitWhitespace
    if W.len >= 2: K.incl W[0]
    i = text.find("otter: region ", i + 14)

proc picturesOf(dir: string): seq[string] {.role: dataFetcher, tag: "stats".} =
  if not dirExists(dir / "build"): return
  for f in walkDirRec(dir / "build"):
    if "nimcache" in f or "/homes/" in f or "/cache" in f: continue
    if f.endsWith(".uix") or f.endsWith(".json"): result.add f
  result.sort()

proc bigRegionsOf*(root: string; files: seq[string]; finger = false): RegionReport {.role: metaOrchestrator, input: thirdParty, tag: "stats".} =
  ## root: the repository   files: its source files   finger: look for touch gestures even in a wide window.
  let dir = absolutePath(root).normalizedPath
  var
    T = initTable[string, Gestures]()
    kept = initHashSet[string]()
    R: seq[BigRegion] = @[]
    X: seq[string] = @[]
    (tall, wide) = (0, 0)
    heard: Gestures = {}
  result.finger = finger
  if dirExists(dir / "src"):
    for f in walkDirRec(dir / "src"):
      if f.endsWith(".xml") and "/build/" notin f: X.add f
  for f in files:
    if not f.endsWith(".nim"): continue
    let s = textOf(if f.isAbsolute: f else: dir / f)
    wordsKept(s, kept)
    if "mouseforward" in s.toLowerAscii: heard.incl geForward
  for f in X:
    let s = textOf(f)
    wordsKept(s, kept)
    readXml(s, T, result.nameless)
    if "onBack=" in s: heard.incl geBack
    for p in partFiles(dir, s): readXml(textOf(p), T, result.nameless)
  for f in picturesOf(dir):
    if result.states >= MostStates: break
    var N: seq[RegionNode] = @[]
    if f.endsWith(".uix"):
      N = phoneNodes(textOf(f))
      result.finger = true
    else:
      try: N = nodesOf(parseJson(textOf(f)), T) except CatchableError: discard
    if N.len == 0: continue
    if N[0].h > N[0].w: inc tall else: inc wide
    inc result.states
    R.add regionsOf(N, f.splitFile.name)
  if result.states == 0:
    result.error = "no measured pictures below build/: run the window test first (nimble testWindow), or put a phone's `uiautomator dump` there as <name>.uix"
    return
  result.finger = result.finger or tall > wide
  if not result.finger: result.nowhere = WholeWindow - heard
  for r in merged(R, result.finger):
    if r.name notin kept: result.regions.add r

proc placeWords(b: BigRegion): string {.role: parser, tag: "stats".} =
  result = $int(b.w) & "x" & $int(b.h)
  if b.edges.len > 0: result.add ", at the " & b.edges.join("+") & (if b.edges.len > 1: " edges" else: " edge")

proc bigRegionLines*(r: RegionReport): seq[string] {.role: dataWriter, tag: "stats".} =
  if r.error.len > 0: return @["regions: " & r.error]
  result.add "big-region interaction opportunities: " & $r.regions.len & " region(s) in " & $r.states & " picture(s), " & (if r.finger: "finger" else: "mouse")
  for i, b in r.regions:
    if i >= Shown:
      result.add "  ... and " & $(r.regions.len - Shown) & " smaller ones (--json has all)"
      break
    var W: seq[string] = @[]
    for g in b.offered(r.finger): W.add $g & " " & $int(round(100 * b.free[g])) & "%"
    result.add "  OPPORTUNITY ." & b.name & "  (" & b.placeWords & "; picture " & b.state & ")  free: " & W.join(", ")
  for g in r.nowhere: result.add "  the " & $g & " of the mouse is heard nowhere in the program"
  if r.nameless > 0: result.add "  " & $r.nameless & " thing(s) answer a gesture but have no class: not seen in the pictures"
  if r.finger: result.add "  fits: swipe left/right = the neighbour (day, tab, page) · swipe down = close or reload · hold = the menu of the thing"
  else: result.add "  fits: wheel = the neighbour (workspace, day, tab, value) · middle = a second copy, or close · right = the menu of the thing"

proc bigRegionsJson*(r: RegionReport): string {.role: dataWriter, tag: "stats".} =
  var A = newJArray()
  for b in r.regions:
    var F = newJObject()
    for g in b.offered(r.finger): F[$g] = %b.free[g]
    A.add %*{"class": b.name, "picture": b.state, "w": b.w, "h": b.h, "edges": b.edges, "score": b.score, "free": F}
  result = pretty(%*{"error": r.error, "pictures": r.states, "finger": r.finger, "nameless": r.nameless, "nowhere": r.nowhere.len, "regions": A})

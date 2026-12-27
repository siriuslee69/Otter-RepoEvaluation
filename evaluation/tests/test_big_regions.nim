## Big regions <- where a wheel, a button or a swipe still does nothing.
import std/[json, os, strutils, tables, unittest]
import runePragmas
import ../../src/protocols/code_stats/big_regions

const Bar = """<Window dock="bottom"><!-- <HBox class="ghost" onWheel="x"/> -->
  <HBox class="bar" onWheel="turn(dy)"><Button class="key" tip="a > b" onClick="go()" onMiddle="twice()"/></HBox>
  <Scroll class="list"/><VBox class="page"/><Button onClick="nameless()"/></Window>"""

proc box(c: string; x, y, w, h: float; high = 0.0): JsonNode = %*{"classes": c, "x": x, "y": y, "w": w, "h": h, "opacity": 1.0, "content": [w, max(h, high)]}

proc put(path, text: string) =
  createDir(path.parentDir)
  writeFile(path, text)

suite "big regions":
  # {.testKind: tkUnit, covers: "readXml".}
  test "what a class answers is read off the file, comments left out":
    var
      T = initTable[string, Gestures]()
      n = 0
    readXml(Bar, T, n)
    check geWheel in T["bar"] and T["key"] == {geLeft, geMiddle} and "ghost" notin T and n == 1

  # {.testKind: tkUnit, covers: "regionsOf|merged|bigRegionsOf".}
  test "the free gestures of a page, a list and a bar":
    let root = getTempDir() / "otter_big_regions" / "App"
    removeDir(root.parentDir)
    put(root / "src/app.xml", Bar)
    put(root / "build/window/one.json", $ %*[box("", 0, 0, 1000, 800), box("page", 0, 0, 500, 750), box("list", 500, 0, 500, 750, 3000), box("bar", 0, 750, 1000, 50), box("key", 0, 750, 100, 50)])
    put(root / "build/window/plan.json", """{"steps": []}""")
    let r = bigRegionsOf(root, @[])
    var N = initTable[string, Gestures]()
    for b in r.regions: N[b.name] = b.offered(false)
    check r.states == 1 and not r.finger and r.nowhere == {geBack, geForward}
    check geWheel in N["page"] and geMiddle in N["page"]
    check geWheel notin N["list"] and geRight in N["list"]        # it scrolls: the wheel is taken
    check geWheel notin N["bar"] and geMiddle in N["bar"]
    check "bottom" in bigRegionLines(r).join("\n")
    check parseJson(bigRegionsJson(r))["regions"].len == 3
    # a place that is right as it is
    put(root / "src/more.xml", "<!-- otter: region page nothing to step through here --><!--\n otter: region list -->")
    let s = bigRegionsOf(root, @[])
    check s.regions.len == 2                                      # list gave no reason, so it stays
    removeDir(root.parentDir)

  # {.testKind: tkUnit, covers: "phoneNodes|bigRegionsOf".}
  test "a phone's dump gives finger gestures":
    let root = getTempDir() / "otter_big_regions_phone"
    removeDir(root)
    put(root / "build/a.uix", """<hierarchy><node resource-id="x:id/feed" class="a.RecyclerView" clickable="false" scrollable="true" bounds="[0,0][1000,1800]"><node resource-id="x:id/row" class="a.View" clickable="true" long-clickable="true" bounds="[0,0][1000,200]"/></node><node resource-id="x:id/tabs" class="a.View" clickable="false" bounds="[0,1800][1000,2000]"/></hierarchy>""")
    let r = bigRegionsOf(root, @[])
    check r.finger and r.regions.len == 3
    for b in r.regions:
      check geSwipeLeft in b.offered(true)
      check (geSwipeUp in b.offered(true)) == (b.name == "tabs")
      check (geHold in b.offered(true)) == (b.name != "row")
    removeDir(root)

  # {.testKind: tkFuzz, covers: "readXml|nodesOf|phoneNodes|regionsOf".}
  test "broken files are read as nothing":
    var
      T = initTable[string, Gestures]()
      n = 0
    for s in ["<", "<a", "<a b=\"", "<!--", "<Button class=\"", "<<<>>>", "\x00<A \"\"\"", "<node bounds=\"[9999999,1][--,2]\""]:
      readXml(s, T, n)
      discard regionsOf(phoneNodes(s), "x")
    for s in ["[]", "[1]", "{}", "null", """[{"classes": 5, "w": "a"}]""", """[{"classes": "a", "x": -1e300, "y": 1e300, "w": 1e300, "h": 1e300}]"""]:
      discard regionsOf(nodesOf(parseJson(s), T), "x")
    check bigRegionsOf(getTempDir() / "otter_no_such_place", @[]).error.len > 0

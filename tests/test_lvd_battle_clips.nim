## A recording must reproduce the original trial, including spell preparation.
import std/[json, strutils]
import ../games/light_vs_dark/tests/trafficfixture
import ../tools/lvd/[arena_bounds, balance_rules, battle_catalog, build_order_sim, opening_catalog]

proc checkTrial(label: string, mirror: int) =
  var last = -1
  var furthestArcher = 0'i32
  let recorded = observeBattle(label, 1, mirror, proc(w: World) =
    doAssert w.tick == last + 1
    last = w.tick.int
    if w.tick == 0:
      for y in 0'i32 ..< w.map.side:
        for x in 0'i32 ..< w.map.side:
          doAssert w.terrainOpen(x, y) == (x in ArenaMinX..ArenaMaxX and y in ArenaMinY..ArenaMaxY)
    for unit in w.units:
      doAssert w.terrainOpen(unit.tile.x, unit.tile.y)
      if unit.kind == ArcherUnit:
        furthestArcher = max(furthestArcher, abs(unit.tile.x.int32 - ArenaCenter))
      if unit.kind in {MageUnit, ClericUnit} and unit.holdFire:
        doAssert w.tick <= SpellWindupTicks
  )
  doAssert recorded == observeBattle(label, 1, mirror, nil)
  doAssert last > SpellWindupTicks
  let seconds = parseFloat(recorded.split(',')[15])
  doAssert abs(seconds - last.float / TickRate.float) < 0.006
  if label in ["archers7-soldiers8-u0","soldiers17-archers7-u0"]:
    # Archers retreat past the old square. A larger force may catch the
    # last archer just before the wall.
    doAssert furthestArcher > ArenaHeight div 2
    if label == "archers7-soldiers8-u0":
      doAssert furthestArcher == ArenaWidth div 2
    doAssert recorded.split(',')[14] in ["A", "B"]

for mirror in 0..1:
  checkTrial("archers7-soldiers8-u0", mirror)
  checkTrial("soldiers17-archers7-u0", mirror)
  checkTrial("skeleton-package-archers-u0", mirror)
checkTrial("daemon-skeleton-package-u0", 1)
doAssert meets("winA", "A")
doAssert not meets("winA", "draw")
doAssert not meets("winA", "timeout")
doAssert meets("holdA", "draw")
doAssert meets("holdA", "timeout")
doAssert not meets("nonLossA", "B")

let
  source = parseFile("docs/lvd-balance/build-orders.json")
  plans = openingPlans(source)
  first = plans["goals"][0]
  single = %*{"scenario": plans["scenario"], "goals": [first]}
  runs = measureBuildOrders(single)
  fastest = fastestOpenings(single, runs)
doAssert plans["goals"].len == source["goals"].len
doAssert fastest["goals"][0]["candidates"].len == 1
var lastTick = -1
let replay = measureBuildOrders(fastest, proc(w: World) =
  doAssert w.tick.int == lastTick + 1
  lastTick = w.tick.int
)
let run = fastest["goals"][0]["run"]
doAssert lastTick == run["ticks"].getInt
doAssert replay["goals"][0]["runs"][0]["events"] == run["events"]
doAssert replay["goals"][0]["runs"][0]["finalStateHash"] == run["finalStateHash"]

let
  tie = %*{"goals": [{"id": "demo", "title": "Demo", "targets": {},
    "candidates": [{"planId": "one"}, {"planId": "two"}]}]}
  clock = %*{"scenario": {}, "goals": [{"id": "demo", "runs": [
    {"planId": "one", "completed": true, "ticks": 50},
    {"planId": "two", "completed": true, "ticks": 50}]}]}
doAssert fastestOpenings(tie, clock)["goals"][0]["run"]["planId"].getStr == "one"
clock["goals"][0]["runs"][1]["ticks"] = %40
doAssert fastestOpenings(tie, clock)["goals"][0]["run"]["planId"].getStr == "two"
clock["goals"][0]["runs"][1]["completed"] = %false
doAssert fastestOpenings(tie, clock)["goals"][0]["run"]["planId"].getStr == "one"

for spec in tiers()["cases"]:
  if spec["goal"].getStr != "winA":
    doAssert spec["goal"].getStr == "holdA" and spec["a"]["kind"].getStr.endsWith("Towers")
  doAssert spec["tier"].getInt in 1..3
  doAssert not spec.getOrDefault("archived").getBool
  doAssert spec["section"].getStr != "Upgrade value"

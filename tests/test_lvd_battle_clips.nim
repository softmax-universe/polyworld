## A recording must reproduce the original trial, including spell preparation.
import std/[json, strutils]
import ../games/light_vs_dark/tests/trafficfixture
import ../tools/lvd/[balance_rules, battle_catalog, build_order_sim, opening_catalog]

proc checkTrial(label: string, mirror: int) =
  var last = -1
  let recorded = observeBattle(label, 1, mirror, proc(w: World) =
    doAssert w.tick == last + 1
    last = w.tick.int
  )
  doAssert recorded == observeBattle(label, 1, mirror, nil)
  doAssert last > SpellWindupTicks
  let seconds = parseFloat(recorded.split(',')[15])
  doAssert abs(seconds - last.float / TickRate.float) < 0.006

checkTrial("archers7-soldiers8-u0", 0)
checkTrial("daemon-skeleton-package-u0", 1)
doAssert meets("winA", "A", 1, 0, 10)
doAssert not meets("winA", "draw", 0, 0, 10)
doAssert meets("holdA", "draw", 0, 0, 10)
doAssert not meets("nonLossA", "B", 0, 1, 10)
doAssert meets("surviveA", "timeout", 1, 1, 180)
doAssert not meets("surviveA", "timeout", 1, 1, 179)
doAssert not meets("surviveA", "draw", 0, 0, 180)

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
  doAssert spec["tier"].getInt in 1..3
  doAssert not spec.getOrDefault("archived").getBool
  doAssert spec["section"].getStr != "Upgrade value"

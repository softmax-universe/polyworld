## Verify the opening harness runs real timed commands on the stock 1v1 map.
import std/[json, sequtils]
import ../tools/lvd/build_order_sim

let result = measureBuildOrders(%*{
  "scenario": {"map": "Battle Map", "seed": 42, "limitSeconds": 420},
  "goals": [
    {
      "id": "towers", "title": "2 Towers", "targets": {"TowerBuilding": 2},
      "candidates": [{
        "planId": "towers", "initialGoldWorkers": 4,
        "workerRally": [], "builderResource": "wood",
        "actions": [{"kind": "build", "item": "TowerBuilding", "count": 2}]
      }]
    },
    {
      "id": "expansion", "title": "Expansion", "targets": {"TownHallBuilding": 2},
      "candidates": [{
        "planId": "expansion", "initialGoldWorkers": 2,
        "expansion": true, "workerRally": ["expansionGold", "expansionGold", "expansionGold"],
        "expansionMineSplit": [2, 1],
        "actions": [
          {"kind": "build", "item": "TownHallBuilding"},
          {"kind": "train", "item": "PeonUnit", "count": 3}
        ]
      }]
    }
  ]
})

let scenario = result["scenario"]
doAssert scenario["map"].getStr == "Battle Map"
doAssert scenario["mapSide"].getInt == 180 and scenario["mapHeight"].getInt == 46
doAssert scenario["startingWorkers"].getInt == 5

let tower = result["goals"][0]["runs"][0]
doAssert tower["completed"].getBool
doAssert tower["finalCounts"]["TowerBuilding"].getInt == 2
doAssert tower["goldGathered"].getInt >= 100
doAssert tower["seconds"].getFloat > 15

let expanded = result["goals"][1]["runs"][0]
doAssert expanded["completed"].getBool
doAssert expanded["finalCounts"]["TownHallBuilding"].getInt == 2
doAssert expanded["finalCounts"]["PeonUnit"].getInt == 8
let expansion = expanded["expansion"]
doAssert expansion["hallCompleted"].getBool and expansion["workersArrived"].getInt == 3
doAssert expansion["mines"][0]["workers"].getInt == 2
doAssert expansion["mines"][1]["workers"].getInt == 1
let events = expanded["events"].getElems
doAssert events.anyIt(it["kind"].getStr == "scout" and it["item"].getStr == "wood")
doAssert events.countIt(it["kind"].getStr == "mineEntered") == 3

echo "LvD build-order engine tests passed"

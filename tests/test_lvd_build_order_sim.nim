## Verify the opening harness runs real timed commands on the stock 1v1 map.
import std/[json, sequtils]
import ../games/light_vs_dark/content
import ../tools/lvd/build_order_sim

proc armedTowerGoal(upgrade: TowerUpgrade, prerequisites: openArray[BuildingKind]): JsonNode =
  let actions = %*[{"kind": "train", "item": "PeonUnit", "count": 3}]
  for kind in prerequisites:
    actions.add %*{"kind": "build", "item": $kind}
  actions.add %*{"kind": "build", "item": "TowerBuilding", "count": 2}
  actions.add %*{"kind": "upgrade", "item": $upgrade, "count": 2}
  let targets = newJObject()
  targets[$upgrade] = %2
  %*{
    "id": $upgrade, "title": $upgrade, "targets": targets,
    "candidates": [{
      "planId": $upgrade, "initialGoldWorkers": 2,
      "workerRally": ["gold", "wood", "wood"], "actions": actions
    }]
  }

let result = measureBuildOrders(%*{
  "scenario": {"map": "Battle Map", "seed": 42, "limitSeconds": 900},
  "goals": [
    armedTowerGoal(GuardTowerUpgrade, [LumberMillBuilding]),
    armedTowerGoal(CannonTowerUpgrade, [BarracksBuilding, BlacksmithBuilding]),
    {
      "id": "spiders", "title": "8 Spiders", "targets": {"SpiderUnit": 8},
      "candidates": [{
        "planId": "spiders", "initialGoldWorkers": 2, "builderResource": "wood",
        "priorityMode": "strict", "goldWorkersAfterWood": 6,
        "expandGoldWorkers": 4, "expansionMineSplit": [1, 1],
        "workerRally": ["wood", "wood", "gold", "gold", "expansionGold",
          "expansionGold", "expansionGold", "gold", "expansionGold", "expansionGold"],
        "actions": [
          {"kind": "train", "item": "PeonUnit", "count": 4},
          {"kind": "build", "item": "TownHallBuilding"},
          {"kind": "train", "item": "PeonUnit", "count": 3},
          {"kind": "build", "item": "BarracksBuilding"},
          {"kind": "build", "item": "ChurchBuilding"},
          {"kind": "train", "item": "MageUnit", "count": 2},
          {"kind": "train", "item": "PeonUnit", "count": 3},
          {"kind": "research", "item": "SpidersResearch"},
          {"kind": "cast", "item": "SpidersSpell", "count": 4, "casterIndex": 0},
          {"kind": "cast", "item": "SpidersSpell", "count": 4, "casterIndex": 1}
        ]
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

for i, upgrade in [GuardTowerUpgrade, CannonTowerUpgrade]:
  let tower = result["goals"][i]["runs"][0]
  let counts = tower["finalCounts"]
  doAssert tower["completed"].getBool
  doAssert counts["TowerBuilding"].getInt == 2
  doAssert counts["NoTowerUpgrade"].getInt == 0
  doAssert counts[$upgrade].getInt == 2
  let events = tower["events"].getElems
  let starts = events.filterIt(it["kind"].getStr == "upgrade")
  let finishes = events.filterIt(it["kind"].getStr == "upgraded")
  doAssert starts.len == 2 and finishes.len == 2
  doAssert starts[0]["entity"].getInt != starts[1]["entity"].getInt
  let stats = towerUpgradeStats(upgrade)
  for command in starts:
    doAssert command["item"].getStr == $upgrade
    for kind in stats.requires:
      doAssert events.anyIt(it["kind"].getStr == "built" and it["item"].getStr == $kind and
        it["tick"].getInt <= command["tick"].getInt)
    let done = finishes.filterIt(it["entity"].getInt == command["entity"].getInt)
    doAssert done.len == 1 and done[0]["item"].getStr == $upgrade
    doAssert done[0]["tick"].getInt - command["tick"].getInt >= stats.ticks.int

let spiders = result["goals"][2]["runs"][0]
doAssert spiders["completed"].getBool
doAssert spiders["finalCounts"]["TownHallBuilding"].getInt == 2
doAssert spiders["finalCounts"]["FarmBuilding"].getInt == 0
doAssert spiders["finalCounts"]["MageUnit"].getInt == 2
doAssert spiders["finalCounts"]["SpiderUnit"].getInt == 8
doAssert spiders["foodUsed"].getInt == 17 and spiders["foodCap"].getInt == 20
doAssert spiders["expansion"]["workersArrived"].getInt == 9
let spiderEvents = spiders["events"].getElems
doAssert spiderEvents.anyIt(it["kind"].getStr == "move" and it["item"].getStr == "MageUnit")
let casts = spiderEvents.filterIt(it["kind"].getStr == "cast")
doAssert casts.len == 2 and casts.allIt(it["count"].getInt == 4)
doAssert casts[0]["entity"].getInt != casts[1]["entity"].getInt
doAssert casts[0]["tick"].getInt == casts[1]["tick"].getInt

let expanded = result["goals"][3]["runs"][0]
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

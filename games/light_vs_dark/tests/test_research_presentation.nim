import std/[unittest, strutils]
import vmath
import polyworld/gameuis
import ../researchpresentation
import ../[content, sim, maps]

suite "Authoritative research HUD data":
  test "each passive tier selects its own icon and max keeps its last tier":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    for kind in KeenflightArrows .. WindrunnerTraining:
      let cap = researchMaxLevel(kind)
      check cap == 2
      for level in 0'i32 .. cap:
        w.players[0].researchLevels[kind] = level
        let card = w.researchCard(0, NoEntity, kind)
        check card.icon == researchIconKey(kind, min(level + 1, cap))
        check card.level == level
        if level == cap:
          check card.researchStatus == "MAX LEVEL"
          check not card.researchEnabled
          check card.researchTitle == researchName(kind) & " II"
        else:
          check card.gold == (if level == 0: 750 else: 1500)
          check card.wood == 0

  test "active research keeps the icon of the tier being researched":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    var producer = NoEntity
    for building in w.buildings:
      if building.owner == 0:
        producer = building.id
        break
    let index = w.buildingIndex(producer)
    require index >= 0
    for kind in KeenflightArrows .. WindrunnerTraining:
      w.players[0].researchLevels[kind] = 1
      w.buildings[index].kind = researchBuilding(kind)
      w.buildings[index].researchKind = kind
      w.buildings[index].researchLevel = 2
      w.buildings[index].researchTicks = 60
      w.buildings[index].researchTotal = 120
      let card = w.researchCard(0, producer, kind)
      check card.active
      check card.icon.endsWith("_2")
      check card.researchTitle.endsWith(" II")
      let queued = w.researchQueueCard(producer)
      check queued.active and queued.icon == card.icon
      check queued.researchTitle == card.researchTitle
      check queued.researchProgress == 0.5'f32

  test "spell unlock cards have one level and retain their identity":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    for kind in RaiseDeadResearch .. DaemonResearch:
      let before = w.researchCard(0, NoEntity, kind)
      check before.maxLevel == 1
      check before.researchTitle == researchName(kind)
      check before.wood == 0
      w.players[0].researchLevels[kind] = 1
      let learned = w.researchCard(0, NoEntity, kind)
      check learned.researchStatus == "LEARNED"
      check not learned.researchEnabled
      check learned.icon == before.icon
      check learned.researchTitle == before.researchTitle

  test "queue follows producer state through inspection, cancellation and removal":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    var index = -1
    for i, building in w.buildings:
      if building.owner == 1:
        index = i
        break
    require index >= 0
    let id = w.buildings[index].id
    w.buildings[index].kind = BlacksmithBuilding
    w.buildings[index].researchKind = TemperedEdges
    w.buildings[index].researchLevel = 2
    w.buildings[index].researchTicks = 90
    w.buildings[index].researchTotal = 120
    let baseline = Game(world: w).stateHash()
    let queued = w.researchQueueCard(id)
    check queued.active and queued.icon == researchIconKey(TemperedEdges, 2)
    check queued.researchTitle == "Tempered Edges II"
    check queued.researchProgress == 0.25'f32
    check Game(world: w).stateHash() == baseline
    check w.clone().researchQueueCard(id) == queued
    check not w.researchQueueCard(NoEntity).active
    w.buildings[index].researchTicks = 0
    check not w.researchQueueCard(id).active
    w.buildings[index].researchTicks = 90
    w.buildings[index].state = BuildingDying
    check not w.researchQueueCard(id).active
    w.buildings[index].state = BuildingUnderConstruction
    check not w.researchQueueCard(id).active

  test "research coverage tooltips and explicit temporary icon keys":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    let card = w.researchCard(0, NoEntity, TemperedEdges)
    when declared(researchDetails):
      let detail = researchDetails(TemperedEdges, 0, card, true)
      check "Soldiers gain +2 basic damage at tier I and +11.8 total at tier II" in
        detail.description
      check "Riders, Necrolytes and Warlocks gain +2 basic damage per tier" in
        detail.description
      check "Temporary icon" in detail.subtitle
      check "Units and owned buildings gain +2 armor" in
        researchDetails(RunedPlating, 0, card, false).description
      let movement = researchDetails(WindrunnerTraining, 0, card, false).description
      check "1.76 tiles/s before research" in movement
      check "1.95 at tier I and 2.25 at tier II" in movement
    else:
      check false # missing content-backed research tooltip
  test "selected live stats reflect player research including fixed-point speed":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    when declared(selectedResearchStats):
      let before = w.selectedResearchStats(0, KnightUnit)
      w.players[0].researchLevels[TemperedEdges] = 2
      w.players[0].researchLevels[RunedPlating] = 2
      w.players[0].researchLevels[WindrunnerTraining] = 2
      let after = w.selectedResearchStats(0, KnightUnit)
      check after != before
      check after[0] == "Basic: 19.3"
      check after[1] == "Piercing: 1.1"
      check after[2] == "Armor: 9.5"
      check after[3] != before[3]
      let soldier = w.selectedResearchStats(0, SoldierUnit)
      check soldier[0] == "Basic: 20.8"
      check soldier[1] == "Piercing: 1"
      let worker = w.selectedResearchStats(0, PeonUnit)
      check worker[0] == "Attack: 1.5 basic, 1.5 pierce"
      check worker[1] == "Armor: 4"
      check worker[3].startsWith("Carrying:")
    else:
      check false # missing effective selected-unit display

  test "selected building armor follows its owner's completed shields":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    var own, enemy: Building
    for building in w.buildings:
      if building.kind != TownHallBuilding: continue
      if building.owner == 0: own = building
      elif building.owner == 1: enemy = building
    check w.selectedBuildingResearchStats(own) == "Armor: 0"
    w.players[0].researchLevels[RunedPlating] = 1
    check w.selectedBuildingResearchStats(own) == "Armor: 2"
    check w.selectedBuildingResearchStats(enemy) == "Armor: 0"
    w.players[0].researchLevels[RunedPlating] = 2
    check w.selectedBuildingResearchStats(own) == "Armor: 4"

suite "Research command presentation":
  test "next tier uses Roman level and max never offers a third":
    var card = ResearchCard(name: "Runed Plating", level: 0)
    check card.researchTitle == "Runed Plating I"
    card.level = 1
    check card.researchTitle == "Runed Plating II"
    card.level = 2
    check card.researchTitle == "Runed Plating II"
    check card.researchStatus == "MAX LEVEL"
    check not card.researchEnabled

  test "busy and pending commands disable while keeping cost and remaining time":
    var card = ResearchCard(name: "Example", allowed: true,
      gold: 750, wood: 0, ticks: 600, ticksRemaining: 300)
    check card.researchEnabled
    check card.researchCost(30) == "750g  0w  20s"
    card.active = true
    check not card.researchEnabled
    check card.researchStatus == "RESEARCHING"
    check card.researchProgress == 0.5'f32
    check card.researchTiming(30) == "10s left"
    card.active = false
    card.queued = true
    check card.researchStatus == "QUEUED"
    check not card.researchEnabled
    card.queued = false
    card.allowed = false
    card.reason = "Need resources"
    check card.researchStatus == "Need resources"
    check not card.researchEnabled

  test "three research cards fit within the existing command panel":
    let panel = GameUiPanel(origin: vec2(100, 50), size: vec2(318, 160))
    let slots = researchPanels(panel)
    for slot in slots:
      check slot.origin.x >= panel.origin.x
      check slot.origin.y >= panel.origin.y
      check slot.origin.x + slot.size.x <= panel.origin.x + panel.size.x
      check slot.origin.y + slot.size.y <= panel.origin.y + panel.size.y
      check slot.size.x >= 96
    check slots[0].origin.x + slots[0].size.x < slots[1].origin.x

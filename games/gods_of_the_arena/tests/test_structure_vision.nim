import polyworld/[metrics, rngs]
import ../[content, maps, replays, sim]

var preset = defaultConfig()
preset.roadWidth = 62
let navigation = newGame(generateMap(2026, preset), 1000000, 10, false, ReplayData(), drafting = false)

proc fixture(): World =
  result = World(tick: 1, rng: initRng(54), stats: newCombatStats(2), heroes: @[
    Hero(id: 100, class: VanguardKnight, team: RedTeam, hp: 2000, maxHp: 2000),
    Hero(id: 105, class: VanguardKnight, team: BlueTeam, hp: 2000, maxHp: 2000)],
    buildings: @[Building(id: 10, team: RedTeam, kind: TowerBuilding,
      hp: 1300, maxHp: 1300)])
  for cells in result.teamVisible.mitems:
    cells = newSeq[uint8](mapTiles() * mapTiles())
    for cell in cells.mitems: cell = 255
  for cells in result.teamExplored.mitems:
    cells = newSeq[uint8](mapTiles() * mapTiles())

proc seenCells(w: World, team = RedTeam): int =
  for cell in w.teamVisible[team.ord]:
    if cell != 0: inc result

echo "Checking authored sight profiles for every tier, hall, fountain and ancient"
block:
  let w = fixture()
  for night in [false, true]:
    w.tick = if night: ticks(360) else: 1
    doAssert w.isNight == night
    for tier in TowerTier:
      for guard in [false, true]:
        let building = Building(kind: TowerBuilding, tier: tier, guardsGod: guard)
        doAssert w.buildingSightRange(building) == referenceDistance(if night: 800 else: 1900)
    for ranged in [false, true]:
      doAssert w.buildingSightRange(Building(kind: BarracksBuilding, rangedHall: ranged)) ==
        referenceDistance(if night: 600 else: 900)
    doAssert w.buildingSightRange(Building(fountain: true)) == referenceDistance(1300)
    doAssert FortSightRange == referenceDistance(1800)
  w.tick = ticks(360) - 1
  doAssert not w.isNight
  inc w.tick
  doAssert w.isNight
  w.tick = ticks(720)
  doAssert not w.isNight
  w.draftTicks = ticks(90)
  w.preparationTicks = PreparationTicks
  w.tick = w.draftTicks + w.preparationTicks + ticks(360) - 1
  doAssert not w.isNight
  inc w.tick
  doAssert w.isNight

echo "Checking exact detection boundaries, ownership and destruction"
block:
  let w = fixture()
  let edge = WorldPoint(x: referenceDistance(900))
  doAssert w.detects(RedTeam, edge)
  doAssert not w.detects(RedTeam, WorldPoint(x: edge.x + 1))
  doAssert not w.detects(BlueTeam, WorldPoint())
  w.buildings[0].hp = 0
  doAssert not w.detects(RedTeam, edge)
  w.forts[RedTeam.ord] = Fort(id: 1, team: RedTeam, hp: 4250)
  doAssert w.detects(RedTeam, edge)
  doAssert not w.detects(RedTeam, WorldPoint(x: edge.x + 1))
  w.forts[RedTeam.ord].hp = 0
  doAssert not w.detects(RedTeam, edge)
block:
  let w = fixture()
  w.buildings[0].kind = BarracksBuilding
  doAssert not w.detects(RedTeam, WorldPoint())
block:
  let w = fixture()
  w.buildings[0].tier = InnerTower
  w.buildings.add Building(id: 11, team: RedTeam, kind: TowerBuilding,
    hp: 1300, position: WorldPoint(x: referenceDistance(5000)))
  doAssert not w.buildingExposed(w.buildings[0])
  doAssert w.detects(RedTeam, WorldPoint())

echo "Checking concealed heroes are revealed without extending weapon range"
block:
  let w = fixture()
  let enemy = w.heroes[1]
  enemy.position.x = referenceDistance(850)
  doAssert w.applyEffect(enemy.id, InvisibilityEffect, ticks(100), positive = true)
  doAssert w.revealed(RedTeam, enemy)
  w.buildings[0].attackTicks = TowerAttackTicks - 1
  w.updateTower(w.buildings[0])
  doAssert w.towerShots.len == 0 # Detection is not the 700-unit weapon range.
  enemy.position.x = referenceDistance(600)
  w.updateTower(w.buildings[0])
  doAssert w.towerShots.len == 1

echo "Checking true sight requires normal team vision"
block:
  let w = fixture()
  let enemy = w.heroes[1]
  enemy.position.x = referenceDistance(850)
  w.tick = ticks(360)
  doAssert w.applyEffect(enemy.id, InvisibilityEffect, ticks(100), positive = true)
  for cells in w.teamVisible.mitems:
    for cell in cells.mitems: cell = 0
  doAssert w.detects(RedTeam, enemy.position)
  doAssert not w.revealed(RedTeam, enemy)
  # Vision supplied by another allied source can use the tower's detection.
  for cell in w.teamVisible[RedTeam.ord].mitems: cell = 255
  doAssert w.revealed(RedTeam, enemy)

echo "Checking actual ray visibility and cache invalidation at dusk and dawn"
block:
  let w = fixture()
  w.heroes.setLen(0)
  var point = WorldPoint(x: -8 * WorldScale + WorldScale div 2,
    z: (mapTiles() * 9 div 64 - mapTiles() div 2).int32 * WorldScale + WorldScale div 2)
  w.buildings[0].position = point
  w.rebuildVision()
  let dayCells = w.seenCells()
  let day = w.teamVisible[RedTeam.ord]
  doAssert dayCells > 1
  let saved = w.clone()
  w.tick = ticks(360)
  w.rebuildVision()
  doAssert w.seenCells() < dayCells
  let night = w.teamVisible[RedTeam.ord]
  w.rebuildVision()
  doAssert w.teamVisible[RedTeam.ord] == night
  w.tick = ticks(720)
  w.rebuildVision()
  doAssert w.teamVisible[RedTeam.ord] == day
  w.restore(saved)
  w.tick = ticks(360)
  w.rebuildVision()
  doAssert w.teamVisible[RedTeam.ord] == night
  w.buildings[0].hp = 0
  w.rebuildVision()
  doAssert w.seenCells() == 0

echo "Structure vision checks passed"

block wardCounterplay:
  let w = fixture()
  w.heroes[1].hp = 0
  w.heroes[1].state = Dying
  w.footmen = @[Footman(id: 1000, team: BlueTeam, ward: true, hp: WardHp)]
  w.footmen[0].effects[InvisibilityEffect] = EffectTimer(started: w.tick,
    ends: ticks(100), positive: true, removal: Unremovable)
  var observed: WorldObject
  doAssert w.worldObjectById(100, 1000, observed)
  doAssert observed.kind == WardObjectKind
  w.buildings[0].attackTicks = TowerAttackTicks - 1
  w.updateTower(w.buildings[0])
  doAssert w.towerShots.len == 1 and w.towerShots[0].targetId == 1000
  w.buildings[0].hp = 0
  inc w.tick
  doAssert not w.worldObjectById(100, 1000, observed)

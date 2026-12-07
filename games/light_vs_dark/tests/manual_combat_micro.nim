## Records an even, center-map four-soldier skirmish on a small generated map.
## Run with a seed, tactical player (0 or 1), and an optional replay path.
## Pass -1 as the tactical player for an attack-move-only control run.

import
  std/[os, strformat, strutils],
  polyworld/[metrics, tapes],
  ../[content, game, multiplayer, presets, replays, sim, tactics]

const
  Soldiers = 4
  MaxTicks = 360 * TickRate

let
  seed = if paramCount() >= 1: parseInt(paramStr(1)).int32 else: DefaultSeed
  tactical = if paramCount() >= 2: parseInt(paramStr(2)).int32 else: 0'i32
  output = if paramCount() >= 3: paramStr(3) else: ""
var config = defaultConfig(2)
config.seed = seed
config.maxTicks = MaxTicks
config.mapSettings = MapSettings(size: 56, expansions: 0, minDistance: 26)
config.diplomacySettings.enabled = true
config.diplomacySettings.neutralStart = true
config.diplomacySettings.warGraceSeconds = 1
for player, seat in config.players.mpairs:
  seat.name = if player == tactical: "Tactical" else: "Attack-move"
let
  live = newLocalMatch(config, ["", ""])
  world = live.world
  center = world.map.side div 2
var
  troops: array[2, seq[int32]]
  ranksSent, economyStarted: array[2, bool]
  stage: array[2, array[Soldiers, Tile2]]
  declaration, charged: bool
  retreats, switches, rejoined: int
  retreating: seq[int32]
  combatTick: int32

proc centralArena(w: World): Tile2 =
  ## Finds a clear rectangular patch near the map center for the mirrored ranks.
  for radius in 0'i32 .. 10'i32:
    for midY in center - radius .. center + radius:
      for midX in center - radius .. center + radius:
        if max(abs(midX - center), abs(midY - center)) != radius:
          continue
        var clear = true
        for y in midY - 4 .. midY + 4:
          for x in midX - 5 .. midX + 5:
            clear = clear and w.tileOpen(x, y)
        if clear: return tile2(midX, midY)
  NoTile

let arena = world.centralArena()
doAssert arena != NoTile
for player in 0 .. 1:
  for rank in 0 ..< Soldiers:
    stage[player][rank] = tile2(arena.x.int32 + (if player == 0: -3 else: 3),
      arena.y.int32 - 1 + rank.int32)
    doAssert world.tileOpen(stage[player][rank])

proc gatherAndTrain(w: World, player: int32) =
  ## Builds and trains through ordinary commands while both players are at peace.
  let home = w.map.hallOrigin[player]
  if not economyStarted[player]:
    var miners = 0
    for unit in w.units:
      if unit.owner != player or unit.kind != PeonUnit: continue
      if miners < 4:
        doAssert live.applyHarvest(player, unit.id, FirstMineId + player, 0)
        inc miners
      else:
        doAssert live.applyHarvest(player, unit.id, w.nearestTree(unit.tile), 1)
    economyStarted[player] = true
  var barracks = NoEntity
  for building in w.buildings:
    if building.owner == player and building.kind == BarracksBuilding:
      if building.state != BuildingComplete:
        return
      barracks = building.id
      break
  if barracks == NoEntity:
    if not w.canBuild(player, BarracksBuilding):
      return
    for unit in w.units:
      if unit.owner == player and unit.hasBuildPlan and
          unit.pendingBuildKind == BarracksBuilding:
        return
    var builder = NoEntity
    for unit in w.units:
      if unit.owner == player and unit.kind == PeonUnit and
          not unit.isInsideBuilding and unit.carryGold + unit.carryWood == 0:
        builder = unit.id
        break
    if builder == NoEntity:
      return
    for y in home.y.int32 - 5 .. home.y.int32 + 5:
      for x in home.x.int32 - 5 .. home.x.int32 + 5:
        if w.canPlace(player, BarracksBuilding, x, y, builder) and
            live.applyBuild(player, builder, BarracksBuilding.ord.int32, x, y):
          return
    return
  for unit in w.units:
    if unit.owner == player and unit.kind == SoldierUnit and
        unit.state != UnitDying and unit.id notin troops[player]:
      troops[player].add unit.id
  let production = w.buildings[w.buildingIndex(barracks)].queueLength
  if troops[player].len + production < Soldiers and w.canTrain(barracks, SoldierUnit):
    doAssert live.applyTrain(player, barracks, SoldierUnit.ord.int32)

proc decide(w: World) =
  ## Stages mirrored ranks, starts a simultaneous charge, then runs tactical AI.
  if charged:
    if tactical notin 0 .. 1 or w.tick mod 4 != 0:
      return
    for id in troops[tactical]:
      let index = w.unitIndex(id)
      if index < 0 or w.units[index].state == UnitDying:
        continue
      case live.combatMicro(tactical, id)
      of 1:
        inc switches
      of 2:
        inc retreats
        if id notin retreating:
          retreating.add id
      else:
        discard
    return
  var ready = true
  for player in 0'i32 .. 1'i32:
    if troops[player].len < Soldiers:
      gatherAndTrain(w, player)
    if troops[player].len < Soldiers:
      ready = false
      continue
    for rank, id in troops[player]:
      let
        soldier = w.units[w.unitIndex(id)]
        destination = stage[player][rank]
      if not ranksSent[player] or (soldier.state == UnitIdle and soldier.tile != destination):
        doAssert live.applyMove(player, id, destination.x.int32, destination.y.int32)
        ready = false
      if soldier.tile != destination or soldier.state != UnitIdle:
        ready = false
    ranksSent[player] = true
  if not ready:
    return
  if not declaration:
    doAssert live.applyDiplomacy(0, 1, DeclareWar)
    declaration = true
  if not w.atWar(0, 1):
    return
  for player in 0'i32 .. 1'i32:
    for rank, id in troops[player]:
      let
        soldier = w.units[w.unitIndex(id)]
        destination = stage[1 - player][rank]
      doAssert soldier.hp == unitOf(player, SoldierUnit).hp
      doAssert live.applyAttackMove(player, id, destination.x.int32, destination.y.int32)
  charged = true
  combatTick = w.tick

var survivors, health: array[2, int32]
while not world.over and world.tick < MaxTicks:
  world.tickWorld(decide)
  live.recorder.recordHash(live.stateHash())
  live.sampleMetrics()
  if not charged:
    continue
  for index in countdown(retreating.high, 0):
    let slot = world.unitIndex(retreating[index])
    if slot >= 0 and world.units[slot].state == UnitAttacking and
        world.units[slot].animationTicks == 0:
      inc rejoined
      retreating.delete(index)
  survivors = [0'i32, 0'i32]
  health = [0'i32, 0'i32]
  for unit in world.units:
    if unit.kind == SoldierUnit and unit.state != UnitDying:
      inc survivors[unit.owner]
      health[unit.owner] += unit.hp
  if 0 in survivors:
    break
  if world.tick >= combatTick + 45 * TickRate:
    break

echo &"seed {seed} tactical side {tactical}: charge tick {combatTick}, end {world.tick}, soldiers {survivors}, hp {health}, retreats {retreats}, switches {switches}, rejoined {rejoined}"
doAssert charged
if output.len > 0:
  doAssert not fileExists(output)
  live.sampleMetrics(true)
  live.recorder.data.metrics = live.history.replayMetrics()
  saveReplay(output, live.recorder.data)
  let replay = loadReplay(output)
  initializeReplayMatch(replay)
  while run.world.tick < run.maximumTicks and not run.world.over:
    advanceGame()
  doAssert run.replayPlayer.finished
  run.hashCheck.requireReplayComplete(uint32(run.world.tick), replay.hashes.len)
  echo &"verified {replay.hashes.len} ticks, {replay.actions.len} actions in {output}"

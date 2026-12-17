## LvD presentation visibility keeps owned entities and map resources visible.
## View 0 is the existing designated omniscient spectator/replay view;
## positive views are one-based players. These queries never rebuild vision.
import std/math
import content, maps, sim

type RenderVisibilityMask* = enum
  CurrentSightMask, TerrainMemoryMask

proc renderTreeWood*(world: World, viewMode: int32): seq[int16] =
  ## Props and mouse picking only need the standing/stump distinction. Rebuild
  ## it from the original forest and this observer's discoveries on demand.
  if viewMode == 0: return world.treeWood
  result = world.map.treeWood
  for edit in world.knownTreeEdits(viewMode - 1):
    result[edit.index] = 0

proc renderTileVisible*(world: World, viewMode, x, y: int32): bool =
  world.map.inGrid(x, y) and
    (viewMode == 0 or world.visible(viewMode - 1, x, y))

proc renderAreaVisible*(world: World, viewMode: int32,
    x, y, radius: float32): bool =
  ## Conservative world-tile bounds for effect quads/cylinders.
  for row in int32(floor(y-radius)) .. int32(floor(y+radius)):
    for col in int32(floor(x-radius)) .. int32(floor(x+radius)):
      if not world.renderTileVisible(viewMode, col, row): return false
  true

proc renderUnitVisible*(world: World, viewMode: int32, unit: Unit): bool =
  ## Keeps owned units whole while hiding unseen enemy units.
  not unit.state.isInsideBuilding and viewMode in 0 .. world.players.len.int32 and
    (viewMode == 0 or unit.owner == viewMode - 1 or
      world.renderTileVisible(viewMode, unit.tile.x.int32, unit.tile.y.int32))

proc selectedUnitVisible*(world: World, viewMode: int32, unit: Unit): bool =
  ## Retains owned interior workers in the HUD while their model is hidden.
  if unit.hp <= 0 or unit.state == UnitDying or
      viewMode notin 0 .. world.players.len.int32:
    return false
  world.renderUnitVisible(viewMode, unit) or
    (unit.state.isInsideBuilding and
      (viewMode == 0 or unit.owner == viewMode - 1))

iterator raiseDeadMarkers*(world: World, viewMode, player: int32,
    selectedIds: openArray[int32]): tuple[corpse: Unit, inRange: bool] =
  ## Shares the spell's eligibility and range without requiring current mana.
  var casters: seq[Unit]
  for id in selectedIds:
    let index = world.unitIndex(id)
    if index < 0: continue
    let unit = world.units[index]
    if (player < 0 or unit.owner == player) and
        unit.kind == spellCaster(RaiseDeadSpell) and unit.hp > 0 and
        not unit.isInsideBuilding and
        world.researchLevel(unit.owner, spellResearch(RaiseDeadSpell)) > 0:
      casters.add unit
  if casters.len > 0:
    for corpse in world.units:
      if not world.corpseReadyToRaise(corpse) or
          not world.renderTileVisible(viewMode, corpse.tile.x, corpse.tile.y):
        continue
      var inRange = false
      for caster in casters:
        if caster.inRaiseDeadRange(corpse):
          inRange = true
          break
      yield (corpse, inRange)

proc renderBuildingVisible*(world: World, viewMode: int32,
    building: Building): bool =
  ## Reveals the whole building when any footprint tile is visible.
  if viewMode notin 0 .. world.players.len.int32:
    return false
  if building.kind == GoldMineBuilding or building.owner == viewMode - 1:
    return true
  for y in building.origin.y.int32 ..<
      building.origin.y.int32 + building.footprint.depth:
    for x in building.origin.x.int32 ..<
        building.origin.x.int32 + building.footprint.width:
      if world.renderTileVisible(viewMode, x, y): return true

proc renderVisibilityValues*(world: World, viewMode: int32,
    mode: RenderVisibilityMask): seq[uint8] =
  ## Exact row-major cells: NEVER blur CurrentSightMask or linearly sample it.
  ## Ground may blur TerrainMemoryMask separately; props/effects may not.
  result = newSeq[uint8](world.map.side * world.map.side)
  for y in 0'i32 ..< world.map.side:
    for x in 0'i32 ..< world.map.side:
      result[world.map.tileIndex(x, y)] =
        if world.renderTileVisible(viewMode, x, y): 255'u8
        elif mode == TerrainMemoryMask and world.explored(viewMode - 1, x, y): 48'u8
        else: 0'u8

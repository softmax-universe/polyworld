## Ownership-checked human attack-move intents, independent of graphics.
import fixxy, polyworld/bodies
import content, controls, maps, sim

type
  SelectedStance* = enum
    StanceOff, StanceMixed, StanceOn
  UnitStanceKind* = enum
    HoldFireStance, HoldPositionStance, FireOnMoveStance, AutoHealStance,
    AutoRaiseStance, SelfPreservationStance

proc canAttackMove(world: World, player, id: int32): bool =
  ## Accepts living owned combat-capable units outside resource buildings.
  if world == nil or player < 0 or player >= world.players.len:
    return false
  let index = world.unitIndex(id)
  if index < 0:
    return false
  let unit = world.units[index]
  let stats = unitOf(player, unit.kind)
  unit.owner == player and
    (stats.basicTenths > 0 or stats.piercingTenths > 0) and unit.hp > 0 and
    unit.state != UnitDying and not unit.state.isInsideBuilding

proc hasSelectedMilitary*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Includes workers with their weak, explicitly ordered melee attack.
  for id in selected:
    if world.canAttackMove(player, id):
      return true

proc hasSelectedRallyProducer*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Accepts completed, under-construction, and ghost unit producers.
  if world == nil or player < 0 or player >= world.players.len:
    return false
  for id in selected:
    if world.rallyProducer(player, id).id != NoEntity:
      return true

proc canArmAttackMove*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Attack-move arms for combat units or unit-producing buildings (including ghosts).
  world.hasSelectedMilitary(player, selected) or
    world.hasSelectedRallyProducer(player, selected)

proc queueSelectedAttackMove*(world: World, player: int32,
    selected: openArray[int32], x, y: int32, append = false,
    offset = FixedVec2Zero): bool =
  ## Queues combat-capable units without changing selection or immediate sim state.
  ## The normal command flush applies/records them, or submits them online.
  ## Returns false for invalid terrain or a selection without eligible units.
  if world == nil or not world.map.inGrid(x, y) or not world.terrainOpen(x, y):
    return false
  for id in selected:
    if world.canAttackMove(player, id):
      queueAttackMove(player, id, x, y, append = append, offset = offset)
      result = true

proc armSelectedAttackMove*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## A arms an eligible selection and replaces a pending build placement.
  attackMoveArmed = world.canArmAttackMove(player, selected)
  if attackMoveArmed:
    pendingBuild = -1
    attackGroundArmed = false
    repairArmed = false
    castArmed = -1
  attackMoveArmed

proc queueSelectedAttack*(world: World, player: int32,
    selected: openArray[int32], target: int32, append = false): bool =
  ## Armed primary and contextual clicks share ownership/visibility/war rules.
  ## Simulation validates again when the command is committed.
  if world == nil or player < 0 or player >= world.players.len or
      not world.entityAlive(target):
    return false
  if target.isUnitId:
    let index = world.unitIndex(target)
    if world.units[index].hp <= 0 or
        not world.atWar(player, world.units[index].owner) or
        not world.unitVisible(player, index): return false
  elif target.isBuildingId:
    let structure = world.buildings[world.buildingIndex(target)]
    if structure.hp <= 0 or not world.atWar(player, structure.owner) or
        not world.buildingVisible(player, structure): return false
  else:
    return false
  for id in selected:
    if world.canAttackMove(player, id):
      queueAttack(player, id, target, append = append)
      result = true

proc queueArmedAttackMove*(world: World, player: int32,
    selected: openArray[int32], x, y: int32, append = false,
    offset = FixedVec2Zero): bool =
  ## Invalid destinations keep targeting armed; accepted orders consume it.
  if not attackMoveArmed:
    return false
  let unitsOrdered = world.queueSelectedAttackMove(player, selected, x, y,
    append = append, offset = offset)
  let producersRallied = world.queueSelectedRally(player, selected, x, y,
    attackMove = true)
  if unitsOrdered or producersRallied:
    attackMoveArmed = false
    result = true

proc selectedCatapult*(world: World, player, id: int32): bool =
  ## Filters command selections to living owned catapults.
  if not world.canAttackMove(player, id): return false
  world.units[world.unitIndex(id)].kind == CatapultUnit

proc hasSelectedCatapults*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Identifies selections with at least one catapult that can receive orders.
  for id in selected:
    if world.selectedCatapult(player, id): return true

proc commandableUnit(world: World, player, id: int32): bool =
  ## Accepts any living selected unit owned by the commanding player.
  if world == nil or player < 0 or player >= world.players.len:
    return false
  let index = world.unitIndex(id)
  if index < 0: return false
  let unit = world.units[index]
  unit.owner == player and unit.hp > 0 and unit.state != UnitDying and
    not unit.isInsideBuilding

proc selectedUnitStance*(world: World, player: int32,
    selected: openArray[int32], kind = HoldFireStance): SelectedStance =
  ## Summarizes mixed selections without including foreign or unavailable units.
  var held, released = false
  for id in selected:
    if world.commandableUnit(player, id):
      let unit = world.units[world.unitIndex(id)]
      if kind == FireOnMoveStance and not unit.kind.canAttackOnMove: continue
      if kind == SelfPreservationStance and not unit.kind.canDodgeCatapultShots: continue
      if kind in {AutoHealStance, AutoRaiseStance} and
          unit.kind != ClericUnit: continue
      let enabled = case kind
        of HoldFireStance: unit.holdFire
        of HoldPositionStance: unit.standGround
        of FireOnMoveStance: unit.fireOnMove
        of AutoHealStance: unit.autoHeal
        of AutoRaiseStance: unit.autoRaise
        of SelfPreservationStance: unit.selfPreservation
      if enabled: held = true
      else: released = true
  if held and released: StanceMixed
  elif held: StanceOn
  else: StanceOff

proc selectedUnitsHoldFire*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Returns true only when every eligible selected unit is holding fire.
  world.selectedUnitStance(player, selected) == StanceOn

proc selectedUnitsHoldPosition*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Returns true only when every eligible selected unit is holding position.
  world.selectedUnitStance(player, selected, HoldPositionStance) == StanceOn

proc queueSelectedHoldFire*(world: World, player: int32,
    selected: openArray[int32], enabled: bool): bool =
  ## Sets one shared fire mode without changing simulation state on input.
  for id in selected:
    if world.commandableUnit(player, id):
      queueHoldFire(player, id, enabled)
      result = true

proc queueSelectedHoldPosition*(world: World, player: int32,
    selected: openArray[int32], enabled: bool): bool =
  ## Sets one shared position stance through the normal command queue.
  for id in selected:
    if world.commandableUnit(player, id):
      queueHoldPosition(player, id, enabled)
      result = true

proc queueSelectedSelfPreservation*(world: World, player: int32,
    selected: openArray[int32], enabled: bool): bool =
  for id in selected:
    if world.commandableUnit(player, id) and
        world.units[world.unitIndex(id)].kind.canDodgeCatapultShots:
      queueSelfPreservation(player, id, enabled)
      result = true

proc queueSelectedFireOnMove*(world: World, player: int32,
    selected: openArray[int32], enabled: bool): bool =
  ## Applies the stance only to the selection's eligible ranged units.
  for id in selected:
    if world.commandableUnit(player, id) and
        world.units[world.unitIndex(id)].kind.isRanged:
      queueFireOnMove(player, id, enabled)
      result = true

proc queueSelectedAutoHeal*(world: World, player: int32,
    selected: openArray[int32], enabled: bool): bool =
  ## Sets healing only for living owned Necrolytes in the selection.
  for id in selected:
    if world.commandableUnit(player, id) and
        world.units[world.unitIndex(id)].kind == ClericUnit:
      queueAutoHeal(player, id, enabled)
      result = true

proc queueSelectedAutoRaise*(world: World, player: int32,
    selected: openArray[int32], enabled: bool): bool =
  ## Sets automatic corpse raising only for living owned Necrolytes.
  for id in selected:
    if world.commandableUnit(player, id) and
        world.units[world.unitIndex(id)].kind == ClericUnit:
      queueAutoRaise(player, id, enabled)
      result = true

proc queueSelectedStop*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Stops the selected units through the ordinary command queue.
  for id in selected:
    if world.commandableUnit(player, id):
      queueCancel(player, id)
      result = true

proc armSelectedAttackGround*(world: World, player: int32,
    selected: openArray[int32]): bool =
  ## Arms a catapult impact point and replaces other pending target modes.
  attackGroundArmed = world.hasSelectedCatapults(player, selected)
  if attackGroundArmed:
    pendingBuild = -1
    attackMoveArmed = false
    repairArmed = false
    castArmed = -1
  attackGroundArmed

proc queueSelectedAttackGround*(world: World, player: int32,
    selected: openArray[int32], x, y: int32, append = false,
    offset = FixedVec2Zero): bool =
  ## Allows exact map points, including occupied ground, for catapult orders.
  if world == nil or not world.map.inGrid(x, y) or
      not offset.validTileOffset:
    return false
  for id in selected:
    if world.selectedCatapult(player, id):
      queueAttackGround(player, id, x, y, append = append, offset = offset)
      result = true

proc queueArmedAttackGround*(world: World, player: int32,
    selected: openArray[int32], x, y: int32, append = false,
    offset = FixedVec2Zero): bool =
  ## Keeps targeting armed for invalid clicks and consumes accepted targets.
  if attackGroundArmed and world.queueSelectedAttackGround(player, selected,
      x, y, append = append, offset = offset):
    attackGroundArmed = false
    result = true

import
  std/[sets, tables],
  content, sim

const
  BuildingFireGrace* = 2.0'f
  NoDamageTick = -1'i32

type
  BuildingDamageEntry = object
    hp, damagedTick: int32
  BuildingDamage* = object
    entries: Table[int32, BuildingDamageEntry]
    observedTick: int32
    initialized: bool

proc resetBuildingDamage*(state: var BuildingDamage, world: World) =
  ## Establishes a quiet baseline, including already damaged saved buildings.
  state.entries.clear()
  for structure in world.buildings:
    if structure.hp > 0 and structure.state != BuildingDying:
      state.entries[structure.id] = BuildingDamageEntry(
        hp: structure.hp, damagedTick: NoDamageTick)
  state.observedTick = world.tick
  state.initialized = true

proc observeBuildingDamage*(state: var BuildingDamage, world: World) =
  ## Records real health decreases without changing health or simulation data.
  if not state.initialized or world.tick < state.observedTick:
    state.resetBuildingDamage(world)
    return
  var living: HashSet[int32]
  for structure in world.buildings:
    if structure.hp <= 0 or structure.state == BuildingDying:
      continue
    living.incl structure.id
    var entry = state.entries.getOrDefault(structure.id,
      BuildingDamageEntry(hp: structure.hp, damagedTick: NoDamageTick))
    if structure.hp < entry.hp:
      entry.damagedTick = world.tick
    entry.hp = structure.hp
    state.entries[structure.id] = entry
  var removed: seq[int32]
  for id in state.entries.keys:
    if id notin living:
      removed.add id
  for id in removed:
    state.entries.del(id)
  state.observedTick = world.tick

proc buildingFireRemaining*(state: BuildingDamage, id: int32,
    time: float32): float32 =
  ## Returns emission time left after a recent hit, independently of low HP.
  if id notin state.entries:
    return 0
  let damagedTick = state.entries[id].damagedTick
  if damagedTick == NoDamageTick:
    return 0
  max(0.0'f, damagedTick.float32 / TickRate.float32 +
    BuildingFireGrace - time)

proc buildingFireClock*(previous: float32, tick: int32,
    alpha = 0.0'f): float32 =
  ## Prevents pause or network interpolation jitter from rewinding a flame.
  max(previous, (tick.float32 + clamp(alpha, 0.0'f, 1.0'f)) /
    TickRate.float32)

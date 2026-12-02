import
  ../[buildingdamage, content, maps, sim]

proc near(actual, expected: float32) =
  ## Allows clock rounding without hiding a visible timing error.
  doAssert abs(actual - expected) < 0.0001'f,
    $actual & " != " & $expected

let
  game = newGame(generateMap(DefaultSeed), TickRate * 180)
  world = game.world
var index = -1
for candidate, structure in world.buildings:
  if structure.owner == 0 and structure.kind == TownHallBuilding:
    index = candidate
    break
doAssert index >= 0
let id = world.buildings[index].id
var damage: BuildingDamage

# Loading a damaged snapshot must not invent an attack or restore its health.
world.damageEntity(id, 150)
let initialHp = world.buildings[index].hp
var before = game.stateHash()
damage.resetBuildingDamage(world)
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 0), 0)
doAssert world.buildings[index].hp == initialHp
doAssert game.stateHash() == before

# Real damage triggers once, and repeated observations cannot extend the fire.
world.tick = TickRate
world.damageEntity(id, 20)
before = game.stateHash()
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 1), BuildingFireGrace)
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 2), 1)
doAssert game.stateHash() == before

# A later real hit extends the deadline; repairs do not extend it again.
world.tick = TickRate * 2
world.damageEntity(id, 30)
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 2), BuildingFireGrace)
world.tick = TickRate * 3
world.buildings[index].hp += 5
before = game.stateHash()
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 3), 1)
doAssert game.stateHash() == before

# After attacks stop, low HP persists quietly through many simulation ticks.
let damagedHp = world.buildings[index].hp
for tick in TickRate * 4 .. TickRate * 12:
  world.tick = tick
  before = game.stateHash()
  damage.observeBuildingDamage(world)
  near(damage.buildingFireRemaining(id, tick.float32 / TickRate.float32), 0)
  doAssert world.buildings[index].hp == damagedHp
  doAssert game.stateHash() == before

# Pause and interpolation jitter cannot rewind either phase or the deadline.
var clock = buildingFireClock(0, TickRate * 12, 0.75'f)
let heldClock = clock
for alpha in [0.0'f, 0.3'f, 0.0'f, 0.7'f]:
  clock = buildingFireClock(clock, TickRate * 12, alpha)
  near(clock, heldClock)
clock = buildingFireClock(clock, TickRate * 13, 0.5'f)
doAssert clock > heldClock

# Catch-up expires without presenting stale fire or changing saved HP.
world.tick = TickRate * 14
world.damageEntity(id, 10)
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 14), 2)
world.tick = TickRate * 30
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 30), 0)

# Rewinding or explicitly replacing a world establishes another quiet baseline.
world.tick = TickRate * 10
before = game.stateHash()
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 10), 0)
damage.resetBuildingDamage(world)
near(damage.buildingFireRemaining(id, 10), 0)
doAssert game.stateHash() == before

# Destruction and removal clear active damage even before its grace expires.
world.tick += 1
world.damageEntity(id, 10)
damage.observeBuildingDamage(world)
doAssert damage.buildingFireRemaining(id, 10) > 0
world.damageEntity(id, world.buildings[index].hp)
before = game.stateHash()
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 10), 0)
doAssert game.stateHash() == before
world.buildings.delete(index)
damage.observeBuildingDamage(world)
near(damage.buildingFireRemaining(id, 10), 0)

echo "PASS building damage fire, expiry, preserved HP, pause and reset"

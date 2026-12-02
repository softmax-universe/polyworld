include ../src/polyworld/particles

proc fireIndex(system: ParticleSystem, id: int32): int =
  ## Finds one keyed building emitter without a graphics context.
  for index, effect in system.effects:
    if effect.kind == BuildingFire and effect.anchor == id:
      return index
  -1

proc closeEnough(actual, expected: float32): bool =
  ## Compares presentation deadlines without depending on float rounding.
  abs(actual - expected) < 0.0001'f

var system: ParticleSystem
system.setBuildingFireTime(10)
system.refreshBuildingFire(41, vec3(2, 0, 3), vec3(3, 2, 4), 2, owner = 1)
doAssert system.effects.len == 1
let first = system.effects[0]
doAssert first.kind == BuildingFire and first.anchor == 41
doAssert first.owner == 1
doAssert first.startTime.closeEnough(10)
doAssert first.endTime.closeEnough(12 + BuildingFireTail)

system.setBuildingFireTime(10.5)
for frame in 0 ..< 120:
  system.refreshBuildingFire(41, vec3(3, 0, 4), vec3(3, 2, 4), 2, owner = 1)
doAssert system.effects.len == 1,
  "Refreshing a damaged building must not allocate a new draw each frame."
let refreshed = system.effects[0]
doAssert refreshed.startTime == first.startTime
doAssert refreshed.seed == first.seed,
  "Repeated hits must preserve the flame phase instead of restarting it."
doAssert refreshed.origin == vec3(3, 0, 4)
doAssert refreshed.endTime.closeEnough(12.5'f + BuildingFireTail)
system.followParticleAnchors(proc(id: int32, position: var Vec3): bool =
  ## Simulates a caller that recognizes a building key as an entity anchor.
  position = vec3(20, 0, 30)
  id == 41)
doAssert system.effects[0].origin == refreshed.origin
doAssert system.effects[0].target == refreshed.target,
  "An entity-anchor callback must not translate the building's dimensions."

system.emitParticleBurst(CombatSparks, vec3(0))
system.advanceParticles(2)
doAssert system.effects.len == 1 and system.fireIndex(41) == 0,
  "Ordinary particle time must not expire a paused building emitter."
doAssert system.buildingTime.closeEnough(10.5'f)
let paused = system.effects[0]
system.setBuildingFireTime(10.5)
doAssert system.effects[0] == paused

system.setBuildingFireTime(11)
system.stopBuildingFire(41)
doAssert system.effects.len == 1
doAssert system.effects[0].startTime == first.startTime
doAssert system.effects[0].endTime.closeEnough(11 + BuildingFireTail)
system.setBuildingFireTime(11 + BuildingFireTail + 0.01'f)
doAssert system.effects.len == 0,
  "Flames and smoke must disappear after the last damage grace period."

system.refreshBuildingFire(42, vec3(0), vec3(2), 2, owner = 0)
system.emitParticleBurst(MagicBurst, vec3(0))
system.setBuildingFireTime(100)
doAssert system.fireIndex(42) < 0,
  "Fast-forwarding simulation time must remove stale building smoke."
doAssert system.effects.len == 1 and system.effects[0].kind == MagicBurst,
  "Building playback time must not advance unrelated particle effects."

system.refreshBuildingFire(43, vec3(0), vec3(2), 2)
system.stopBuildingFire(43, immediate = true)
doAssert system.fireIndex(43) < 0,
  "A destroyed or removed building must remove all of its fire immediately."
system.refreshBuildingFire(44, vec3(0), vec3(2), 2)
system.setBuildingFireTime(2)
doAssert system.fireIndex(44) < 0,
  "Rewinding a replay must not retain future building fire."
doAssert system.effects.len == 1 and system.effects[0].kind == MagicBurst

system.clearParticles()
for id in 1'i32 .. 500'i32:
  system.refreshBuildingFire(id, vec3(0), vec3(2), 2)
doAssert system.effects.len <= MaximumParticleEffects,
  "A large siege must retain the global bounded particle budget."
system.clearParticles()
doAssert system.effects.len == 0
echo "Building particles passed: keyed phase, pause, stop, rewind and budget."

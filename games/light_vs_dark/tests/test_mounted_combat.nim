import
  vmath,
  ../[content, mountedcombat]

var state: MountedCombat
state.recordMountedAttack(10, 0, 40, CatapultUnit,
  vec3(0), vec3(0, 1.5, -0.35), vec3(0, 0.7, 8), 0, 2.6, 1.4)
state.recordMountedAttack(10, 0, 40, CatapultUnit,
  vec3(0), vec3(0), vec3(99), 0, 2.6, 1.4)
doAssert state.attacks.len == 1
doAssert state.attacks[0].target == vec3(0, 0.7, 8)
doAssert state.attacks[0].mountedAge(40) == 0
doAssert state.attacks[0].mountedSample(0.7).clip == "Fire"
doAssert state.attacks[0].mountedSample(2.7).clip == "Reload"
doAssert not state.attacks[0].mountedSample(4.01).active
doAssert not state.attacks[0].mountedStoneVisible(0.79)
doAssert state.attacks[0].mountedStoneVisible(CatapultReleaseTime)
doAssert state.attacks[0].mountedStonePosition(CatapultReleaseTime) ==
  state.attacks[0].release
let originalTarget = state.attacks[0].target
state.attacks[0].followMountedSource(vec3(0.2, 0, 0), 0.5)
doAssert state.attacks[0].release == vec3(0.2, 1.5, -0.35)
doAssert state.attacks[0].target == originalTarget
state.attacks[0].followMountedSource(vec3(0.3, 0, 0), CatapultReleaseTime)
let lockedRelease = state.attacks[0].release
state.attacks[0].followMountedSource(vec3(9), 1)
doAssert state.attacks[0].release == lockedRelease
doAssert state.attacks[0].mountedFacing(0.7, 1, true) == 0
doAssert abs(state.attacks[0].mountedFacing(1, 1, true) - 1) < 0.00001
doAssert state.attacks[0].mountedFacing(1, 1, false) == 0
let impact = state.attacks[0].mountedImpactTime
doAssert length(state.attacks[0].mountedStonePosition(impact) -
  state.attacks[0].target) < 0.00001
doAssert not state.attacks[0].mountedStoneVisible(impact)
doAssert state.attacks[0].takeMountedImpact(impact)
doAssert not state.attacks[0].takeMountedImpact(impact + 1)
state.attacks[0].interruptMountedAttack(1)
doAssert not state.attacks[0].mountedSample(1).active
doAssert state.attacks[0].mountedStoneVisible(1)
state.recordMountedAttack(10, 0, 200, CatapultUnit,
  vec3(0), vec3(0, 1.5, -0.35), vec3(4, 0.7, 0), 1.5, 2.6, 1.4)
doAssert state.attacks.len == 1
doAssert not state.attacks[0].impactShown
doAssert state.attacks[0].target == vec3(4, 0.7, 0)
state.attacks[0].interruptMountedAttack(0.5)
doAssert not state.attacks[0].mountedStoneVisible(1)
doAssert not state.attacks[0].takeMountedImpact(4)
state.recordMountedAttack(20, 1, 200, KnightUnit,
  vec3(0), vec3(0), vec3(0, 0.7, 1), 0, 22.0 / 30, 0)
doAssert state.attacks[^1].mountedSample(0.2).clip == "Thrust"
doAssert state.attacks[^1].mountedFacing(0.2, -1, true) == 0
doAssert abs(state.attacks[^1].mountedFacing(0.5, -1, true) + 1) < 0.00001
doAssert not state.attacks[^1].mountedSample(0.75).active
doAssert not state.attacks[^1].takeMountedImpact(KnightContactTime - 0.01)
doAssert state.attacks[^1].takeMountedImpact(KnightContactTime)
doAssert not state.attacks[^1].takeMountedImpact(KnightContactTime)
state.expireMountedAttacks(200 + 6 * TickRate)
doAssert state.attacks.len == 0
state.recordMountedAttack(20, 1, 300, KnightUnit,
  vec3(0), vec3(0), vec3(1), 0, 22.0 / 30, 0)
state.clearMountedCombat()
doAssert state.attacks.len == 0
echo "Mounted combat timing, target retention, interruption and reset pass."

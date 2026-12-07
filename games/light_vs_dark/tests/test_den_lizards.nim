import
  std/math,
  vmath,
  ../[content, denlizards, sim]

var structure = Building(kind: StablesBuilding,
  state: BuildingComplete, hp: 100)
doAssert structure.denLizardVisible(true)
doAssert not structure.denLizardVisible(false)
for state in [BuildingUnderConstruction, BuildingDying]:
  structure.state = state
  doAssert not structure.denLizardVisible(true)
structure.state = BuildingComplete
structure.hp = 0
doAssert not structure.denLizardVisible(true)
structure.hp = 100
structure.kind = FarmBuilding
doAssert not structure.denLizardVisible(true)

var sawWalk, sawRest = false
for id in [1'i32, 100, 4321, 100000]:
  for frame in 0 .. 3600:
    let
      seconds = frame.float32 / 60
      sample = denLizardSample(id, seconds)
      next = denLizardSample(id, seconds + 0.001'f)
    doAssert sample.offset.x in 0.099'f .. 0.701'f
    doAssert sample.offset.z in 0.099'f .. 0.701'f
    doAssert abs(sample.offset.y) < 0.0001'f
    doAssert sample == denLizardSample(id, seconds)
    doAssert length(next.offset - sample.offset) < 0.00017'f
    if sample.walking and next.walking:
      let direction = rotateY(sample.facing) * vec3(0, 0, 1)
      doAssert dot(direction, normalize(next.offset - sample.offset)) > 0.999'f
      sawWalk = true
    elif not sample.walking and not next.walking:
      doAssert next.offset == sample.offset
      sawRest = true
doAssert sawWalk and sawRest
doAssert denLizardSample(1, 5) != denLizardSample(100, 5)
echo "Lizard Den ambient visibility, route, facing and replay checks passed."

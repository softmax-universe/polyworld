import
  std/[macros, os, sets, strformat],
  jsony, pixie, vmath,
  polyworld/[assets, groves, quadterrain, rtscameras, worldbars],
  ../[assets, buildings, content, factions, sim]

type
  Model = object
    name: string
    dimensions: array[3, float32]
  Manifest = object
    models: seq[Model]

let
  art = loadBuildingArt(Grove(), textured = false, factions = [Emerald])
  manifest = readFile(BuildingModelRoot.parentDir / "manifest.json")
    .fromJson(Manifest)
  footprint = BuildingTable[TowerBuilding].footprint
  centre = vec3(2, 0.5, 3)
  paths = buildingModelPaths()
var names: HashSet[string]

for upgrade in TowerUpgrade:
  let
    structure = Building(
      kind: TowerBuilding, state: BuildingComplete, owner: 0,
      towerUpgrade: upgrade
    )
    part = art.buildingParts(structure, centre)[0]
    size = part.pack.propSize(part.name) * part.scale
  doAssert part.name == TowerProps[upgrade]
  doAssert part.name notin names
  names.incl part.name
  doAssert part.position == centre and part.scale == BuildingScale
  doAssert art.buildingSize(structure) == size
  doAssert size.x <= footprint.width.float32 + 0.01'f
  doAssert size.z <= footprint.depth.float32 + 0.01'f
  doAssert BuildingModelRoot / (part.name & ".glb") in paths
  var found = false
  for model in manifest.models:
    if model.name == part.name:
      found = true
      for axis in 0 ..< 3:
        doAssert abs(size[axis] / BuildingScale -
          model.dimensions[axis]) < 0.001'f
  doAssert found
  for faction in Faction:
    let portrait = readImage(towerUpgradePortraitPath(faction, upgrade))
    doAssert portrait.width == 256 and portrait.height == 256

  # Each completed silhouette must leave room above it for the full bar stack.
  for zoom in [6'f, 17'f, 32'f]:
    let
      eye = rtsCameraEye(centre, zoom)
      view = lookAt(eye, centre, vec3(0, 1, 0))
      matrix = perspective(45'f, 16'f / 9, 0.1'f, 100'f) * view
      forward = normalize(centre - eye)
      right = normalize(cross(forward, vec3(0, 1, 0)))
      up = normalize(cross(right, forward))
      anchor = art.buildingStatusAnchor(structure, centre, matrix, up)
      stackDepth = 0.15'f + DefaultGap + 0.08'f + DefaultBorder
      bar = matrix * vec4(anchor - up * stackDepth, 1)
    for x in [-size.x / 2, size.x / 2]:
      for z in [-size.z / 2, size.z / 2]:
        let roof = matrix * vec4(part.position + vec3(x, size.y, z), 1)
        doAssert bar.y / bar.w > roof.y / roof.w

var structure = Building(
  kind: TowerBuilding, state: BuildingComplete, owner: 0,
  towerUpgradeTarget: CannonTowerUpgrade,
  towerUpgradeTicks: 1, towerUpgradeTotal: 40 * TickRate
)
doAssert art.buildingParts(structure, centre)[0].name == "tower_observation"
structure.towerUpgrade = CannonTowerUpgrade
structure.towerUpgradeTicks = 0
doAssert art.buildingParts(structure, centre)[0].name == "tower_cannon"
structure.state = BuildingUnderConstruction
structure.buildTicks = 100
structure.buildTotal = 100
doAssert art.buildingParts(structure, centre)[0].name ==
  "tower_observation_foundation"
structure.buildTicks = 50
doAssert art.buildingParts(structure, centre)[0].name ==
  "tower_observation_walls"
doAssert buildingProp(BarracksBuilding, CannonTowerUpgrade) == "barracks"

var declared: HashSet[string]
for asset in browserAssets():
  declared.incl asset.output
for upgrade in TowerUpgrade:
  doAssert "terrain/lvd_buildings/models/" & TowerProps[upgrade] &
    ".glb" in declared
  doAssert towerUpgradePortraitPath(upgrade).assetName in declared
  for faction in Faction:
    doAssert towerUpgradePortraitPath(faction, upgrade).assetName in declared
for stage in ConstructionStage:
  let name = constructionProp(TowerBuilding, stage)
  doAssert "terrain/lvd_buildings/models/construction/" &
    ConstructionNames[stage.ord] & "/" & name & ".glb" in declared

# Exercise the renderer's real cache key so completed upgrades rebake props.
var
  run = Game(world: World(buildings: @[
    Building(id: 1, kind: TowerBuilding, state: BuildingComplete)
  ]))
  viewMode = 0'i32

proc shownBuilding(structure: Building): bool =
  ## Keeps this cache regression independent of fog and map generation.
  true

macro productionBuildingKey(): untyped =
  ## Imports the real nested cache key without starting the graphical match.
  for node in parseStmt(staticRead("../graphics.nim")):
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkProcDef and child[0].repr == "buildingKey":
          return child
  error("Missing buildingKey in graphics.nim")

productionBuildingKey()
let baseKey = buildingKey()
run.world.buildings[0].towerUpgradeTarget = GuardTowerUpgrade
run.world.buildings[0].towerUpgradeTicks = 10
doAssert buildingKey() == baseKey
run.world.buildings[0].towerUpgrade = GuardTowerUpgrade
run.world.buildings[0].towerUpgradeTicks = 0
let guardKey = buildingKey()
doAssert guardKey != baseKey
run.world.buildings[0].towerUpgrade = CannonTowerUpgrade
doAssert buildingKey() != baseKey and buildingKey() != guardKey
run.world.buildings[0].towerUpgrade = NoTowerUpgrade
doAssert buildingKey() == baseKey

echo "Tower models, portraits, bounds, browser assets, and upgrade cache passed."

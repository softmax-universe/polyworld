import
  jsony, pixie, vmath,
  polyworld/[assets, groves, quadterrain],
  assets, content, factions, sim

type
  ConstructionModel = object
    name: string
    offset: array[3, float32]
  ConstructionManifest = object
    models: seq[ConstructionModel]
  BuildingArt* = object
    pack*, rocks*: PropPack
    factions*: seq[Faction]
    factionPacks*: array[Faction, PropPack]
    sizes*: array[BuildingKind, Vec3]
    towerSizes*: array[TowerUpgrade, Vec3]
    constructionSizes: array[BuildingKind, array[ConstructionStage, Vec3]]
    completedOffsets*: array[BuildingKind, Vec3]
    offsets*: array[BuildingKind, array[ConstructionStage, Vec3]]
  BuildingPart* = object
    pack*: PropPack
    name*: string
    position*: Vec3
    rotation*, scale*: float32

proc renameHook(model: var ConstructionModel, fieldName: var string) =
  ## Reads the exporter alignment field into its local offset.
  if fieldName == "placement_offset_after_polyworld_centering":
    fieldName = "offset"

proc buildingModelScale(kind: BuildingKind): float32 =
  ## The Barracks and Sanctum models were authored for two-tile-wide sites.
  if kind in {BarracksBuilding, ChurchBuilding}:
    BuildingScale * 1.5'f
  else:
    BuildingScale

proc loadBuildingArt*(
  grove: Grove,
  textured = true,
  factions: openArray[Faction] = []
): BuildingArt =
  ## Preserves the authored scale and alignment of every building stage.
  var manifest, completed: ConstructionManifest
  try:
    manifest = readFile(ConstructionManifestPath).fromJson(ConstructionManifest)
    completed = readFile(BuildingManifestPath).fromJson(ConstructionManifest)
  except IOError, JsonError, ValueError:
    raise newException(
      AssetError, "Cannot read LvD building models: " & getCurrentExceptionMsg()
    )
  for kind in BuildingKind:
    for model in completed.models:
      if model.name == BuildingProps[kind]:
        result.completedOffsets[kind] = vec3(
          model.offset[0], model.offset[1], model.offset[2]
        )
        break
  for kind in TownHallBuilding .. BuildableHigh:
    for stage in ConstructionStage:
      let name = constructionProp(kind, stage)
      var found = false
      for model in manifest.models:
        if model.name == name:
          result.offsets[kind][stage] = vec3(
            model.offset[0], model.offset[1], model.offset[2]
          )
          found = true
          break
      if not found:
        raise newException(AssetError, "Missing LvD construction model: " & name)
  result.pack = loadPropPack(
    buildingModelPaths(),
    unitHeight = false,
    textured = textured,
    textureSize = 512,
    mergeNodes = true,
    materialColors = true
  )
  result.factions = @factions
  let sourceAtlas =
    if textured and factions.len > 0:
      readImage(BuildingTexturePath)
    else:
      nil
  for faction in factions:
    if result.factionPacks[faction] == nil:
      result.factionPacks[faction] =
        if textured:
          result.pack.retexturePropPack(
            readImage(factionTexturePath(faction)),
            sourceImage = sourceAtlas
          )
        else:
          result.pack
  result.rocks = grove.rocks
  for kind in BuildingKind:
    result.sizes[kind] =
      result.pack.propSize(BuildingProps[kind]) * kind.buildingModelScale()
  for upgrade in TowerUpgrade:
    result.towerSizes[upgrade] =
      result.pack.propSize(TowerProps[upgrade]) * BuildingScale
  for kind in TownHallBuilding .. BuildableHigh:
    for stage in ConstructionStage:
      result.constructionSizes[kind][stage] =
        result.pack.propSize(constructionProp(kind, stage)) * kind.buildingModelScale()

proc buildingPack*(art: BuildingArt, owner: int32): PropPack =
  ## Uses the owner's trim while neutral structures keep their original art.
  if owner >= 0 and owner < art.factions.len:
    art.factionPacks[art.factions[owner]]
  else:
    art.pack

proc constructionStage*(structure: Building): ConstructionStage =
  ## Switches from foundations to walls halfway through actual build work.
  if structure.buildTotal > 0 and
    structure.buildTicks <= structure.buildTotal div 2:
      WallsStage
  else:
    FoundationStage

proc buildingSize*(art: BuildingArt, structure: Building): Vec3 =
  ## Uses the completed upgrade's bounds for bars and attack origins.
  if structure.state == BuildingUnderConstruction:
    art.constructionSizes[structure.kind][structure.constructionStage()]
  elif structure.kind == TowerBuilding:
    art.towerSizes[structure.towerUpgrade]
  else:
    art.sizes[structure.kind]

proc buildingModelOrigin*(art: BuildingArt, structure: Building, centre: Vec3): Vec3 =
  ## Restores the authored pivot after the loader centers each stage's bounds.
  result = centre
  if structure.state == BuildingUnderConstruction:
    let stage = structure.constructionStage()
    result += art.offsets[structure.kind][stage] * structure.kind.buildingModelScale()
  else:
    result += art.completedOffsets[structure.kind] * structure.kind.buildingModelScale()

proc buildingSelectionCentre*(art: BuildingArt, structure: Building, centre: Vec3): Vec3 =
  ## Keeps the selection point inside the visible model at each construction stage.
  art.buildingModelOrigin(structure, centre) +
    vec3(0, art.buildingSize(structure).y * 0.5'f, 0)

proc buildingStatusAnchor*(art: BuildingArt, structure: Building, centre: Vec3,
    viewProjection: Mat4, cameraUp: Vec3): Vec3 =
  ## Places the top of the bar stack above the projected building bounds.
  let
    size = art.buildingSize(structure)
    position = art.buildingModelOrigin(structure, centre)
    roof = position + vec3(0, size.y, 0)
    centreClip = viewProjection * vec4(roof, 1)
    upClip = viewProjection * vec4(cameraUp, 0)
  const StackClearance = 0.4'f
  if centreClip.w <= 0 or upClip.y <= 0:
    return roof + cameraUp * StackClearance
  var top = centreClip.y / centreClip.w
  for x in [-size.x * 0.5'f, size.x * 0.5'f]:
    for y in [0'f, size.y]:
      for z in [-size.z * 0.5'f, size.z * 0.5'f]:
        let corner = viewProjection * vec4(position + vec3(x, y, z), 1)
        if corner.w > 0:
          top = max(top, corner.y / corner.w)
  # Moving camera-up raises the anchor without changing its depth.
  let lift = (top * centreClip.w - centreClip.y) / upClip.y
  roof + cameraUp * (lift + StackClearance)

proc completedBuildingPart*(art: BuildingArt, kind: BuildingKind, centre: Vec3,
    owner: int32, towerUpgrade = NoTowerUpgrade): BuildingPart =
  ## Uses the same model, scale and pivot for placement previews and finished buildings.
  let modelScale = kind.buildingModelScale()
  BuildingPart(
    pack: art.buildingPack(owner),
    name: buildingProp(kind, towerUpgrade),
    position: centre + art.completedOffsets[kind] * modelScale,
    scale: modelScale
  )

proc buildingParts*(
  art: BuildingArt,
  kind: BuildingKind,
  centre: Vec3,
  state = BuildingComplete,
  stage = FoundationStage,
  owner = -1'i32,
  towerUpgrade = NoTowerUpgrade
): seq[BuildingPart] =
  ## Shares the same assembly between terrain, selection, and UI portraits.
  let modelScale = kind.buildingModelScale()
  var parts: seq[BuildingPart]
  proc addRock(variant: int, offset: Vec3, height: float32) =
    ## Places one grounded RockGen boulder at an explicit assembly offset.
    let name = modelName(LightRock, variant)
    parts.add BuildingPart(
      pack: art.rocks,
      name: name,
      position: centre + offset - vec3(0, 0.03'f * modelScale, 0),
      rotation: variant.float32 * 0.7'f,
      scale: height / art.rocks.propSize(name).y
    )
  if state == BuildingDying:
    addRock(1, vec3(-0.45'f, 0, 0) * modelScale, 0.35'f * modelScale)
    addRock(4, vec3(0.1'f, 0, -0.2'f) * modelScale, 0.5'f * modelScale)
    addRock(7, vec3(0.55'f, 0, 0.3'f) * modelScale, 0.3'f * modelScale)
    return parts
  if kind == GoldMineBuilding:
    let rockScale = art.sizes[kind].y / 1.4'f
    proc addMineRock(variant: int, offset: Vec3, height: float32) =
      ## Fits the generated rock pile around the scaled mine entrance.
      addRock(variant, offset * rockScale, height * rockScale)
    addMineRock(0, vec3(0, 0, -1.0'f), 1.65'f)
    addMineRock(3, vec3(-0.8'f, 0, -0.6'f), 1.3'f)
    addMineRock(7, vec3(0.8'f, 0, -0.65'f), 1.25'f)
    addMineRock(4, vec3(0, 1.15'f, -0.7'f), 0.9'f)
    addMineRock(2, vec3(-0.95'f, 0, 0.1'f), 0.38'f)
    addMineRock(5, vec3(0.95'f, 0, 0.05'f), 0.3'f)
    parts.add BuildingPart(
      pack: art.pack,
      name: BuildingProps[kind],
      position: centre + vec3(0, 0, rockScale),
      scale: BuildingScale
    )
    return parts
  if state == BuildingUnderConstruction:
    parts.add BuildingPart(
      pack: art.buildingPack(owner),
      name: constructionProp(kind, stage),
      position: centre + art.offsets[kind][stage] * modelScale,
      scale: modelScale
    )
    return parts
  parts.add art.completedBuildingPart(kind, centre, owner, towerUpgrade)
  parts

proc buildingParts*(
  art: BuildingArt,
  structure: Building,
  centre: Vec3
): seq[BuildingPart] =
  ## Uses the same progress stage for terrain, picking, and selection masks.
  art.buildingParts(
    structure.kind, centre, structure.state, structure.constructionStage(),
    structure.owner, structure.towerUpgrade
  )

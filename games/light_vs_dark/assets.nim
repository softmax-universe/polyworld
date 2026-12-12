import
  std/os,
  jsony,
  polyworld/[assets, chargen, common, terrainsurfaces, soundassets],
  polyworld/chargen/teamcolors,
  content, factions

const
  MusicPath* = DataRoot & "/music/yearning-of-the-deep-woods.ogg"
  LogoPath* = DataRoot & "/themes/lvd/lvd_logo.png"
  MenuRoot* = DataRoot & "/themes/lvd/menu/"
  MenuImages* = ["background", "logo"]
  UnitSymbolsPath* = DataRoot & "/themes/lvd/unit-symbols.png"
  LvdTerrainTiles* = ["crypt-rock-1", "courtyard-stone-1"]
  LvdRockSurface* = SurfaceNames.len.float32
  LvdStoneSurface* = LvdRockSurface + 1
  LvdWebTerrainAssets* = TerrainAssets(splitProps: true, size: 256)
  LvdTerrainAssets* =
    when defined(emscripten): LvdWebTerrainAssets
    else: TerrainAssets(size: 1024)
  RosterPath* = ChargenLibrary & "/lvd.json"
  MountedKnightPath* = DataRoot & "/characters/mounts/lizard-rider.glb"
  CatapultModelPath* = DataRoot & "/vehicles/catapult-game.glb"
  LizardDenLizardPath* =
    DataRoot & "/characters/mounts/lizard-bare-animated.glb"
  SpecialUnitScale* = 0.5'f
  MountedKnightSizeMultiplier* = 1.4'f
  SpecialTextureSize* = 512
  CharacterClips* = [
    "Idle_Loop", "Jog_Fwd_Loop", "Death01", "Dance_Loop", "Interact",
    "Sword_Idle", "Sword_Attack", "Pistol_Idle_Loop", "Pistol_Shoot",
    "Spell_Simple_Idle_Loop", "Spell_Simple_Shoot"
  ]
  UnitHeights* = [
    PeonUnit: 1.20'f,
    SoldierUnit: 1.20'f,
    ArcherUnit: 1.20'f,
    MageUnit: 1.20'f,
    KnightUnit: 1.65'f * MountedKnightSizeMultiplier,
    CatapultUnit: 1.65'f,
    ClericUnit: 1.20'f,
    SummonUnit: 2.34'f,
    SkeletonUnit: 1.15'f,
    SpiderUnit: 0.465'f
  ]
  UnitNames*: array[UnitKind, string] = [
    "Worker", "Soldier", "Archer", "Warlock", "Rider", "Catapult",
    "Necrolyte", "Daemon", "Skeleton", "Spider"
  ]
  ResearchArt: array[ResearchKind, array[MaxResearchLevel, string]] = [
    ["verdant_arrow", "hail_of_arrows"],
    ["sword_attack", "blazing_blade"],
    ["stone_armor", "inferno_aegis"],
    ["winged_boot", "gale_slash"],
    ["bone_marionette", ""],
    ["dragon_sight", ""],
    ["turnblade_rune", ""],
    ["dark_eclipse", ""],
    ["sporeburst", ""],
    ["void_portal", ""]
  ]
  BuildingModelRoot* = DataRoot & "/terrain/lvd_buildings/models"
  BuildingManifestPath* = DataRoot & "/terrain/lvd_buildings/manifest.json"
  BuildingTexturePath* =
    DataRoot & "/terrain/lvd_buildings/textures/buildings-atlas.png"
  FactionTextureRoot* = DataRoot & "/terrain/lvd_buildings/textures/factions"
  ConstructionManifestPath* =
    DataRoot & "/terrain/lvd_buildings/construction-manifest.json"
  ConstructionNames* = ["foundation", "walls"]
  BuildingScale* = 0.5'f
  TowerProps*: array[TowerUpgrade, string] = [
    "tower_observation", "tower", "tower_cannon"
  ]
  BuildingProps*: array[BuildingKind, string] = [
    "town_hall", "farm", "barracks", "lumber_mill", TowerProps[NoTowerUpgrade],
    "lizard_den", "stone_circle", "blacksmith", "gold_mine"
  ]

type
  ConstructionStage* = enum
    FoundationStage, WallsStage
  UnitPreset* = object
    kind*: string
    preset*: Preset
    skinRgb*: array[3, float32]
  CharacterRoster* = object
    factions*: seq[Faction]
    players*: seq[seq[UnitPreset]]

proc woodAxePreset*(preset: Preset): Preset =
  ## Preserve the outfit and its colors while equipping the right-hand axe.
  result = preset
  result.parts = @[]
  var replaced = false
  for part in preset.parts:
    if part.category == "Right hand":
      var axe = part
      axe.item = "Berserker axe"
      result.parts.add axe
      replaced = true
    else:
      result.parts.add part
  if not replaced:
    result.parts.add PresetPart(category: "Right hand", item: "Berserker axe")

proc readCharacterRoster*(
  factions: openArray[Faction] = []
): CharacterRoster =
  ## Loads approved looks in the stable player and simulation role order.
  try:
    result = readFile(RosterPath).fromJson(CharacterRoster)
  except IOError, JsonError, ValueError:
    raise newException(
      ChargenError, "Cannot read LvD roster: " & getCurrentExceptionMsg()
    )
  if result.players.len != FactionCount:
    raise newException(ChargenError, "LvD roster needs two player looks.")
  if result.factions.len != FactionCount:
    raise newException(ChargenError, "LvD roster needs a faction per player.")
  if factions.len > 0:
    let looks = result.players
    result.players = newSeq[seq[UnitPreset]](factions.len)
    for player in 0 ..< factions.len:
      result.players[player] = looks[player mod FactionCount]
    result.factions = @factions
  for player, units in result.players.mpairs:
    if units.len != SummonUnit.ord + 1:
      raise newException(ChargenError, "LvD roster needs eight authored roles.")
    for kind in SkeletonUnit .. SpiderUnit:
      units.add UnitPreset(kind: $kind)
    for kind in UnitKind:
      units[kind.ord].skinRgb = result.factions[player].skinRgb()
      if kind in {ArcherUnit, KnightUnit}:
        # Looks repeat across seats; separate their mutable part lists.
        var parts: seq[PresetPart]
        for part in units[kind.ord].preset.parts:
          parts.add part
        units[kind.ord].preset.parts = parts
        if kind == ArcherUnit:
          units[kind.ord].preset.tintRangerTeam(units[kind.ord].skinRgb)
        else:
          units[kind.ord].preset.tintVanguardTeam(units[kind.ord].skinRgb)
      let entry = units[kind.ord]
      if entry.kind != $kind:
        raise newException(ChargenError, "LvD roster is missing " & $kind)
      for channel in entry.skinRgb:
        if not (channel >= 0 and channel <= 1):
          raise newException(ChargenError, "Invalid LvD skin color.")

proc unitPortraitPath*(player: int32, kind: UnitKind): string =
  ## Returns the output path used by the offline character portrait tool.
  DataRoot / "characters/chargen/portraits/lvd" /
    ($player & "_" & $kind.ord & ".png")

proc researchIconPath*(kind: ResearchKind, tier: int32): string =
  ## Maps a research tier to the shared painted ability art.
  DataRoot / "abilities" / (ResearchArt[kind][tier - 1] & ".png")

proc constructionProp*(
  kind: BuildingKind,
  stage: ConstructionStage
): string =
  ## Names one authored construction stage for a buildable structure.
  BuildingProps[kind] & "_" & ConstructionNames[stage.ord]

proc buildingProp*(kind: BuildingKind,
    towerUpgrade = NoTowerUpgrade): string =
  ## Selects the completed mesh without changing the simulation building kind.
  if kind == TowerBuilding:
    TowerProps[towerUpgrade]
  else:
    BuildingProps[kind]

proc buildingModelPaths*(): seq[string] =
  ## Lists completed buildings and both stages of each buildable structure.
  for name in BuildingProps:
    result.add BuildingModelRoot / (name & ".glb")
  for upgrade in GuardTowerUpgrade .. CannonTowerUpgrade:
    result.add BuildingModelRoot / (TowerProps[upgrade] & ".glb")
  for kind in TownHallBuilding .. BuildableHigh:
    for stage in ConstructionStage:
      result.add BuildingModelRoot / "construction" /
        ConstructionNames[stage.ord] / (constructionProp(kind, stage) & ".glb")

proc buildingPortraitPath*(player: int32, kind: BuildingKind): string =
  ## Returns the shared portrait rendered from the game's CC0 assembly.
  DataRoot / "terrain/lvd_buildings/portraits" / (BuildingProps[kind] & ".png")

proc factionTexturePath*(faction: Faction): string =
  ## Returns the CC0 trim atlas matching a faction's color and architecture.
  FactionTextureRoot / (FactionFiles[faction] & ".png")

proc buildingPortraitPath*(faction: Faction, kind: BuildingKind): string =
  ## Returns a portrait rendered with the owning faction's actual trim.
  if kind == GoldMineBuilding:
    buildingPortraitPath(-1, kind)
  else:
    DataRoot / "terrain/lvd_buildings/portraits" / FactionFiles[faction] /
      (BuildingProps[kind] & ".png")

proc towerUpgradePortraitPath*(upgrade: TowerUpgrade): string =
  ## Returns the neutral portrait for a tower's actual completed model.
  DataRoot / "terrain/lvd_buildings/portraits" /
    (TowerProps[upgrade] & ".png")

proc towerUpgradePortraitPath*(faction: Faction,
    upgrade: TowerUpgrade): string =
  ## Returns the faction portrait for a tower's actual completed model.
  DataRoot / "terrain/lvd_buildings/portraits" / FactionFiles[faction] /
    (TowerProps[upgrade] & ".png")

proc generatedCharacterAssets*(): seq[Asset] =
  ## Packs selected humanoids and self-contained mounted and siege units.
  let
    directory = DataRoot / "characters/chargen"
    manifest = readManifest(directory)
    roster = readCharacterRoster()
  result.add fileAsset("characters/chargen/lvd.json")
  result.add modelAsset(MountedKnightPath, textureSize = SpecialTextureSize)
  result.add modelAsset(CatapultModelPath, textureSize = SpecialTextureSize)
  result.add modelAsset(LizardDenLizardPath, textureSize = SpecialTextureSize)
  result.add fileAsset("characters/mounts/source/lizard-rider/license.md")
  result.add fileAsset("characters/mounts/source/lizard/license.md")
  result.add fileAsset("vehicles/source/catapult-game/license.md")
  for path in ["manifest.json", manifest.skinPalette, manifest.hairPalette,
      manifest.pupilPalette, manifest.hatPalette]:
    result.add fileAsset(directory / path)
  for category in manifest.categories:
    for path in walkFiles(directory / category.directory / "*.json"):
      result.add fileAsset(path)
  result.add modelAsset(directory / manifest.rig)
  for name in ["resource_wood", "resource_gold"]:
    result.add modelAsset(directory / "clothing/backs" / (name & ".glb"))
  for units in roster.players:
    for entry in units:
      if entry.kind in [$SkeletonUnit, $SpiderUnit, $KnightUnit, $CatapultUnit]:
        continue
      var presets = @[entry.preset]
      if entry.kind == $PeonUnit:
        presets.add woodAxePreset(entry.preset)
      for preset in presets:
        let inventory = manifest.presetManifest(preset)
        for category in inventory.categories:
          for item in category.items:
            for path in item.files:
              result.add modelAsset(directory / path, textureSize = 512)
            for path in [item.texture, item.pupilMask]:
              if path.len > 0:
                result.add imageAsset(directory / path, 512)
  for name in CharacterClips:
    var found = false
    for clip in manifest.clips:
      if clip.name == name:
        if clip.kind != "universal":
          raise newException(ChargenError, "Non-CC0 LvD clip: " & name)
        result.add modelAsset(directory / clip.file)
        found = true
    if not found:
      raise newException(ChargenError, "Missing LvD clip: " & name)

proc browserAssets*(): seq[Asset] =
  ## Declares every presentation asset reachable by either faction.
  for path in [DefaultFontPath, BoldFontPath, MonoFontPath, LogoPath]:
    result.add fileAsset(path)
  result.add Asset(kind: ImageDirectory, source: IconDir.assetName)
  result.add soundAssets()
  result.add fileAsset(MusicPath)
  result.add fileAsset("music/yearning-of-the-deep-woods.json")
  for name in MenuImages:
    result.add fileAsset(MenuRoot & name & ".png")
  for kind in ResearchKind:
    for tier in 1'i32 .. researchMaxLevel(kind):
      result.add imageAsset(researchIconPath(kind, tier), 128)
  for path in ["LICENSE", "licenses/lvd.md",
      "terrain/lvd_buildings/license.md",
      "fonts/OFL-Rubik.txt", "fonts/OFL-OverpassMono.txt",
      "animations/quaternius/universal_standard/README.txt"]:
    result.add fileAsset(path)
  result.add terrainAssets(
    NoTrees, GeneratedTerrain, NoRocks, LvdWebTerrainAssets, LvdTerrainTiles
  )
  for path in TreegenTextures:
    result.add imageAsset(path, GeneratorTextureSize)
  result.add imageAsset(RockgenTexture, GeneratorTextureSize)
  for path in buildingModelPaths():
    result.add modelAsset(path, textureSize = 512)
  result.add imageAsset(BuildingTexturePath, 512)
  result.add fileAsset(BuildingManifestPath)
  result.add fileAsset(ConstructionManifestPath)
  result.add fileAsset(FactionTextureRoot / "manifest.json")
  for faction in Faction:
    result.add imageAsset(factionTexturePath(faction), 512)
    for kind in TownHallBuilding .. BuildableHigh:
      result.add fileAsset(buildingPortraitPath(faction, kind))
    for upgrade in GuardTowerUpgrade .. CannonTowerUpgrade:
      result.add fileAsset(towerUpgradePortraitPath(faction, upgrade))
  result.add generatedCharacterAssets()
  result.add fileAsset(UnitSymbolsPath)
  for kind in BuildingKind:
    result.add fileAsset(buildingPortraitPath(0, kind))
  for upgrade in GuardTowerUpgrade .. CannonTowerUpgrade:
    result.add fileAsset(towerUpgradePortraitPath(upgrade))

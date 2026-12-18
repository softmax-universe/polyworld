import
  std/os,
  jsony,
  polyworld/[assets, chargen, common, soundassets],
  content

const
  ControlIconNames*: array[ControlEffect, string] = [
    "", "stunned", "silenced", "rooted"
  ]
  MenuRoot* = DataRoot & "/themes/gota/menu/"
  LogoPath* = MenuRoot & "logo.png"
  GotaMusicPath* = DataRoot & "/music/gota/the-celtic-storm.ogg"
  MenuImages* = ["background", "logo"]
  LicensePaths* = [
    "LICENSE", "licenses/gota.md",
    "fonts/OFL-Rubik.txt", "fonts/OFL-OverpassMono.txt",
    "terrain/water_normals/license.md",
    "animations/quaternius/universal_standard/README.txt"
  ]
  FortTextures* = ["mossy-building-stone-1", "courtyard-stone-1"]
  CryptTextures* = [
    "crypt-rock-1", "crypt-rock-2", "crypt-stone-1", "crypt-flagstone-1",
    "crypt-grate-2"
  ]
  ArenaTextures* = @FortTextures & @CryptTextures
  FortModelRoot = DataRoot & "/terrain/blender_forts/models/"
  FortFactions = ["dark", "light"]
  FortModelNames* = [
    "tower_level1", "tower_level2", "tower_level3", "barracks", "pillar", "wall"
  ]
  FortTextureSize* =
    when defined(emscripten): 512
    else: 1024
  GotaWebTerrainAssets* = TerrainAssets(
    water: true, splitProps: true, size: 256
  )
  GotaTerrainAssets* =
    when defined(emscripten): GotaWebTerrainAssets
    else: TerrainAssets(water: true, size: 1024)
  GotaTreeStyle* = NoTrees
  NeutralNames* = [
    "Dustling", "Bog Runt", "Tusk Raider", "Velvet Stalker",
    "Ironhide Chief", "Infernal Duke"
  ]
  NeutralTargetHeight* = 0.816'f
  CharacterDir = "characters/chargen"
  NeutralRosterPath* = DataRoot & "/" & CharacterDir & "/cta.json"
  CreepPresets* = ["Purple Creep", "Blue Creep"]
  CreepClips* = [
    "Jog_Fwd_Loop", "Sword_Idle", "Death01", "Dance_Loop", "Sword_Attack",
    "Spell_Simple_Idle_Loop", "Spell_Simple_Shoot"
  ]
  CreepTargetHeight* = 2.25'f
  GodPresets* = ["Hades", "Zeus"]
  GodClips* = ["Idle_Loop", "Death01", "Dance_Loop"]
  HeroTargetHeight* = 1.7'f
  GodTargetHeight* = HeroTargetHeight * 1.5'f
  HeroPortraitKeys*: array[HeroClass, string] = [
    "gota_vanguard_knight",
    "gota_ranger",
    "gota_arcanist",
    "gota_druid_warden",
    "gota_demon_hunter",
    "gota_death_knight",
    "gota_crossbowman",
    "gota_lich",
    "gota_warlock",
    "gota_berserker",
    "gota_iron_guardian",
    "gota_venom_archer",
    "gota_stormcaller",
    "gota_frost_warden",
    "gota_hexcaster"
  ]
  # Existing model preset IDs; player-facing names come from HeroSpecs.
  HeroPresets*: array[HeroClass, string] = [
    "Vanguard Knight", "Ranger", "Arcanist", "Druid Warden", "Demon Hunter",
    "Death Knight", "Crossbowman", "Lich", "Warlock", "Berserker",
    "Vanguard Knight", # Shared original armored model until a bespoke guardian preset.
    "Ranger", # Original ranged model shared until a bespoke venom archer preset.
    "Arcanist", # Original caster model shared until a bespoke stormcaller preset.
    "Arcanist", # Original caster model shared until a bespoke frost warden preset.
    "Warlock" # Original caster model shared until a bespoke hexcaster preset.
  ]
  HeroClips* = [
    "Jog_Fwd_Loop", "Idle_Loop", "Death01", "Sword_Idle", "Sword_Attack",
    "Pistol_Idle_Loop", "Pistol_Shoot",
    "Spell_Simple_Idle_Loop", "Spell_Simple_Shoot",
    "Spell_Simple_Enter", "Spell_Simple_Exit"
  ]
  HeroCastAnimations* = [
    "Spell_Simple_Enter", "Spell_Simple_Shoot", "Spell_Simple_Exit"
  ]
  HeroPortraitRoot = DataRoot & "/characters/chargen/portraits/"
  HeroPortraitPaths*: array[HeroClass, string] = [
    HeroPortraitRoot & "vanguard_knight.profile.png",
    HeroPortraitRoot & "ranger.profile.png",
    HeroPortraitRoot & "arcanist.profile.png",
    HeroPortraitRoot & "druid_warden.profile.png",
    HeroPortraitRoot & "demon_hunter.profile.png",
    HeroPortraitRoot & "death_knight.profile.png",
    HeroPortraitRoot & "crossbowman.profile.png",
    HeroPortraitRoot & "lich.profile.png",
    HeroPortraitRoot & "warlock.profile.png",
    HeroPortraitRoot & "berserker.profile.png",
    HeroPortraitRoot & "vanguard_knight.profile.png",
    HeroPortraitRoot & "ranger.profile.png",
    HeroPortraitRoot & "arcanist.profile.png",
    HeroPortraitRoot & "arcanist.profile.png",
    HeroPortraitRoot & "warlock.profile.png"
  ]

type
  NeutralRecipe* = object
    preset*: Preset
    skinRgb*: array[3, float32]
  NeutralRoster = object
    mobs: seq[NeutralRecipe]

proc neutralRecipes*(path = NeutralRosterPath): array[6, NeutralRecipe] =
  ## Selects six approved melee recipes without loading the full CTA cast.
  var roster: NeutralRoster
  try:
    roster = readFile(path).fromJson(NeutralRoster)
  except IOError, JsonError:
    raise newException(ChargenError,
      "Cannot read neutral roster: " & getCurrentExceptionMsg())
  for i, name in NeutralNames:
    var found = false
    for recipe in roster.mobs:
      if recipe.preset.name == name:
        for channel in recipe.skinRgb:
          if not (channel >= 0 and channel <= 1):
            raise newException(ChargenError, "Invalid neutral skin color.")
        result[i] = recipe
        found = true
        break
    if not found:
      raise newException(ChargenError, "Missing neutral recipe: " & name)

proc draftedPortraitKey*(class: HeroClass): string {.raises: [].} =
  ## Names the desaturated portrait used for unavailable draft choices.
  HeroPortraitKeys[class] & ".drafted"

proc creepPreset*(manifest: Manifest, team: int, kind: CreepKind): Preset =
  ## Equips ranged creeps with an existing staff while preserving team colors.
  result = manifest.namedPreset(CreepPresets[team])
  if kind == RangedCreep:
    result.pose = "Spell_Simple_Idle_Loop"
    for part in result.parts.mitems:
      if part.category == "Right hand":
        part.item = "Arcanist staff"

proc creepAnimationNames*(kind: CreepKind): array[6, string] =
  ## Maps creep simulation slots to sword swings or staff spell releases.
  result = [
    "Jog_Fwd_Loop", "Sword_Idle", "Death01", "Dance_Loop",
    "Sword_Attack", "Sword_Attack"
  ]
  if kind == RangedCreep:
    result[1] = "Spell_Simple_Idle_Loop"
    result[4] = "Spell_Simple_Shoot"
    result[5] = "Spell_Simple_Shoot"

proc creepStrikeTime*(kind: CreepKind): float32 =
  ## Returns the authored sword impact or staff spell release time.
  case kind
  of MeleeCreep:
    19'f / 30
  of RangedCreep:
    6'f / 30

proc heroAnimationNames*(class: HeroClass): array[5, string] =
  ## Maps deterministic animation slots to each class's weapon style.
  result[0] = "Jog_Fwd_Loop"
  result[2] = "Death01"
  case class.heroSpec.attackStyle
  of MeleeAttack:
    result[1] = "Sword_Idle"
    result[3] = "Sword_Attack"
  of RangedAttack:
    result[1] = "Pistol_Idle_Loop"
    result[3] = "Pistol_Shoot"
  of MagicAttack:
    result[1] = "Spell_Simple_Idle_Loop"
    result[3] = "Spell_Simple_Shoot"
  result[4] = result[3]

proc heroStrikeTime*(class: HeroClass): float32 =
  ## Returns the authored contact or release time in the attack clip.
  case class.heroSpec.attackStyle
  of MeleeAttack: 19'f / 30
  of RangedAttack: 3'f / 30
  of MagicAttack: 6'f / 30

proc fortModelPaths*(team: int): seq[string] =
  ## Returns complete fort assets in red/dark and blue/light team order.
  for name in FortModelNames:
    result.add FortModelRoot & FortFactions[team] & "/" & name & ".glb"

proc deathEyesPart*(manifest: Manifest): PartItem =
  ## Finds the authored death expression used by all arena characters.
  for category in manifest.categories:
    if category.key == "Eyes":
      for item in category.items:
        if item.name == "Dead X":
          return item
  raise newException(ChargenError, "Missing Dead X eyes.")

proc generatedCharacterAssets*(artRoot = DataRoot): seq[Asset] =
  ## Packs generated characters with only their selected meshes and clips.
  let
    sourceDir = artRoot / CharacterDir
    manifest = readManifest(sourceDir)
  for path in ["manifest.json", manifest.skinPalette, manifest.hairPalette,
      manifest.pupilPalette, manifest.hatPalette]:
    result.add fileAsset(CharacterDir / path)
  # Discovery reads part descriptors, but only selected meshes are loaded.
  for category in manifest.categories:
    for path in walkFiles(sourceDir / category.directory / "*.json"):
      result.add fileAsset(relativePath(path, artRoot))
  result.add modelAsset(CharacterDir / manifest.rig)
  for path in manifest.deathEyesPart().files:
    result.add modelAsset(CharacterDir / path, textureSize = 512)
  result.add fileAsset(NeutralRosterPath)
  var presets: seq[Preset]
  for recipe in neutralRecipes(artRoot / NeutralRosterPath.assetName):
    presets.add recipe.preset
  for team in 0 ..< CreepPresets.len:
    for kind in CreepKind:
      presets.add manifest.creepPreset(team, kind)
  for name in @GodPresets & @HeroPresets:
    presets.add manifest.namedPreset(name)
  for preset in presets:
    let inventory = manifest.presetManifest(preset)
    for category in inventory.categories:
      for item in category.items:
        for path in item.files:
          result.add modelAsset(CharacterDir / path, textureSize = 512)
        for path in [item.texture, item.pupilMask]:
          if path.len > 0:
            result.add imageAsset(CharacterDir / path, 512)
  for clip in manifest.clips:
    if clip.name in CreepClips or clip.name in GodClips or
      clip.name in HeroClips:
        result.add modelAsset(CharacterDir / clip.file)

proc browserAssets*(artRoot = DataRoot): seq[Asset] =
  ## Declares every presentation asset reachable by an arena match.
  result = hudAssets(LogoPath)
  result.add soundAssets()
  result.add fileAsset(GotaMusicPath)
  result.add fileAsset("music/gota/the-celtic-storm.json")
  for asset in result.mitems:
    if asset.source == LogoPath.assetName:
      asset = imageAsset(LogoPath, 768)
  result.add imageAsset(MenuRoot & "background.png", 1536)
  for path in LicensePaths:
    result.add fileAsset(path)
  result.add terrainAssets(
    GotaTreeStyle, GeneratedTerrain, NoRocks, GotaWebTerrainAssets, ArenaTextures
  )
  for path in TreegenTextures:
    result.add imageAsset(path, GeneratorTextureSize)
  result.add imageAsset(RockgenTexture, GeneratorTextureSize)
  for team in 0 ..< FortFactions.len:
    for path in fortModelPaths(team):
      result.add modelAsset(path, textureSize = 512)
  result.add generatedCharacterAssets(artRoot)
  for path in HeroPortraitPaths:
    result.add fileAsset(path)
  for hero in HeroClass:
    for slot in HeroAbilitySlot:
      result.add fileAsset(
        "abilities/" & heroAbility(hero, slot).abilitySpec.icon & ".png"
      )
  for item in Item:
    if item != NoItem:
      result.add fileAsset("items/" & item.itemSpec.icon & ".png")

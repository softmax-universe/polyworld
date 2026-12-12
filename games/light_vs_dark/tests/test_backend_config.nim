import jsony, polyworld/rooms, ../[presets, lobbies]

let config = parseConfig("""{"playerCount":13,"mapSettings":{"layout":"RandomLayout","size":160},"diplomacySettings":{"warGraceSeconds":7}}""")
doAssert config.playerCount == 13
doAssert config.players.len == 13
doAssert config.mapSettings.expansions == 2
doAssert config.diplomacySettings.offerSeconds == 60
doAssert config.maxTicks == DefaultDurationTicks
doAssert parseConfig(config.toJson()) == config
doAssert defaultConfig().playerCount == 2
block durationDefaultsAndRoundTrips:
  doAssert DefaultDurationTicks == SharedTickRate * 20 * 60
  doAssert LvdConfig().maxTicks == DefaultDurationTicks
  doAssert defaultConfig().maxTicks == DefaultDurationTicks
  for players in [2, 4]:
    let lobby = defaultLobbyConfig(players)
    doAssert lobby.playerCount == players
    doAssert lobby.maxTicks == 0
    doAssert parseConfig(lobby.toJson()) == lobby
    doAssert lobby.gameConfig().maxTicks == 0
  for limit in [0'i32, 1'i32, SharedTickRate * 65,
      DefaultDurationTicks, SharedTickRate * 60 * 60]:
    var custom = defaultLobbyConfig()
    custom.maxTicks = limit
    custom.validate()
    doAssert parseConfig(custom.toJson()) == custom
    doAssert custom.gameConfig().maxTicks == limit
  doAssert parseConfig("{\"maxTicks\":0}").maxTicks == 0
for players in 1 .. MaxSeats:
  var modest = LvdConfig(playerCount: players,
    mapSettings: MapSettings(layout: RandomLayout, size: 48,
      expansions: 0, minDistance: 1))
  modest.validate()
for players in [2, 8, 16]:
  discard defaultConfig(players)
for bytes in ["{\"playerCount\":0}", "{\"playerCount\":65}",
    "{\"maxTicks\":-1}", "{\"maxTicks\":2147483647}",
    "{\"playerCount\":3,\"players\":[{\"name\":\"a\"}]}",
    "{\"diplomacySettings\":{\"warGraceSeconds\":0}}"]:
  var rejected = false
  try: discard parseConfig(bytes)
  except LvdError: rejected = true
  doAssert rejected, bytes
block finiteDurationBoundary:
  var custom = defaultLobbyConfig()
  custom.maxTicks = SharedTickRate * 60 * 60 + 1
  var rejected = false
  try:
    discard parseConfig(custom.toJson())
  except LvdError:
    rejected = true
  doAssert rejected, "Finite durations retain the one-hour validation limit"
block rejectsOversizedRemoteMapBeforeGeneration:
  var rejected = false
  try:
    discard parseConfig("""{"playerCount":64,"mapSettings":{"layout":"RandomLayout","size":724,"expansions":0,"minDistance":1}}""")
  except LvdError:
    rejected = true
  doAssert rejected, "4096-square terrain with 64 players must fail before allocation"

block budgetBoundaries:
  # 32 * 512^2 is exactly the combined player-cell allowance.
  var boundary = LvdConfig(playerCount: 32,
    mapSettings: MapSettings(layout: RandomLayout, size: 128,
      expansions: 0, minDistance: 1))
  boundary.mapSettings.size = 127
  doAssert generatedMapSide(boundary.seed, 32, boundary.mapSettings) == 508
  boundary.validate()
  boundary.mapSettings.size = 128
  doAssert generatedMapSide(boundary.seed, 32, boundary.mapSettings) == 512
  doAssert 32'i64 * 512 * 512 == MaxConfigPlayerCells
  boundary.validate()
  # Same actual side, one extra player: below the map cap, above player cells.
  boundary.playerCount = 33
  boundary.mapSettings.size = 126
  doAssert generatedMapSide(boundary.seed, 33, boundary.mapSettings) == 512
  var rejected = false
  try: boundary.validate()
  except LvdError: rejected = true
  doAssert rejected

  boundary.playerCount = 1
  boundary.mapSettings.size = 510
  boundary.validate()
  boundary.mapSettings.size = 512
  doAssert 512'i64 * 512 == MaxConfigMapCells
  boundary.validate()
  boundary.mapSettings.size = 513
  rejected = false
  try: boundary.validate()
  except LvdError: rejected = true
  doAssert rejected

for layout in [SpokeLayout, RandomLayout]:
  let settings = MapSettings(layout: layout, size: 32, expansions: 2,
    minDistance: 180)
  # Both spoke geometry and random placement retries grow well past size=32.
  doAssert generatedMapSide(2026, 5, settings) > 180
  doAssert generatedMapSide(2026, 5, settings) == generateMap(2026, 5, settings).side
  LvdConfig(playerCount: 5, mapSettings: settings).validate()

block automaticGrowthCannotBypassBudget:
  for layout in [SpokeLayout, RandomLayout]:
    let grown = LvdConfig(playerCount: 5,
      mapSettings: MapSettings(layout: layout, size: 32,
        expansions: 2, minDistance: 300))
    doAssert generatedMapSide(grown.seed, grown.playerCount, grown.mapSettings) > 512
    var rejected = false
    try: discard parseConfig(grown.toJson())
    except LvdError: rejected = true
    doAssert rejected, "Budget must use the grown map, not baseline size"

block previewValidatesBeforeTerrainAllocation:
  let oversized = LvdConfig(playerCount: 64,
    mapSettings: MapSettings(layout: RandomLayout, size: 724,
      expansions: 0, minDistance: 1))
  var rejected = false
  try: discard previewMap(oversized)
  except LvdError as error:
    rejected = error.msg == "Map and roster exceed browser cell budget; reduce map size, spacing, expansions or players"
  doAssert rejected, "Preview must share the config budget before generation"

block battleMapSettingsRoundTripAndGrowth:
  doAssert NvnLayout.layoutLabel() == "Battle Map"
  var config = LvdConfig(playerCount: 6, mapSettings: MapSettings(layout: NvnLayout))
  config.normalizeTeams()
  config.players = unnamedPlayers(6)
  let decoded = parseConfig(config.toJson())
  doAssert decoded == config
  let map = previewMap(decoded)
  doAssert map.mines.len == 33
  doAssert map.teams == @[0'i32, 1, 0, 1, 0, 1]
  let firstTeams = config.diplomacySettings.teams
  doAssert config.rosterStep() == 2
  config.resizePlayers(config.playerCount + config.rosterStep())
  doAssert config.diplomacySettings.teams == firstTeams & @[0'i32, 1]
  let grown = previewMap(config)
  doAssert grown.height > map.height and grown.mines.len == 44
  doAssert grown.hallOrigin.len == 8
  config.diplomacySettings.teams = @[0'i32, 0, 0, 0, 1, 1, 1, 1]
  config.resizePlayers(6)
  doAssert previewMap(config).mines.len == 33
  doAssert config.diplomacySettings.teams == @[0'i32, 0, 0, 1, 1, 1]
  var converted = defaultConfig(4)
  converted.useBattleMap()
  doAssert converted.resolvedTeamCount() == 2
  doAssert previewMap(converted).mines.len == 22

block fixedTeamLayoutDraftAndGrowth:
  for (layout, label) in [(CoastalIslandLayout, "Island"),
      (IslandLayout, "Island (classic)"), (RingLayout, "Ring"),
      (ChokepointLayout, "Chokepoint (classic)"),
      (WoodlandChokepointLayout, "Chokepoint (woodland)"),
      (CompactChokepointLayout, "Chokepoint"), (GoldRushLayout, "Gold Rush (classic)"),
      (WaterGoldRushLayout, "Gold Rush"), (MeadowLayout, "Meadow (classic)"),
      (CompactMeadowLayout, "Meadow")]:
    doAssert layout.layoutLabel() == label
    var config = defaultLobbyConfig(3)
    config.diplomacySettings.enabled = true
    config.useLayout(layout)
    doAssert config.resolvedTeamCount() == 2
    doAssert not config.diplomacySettings.enabled
    doAssert config.rosterStep() == 1
    doAssert parseConfig(config.toJson()) == config
    config.resizePlayers(config.playerCount + config.rosterStep())
    doAssert config.rosterStep() == 2
    let first = previewMap(parseConfig(config.toJson()))
    doAssert first.teams == config.diplomacySettings.teams
    config.resizePlayers(config.playerCount + config.rosterStep())
    let grown = previewMap(config)
    doAssert grown.teams == first.teams & @[0'i32, 1]
    doAssert grown.hallOrigin.len == 6
    doAssert grown.side > first.side or grown.height > first.height

block islandLayoutConfigCompatibility:
  let classic = parseConfig("""{"playerCount":4,"mapSettings":{"layout":"Island"}}""")
  let coast = parseConfig("""{"playerCount":4,"mapSettings":{"layout":"CoastalIsland"}}""")
  doAssert classic.mapSettings.layout == IslandLayout
  doAssert coast.mapSettings.layout == CoastalIslandLayout
  doAssert previewMap(classic).mines.len == 12
  doAssert previewMap(coast).mines.len == 12

block chokepointLayoutConfigCompatibility:
  let classic = parseConfig("""{"playerCount":6,"mapSettings":{"layout":"Chokepoint"}}""")
  let woodland = parseConfig("""{"playerCount":6,"mapSettings":{"layout":"WoodlandChokepoint"}}""")
  let compact = parseConfig("""{"playerCount":6,"mapSettings":{"layout":"CompactChokepoint"}}""")
  doAssert classic.mapSettings.layout == ChokepointLayout
  doAssert woodland.mapSettings.layout == WoodlandChokepointLayout
  doAssert previewMap(classic).mines.len == 12
  doAssert compact.mapSettings.layout == CompactChokepointLayout
  let
    woodlandMap = previewMap(woodland)
    compactMap = previewMap(compact)
  doAssert compactMap.mines.len == 18 and woodlandMap.mines.len == 18
  doAssert compactMap.side < woodlandMap.side and compactMap.height < woodlandMap.height

block openFieldLayoutConfigs:
  for (name, layout, mines) in [("GoldRush", GoldRushLayout, 12),
      ("WaterGoldRush", WaterGoldRushLayout, 12), ("Meadow", MeadowLayout, 9),
      ("CompactMeadow", CompactMeadowLayout, 9)]:
    let config = parseConfig("""{"playerCount":4,"mapSettings":{"layout":""" &
      name.toJson() & "}}")
    doAssert config.mapSettings.layout == layout
    doAssert config.diplomacySettings.teams == @[0'i32, 1, 0, 1]
    doAssert previewMap(config).mines.len == mines

echo "LvD config passed"

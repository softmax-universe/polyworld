import std/[tables, unittest]
import bassy, vmath
import polyworld/[chargen, characters, particleshaders]
import ../[appearances, assets, bots, content, diplomacies, maps,
  researchpresentation, sim]

proc runBasicGlobals(game: Game, source: string,
    names: openArray[string]): seq[int32] =
  game.loadBots([source, "end\n"])
  game.world.rebuildVision()
  game.runBotDecisions()
  for brain in game.brains:
    doAssert not brain.failed, brain.lastError
  for name in names:
    result.add game.brains[0].runtime.getGlobal(name)

suite "Upgrade legibility":
  test "selection upgrade badges cover each unit kind and fit selection width":
    let w = newWorld(generateMap(DefaultSeed), TickRate * 600)
    w.players[1].researchLevels[TemperedEdges] = 2
    w.players[1].researchLevels[RunedPlating] = 1
    w.players[1].researchLevels[KeenflightArrows] = 2
    w.players[1].researchLevels[WindrunnerTraining] = 1
    w.players[1].researchLevels[FleshBindResearch] = 1
    w.players[1].researchLevels[DaemonResearch] = 1

    let soldierBadges = w.selectedUnitUpgradeBadges(1, SoldierUnit)
    check soldierBadges.len == 2
    check soldierBadges[0].kind == TemperedEdges
    check soldierBadges[0].level == 2
    check soldierBadges[0].tierLabel == "2"
    check soldierBadges[0].icon == researchIconKey(TemperedEdges, 2)
    check soldierBadges[1].kind == RunedPlating
    check soldierBadges[1].level == 1
    check soldierBadges[1].tierLabel == "1"
    check soldierBadges[1].icon == researchIconKey(RunedPlating, 1)

    let archerBadges = w.selectedUnitUpgradeBadges(1, ArcherUnit)
    check archerBadges.len == 2
    check archerBadges[0].kind == KeenflightArrows
    check archerBadges[0].level == 2
    check archerBadges[0].icon == researchIconKey(KeenflightArrows, 2)

    let knightBadges = w.selectedUnitUpgradeBadges(1, KnightUnit)
    check knightBadges.len == 3
    check knightBadges[2].kind == WindrunnerTraining
    check knightBadges[2].level == 1

    let clericBadges = w.selectedUnitUpgradeBadges(1, ClericUnit)
    check clericBadges.len == 5
    check clericBadges[4].kind == FleshBindResearch
    check clericBadges[4].level == 1
    check clericBadges[4].tierLabel == "1"
    check clericBadges[2].kind == RaiseDeadResearch
    check clericBadges[2].level == 0
    check clericBadges[2].tierLabel == ""

    # Every unit's badge row must fit inside the 188px selection details width.
    for kind in UnitKind:
      let badges = w.selectedUnitUpgradeBadges(1, kind)
      check badges.len >= 1
      let panels = unitUpgradeBadgePanels(vec2(0, 0), 188'f32, badges.len)
      check panels.len == badges.len
      for p in panels:
        check p.origin.x + p.size.x <= 188.01'f32
      let tip = unitUpgradeTooltip(badges[0], 1)
      check tip.title.len > 0

  test "BASIC policies read visible enemy unit upgrades without fog leaks":
    let g = newGame(generateMap(DefaultSeed), TickRate * 600,
      DiplomacySettings(teams: @[0'i32, 1]))
    let w = g.world
    w.players[1].researchLevels[KeenflightArrows] = 2
    w.players[1].researchLevels[TemperedEdges] = 2
    w.players[1].researchLevels[RunedPlating] = 1
    w.players[1].researchLevels[DaemonResearch] = 1

    let hall0 = w.map.hallOrigin[0]
    let nearTile = Tile2(x: hall0.x + 2, y: hall0.y)
    let farTile = w.map.hallOrigin[1]

    # Place an enemy soldier in fog near enemy base first.
    let hiddenSoldier = w.spawnUnit(1, SoldierUnit, farTile)
    w.rebuildVision()
    require not w.unitVisible(0, w.units[w.unitIndex(hiddenSoldier)])

    let hiddenVals = runBasicGlobals(g,
      "h1 = unitResearchLevel(" & $hiddenSoldier & ", 1)\n" &
      "h2 = unitResearchLevel(" & $hiddenSoldier & ", 2)\n",
      ["h1", "h2"])
    check hiddenVals == @[0'i32, 0]

    # Place a visible enemy Soldier, Archer, and Peon near player 0's hall.
    let visSoldier = w.spawnUnit(1, SoldierUnit, nearTile)
    let visArcher = w.spawnUnit(1, ArcherUnit, Tile2(x: hall0.x + 3, y: hall0.y))
    let visPeon = w.spawnUnit(1, PeonUnit, Tile2(x: hall0.x + 2, y: hall0.y + 1))

    let visVals = runBasicGlobals(g,
      "s1 = unitResearchLevel(" & $visSoldier & ", 1)\n" &
      "s2 = unitResearchLevel(" & $visSoldier & ", 2)\n" &
      "s0 = unitResearchLevel(" & $visSoldier & ", 0)\n" &
      "a0 = unitResearchLevel(" & $visArcher & ", 0)\n" &
      "p2 = unitResearchLevel(" & $visPeon & ", 2)\n" &
      "p1 = unitResearchLevel(" & $visPeon & ", 1)\n" &
      "p9 = unitResearchLevel(" & $visPeon & ", 9)\n" &
      "idx = obsIndexOf(" & $visSoldier & ")\n" &
      "o1 = obsResearchLevel(idx, 1)\n" &
      "o2 = obsResearchLevel(idx, 2)\n" &
      "o0 = obsResearchLevel(idx, 0)\n",
      ["s1", "s2", "s0", "a0", "p2", "p1", "p9", "o1", "o2", "o0"])
    check visVals == @[
      2'i32, # Soldier Tempered Edges
      1, # Soldier Runed Plating
      0, # Soldier does not expose Keenflight Arrows
      2, # Archer Keenflight Arrows
      1, # Peon Runed Plating
      0, # Peon does not expose Tempered Edges
      0, # Peon does not expose Daemon Research
      2, # obsResearchLevel Soldier Tempered Edges
      1, # obsResearchLevel Soldier Runed Plating
      0  # obsResearchLevel Soldier Keenflight Arrows
    ]

  test "Soldier sword scales up with Tempered Edges tier":
    let
      manifest = readManifest(ChargenLibrary)
      roster = readCharacterRoster()
    var cache: UnitModelCache
    let
      baseModel = cache.loadUnitModel(manifest, roster.players[0][SoldierUnit.ord], SoldierUnit, swordTier = 0)
      tier1Model = cache.loadUnitModel(manifest, roster.players[0][SoldierUnit.ord], SoldierUnit, swordTier = 1)
      tier2Model = cache.loadUnitModel(manifest, roster.players[0][SoldierUnit.ord], SoldierUnit, swordTier = 2)
    check baseModel != tier1Model
    check tier1Model != tier2Model
    check soldierSwordScale(0) == 1.0'f
    check soldierSwordScale(1) > soldierSwordScale(0)
    check soldierSwordScale(2) > soldierSwordScale(1)

    proc rightHandIbmScale(model: CharacterModel): float32 =
      let
        inventory = manifest.presetManifest(roster.players[0][SoldierUnit.ord].preset)
        nodes = partNodes(model.file.root)
      for category in inventory.categories:
        if category.key != "Right hand": continue
        for item in category.items:
          for name in item.nodes:
            if name in nodes and nodes[name].skin != nil:
              let node = nodes[name]
              var socket = 0
              if item.attachmentBone.len > 0:
                for i, joint in node.skin.joints:
                  if joint.name == item.attachmentBone:
                    socket = i
                    break
              let ibm = node.skin.inverseBindMatrices[socket]
              return length(vec3(ibm[0, 0], ibm[0, 1], ibm[0, 2]))
      0'f

    let
      s0 = rightHandIbmScale(baseModel)
      s1 = rightHandIbmScale(tier1Model)
      s2 = rightHandIbmScale(tier2Model)
    check s0 > 0.1'f
    check abs(s1 / s0 - soldierSwordScale(1)) < 0.01'f
    check abs(s2 / s0 - soldierSwordScale(2)) < 0.01'f

  test "upgraded arrow particle effect kinds exist and are distinct":
    check ArrowWake != ArrowWakeTier1
    check ArrowWakeTier1 != ArrowWakeTier2
    check ArrowWake != ArrowWakeTier2

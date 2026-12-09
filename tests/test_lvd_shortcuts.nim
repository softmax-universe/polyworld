import std/[json, unittest]
import ../games/light_vs_dark/[shortcuts, content, controls, maps, sim]

proc openMenu(state: var ShortcutState, actions: ShortcutActions) =
  ## Enters a fresh menu prefix and releases it before the next key.
  let matched = state.pressShortcut(DefaultShortcuts, 'B', 0, actions = actions)
  doAssert matched.consumed and matched.action == -1 and state.armed
  state.releaseShortcut('B')

suite "LvD build menu shortcuts":
  test "a prefix is required and the open menu accepts repeated choices":
    var state: ShortcutState
    let actions = {BuildFarmShortcut}
    check not state.pressShortcut(DefaultShortcuts, 'F', 0,
      actions = actions).consumed
    state.releaseShortcut('F')
    state.openMenu(actions)
    check state.pressShortcut(DefaultShortcuts, 'F', 3600,
      actions = actions).action == BuildFarmShortcut.ord
    check state.armed
    let repeated = state.pressShortcut(DefaultShortcuts, 'F', 3601,
      actions = actions)
    check repeated.action == -1 and repeated.consumed
    check state.armed
    # Spamming the key retries the same building without reopening the menu.
    for attempt in 0 ..< 3:
      state.releaseShortcut('F')
      check state.pressShortcut(DefaultShortcuts, 'F', 3602 + attempt.float64,
        actions = actions).action == BuildFarmShortcut.ord
      check state.armed

  test "a key handled outside the menu stays suppressed until release":
    var state: ShortcutState
    let actions = {BuildFarmShortcut}
    state.openMenu(actions)
    check DefaultShortcuts.buildMenuAction('f', actions) == BuildFarmShortcut.ord
    check DefaultShortcuts.buildMenuAction('\e', actions) == -1
    check DefaultShortcuts.buildMenuAction('F', {}) == -1
    state.consumeShortcut('\e')
    let repeated = state.pressShortcut(DefaultShortcuts, '\e', 1,
      actions = actions)
    check repeated.consumed and repeated.action == -1
    check state.armed
    state.releaseShortcut('\e')
    check state.pressShortcut(DefaultShortcuts, '\e', 2,
      actions = actions).consumed
    check not state.armed

  test "Build is a separate rebindable action and Town Hall stays Q":
    var
      bindings = DefaultShortcuts
      state: ShortcutState
    let actions = {BuildTownHallShortcut}
    check bindings[BuildMenuShortcut] == "B"
    check bindings[BuildTownHallShortcut] == "Q"
    let opened = state.pressShortcut(bindings, 'B', 0, actions = actions)
    check opened.consumed and opened.action == -1 and state.armed
    state.releaseShortcut('B')
    check state.pressShortcut(bindings, 'Q', 1, actions = actions).action ==
      BuildTownHallShortcut.ord
    state.resetShortcut()
    check bindings.setShortcut(BuildMenuShortcut, "V") == ""
    check bindings[BuildTownHallShortcut] == "Q"
    check not state.pressShortcut(bindings, 'B', 2, actions = actions).consumed
    state.releaseShortcut('B')
    check state.pressShortcut(bindings, 'V', 3, actions = actions).consumed
    check state.armed
    state.releaseShortcut('V')
    check state.pressShortcut(bindings, 'Q', 4, actions = actions).action ==
      BuildTownHallShortcut.ord
    check state.armed
    check bindings.setShortcut(IdlePeonShortcut, "B") == ""
    check bindings.setShortcut(RepairShortcut, "V").len > 0
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings
    bindings.resetShortcuts()
    check bindings[BuildMenuShortcut] == "B"
    check bindings[BuildTownHallShortcut] == "Q"

  test "BB requires two distinct presses and queues only one command":
    var state: ShortcutState
    let actions = {BuildBarracksShortcut}
    check state.pressShortcut(DefaultShortcuts, 'B', 0,
      actions = actions).action == -1
    check state.armed
    check state.pressShortcut(DefaultShortcuts, 'B', 1,
      actions = actions).action == -1
    check state.armed
    state.releaseShortcut('B')
    check state.pressShortcut(DefaultShortcuts, 'B', 2,
      actions = actions).action == BuildBarracksShortcut.ord
    check state.armed
    check state.pressShortcut(DefaultShortcuts, 'B', 3,
      actions = actions).action == -1

  test "all configured menu and standalone commands match in context":
    for action in ShortcutAction:
      if action == BuildMenuShortcut: continue
      var state: ShortcutState
      check DefaultShortcuts[action].len == 1
      check shortcutLabel(action).len > 0
      if action in BuildMenuActions:
        state.openMenu({action})
      check state.pressShortcut(DefaultShortcuts,
        DefaultShortcuts[action][0], 0, actions = {action}).action == action.ord
      check state.armed == (action in BuildMenuActions)

  test "unrelated selections cannot open a menu":
    for actions in [ShortcutActions({}), {IdlePeonShortcut},
        {CancelSiteShortcut, IdlePeonShortcut}]:
      var state: ShortcutState
      check not state.pressShortcut(DefaultShortcuts, 'B', 0,
        actions = actions).consumed
      check not state.armed

  test "invalid suffix and Escape close and consume the menu":
    for key in ['A', 'S', 'X', 'G', '\e']:
      var state: ShortcutState
      state.openMenu({BuildFarmShortcut})
      let matched = state.pressShortcut(DefaultShortcuts, key, 1,
        actions = {BuildFarmShortcut, IdlePeonShortcut, CancelSiteShortcut})
      check matched.consumed and matched.action == -1
      check not state.armed

  test "unit selections leave the combat keys and cancel available":
    for key in ['A', 'S', 'D', 'C']:
      var state: ShortcutState
      check not state.pressShortcut(DefaultShortcuts, key, 0,
        actions = {IdlePeonShortcut, CancelSiteShortcut}).consumed
    var state: ShortcutState
    check state.pressShortcut(DefaultShortcuts, 'X', 0,
      actions = {CancelSiteShortcut}).action ==
      CancelSiteShortcut.ord

  test "producer keys take priority over Build, Cancel and Idle Worker":
    for action in [TrainKnightShortcut, TowerGuardShortcut, TowerCannonShortcut]:
      var state: ShortcutState
      let key = DefaultShortcuts[action][0]
      let actions = {action, IdlePeonShortcut, CancelSiteShortcut}
      let matched = state.pressShortcut(DefaultShortcuts, key, 0,
        actions = actions)
      check matched.consumed and matched.action == action.ord
      check not state.armed
      let repeated = state.pressShortcut(DefaultShortcuts, key, 1,
        actions = actions)
      check repeated.consumed and repeated.action == -1
    var state: ShortcutState
    check not state.pressShortcut(DefaultShortcuts, 'B', 0,
      actions = {TrainPeonShortcut}).consumed
    check not state.armed

  test "cancellation suppresses held prefix and input ownership resets it":
    var state: ShortcutState
    discard state.pressShortcut(DefaultShortcuts, 'B', 0)
    state.cancelShortcut()
    check not state.armed
    check state.pressShortcut(DefaultShortcuts, 'B', 1).consumed
    check not state.armed
    state.releaseShortcut('B')
    state.openMenu({BuildFarmShortcut})
    check not state.pressShortcut(DefaultShortcuts, 'A', 2,
      gameplay = false).consumed
    check not state.armed
    state.resetShortcut()
    state.openMenu({BuildFarmShortcut})
    check not state.pressShortcut(DefaultShortcuts, 'A', 3,
      modified = true).consumed
    check not state.armed

  test "base command defaults and contextual keys stay distinct":
    for first in ShortcutAction:
      if first <= RepairShortcut or first == BuildMenuShortcut:
        check DefaultShortcuts[first][0] in "QWERTASDFGHZXCVB"
      for second in ShortcutAction:
        if first < second and first != TrainSummonShortcut and
            second != TrainSummonShortcut and
            ((first in ProducerActions and second in ProducerActions) or
              (first in BuildMenuActions and second in BuildMenuActions and
                (first <= BuildBlacksmithShortcut) ==
                (second <= BuildBlacksmithShortcut))):
          check DefaultShortcuts[first] != DefaultShortcuts[second]
    check DefaultShortcuts[CancelSiteShortcut] == "X"
    check DefaultShortcuts[IdlePeonShortcut] == "G"
    check DefaultShortcuts[BuildMenuShortcut] == "B"

  test "suffix keys may share global keys and a different palette":
    var bindings = DefaultShortcuts
    check bindings.setShortcut(BuildTownHallShortcut, "a") == ""
    check bindings.setShortcut(BuildBlacksmithShortcut, "X") == ""
    check bindings.setShortcut(BuildBarracksShortcut, "f").len > 0
    check bindings.setShortcut(BuildBarracksShortcut, "7") == ""
    check bindings.setShortcut(TrainPeonShortcut, "7") == ""
    for invalid in ["", "BB", "B !", "Ctrl+B"]:
      check bindings.setShortcut(BuildBarracksShortcut, invalid).len > 0
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings
    check decodeShortcuts("") == DefaultShortcuts
    expect ValueError: discard decodeShortcuts("not json")
    bindings.resetShortcuts()
    check bindings == DefaultShortcuts

  test "standalone idle key stays distinct from reserved global commands":
    var bindings = DefaultShortcuts
    for key in ReservedShortcutKeys:
      check bindings.setShortcut(IdlePeonShortcut, $key).len > 0
    check bindings.setShortcut(IdlePeonShortcut, "Q") == ""
    check bindings.setShortcut(BuildFarmShortcut, "G") == ""
    check bindings.setShortcut(CancelSiteShortcut, "7").len > 0
    check bindings.setShortcut(CancelSiteShortcut, "X") == ""
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings
    var invalid = bindings
    invalid[IdlePeonShortcut] = "B"
    expect ValueError: discard decodeShortcuts(encodeShortcuts(invalid))
    invalid = bindings
    invalid[TrainPeonShortcut] = bindings[ResearchArrowsShortcut]
    expect ValueError: discard decodeShortcuts(encodeShortcuts(invalid))

suite "LvD shortcut migration":
  setup:
    let oldKeys = [
      "H", "F", "B", "L", "T", "U", "C", "K",
      "P", "S", "A", "M", "K", "C", "H", "E", "Q", "W", "R", "V", "X"
    ]
    var saved = newJObject()
    saved["version"] = %2
    saved["bindings"] = newJObject()
    for action in ShortcutAction.low .. CancelSiteShortcut:
      saved["bindings"][$action] = %oldKeys[action.ord]

  test "both legacy default formats become the build menu layout":
    check decodeShortcuts($saved) == DefaultShortcuts
    check shortcutMigrationReport.len > 0
    saved["version"] = %1
    for action in ShortcutAction.low .. CancelSiteShortcut:
      saved["bindings"][$action] = %("B " & oldKeys[action.ord])
    check decodeShortcuts($saved) == DefaultShortcuts

  test "version three defaults migrate including the idle Worker key":
    let previousKeys = [
      "Q", "W", "E", "R", "F", "Z", "V", "T",
      "Q", "W", "E", "R", "F", "Z", "V", "T", "G", "B", "H", "Y", "X", "."
    ]
    saved["version"] = %3
    for action in ShortcutAction.low .. IdlePeonShortcut:
      saved["bindings"][$action] = %previousKeys[action.ord]
    check decodeShortcuts($saved) == DefaultShortcuts
    check parseJson(encodeShortcuts(DefaultShortcuts))["version"].getInt == 16

  test "version eight frees S for Stop while keeping valid custom keys":
    var prior = DefaultShortcuts
    prior[TrainSoldierShortcut] = "S"
    prior[TrainKnightShortcut] = "7"
    var versionEight = parseJson(encodeShortcuts(prior))
    versionEight["version"] = %8
    let migrated = decodeShortcuts($versionEight)
    check migrated[TrainSoldierShortcut] == "H"
    check migrated[TrainKnightShortcut] == "7"
    check migrated[BuildStablesShortcut] == "S"
    check shortcutMigrationReport.len > 0
    check decodeShortcuts(encodeShortcuts(migrated)) == migrated

    versionEight["bindings"][$TrainSoldierShortcut] = %"5"
    versionEight["bindings"][$TrainArcherShortcut] = %"S"
    let repaired = decodeShortcuts($versionEight)
    check repaired[TrainSoldierShortcut] == "5"
    check repaired[TrainArcherShortcut] == "A"

  test "version seven keeps child edits and adds the separate Build binding":
    var prior = DefaultShortcuts
    check prior.setShortcut(BuildTownHallShortcut, "7") == ""
    var versionSeven = parseJson(encodeShortcuts(prior))
    versionSeven["version"] = %7
    versionSeven["bindings"].delete($BuildMenuShortcut)
    let migrated = decodeShortcuts($versionSeven)
    check migrated[BuildMenuShortcut] == "B"
    check migrated[BuildTownHallShortcut] == "7"
    check decodeShortcuts(encodeShortcuts(migrated)) == migrated

  test "custom bindings keep priority over conflicting new defaults":
    saved["bindings"][$BuildTownHallShortcut] = %"F"
    saved["bindings"][$TrainSoldierShortcut] = %"A"
    let migrated = decodeShortcuts($saved)
    check migrated[BuildTownHallShortcut] == "F"
    check migrated[BuildFarmShortcut] != "F"
    check migrated[TrainSoldierShortcut] == "A"
    check migrated[TrainArcherShortcut] != "A"
    check decodeShortcuts(encodeShortcuts(migrated)) == migrated

  test "legacy suffix action keys survive while custom cancel is repaired":
    saved["bindings"][$BuildBarracksShortcut] = %"A"
    saved["bindings"][$TrainKnightShortcut] = %"X"
    saved["bindings"][$CancelSiteShortcut] = %"7"
    let migrated = decodeShortcuts($saved)
    check migrated[BuildBarracksShortcut] == "A"
    check migrated[TrainKnightShortcut] == "X"
    check migrated[CancelSiteShortcut] == "X"
    check shortcutMigrationReport.len > 0
    check decodeShortcuts(encodeShortcuts(migrated)) == migrated

  test "partial old files preserve edits and acquire current missing defaults":
    saved["bindings"] = %*{"BuildBarracksShortcut": "7"}
    let migrated = decodeShortcuts($saved)
    check migrated[BuildBarracksShortcut] == "7"
    check migrated[TrainPeonShortcut] == "W"
    check migrated[CancelSiteShortcut] == "X"
    check migrated[IdlePeonShortcut] == "G"

suite "LvD shortcut commands":
  setup:
    clearPlayerCommands()
    let world = newWorld(generateMap(DefaultSeed), TickRate * 60)
    let game = Game(world: world)
    world.players[LightPlayer].gold = 10000
    world.players[LightPlayer].wood = 10000
    world.players[LightPlayer].foodCap = 100
  teardown:
    clearPlayerCommands()

  test "catapult fire controls filter selections and use authoritative commands":
    let
      id = world.spawnUnit(LightPlayer, CatapultUnit, tile2(40, 40))
      soldier = world.spawnUnit(LightPlayer, SoldierUnit, tile2(41, 40))
      enemy = world.spawnUnit(DarkPlayer, CatapultUnit, tile2(43, 40))
      catapult = world.units[world.unitIndex(id)]
      selected = @[id, soldier, enemy, world.units[0].id]
      actions = world.contextualActions(LightPlayer, selected)
    check HoldFireShortcut in actions and AttackGroundShortcut in actions
    pendingBuild = FarmBuilding.ord
    attackMoveArmed = true
    repairArmed = true
    castArmed = 1
    check world.performShortcut(LightPlayer, selected, HoldFireShortcut)
    check pendingBuild == -1 and not attackMoveArmed and not repairArmed
    check castArmed == -1
    check not catapult.holdFire
    game.flushPlayerCommands()
    check catapult.holdFire
    check not world.units[world.unitIndex(enemy)].holdFire
    check world.performShortcut(LightPlayer, selected, HoldFireShortcut)
    game.flushPlayerCommands()
    check not catapult.holdFire
    check world.performShortcut(LightPlayer, selected, AttackGroundShortcut)
    check attackGroundArmed and not attackMoveArmed and pendingBuild == -1
    clearPlayerCommands()
    check not attackGroundArmed
    check not world.performShortcut(LightPlayer, [enemy], HoldFireShortcut)
    check not world.performShortcut(LightPlayer, [soldier], AttackGroundShortcut)

  test "catapult command keys override global keys only in their selection":
    var state: ShortcutState
    let catapult = world.spawnUnit(LightPlayer, CatapultUnit, tile2(40, 40))
    let actions = world.contextualActions(LightPlayer, [catapult])
    check state.pressShortcut(DefaultShortcuts, 'G', 0,
      actions = actions + {IdlePeonShortcut}).action == AttackGroundShortcut.ord
    state.releaseShortcut('G')
    check state.pressShortcut(DefaultShortcuts, 'G', 1,
      actions = {IdlePeonShortcut}).action == IdlePeonShortcut.ord
    state.resetShortcut()
    check state.pressShortcut(DefaultShortcuts, 'F', 2,
      actions = actions).action == HoldFireShortcut.ord
    var bindings = DefaultShortcuts
    check bindings.setShortcut(HoldFireShortcut, "7") == ""
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings
    var old = parseJson(encodeShortcuts(bindings))
    old["version"] = %10
    old["bindings"].delete($HoldFireShortcut)
    old["bindings"].delete($AttackGroundShortcut)
    let migrated = decodeShortcuts($old)
    check migrated[HoldFireShortcut] == "F"
    check migrated[AttackGroundShortcut] == "G"

  test "build arms only with eligible owned selected worker and real prerequisites":
    let worker = world.units[0].id
    require world.units[0].kind == PeonUnit
    require world.units[0].owner == LightPlayer
    check BuildTownHallShortcut in world.contextualActions(LightPlayer, [worker])
    check world.performShortcut(LightPlayer, [worker], BuildTownHallShortcut)
    check pendingBuild == TownHallBuilding.ord
    pendingBuild = -1
    check world.performShortcut(LightPlayer, [worker], BuildFarmShortcut)
    check pendingBuild == FarmBuilding.ord
    pendingBuild = -1
    for player in [-1'i32, DarkPlayer, world.players.len.int32]:
      check not world.performShortcut(player, [worker], BuildFarmShortcut)
    check not world.performShortcut(LightPlayer, [], BuildFarmShortcut)
    world.units[0].state = UnitInMine
    check not world.performShortcut(LightPlayer, [worker], BuildFarmShortcut)
    world.units[0].state = UnitDying
    check not world.performShortcut(LightPlayer, [worker], BuildFarmShortcut)
    world.units[0].state = UnitIdle
    world.units[0].hp = 0
    check not world.performShortcut(LightPlayer, [worker], BuildFarmShortcut)
    world.units[0].hp = 40
    check not world.performShortcut(LightPlayer, [worker], BuildStablesShortcut)
    check pendingBuild == -1
    world.players[LightPlayer].gold = 0
    check BuildTownHallShortcut in world.contextualActions(LightPlayer, [worker])
    check world.performShortcut(LightPlayer, [worker], BuildTownHallShortcut)
    check pendingBuild == TownHallBuilding.ord
    check world.performShortcut(LightPlayer, [worker], BuildFarmShortcut)
    check pendingBuild == FarmBuilding.ord

  test "train queues through controls and revalidates affordability at flush":
    var hall = NoEntity
    for building in world.buildings:
      if building.owner == LightPlayer and building.kind == TownHallBuilding:
        hall = building.id
    require hall != NoEntity
    let index = world.buildingIndex(hall)
    let before = world.players[LightPlayer].gold
    check world.performShortcut(LightPlayer, [hall], TrainPeonShortcut)
    check world.buildings[index].queueLength == 0
    check world.players[LightPlayer].gold == before
    game.flushPlayerCommands()
    check world.buildings[index].queueLength == 1
    check world.players[LightPlayer].gold == before - unitOf(LightPlayer, PeonUnit).gold
    check not world.performShortcut(DarkPlayer, [hall], TrainPeonShortcut)
    check not world.performShortcut(LightPlayer, [hall], TrainSoldierShortcut)
    check world.performShortcut(LightPlayer, [hall], TrainPeonShortcut)
    world.players[LightPlayer].gold = 0
    game.flushPlayerCommands()
    check world.buildings[index].queueLength == 1
    check not world.performShortcut(LightPlayer, [hall], TrainPeonShortcut)

## Necrolyte auto-raise uses selection filtering and authoritative command routing.
import std/[json, strutils]
import trafficfixture, ../[attackorders, controls, multiplayer, replays, shortcuts]

proc networkGame(world: World): Game =
  let setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
    gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
    maximumTicks: world.maximumTicks.uint32, mapHash: 1,
    contentHash: contentHash(), players: @[
      ReplayPlayerSetup(id: 0, startX: 3, startY: 3),
      ReplayPlayerSetup(id: 1, startX: 72, startY: 72)])
  Game(world: world, networked: true, recorder: initReplayRecorder(setup))

proc acceptSubmissions(game: Game) =
  for action in game.submissions:
    doAssert game.world.applyReplayAction(action)
  game.submissions.setLen(0)

block onlyNecrolytesExposeAutoRaise:
  for kind in UnitKind:
    let
      world = trafficFixture(0, "open").world
      id = world.spawnUnit(0, kind, tile2(25, 25))
      actions = world.contextualActions(0, [id])
    doAssert (AutoRaiseShortcut in actions) == (kind == ClericUnit)
    doAssert HoldFireShortcut in actions and HoldPositionShortcut in actions

block mixedSelectionsExcludeOtherUnitsAndUseOneMode:
  clearPlayerCommands()
  let
    world = trafficFixture(0, "open").world
    first = world.spawnUnit(0, ClericUnit, tile2(25, 25))
    second = world.spawnUnit(0, ClericUnit, tile2(25, 27))
    warlock = world.spawnUnit(0, MageUnit, tile2(25, 29))
    enemy = world.spawnUnit(1, ClericUnit, tile2(40, 40))
    dead = world.spawnUnit(0, ClericUnit, tile2(27, 25))
    selected = @[first, warlock, enemy, dead, second, NoEntity]
    game = world.networkGame()
  world.units[world.unitIndex(dead)].state = UnitDying
  doAssert world.selectedUnitStance(0, selected, AutoRaiseStance) == StanceOn
  doAssert world.applyAutoRaise(0, second, false)
  doAssert world.selectedUnitStance(0, selected, AutoRaiseStance) == StanceMixed
  for enabled in [true, false]:
    doAssert world.performShortcut(0, selected, AutoRaiseShortcut)
    game.flushPlayerCommands()
    doAssert game.submissions.len == 2
    for i, action in game.submissions:
      doAssert action.kind == ActionAutoRaise
      doAssert action.entityId == [first, second][i]
      doAssert action.first == int32(enabled)
      var decoded = decodeSubmission(encodeSubmission(action))
      decoded.tick = action.tick
      doAssert decoded == action
    game.acceptSubmissions()
    doAssert world.selectedUnitStance(0, selected, AutoRaiseStance) ==
      (if enabled: StanceOn else: StanceOff)
  doAssert world.units[world.unitIndex(first)].autoHeal
  doAssert world.units[world.unitIndex(second)].autoHeal
  doAssert world.units[world.unitIndex(enemy)].autoRaise
  doAssert not world.queueSelectedAutoRaise(0, [warlock, enemy, dead], true)
  game.flushPlayerCommands()
  doAssert game.submissions.len == 0

block keyboardDefaultAndSavedBindings:
  doAssert DefaultShortcuts[AutoRaiseShortcut] == "T"
  doAssert DefaultShortcuts[CastRaiseDeadShortcut] == "H"
  var state: ShortcutState
  let actions = StanceActions + {CastRaiseDeadShortcut, RepairShortcut}
  doAssert state.pressShortcut(DefaultShortcuts, 'T', 0,
    actions = actions).action == AutoRaiseShortcut.ord
  doAssert state.pressShortcut(DefaultShortcuts, 'T', 0,
    actions = actions).action == -1
  state.releaseShortcut('T')
  doAssert state.pressShortcut(DefaultShortcuts, 'R', 0,
    actions = actions).action == RepairShortcut.ord
  doAssert decodeShortcuts(encodeShortcuts(DefaultShortcuts)) == DefaultShortcuts
  let old = %*{"version": 14, "bindings": {
    "CastRaiseDeadShortcut": "7", "AutoHealShortcut": "8"}}
  let migrated = decodeShortcuts($old)
  doAssert migrated[CastRaiseDeadShortcut] == "7"
  doAssert migrated[AutoHealShortcut] == "8"
  doAssert migrated[AutoRaiseShortcut] == "T"
  let conflicting = %*{"version": 14, "bindings": {
    "CastRaiseDeadShortcut": "T"}}
  let repaired = decodeShortcuts($conflicting)
  doAssert repaired[CastRaiseDeadShortcut] == "T"
  doAssert repaired[AutoRaiseShortcut] != "T"
  doAssert "Auto Raise" in shortcutLabel(AutoRaiseShortcut)

echo "Auto Raise selection, keyboard, migration and network intent checks passed"

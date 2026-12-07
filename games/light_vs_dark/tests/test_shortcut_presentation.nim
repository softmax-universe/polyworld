import std/[json, unittest]
import ../[content, shortcuts, shortcutpresentation]

suite "LvD build menu key presentation":
  test "command badges show single keys and routes explain the separate Build action":
    for action in ShortcutAction:
      var bindings = DefaultShortcuts
      let route =
        if action in BuildMenuActions: "B " & bindings[action]
        else: bindings[action]
      check bindings.commandKeyLabel(action) == bindings[action]
      check bindings.shortcutRouteLabel(action) == route
      check bindings.commandKeyLabel(action, true) == bindings[action]
      if action == CancelSiteShortcut:
        check bindings.setShortcut(action, "7").len > 0
        check bindings.commandKeyLabel(action) == "X"
      else:
        check bindings.setShortcut(action, "7") == ""
        let edited = if action in BuildMenuActions: "B 7" else: "7"
        check bindings.commandKeyLabel(action) == "7"
        check decodeShortcuts(encodeShortcuts(bindings)).shortcutRouteLabel(action) == edited

  test "conflicts leave labels unchanged":
    var bindings = DefaultShortcuts
    check bindings.setShortcut(BuildChurchShortcut, "F").len > 0
    check bindings.commandKeyLabel(BuildChurchShortcut) == "C"

  test "worker construction and building commands show distinct routes":
    check DefaultShortcuts.shortcutRouteLabel(FarmBuilding.shortcutAction) == "B F"
    check DefaultShortcuts.shortcutRouteLabel(PeonUnit.shortcutAction) == "W"
    check DefaultShortcuts.commandKeyLabel(KnightUnit.shortcutAction) == "X"
    check DefaultShortcuts.commandKeyLabel(IdlePeonShortcut) == "G"
    check DefaultShortcuts.commandKeyLabel(CancelSiteShortcut) == "X"
    check DefaultShortcuts.commandKeyLabel(HoldFireShortcut) == "F"
    check DefaultShortcuts.commandKeyLabel(HoldPositionShortcut) == "V"

  test "Build and Town Hall display separate bindings after remapping":
    var bindings = DefaultShortcuts
    check bindings.commandKeyLabel(BuildMenuShortcut) == "B"
    check bindings.commandKeyLabel(BuildTownHallShortcut) == "Q"
    check bindings.shortcutRouteLabel(BuildTownHallShortcut) == "B Q"
    check bindings.setShortcut(BuildMenuShortcut, "V") == ""
    check bindings.commandKeyLabel(BuildMenuShortcut) == "V"
    check bindings.commandKeyLabel(BuildTownHallShortcut) == "Q"
    check bindings.shortcutRouteLabel(BuildTownHallShortcut) == "V Q"
    check bindings.shortcutRouteLabel(BuildMenuShortcut) == "V"

  test "Town Hall cycling shares H with the active command palette":
    var state: ShortcutState
    for action in [TrainSoldierShortcut, CastRaiseDeadShortcut]:
      check state.pressShortcut(DefaultShortcuts, 'H', 0,
        actions = {action, TownHallCycleShortcut}).action == action.ord
      state.releaseShortcut('H')
    check state.pressShortcut(DefaultShortcuts, 'H', 0,
      actions = {TownHallCycleShortcut}).action == TownHallCycleShortcut.ord

  test "Saved standalone bindings survive the new Town Hall key":
    let old = %*{"version": 9, "bindings": {"IdlePeonShortcut": "H"}}
    let bindings = decodeShortcuts($old)
    check bindings[IdlePeonShortcut] == "H"
    check bindings[TownHallCycleShortcut] != "H"
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings

  test "saved spell keys survive the new position stance":
    let old = %*{"version": 11,
      "bindings": {"CastRaiseDeadShortcut": "V"}}
    let bindings = decodeShortcuts($old)
    check bindings[CastRaiseDeadShortcut] == "V"
    check bindings[HoldPositionShortcut] != "V"
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings

  test "saved spell keys survive the new movement-fire stance":
    let old = %*{"version": 12,
      "bindings": {"CastRaiseDeadShortcut": "Q"}}
    let bindings = decodeShortcuts($old)
    check bindings[CastRaiseDeadShortcut] == "Q"
    check bindings[FireOnMoveShortcut] != "Q"
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings

  test "saved spells using P survive the new Self Preservation binding":
    let old = %*{"version": 15,
      "bindings": {"CastRaiseDeadShortcut": "P"}}
    let bindings = decodeShortcuts($old)
    check bindings[CastRaiseDeadShortcut] == "P"
    check bindings[SelfPreservationShortcut] != "P"
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings

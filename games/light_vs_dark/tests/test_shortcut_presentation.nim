import std/unittest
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

import std/unittest
import ../[content, shortcuts, shortcutpresentation]

suite "LvD build menu key presentation":
  test "menu hints show their route and shorten only when armed":
    for action in ShortcutAction:
      var bindings = DefaultShortcuts
      let route =
        if action.isMenuShortcut: "B " & bindings[action]
        else: bindings[action]
      check bindings.commandKeyLabel(action) == route
      check bindings.shortcutRouteLabel(action) == route
      check bindings.commandKeyLabel(action, true) == bindings[action]
      if action == CancelSiteShortcut:
        check bindings.setShortcut(action, "7").len > 0
        check bindings.commandKeyLabel(action) == "X"
      else:
        check bindings.setShortcut(action, "7") == ""
        let edited = if action.isMenuShortcut: "B 7" else: "7"
        check bindings.commandKeyLabel(action) == edited
        check decodeShortcuts(encodeShortcuts(bindings)).shortcutRouteLabel(action) == edited

  test "conflicts leave labels unchanged":
    var bindings = DefaultShortcuts
    check bindings.setShortcut(BuildChurchShortcut, "F").len > 0
    check bindings.commandKeyLabel(BuildChurchShortcut) == "B C"

  test "farm Worker and Knight show the requested sequences":
    check DefaultShortcuts.shortcutRouteLabel(FarmBuilding.shortcutAction) == "B F"
    check DefaultShortcuts.shortcutRouteLabel(PeonUnit.shortcutAction) == "B W"
    check DefaultShortcuts.commandKeyLabel(KnightUnit.shortcutAction) == "B X"
    check DefaultShortcuts.commandKeyLabel(IdlePeonShortcut) == "G"
    check DefaultShortcuts.commandKeyLabel(CancelSiteShortcut) == "X"

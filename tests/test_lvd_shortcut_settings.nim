import std/unittest
import silky, vmath, windy
import polyworld/[menus, inputs]
import ../games/light_vs_dark/[lobbies, shortcuts, shortcutsettings]

suite "LvD shortcut settings integration":
  test "settings entry point accepts the shared main menu and match layout":
    static:
      doAssert compiles(block:
        let sk = Silky()
        let window: Window = nil
        var preferences = Preferences()
        discard sk.lvdSettingsPanel(window, preferences, "Polyworld LvD", vec2(0))
      )
  test "button adapter supports letters digits punctuation and Escape":
    check shortcutKey(KeyB) == 'B'
    check shortcutKey(KeyP) == 'P'
    check shortcutKey(Key7) == '7'
    check shortcutKey(KeyEscape) == '\e'
    check shortcutKey(KeyPeriod) == '.'
    check shortcutKey(KeyComma) == ','
    check shortcutKey(MouseLeft) == '\0'
  test "consumed sequence keys cannot trigger polled mouse aliases":
    var bindings = LvdControlProfile.defaults
    when declared(maskShortcutBindings):
      let masked = maskShortcutBindings(bindings, {KeyS, KeyA})
      check masked[PanInput] == [MouseMiddle, ButtonUnknown]
      check masked[AttackMoveInput] == [ButtonUnknown, ButtonUnknown]
      check bindings == LvdControlProfile.defaults
    else:
      check false

  test "native config roundtrip uses isolated app namespace":
    let app = "Polyworld LvD Shortcut Tests"
    var custom = DefaultShortcuts
    check custom.setShortcut(BuildBarracksShortcut, "7") == ""
    check custom.setShortcut(IdlePeonShortcut, ",") == ""
    saveShortcuts(custom, app)
    check readShortcuts(app) == custom
    custom.resetShortcuts()
    saveShortcuts(custom, app)
    check readShortcuts(app) == DefaultShortcuts
  test "suffix editor keeps old assignment on duplicate and commits input":
    var editor: ShortcutEditor
    var bindings = DefaultShortcuts
    editor.beginEdit(BuildBarracksShortcut)
    check editor.editKey(bindings, 'T') == false
    check editor.error.len > 0
    check bindings == DefaultShortcuts
    editor.beginEdit(BuildBarracksShortcut)
    check editor.editKey(bindings, '7') == true
    check bindings[BuildBarracksShortcut] == "7"
    editor.beginEdit(TrainPeonShortcut)
    check editor.editKey(bindings, '\e') == false
    check not editor.active
    check bindings[TrainPeonShortcut] == "W"
    editor.beginEdit(IdlePeonShortcut)
    check editor.editKey(bindings, ',')
    check bindings[IdlePeonShortcut] == ","

  test "standalone defaults do not conflict with active game controls":
    for action in ShortcutAction:
      if not action.isContextualShortcut and action != CancelSiteShortcut:
        check LvdControlProfile.defaults.shortcutInputConflict(
          DefaultShortcuts[action][0]) == ""

  test "menu suffixes can share global keys without changing their controls":
    var editor: ShortcutEditor
    var bindings = DefaultShortcuts
    var controls = LvdControlProfile.defaults
    controls[CameraInput] = [KeyJ, ButtonUnknown]
    editor.beginEdit(BuildBarracksShortcut)
    check editor.editKey(bindings, 'J', controls)
    check bindings[BuildBarracksShortcut] == "J"
    check controls[CameraInput] == [KeyJ, ButtonUnknown]
    for item in [(TrainArcherShortcut, 'A'), (TrainSoldierShortcut, 'H'),
        (TrainKnightShortcut, 'X'), (ResearchEdgesShortcut, 'D')]:
      editor.beginEdit(item[0])
      check editor.editKey(bindings, item[1], controls)
      check bindings[item[0]] == $item[1]
    check controls[AttackMoveInput] == [KeyA, ButtonUnknown]
    check controls[StopInput] == [KeyS, ButtonUnknown]
    editor.beginEdit(TrainSoldierShortcut)
    check not editor.editKey(bindings, 'S', controls)
    check editor.error == "S is reserved for Stop."
    check bindings[TrainSoldierShortcut] == "H"

  test "standalone keys and current Build binding stay protected in both editors":
    var editor: ShortcutEditor
    var bindings = DefaultShortcuts
    let controls = LvdControlProfile.defaults
    editor.beginEdit(IdlePeonShortcut)
    check not editor.editKey(bindings, 'A', controls)
    check editor.error.len > 0
    check bindings == DefaultShortcuts
    editor.beginEdit(IdlePeonShortcut)
    check not editor.editKey(bindings, 'B', controls)
    check bindings == DefaultShortcuts
    editor.beginEdit(CancelSiteShortcut)
    check not editor.active
    check not editor.editKey(bindings, '7', controls)
    check bindings[CancelSiteShortcut] == "X"
    currentShortcuts = DefaultShortcuts
    let extension = lvdShortcutExtension()
    check extension.validateBinding(CameraInput, KeyB).len > 0
    check extension.validateBinding(CameraInput, KeyX).len > 0
    check extension.validateBinding(CameraInput, KeyG).len > 0
    check extension.validateBinding(CameraInput, KeyQ) == ""
    check extension.validateBinding(CameraInput, KeyA) == ""
    check extension.validateBinding(CameraInput, KeyPeriod) == ""
    check extension.validateBinding(CameraInput, KeyJ) == ""
    check extension.validateBinding(CameraInput, ButtonUnknown) == ""

  test "Build can be rebound independently and controls protect its current key":
    var editor: ShortcutEditor
    var bindings = DefaultShortcuts
    let
      controls = LvdControlProfile.defaults
      saved = currentShortcuts
    defer: currentShortcuts = saved
    editor.beginEdit(BuildMenuShortcut)
    check editor.active
    check not editor.editKey(bindings, 'A', controls)
    check bindings[BuildMenuShortcut] == "B"
    editor.beginEdit(BuildMenuShortcut)
    check editor.editKey(bindings, 'V', controls)
    check bindings[BuildMenuShortcut] == "V"
    check bindings[BuildTownHallShortcut] == "Q"
    currentShortcuts = bindings
    let extension = lvdShortcutExtension()
    check extension.validateBinding(CameraInput, KeyV).len > 0
    check extension.validateBinding(CameraInput, KeyB) == ""
    editor.beginEdit(RepairShortcut)
    check not editor.editKey(bindings, 'V', controls)
    check bindings[RepairShortcut] == "R"
    bindings.resetShortcuts()
    check bindings[BuildMenuShortcut] == "B"
    check bindings[BuildTownHallShortcut] == "Q"

  test "saved global controls do not move B-menu suffixes":
    var controls = LvdControlProfile.defaults
    controls[CameraInput] = [KeyQ, ButtonUnknown]
    var bindings = DefaultShortcuts
    let report = bindings.reconcileShortcutInputs(controls)
    check report == ""
    check controls[CameraInput] == [KeyQ, ButtonUnknown]
    check bindings == DefaultShortcuts
    check bindings.reconcileShortcutInputs(controls) == ""
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings

  test "legacy B controls migrate without blocking the command prefix":
    var controls = LvdControlProfile.defaults
    controls[CameraInput] = [KeyB, KeyJ]
    controls[OrderInput] = [MouseRight, KeyB]
    let previousReport = shortcutSettingsError
    defer: shortcutSettingsError = previousReport
    shortcutSettingsError = ""
    controls.migrateLvdBindings()
    check controls[CameraInput] == [ButtonUnknown, KeyJ]
    check controls[OrderInput] == [MouseRight, ButtonUnknown]
    check controls[ShopInput] == [KeyB, ButtonUnknown]
    check shortcutSettingsError.len > 0
    for action in LvdInputActions:
      check KeyB notin controls[action]
    let migrated = controls
    let report = shortcutSettingsError
    controls.migrateLvdBindings()
    check controls == migrated
    check shortcutSettingsError == report

  test "global B is preserved once Build uses another key":
    let saved = currentShortcuts
    defer: currentShortcuts = saved
    currentShortcuts = DefaultShortcuts
    check currentShortcuts.setShortcut(BuildMenuShortcut, "V") == ""
    var controls = LvdControlProfile.defaults
    controls[CameraInput] = [KeyB, KeyJ]
    controls.migrateLvdBindings()
    check controls[CameraInput] == [KeyB, KeyJ]
    check currentShortcuts[BuildMenuShortcut] == "V"

  test "custom G control keeps priority over the idle Worker default":
    var controls = LvdControlProfile.defaults
    controls[CameraInput] = [KeyG, ButtonUnknown]
    var bindings = DefaultShortcuts
    check bindings.reconcileShortcutInputs(controls).len > 0
    check bindings[IdlePeonShortcut] != "G"
    check controls.shortcutInputConflict(bindings[IdlePeonShortcut][0]) == ""
    check controls[CameraInput] == [KeyG, ButtonUnknown]
    for action in ShortcutAction:
      if action.isContextualShortcut:
        check bindings[action] == DefaultShortcuts[action]
    check decodeShortcuts(encodeShortcuts(bindings)) == bindings

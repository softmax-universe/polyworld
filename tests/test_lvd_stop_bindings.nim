import std/unittest
import windy
import polyworld/inputs
import ../games/light_vs_dark/lobbies

suite "LvD Stop binding migration":
  test "S stops and X is free for fixed cancel":
    check LvdControlProfile.defaults[StopInput] == [KeyS, ButtonUnknown]
    check LvdControlProfile.defaults[PanInput] == [MouseMiddle, ButtonUnknown]
    check LvdControlProfile.defaults[ShadingInput] == [KeyF12, ButtonUnknown]
    check LvdControlProfile.defaults[DebugInput] == [KeyF9, ButtonUnknown]
    check LvdControlProfile.defaults[TraceInput] == [KeyF10, ButtonUnknown]

  test "debug keys leave F1 through F8 to camera locations":
    for action in InputAction:
      for button in LvdControlProfile.defaults[action]:
        check button notin [KeyF1, KeyF2, KeyF3, KeyF4, KeyF5, KeyF6, KeyF7,
          KeyF8] or action == WaterPanelInput
    var bindings = LvdControlProfile.defaults
    bindings[DebugInput] = [KeyF1, ButtonUnknown]
    bindings[TraceInput] = [KeyF2, ButtonUnknown]
    bindings[ShadingInput] = [KeyF5, ButtonUnknown]
    bindings.migrateLvdBindings()
    check bindings == LvdControlProfile.defaults
    # A deliberate choice of a function key is the player's to keep.
    bindings[DebugInput] = [KeyF1, KeyF3]
    bindings[ShadingInput] = [KeyF6, ButtonUnknown]
    let custom = bindings
    bindings.migrateLvdBindings()
    check bindings == custom

  test "exact old defaults upgrade independently and idempotently":
    var bindings = LvdControlProfile.defaults
    bindings[StopInput] = [KeyX, ButtonUnknown]
    bindings[PanInput] = [MouseMiddle, KeyS]
    bindings[CameraInput] = [KeyJ, KeyK]
    bindings.migrateLvdBindings()
    check bindings[StopInput] == [KeyS, ButtonUnknown]
    check bindings[PanInput] == [MouseMiddle, ButtonUnknown]
    check bindings[CameraInput] == [KeyJ, KeyK]
    let once = bindings
    bindings.migrateLvdBindings()
    check bindings == once

  test "custom stop and pan bindings survive migration":
    var bindings = LvdControlProfile.defaults
    bindings[StopInput] = [KeyH, KeyJ]
    bindings[PanInput] = [KeyS, KeyK]
    let custom = bindings
    bindings.migrateLvdBindings()
    check bindings == custom

  test "previous S and X defaults migrate and X cannot remain a global action":
    var bindings = LvdControlProfile.defaults
    bindings[StopInput] = [KeyS, KeyX]
    bindings[CameraInput] = [KeyX, KeyK]
    bindings[ShadingInput] = [KeyT, ButtonUnknown]
    bindings.migrateLvdBindings()
    check bindings[StopInput] == [KeyS, ButtonUnknown]
    check bindings[CameraInput] == [ButtonUnknown, KeyK]
    check bindings[ShadingInput] == [KeyF12, ButtonUnknown]
    for action in InputAction:
      check KeyX notin bindings[action]

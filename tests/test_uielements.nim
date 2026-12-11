## The registry of controls a menu draws: what is listed, how a queued press
## or value reaches the control that draws it, and what is refused.
import std/[json, unittest]
import polyworld/uielements

proc refused(kind: string, action: proc()): bool =
  try:
    action()
  except UiError as problem:
    result = problem.kind == kind

var
  name = "Ada"
  bot = "base"
  seed = 7
  size = 90
  offer = 596
  shadows = false
  pressed: seq[string]
  modal = false
  showStart = true

proc frame() =
  ## One frame of a small screen, as a menu loop draws it.
  rollUiElements()
  if uiButton("Single Player"): pressed.add "single"
  if uiButton("Locked", enabled = false): pressed.add "locked"
  uiScope "seat_3":
    if uiButton("", id = "card"): pressed.add "card"
    uiSelect("bot", bot, ["base", "rush"])
  uiHidden:
    if uiButton("Exit"): pressed.add "exit"
  if modal:
    uiModal()
    if uiButton("Cancel"): pressed.add "cancel"
  uiText("player_name", name)
  uiNumber("map_seed", seed, 0, 99, 1, label = "Map seed")
  uiNumber("map_size", size, 32, 4096, 2)
  uiNumber("offer_time", offer, 1, 600, 5)
  uiToggle("Disable shadows", shadows)
  if showStart and uiButton("Start Game"): pressed.add "start"
  if uiButton("Start Game"): pressed.add "second start"
  if uiButton(""): pressed.add "nameless"

proc ids(): seq[string] =
  for element in uiElements():
    result.add element.id

suite "UI elements":
  test "off, nothing is recorded and nothing is pressed":
    uiElementsOn = false
    frame()
    frame()
    check uiElements().len == 0 and pressed.len == 0
    check refused("not_found", proc() = queueUiPress("single_player", ""))

  test "a frame's controls are listed by id":
    uiElementsOn = true
    check uiSlug("Single Player") == "single_player"
    check uiSlug("Choose local .bas / .zip...") == "choose_local_bas_zip"
    frame()
    frame()
    # The hidden one and the nameless one are not there, and a second
    # control with an id already taken is dropped.
    check ids() == @["single_player", "locked", "seat_3.card", "seat_3.bot",
      "player_name", "map_seed", "map_size", "offer_time",
      "disable_shadows", "start_game"]
    let elements = uiElements()
    check elements[0].kind == UiButton and elements[0].enabled
    check elements[0].label == "Single Player"
    check not elements[1].enabled
    check elements[3].kind == UiSelect and elements[3].value == "base"
    check elements[3].options == @["base", "rush"]
    check elements[4].kind == UiText and elements[4].value == "Ada"
    check elements[5].kind == UiNumber and elements[5].value == "7"
    check elements[5].label == "Map seed"
    check elements[5].minimum == 0 and elements[5].maximum == 99
    check elements[8].kind == UiToggle and elements[8].value == "false"
    check pressed.len == 0

  test "a queued press is a click on the next frame, once":
    queueUiPress("start_game", "t1")
    check refused("busy", proc() = queueUiPress("single_player", ""))
    frame()
    check pressed == @["start"]
    check takeUiOutcomes() == @[UiOutcome(applied: true, id: "start_game",
      tag: "t1")]
    frame()
    frame()
    check pressed == @["start"] and takeUiOutcomes().len == 0
    pressed.setLen(0)
    queueUiPress("seat_3.card", "")
    frame()
    check pressed == @["card"]
    discard takeUiOutcomes()
    pressed.setLen(0)

  test "a press goes by id, and one no frame draws is dropped and said":
    queueUiPress("start_game", "t2")
    showStart = false
    # Another control that goes by the same id takes the press: an id is
    # all a press names.
    frame()
    check pressed == @["second start"]
    discard takeUiOutcomes()
    pressed.setLen(0)
    showStart = true
    frame()
    queueUiPress("seat_3.card", "t3")
    uiElementsOn = false
    frame()
    frame()
    frame()
    uiElementsOn = true
    check pressed.len == 0
    check takeUiOutcomes() == @[UiOutcome(applied: false, id: "seat_3.card",
      tag: "t3")]
    frame()
    frame()

  test "what cannot be pressed is refused":
    check refused("not_found", proc() = queueUiPress("nope", ""))
    check refused("not_found", proc() = queueUiPress("exit", ""))
    check refused("forbidden", proc() = queueUiPress("locked", ""))
    check refused("invalid", proc() = queueUiPress("player_name", ""))
    check refused("invalid", proc() = queueUiSet("start_game", %true, ""))
    modal = true
    frame()
    frame()
    # Under a modal only the modal's own controls take a press.
    check refused("forbidden", proc() = queueUiPress("single_player", ""))
    queueUiPress("cancel", "")
    frame()
    check pressed == @["cancel"]
    pressed.setLen(0)
    modal = false
    frame()
    frame()
    discard takeUiOutcomes()

  test "a value is set on the control that holds it":
    check refused("invalid", proc() = queueUiSet("seat_3.bot", %"nope", ""))
    check refused("invalid", proc() = queueUiSet("seat_3.bot", %3, ""))
    check refused("invalid", proc() = queueUiSet("map_seed", %100, ""))
    check refused("invalid", proc() = queueUiSet("map_seed", %"7", ""))
    # Only whole steps from where it stands.
    check refused("invalid", proc() = queueUiSet("map_size", %91, ""))
    queueUiSet("map_size", %64, "")
    frame()
    check size == 64
    # A whole number written as a float is the same number.
    queueUiSet("map_size", %100.0, "")
    frame()
    check size == 100
    # The ends of the range are reached by a click that is cut short.
    check refused("invalid", proc() = queueUiSet("offer_time", %599, ""))
    queueUiSet("offer_time", %600, "")
    frame()
    check offer == 600
    check refused("invalid", proc() = queueUiSet("disable_shadows", %1, ""))
    check refused("invalid", proc() = queueUiSet("player_name", %5, ""))
    queueUiSet("seat_3.bot", %"rush", "")
    frame()
    queueUiSet("player_name", %"Grace", "")
    frame()
    queueUiSet("map_seed", %42, "")
    frame()
    queueUiSet("disable_shadows", %true, "s")
    frame()
    check bot == "rush" and name == "Grace" and seed == 42 and shadows
    check takeUiOutcomes().len == 7
    frame()
    check uiElements()[3].value == "rush"
    check pressed.len == 0

## The controls a menu draws, by name, for a program beside the player to
## list and to use: a player's cogent, which cannot see the screen.
##
## The menus are immediate-mode: a button is a call that draws it and says
## whether it was clicked, and nothing keeps a list of them. So each helper
## that draws a control also tells this registry what it drew. The registry
## keeps the list of the last whole frame, and holds at most one queued
## action. When the helper that draws the action's control runs, it is told
## so: a button then answers as if clicked, and a field takes the value. An
## action therefore goes through the code a click goes through, and can do
## nothing a click could not.
##
## It is off unless a game turns it on with `uiElementsOn`. Off, every call
## here does nothing, so games that share the menu helpers are unchanged.
## See docs/cogents.md.

import std/[json, math, strutils]

type
  UiKind* = enum
    UiButton = "button"
    UiText = "text"
    UiSelect = "select"
    UiNumber = "slider"
    UiToggle = "toggle"

  UiElement* = object
    ## One control as it was drawn.
    id*, label*: string
    value*: string ## What a field holds, as text. Empty for a button.
    kind*: UiKind
    enabled*: bool
    options*: seq[string] ## A select's choices.
    minimum*, maximum*, step*: float ## A number's range.

  UiOutcome* = object
    ## How a queued action ended: applied by its control, or dropped because
    ## no frame drew that control again.
    applied*: bool
    id*, tag*: string

  UiError* = object of CatchableError
    ## Why an action was not queued.
    kind*: string ## not_found, forbidden, invalid or busy.

  Action = object
    waiting: bool
    fresh: bool ## Queued since the last frame began.
    id, tag: string
    value: JsonNode ## nil for a press.

var
  uiElementsOn*: bool
    ## Set once by a game whose controls are to be listed.
  drawing, published: seq[UiElement]
  scopes: seq[string]
  hidden: int
  action: Action
  outcomes: seq[UiOutcome]

proc refuse(kind, problem: string) {.noreturn.} =
  var error = newException(UiError, problem)
  error.kind = kind
  raise error

proc uiSlug*(label: string): string =
  ## A label as an id: its letters and digits in lower case, with one
  ## underscore for each run of anything else.
  for letter in label:
    if letter in Letters + Digits:
      result.add letter.toLowerAscii
    elif result.len > 0 and result[^1] != '_':
      result.add '_'
  result.removeSuffix('_')

proc rollUiElements*() =
  ## Ends one frame and begins the next. Call it once a frame, outside
  ## drawing. The controls drawn since the last call become the list
  ## `uiElements` gives, and a queued action no frame applied is dropped.
  published = move drawing
  drawing = @[]
  if action.waiting:
    if action.fresh:
      # It may have been queued part way through the frame: the next whole
      # frame is its chance.
      action.fresh = false
    else:
      outcomes.add UiOutcome(applied: false, id: action.id, tag: action.tag)
      action = Action()

proc uiElements*(): lent seq[UiElement] =
  ## The controls of the last whole frame, in the order they were drawn.
  published

proc takeUiOutcomes*(): seq[UiOutcome] =
  ## How the actions ended since the last call, oldest first.
  result = move outcomes
  outcomes = @[]

proc pushUiScope*(prefix: string) =
  scopes.add prefix

proc popUiScope*() =
  scopes.setLen(scopes.len - 1)

template uiScope*(prefix: string, body: untyped) =
  ## The ids of controls drawn in `body` begin with `prefix` and a dot, so a
  ## row of controls that repeats is told apart by its row.
  pushUiScope(prefix)
  try:
    body
  finally:
    popUiScope()

proc hideUi*(by: int) =
  hidden += by

template uiHidden*(body: untyped) =
  ## Controls drawn in `body` are not listed and take no action: for what a
  ## program beside the player must not use.
  hideUi(1)
  try:
    body
  finally:
    hideUi(-1)

template uiListed*(body: untyped) =
  ## Controls drawn in `body` are listed although it is inside `uiHidden`:
  ## for the few controls of a screen that is otherwise not to be used.
  hideUi(-1)
  try:
    body
  finally:
    hideUi(1)

proc uiModal*() =
  ## Says a modal is drawn from here on: every control drawn before it in
  ## this frame is under it, where a click cannot reach, so it is listed as
  ## disabled.
  for element in drawing.mitems:
    element.enabled = false

proc note(element: UiElement): bool =
  ## Lists a control and says whether the queued action is for it. A second
  ## control with an id already drawn this frame is not listed.
  for other in drawing:
    if other.id == element.id:
      return false
  drawing.add element
  result = action.waiting and action.id == element.id and element.enabled
  if result:
    outcomes.add UiOutcome(applied: true, id: action.id, tag: action.tag)

proc scoped(id, label: string): string =
  ## The id a control goes by, or "" for one that is not to be listed.
  if not uiElementsOn or hidden > 0:
    return ""
  result = if id.len > 0: id else: uiSlug(label)
  if result.len > 0:
    for index in countdown(scopes.high, 0):
      result = scopes[index] & "." & result

proc uiButton*(label: string, enabled = true, id = ""): bool =
  ## Lists a button. True when the queued action presses it: the caller
  ## then does what it does for a click.
  let id = scoped(id, label)
  if id.len == 0:
    return false
  result = note(UiElement(id: id, label: label, kind: UiButton,
    enabled: enabled))
  if result:
    action = Action()

proc uiText*(id: string, value: var string, enabled = true, label = "") =
  ## Lists a text field, and gives it the queued value when there is one.
  let id = scoped(id, label)
  if id.len > 0 and note(UiElement(id: id, label: label, kind: UiText,
      enabled: enabled, value: value)):
    value = action.value.getStr
    action = Action()

proc uiSelect*[T](id: string, value: var T, options: openArray[T],
    enabled = true, label = "") =
  ## Lists a choice among `options`, each by its `$`, and makes the queued
  ## one the choice when there is one.
  let id = scoped(id, label)
  if id.len == 0:
    return
  var element = UiElement(id: id, label: label, kind: UiSelect,
    enabled: enabled, value: $value)
  for option in options:
    element.options.add $option
  if note(element):
    for option in options:
      if $option == action.value.getStr:
        value = option
        break
    action = Action()

proc uiNumber*[T: SomeNumber](id: string, value: var T,
    minimum, maximum, step: T, enabled = true, label = "") =
  ## Lists a number within a range, and gives it the queued value when
  ## there is one.
  let id = scoped(id, label)
  if id.len > 0 and note(UiElement(id: id, label: label, kind: UiNumber,
      enabled: enabled, value: $value, minimum: minimum.float,
      maximum: maximum.float, step: step.float)):
    # A whole number may arrive written as a float.
    value =
      when T is SomeFloat: T(action.value.getFloat)
      else: T(round(action.value.getFloat))
    action = Action()

proc uiToggle*(label: string, value: var bool, enabled = true, id = "") =
  ## Lists an on-off setting, and gives it the queued value when there is
  ## one.
  let id = scoped(id, label)
  if id.len > 0 and note(UiElement(id: id, label: label, kind: UiToggle,
      enabled: enabled, value: $value)):
    value = action.value.getBool
    action = Action()

proc find(id: string): UiElement =
  ## The control an action is for, as the last whole frame drew it. Raises
  ## `UiError` when no action can be queued for it now.
  if action.waiting:
    refuse("busy", "The action on " & action.id & " has not been applied " &
      "yet. Send this one again in a moment.")
  for element in published:
    if element.id == id:
      if not element.enabled:
        refuse("forbidden", id & " is disabled on this screen, or is under " &
          "an open dialog.")
      return element
  refuse("not_found", "No control " & id & " is on screen now.")

proc queueUiPress*(id, tag: string) =
  ## Queues a press of the button `id`, for the frame that draws it next.
  ## Raises `UiError` when it is not a button that can be pressed now.
  let element = find(id)
  if element.kind != UiButton:
    refuse("invalid", id & " is a " & $element.kind & ", not a button. " &
      "Set its value instead.")
  action = Action(waiting: true, fresh: true, id: id, tag: tag)

proc queueUiSet*(id: string, value: JsonNode, tag: string) =
  ## Queues `value` for the field `id`. Raises `UiError` when it is not a
  ## field that can be set now, or the value is not one it takes.
  let element = find(id)
  case element.kind
  of UiButton:
    refuse("invalid", id & " is a button. Press it instead.")
  of UiText:
    if value == nil or value.kind != JString:
      refuse("invalid", id & " takes a string.")
  of UiSelect:
    if value == nil or value.kind != JString or
        value.getStr notin element.options:
      refuse("invalid", id & " takes one of its options: " &
        element.options.join(", ") & ".")
  of UiNumber:
    if value == nil or value.kind notin {JInt, JFloat} or
        value.getFloat < element.minimum or value.getFloat > element.maximum:
      refuse("invalid", id & " takes a number from " & $element.minimum &
        " to " & $element.maximum & ".")
    # The player changes it a step at a time, so only whole steps from
    # where it stands are values a click could reach, and the two ends of
    # the range, where a step is cut short.
    let steps = (value.getFloat - parseFloat(element.value)) / element.step
    if element.step > 0 and abs(steps - round(steps)) > 1e-6 and
        value.getFloat != element.minimum and
        value.getFloat != element.maximum:
      refuse("invalid", id & " is " & element.value & " and changes in " &
        "steps of " & $element.step & ".")
  of UiToggle:
    if value == nil or value.kind != JBool:
      refuse("invalid", id & " takes true or false.")
  action = Action(waiting: true, fresh: true, id: id, tag: tag, value: value)

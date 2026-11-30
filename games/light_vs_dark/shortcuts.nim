## Build-menu commands and standalone actions, independent of rendering.
import std/[json, strutils]
import content, controls, sim

type
  ShortcutAction* = enum
    BuildTownHallShortcut, BuildFarmShortcut, BuildBarracksShortcut,
    BuildLumberMillShortcut, BuildTowerShortcut, BuildStablesShortcut,
    BuildChurchShortcut, BuildBlacksmithShortcut,
    TrainPeonShortcut, TrainSoldierShortcut, TrainArcherShortcut,
    TrainMageShortcut, TrainKnightShortcut, TrainCatapultShortcut,
    TrainClericShortcut, TrainSummonShortcut,
    ResearchArrowsShortcut, ResearchEdgesShortcut, ResearchPlatingShortcut,
    ResearchWindrunnerShortcut, CancelSiteShortcut, IdlePeonShortcut
  ShortcutBindings* = array[ShortcutAction, string]
  ShortcutActions* = set[ShortcutAction]
  ShortcutState* = object
    armed*: bool
    held: set[char]
    consumedKeys: set[char]
  ShortcutMatch* = object
    consumed*: bool
    action*: int

const
  DefaultShortcuts*: ShortcutBindings = [
    "Q", "F", "B", "W", "T", "S", "C", "E",
    "W", "S", "A", "E", "X", "Z", "C", "R", "Q", "D", "F", "V", "X", "G"
  ]
  PreviousShortcuts: ShortcutBindings = [
    "Q", "W", "E", "R", "F", "Z", "V", "T",
    "Q", "W", "E", "R", "F", "Z", "V", "T", "G", "B", "H", "Y", "X", "."
  ]
  LegacyShortcuts: ShortcutBindings = [
    "H", "F", "B", "L", "T", "U", "C", "K",
    "P", "S", "A", "M", "K", "C", "H", "E", "Q", "W", "R", "V", "X", "."
  ]
  ReservedShortcutKeys* = "ASDCBX"
const ShortcutLabels*: array[ShortcutAction, string] = [
  "Build Town Hall", "Build Farm", "Build Barracks", "Build Lumber Mill",
  "Build Tower", "Build Stables", "Build Church", "Build Blacksmith",
  "Train Worker", "Train Soldier", "Train Archer", "Train Mage",
  "Train Knight", "Train Bomber", "Train Cleric", "Train Elemental",
  "Research Keenflight Arrows", "Research Tempered Edges",
  "Research Runed Plating", "Research Windrunner Training", "Cancel construction",
  "Select next idle Worker"
]
var shortcutMigrationReport*: string

proc shortcutLabel*(action: ShortcutAction): string =
  ## Returns the human-readable name of a contextual command.
  ShortcutLabels[action]

proc isMenuShortcut*(action: ShortcutAction): bool =
  ## Identifies commands entered after the build/train prefix.
  action notin {CancelSiteShortcut, IdlePeonShortcut}

proc sharesContext(a, b: ShortcutAction): bool =
  ## Separates standalone controls from worker and producer menu palettes.
  if a.isMenuShortcut != b.isMenuShortcut:
    return false
  if not a.isMenuShortcut:
    return true
  (a <= BuildBlacksmithShortcut) == (b <= BuildBlacksmithShortcut)

proc normalizeKey(text: string): string =
  ## Normalizes a single command key without accepting modifiers.
  result = text.strip.toUpperAscii
  if result.len != 1 or result[0] notin {'A'..'Z', '0'..'9', '.', ','}:
    raise newException(ValueError, "Use one letter, digit, period, or comma.")

proc shortcutKeyError(action: ShortcutAction, key: string): string =
  ## Reserves standalone actions while allowing contextual suffix reuse.
  if action == CancelSiteShortcut:
    if key != "X":
      return "X is always Cancel and cannot be reassigned."
  elif not action.isMenuShortcut and key[0] in ReservedShortcutKeys:
    return key & " is reserved for a game action; B opens Build and X cancels."

proc setShortcut*(bindings: var ShortcutBindings, action: ShortcutAction,
    text: string): string =
  ## Assigns a valid command key without displacing another command.
  var key: string
  try: key = normalizeKey(text)
  except ValueError: return getCurrentExceptionMsg()
  result = shortcutKeyError(action, key)
  if result.len > 0:
    return
  for other in ShortcutAction:
    if other != action and action.sharesContext(other) and bindings[other] == key:
      return "Already assigned to " & shortcutLabel(other) & " in this palette."
  bindings[action] = key

proc resetShortcuts*(bindings: var ShortcutBindings) =
  ## Restores the left-hand command layout.
  bindings = DefaultShortcuts

proc encodeShortcuts*(bindings: ShortcutBindings): string =
  ## Saves contextual suffixes and standalone keys with their layout version.
  var root = newJObject()
  root["version"] = %4
  var rows = newJObject()
  for action in ShortcutAction: rows[$action] = %bindings[action]
  root["bindings"] = rows
  $root

proc decodeShortcuts*(bytes: string): ShortcutBindings =
  ## Migrates older defaults while preserving valid custom assignments.
  result = DefaultShortcuts
  shortcutMigrationReport = ""
  if bytes.len == 0: return
  try:
    let root = parseJson(bytes)
    if root.kind != JObject or root["version"].getInt notin [1, 2, 3, 4] or
        root["bindings"].kind != JObject:
      raise newException(ValueError, "Unsupported shortcut settings format.")
    let
      version = root["version"].getInt
      migrating = version < 4
      previousDefaults = if version == 3: PreviousShortcuts else: LegacyShortcuts
    var
      custom: ShortcutActions
      defaultsUpdated = false
    for action in ShortcutAction:
      if root["bindings"].hasKey($action):
        var value = root["bindings"][$action].getStr
        if version == 1:
          value = value.splitWhitespace.join("").toUpperAscii
          if value.len != 2 or value[0] notin {'A'..'Z', '0'..'9'}:
            raise newException(ValueError, "Invalid legacy shortcut: " & value)
          value = $value[1]
        value = normalizeKey(value)
        if migrating and value == previousDefaults[action]:
          if value != DefaultShortcuts[action]:
            defaultsUpdated = true
        else:
          result[action] = value
          custom.incl action
    if defaultsUpdated:
      shortcutMigrationReport = "Updated default commands to the B build/train layout. "
    # Preserve custom keys before assigning migrated defaults. Repairs avoid
    # both accepted keys and keys still needed by later commands.
    var order: seq[ShortcutAction]
    for action in ShortcutAction:
      if action in custom: order.add action
    for action in ShortcutAction:
      if action notin custom: order.add action
    var accepted: ShortcutActions
    for action in order:
      var conflict = shortcutKeyError(action, result[action]).len > 0
      for other in accepted:
        if action.sharesContext(other) and result[action] == result[other]: conflict = true
      if conflict:
        if not migrating:
          raise newException(ValueError,
            "Reserved or duplicate shortcut: " & result[action])
        let previous = result[action]
        var candidates = @[DefaultShortcuts[action]]
        if action != CancelSiteShortcut:
          for c in "QWERTASDFGZXCVBYUIOPHJKLNM0123456789.,":
            candidates.add $c
        for candidate in candidates:
          var used = shortcutKeyError(action, candidate).len > 0
          if action != CancelSiteShortcut:
            for other in ShortcutAction:
              if action != other and action.sharesContext(other) and
                  result[other] == candidate:
                used = true
          if not used:
            result[action] = candidate
            break
        shortcutMigrationReport.add shortcutLabel(action) & ": " & previous &
          " conflicted; assigned " & result[action] & ". "
      accepted.incl action
  except CatchableError:
    raise newException(ValueError, "Cannot read shortcuts: " & getCurrentExceptionMsg())

proc contextualActions*(world: World, player: int32,
    selected: openArray[int32]): ShortcutActions =
  ## Availability is deliberately separate: unavailable relevant actions remain
  ## visible, while unrelated producers never appear as disabled commands.
  if world == nil or player < 0 or player >= world.players.len: return
  for id in selected:
    let index = world.unitIndex(id)
    if index >= 0:
      let u = world.units[index]
      if u.owner == player and u.hp > 0 and u.kind == PeonUnit and
          u.state notin {UnitDying, UnitInMine}:
        return {BuildTownHallShortcut .. BuildBlacksmithShortcut}
  for id in selected:
    let index = world.buildingIndex(id)
    if index < 0: continue
    let b = world.buildings[index]
    if b.owner != player or b.hp <= 0 or b.state == BuildingDying: continue
    if b.state == BuildingUnderConstruction:
      result.incl CancelSiteShortcut
      continue
    for kind in UnitKind:
      if unitOf(player, kind).trainedAt == b.kind:
        result.incl ShortcutAction(TrainPeonShortcut.ord + kind.ord)
    for kind in ResearchKind:
      if researchBuilding(kind) == b.kind:
        result.incl ShortcutAction(ResearchArrowsShortcut.ord + kind.ord)

proc selectedResearchProducer*(world: World, player: int32,
    selected: openArray[int32], kind: ResearchKind): int32 =
  ## Prefer a usable selected producer; retain a disabled card if all are busy.
  result = NoEntity
  for id in selected:
    let index = world.buildingIndex(id)
    if index < 0: continue
    let b = world.buildings[index]
    if b.owner != player or b.hp <= 0 or b.kind != researchBuilding(kind): continue
    if world.canResearch(player, id, kind): return id
    if result == NoEntity: result = id

proc performShortcut*(world: World, player: int32,
    selected: openArray[int32], action: ShortcutAction): bool =
  ## Applies a selected command through the shared gameplay submission path.
  if action notin world.contextualActions(player, selected): return false
  if action <= BuildBlacksmithShortcut:
    let kind = BuildingKind(action.ord)
    if not world.canBuild(player, kind): return false
    pendingBuild = kind.ord.int32
    attackMoveArmed = false
    return true
  elif action <= TrainSummonShortcut:
    return world.queueSelectedTrain(player, selected,
      UnitKind(action.ord - TrainPeonShortcut.ord))
  elif action == CancelSiteShortcut:
    for id in selected:
      let index = world.buildingIndex(id)
      if index >= 0:
        let b = world.buildings[index]
        if b.owner == player and b.hp > 0 and b.state == BuildingUnderConstruction:
          queueCancel(player, id)
          result = true
  else:
    let kind = ResearchKind(action.ord - ResearchArrowsShortcut.ord)
    let id = world.selectedResearchProducer(player, selected, kind)
    if id != NoEntity and world.canResearch(player, id, kind):
      queueResearch(player, id, kind)
      return true

proc cancelShortcut*(state: var ShortcutState) =
  ## Closes the menu while keeping held keys suppressed until release.
  state.armed = false

proc resetShortcut*(state: var ShortcutState) =
  ## Clears menu state and held keys when input ownership changes.
  state = ShortcutState()

proc releaseShortcut*(state: var ShortcutState, key: char) =
  ## Permits another physical press after the current key is released.
  state.held.excl key.toUpperAscii
  state.consumedKeys.excl key.toUpperAscii

proc pressShortcut*(state: var ShortcutState, bindings: ShortcutBindings,
    key: char, now: float64, gameplay = true, modified = false,
    actions: ShortcutActions = {ShortcutAction.low .. ShortcutAction.high}): ShortcutMatch =
  ## Matches one prefix/suffix sequence without repeats or a timing deadline.
  result.action = -1
  let key = key.toUpperAscii
  if not gameplay or modified:
    state.cancelShortcut()
    state.held.incl key
    return
  if key in state.held:
    result.consumed = key in state.consumedKeys
    return
  state.held.incl key
  if state.armed:
    state.armed = false
    result.consumed = true
    state.consumedKeys.incl key
    for action in actions:
      if action.isMenuShortcut and bindings[action] == $key:
        result.action = action.ord
        return
    return
  if key == 'B':
    for action in actions:
      if action.isMenuShortcut:
        state.armed = true
        result.consumed = true
        state.consumedKeys.incl key
        return
    return
  for action in actions:
    if not action.isMenuShortcut and bindings[action] == $key:
      result.action = action.ord
      result.consumed = true
      state.consumedKeys.incl key
      return

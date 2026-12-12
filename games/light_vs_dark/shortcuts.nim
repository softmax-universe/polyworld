## Build-menu commands and standalone actions, independent of rendering.
import std/[json, strutils]
import content, controls, sim, attackorders

type
  ShortcutAction* = enum
    BuildTownHallShortcut, BuildFarmShortcut, BuildBarracksShortcut,
    BuildLumberMillShortcut, BuildTowerShortcut, BuildStablesShortcut,
    BuildChurchShortcut, BuildBlacksmithShortcut,
    TrainPeonShortcut, TrainSoldierShortcut, TrainArcherShortcut,
    TrainMageShortcut, TrainKnightShortcut, TrainCatapultShortcut,
    TrainClericShortcut, TrainSummonShortcut,
    ResearchArrowsShortcut, ResearchEdgesShortcut, ResearchPlatingShortcut,
    ResearchWindrunnerShortcut, CancelSiteShortcut, IdlePeonShortcut,
    RepairShortcut,
    ResearchRaiseDeadShortcut, ResearchDarkVisionShortcut,
    ResearchFleshBindShortcut, ResearchSpidersShortcut,
    ResearchPoisonCloudShortcut, ResearchDaemonShortcut,
    CastRaiseDeadShortcut, CastDarkVisionShortcut, CastFleshBindShortcut,
    CastSpidersShortcut, CastPoisonCloudShortcut, CastDaemonShortcut,
    TowerGuardShortcut, TowerCannonShortcut, BuildMenuShortcut, TownHallCycleShortcut,
    HoldFireShortcut, AttackGroundShortcut, HoldPositionShortcut,
    FireOnMoveShortcut, AutoHealShortcut, AutoRaiseShortcut, SelfPreservationShortcut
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
  BuildMenuActions* = {BuildTownHallShortcut .. BuildBlacksmithShortcut}
  SpellActions = {CastRaiseDeadShortcut .. CastDaemonShortcut}
  CatapultActions* = {AttackGroundShortcut}
  StanceActions* = {HoldFireShortcut, HoldPositionShortcut, FireOnMoveShortcut,
    AutoHealShortcut, AutoRaiseShortcut, SelfPreservationShortcut}
  ProducerActions* = {TrainPeonShortcut .. ResearchWindrunnerShortcut,
    ResearchRaiseDeadShortcut .. ResearchDaemonShortcut,
    TowerGuardShortcut, TowerCannonShortcut}
  DirectCommandActions* = ProducerActions + SpellActions + CatapultActions +
    StanceActions
  ShortcutSettingsVersion = 17
  DefaultShortcuts*: ShortcutBindings = [
    "Q", "F", "B", "W", "T", "S", "C", "E",
    "W", "H", "R", "E", "X", "Z", "C", "R", "Q", "D", "F", "V", "X", "G",
    "R", "T", "Y", "U", "I", "O", "P", "H", "J", "K", "L", "N", "M", "G", "B", "B", "H", "F", "G", "V", "Q", "E", "T", "P"
  ]
  PreviousArcherShortcuts = block:
    var bindings = DefaultShortcuts
    bindings[TrainArcherShortcut] = "A"
    bindings
  PreviousProducerShortcuts = block:
    var bindings = PreviousArcherShortcuts
    bindings[TrainSoldierShortcut] = "S"
    bindings
  PreviousShortcuts: ShortcutBindings = [
    "Q", "W", "E", "R", "F", "Z", "V", "T",
    "Q", "W", "E", "R", "F", "Z", "V", "T", "G", "B", "H", "Y", "X", ".",
    "R", "T", "Y", "U", "I", "O", "P", "H", "J", "K", "L", "N", "M", "G", "B", "B", "H", "F", "G", "V", "Q", "E", "T", "P"
  ]
  LegacyShortcuts: ShortcutBindings = [
    "H", "F", "B", "L", "T", "U", "C", "K",
    "P", "S", "A", "M", "K", "C", "H", "E", "Q", "W", "R", "V", "X", ".",
    "R", "T", "Y", "U", "I", "O", "P", "H", "J", "K", "L", "N", "M", "G", "B", "B", "H", "F", "G", "V", "Q", "E", "T", "P"
  ]
  ReservedShortcutKeys* = "ASDCX"
const ShortcutLabels*: array[ShortcutAction, string] = [
  "Build Town Hall", "Build Farm", "Build Barracks", "Build Lumber Mill",
  "Build Tower", "Build Lizard Den", "Build Sanctum", "Build Blacksmith",
  "Train Worker", "Train Soldier", "Train Archer", "Train Warlock",
  "Train Rider", "Train Bomber", "Train Necrolyte", "Train Elemental",
  "Research Keenflight Arrows", "Research Tempered Edges",
  "Research Runed Plating", "Research Windrunner Training", "Cancel construction or upgrade",
  "Select next idle Worker", "Repair building",
  "Research Raise Dead", "Research Dark Vision", "Research Flesh Bind",
  "Research Spiders", "Research Poison Cloud", "Research Daemon",
  "Cast Raise Dead", "Cast Dark Vision", "Cast Flesh Bind",
  "Summon Spiders", "Cast Poison Cloud", "Summon Daemon",
  "Upgrade to Guard Tower", "Upgrade to Cannon Tower", "Build",
  "Select next Town Hall", "Toggle Hold Fire", "Attack Ground",
  "Toggle Hold Position", "Toggle Fire on the Move", "Toggle Auto Heal", "Toggle Auto Raise",
  "Toggle Self Preservation"
]
var shortcutMigrationReport*: string

proc shortcutLabel*(action: ShortcutAction): string =
  ## Returns the human-readable name of a contextual command.
  ShortcutLabels[action]

proc isContextualShortcut*(action: ShortcutAction): bool =
  ## Allows command keys to share bindings with controls in other contexts.
  action in BuildMenuActions + DirectCommandActions

proc isResearchShortcut*(action: ShortcutAction): bool =
  ## Distinguishes research from commands appended after the original palette.
  action in {ResearchArrowsShortcut .. ResearchWindrunnerShortcut} or
    action in {ResearchRaiseDeadShortcut .. ResearchDaemonShortcut}

proc isSpellShortcut*(action: ShortcutAction): bool =
  ## Identifies spell casts without depending on research enum ordinals.
  action in {CastRaiseDeadShortcut .. CastDaemonShortcut}

proc isTowerUpgradeShortcut*(action: ShortcutAction): bool =
  ## Keeps local building upgrades separate from player-wide research.
  action in {TowerGuardShortcut, TowerCannonShortcut}

proc towerUpgradeShortcut*(kind: TowerUpgrade): ShortcutAction =
  ## Maps tower paths to appended, stable shortcut identifiers.
  case kind
  of GuardTowerUpgrade: TowerGuardShortcut
  of CannonTowerUpgrade: TowerCannonShortcut
  of NoTowerUpgrade:
    raise newException(ValueError, "A base Tower has no upgrade command.")

proc shortcutTowerUpgrade*(action: ShortcutAction): TowerUpgrade =
  ## Resolves a tower upgrade without depending on other command ordinals.
  case action
  of TowerGuardShortcut: GuardTowerUpgrade
  of TowerCannonShortcut: CannonTowerUpgrade
  else:
    raise newException(ValueError, "Not a tower upgrade shortcut.")

proc researchShortcut*(kind: ResearchKind): ShortcutAction =
  ## Preserves existing saved shortcut identifiers when adding spell research.
  case kind
  of KeenflightArrows: ResearchArrowsShortcut
  of TemperedEdges: ResearchEdgesShortcut
  of RunedPlating: ResearchPlatingShortcut
  of WindrunnerTraining: ResearchWindrunnerShortcut
  of RaiseDeadResearch: ResearchRaiseDeadShortcut
  of DarkVisionResearch: ResearchDarkVisionShortcut
  of FleshBindResearch: ResearchFleshBindShortcut
  of SpidersResearch: ResearchSpidersShortcut
  of PoisonCloudResearch: ResearchPoisonCloudShortcut
  of DaemonResearch: ResearchDaemonShortcut

proc shortcutResearch*(action: ShortcutAction): ResearchKind =
  ## Resolves a research command through its explicit stable mapping.
  for kind in ResearchKind:
    if researchShortcut(kind) == action:
      return kind
  raise newException(ValueError, "Not a research shortcut.")

proc spellShortcut*(kind: SpellKind): ShortcutAction =
  ## Maps the contiguous spell catalog to its appended command identifiers.
  ShortcutAction(CastRaiseDeadShortcut.ord + kind.ord)

proc shortcutSpell*(action: ShortcutAction): SpellKind =
  ## Resolves an explicitly identified spell command.
  doAssert action.isSpellShortcut
  SpellKind(action.ord - CastRaiseDeadShortcut.ord)

proc sharesContext(a, b: ShortcutAction): bool =
  ## Separates standalone controls from worker and producer palettes.
  if a == TrainSummonShortcut or b == TrainSummonShortcut:
    return false
  if a.isContextualShortcut != b.isContextualShortcut:
    return false
  if not a.isContextualShortcut:
    return true
  if a in ProducerActions or b in ProducerActions:
    return a in ProducerActions and b in ProducerActions
  (a <= BuildBlacksmithShortcut) == (b <= BuildBlacksmithShortcut)

proc normalizeKey(text: string): string =
  ## Normalizes a single command key without accepting modifiers.
  result = text.strip.toUpperAscii
  if result.len != 1 or result[0] notin {'A'..'Z', '0'..'9', '.', ','}:
    raise newException(ValueError, "Use one letter, digit, period, or comma.")

proc shortcutKeyError(action: ShortcutAction, key: string): string =
  ## Reserves standalone actions while allowing contextual key reuse.
  if action == CancelSiteShortcut:
    if key != "X":
      return "X is always Cancel and cannot be reassigned."
  elif action in ProducerActions and key == "S":
    return "S is reserved for Stop."
  elif not action.isContextualShortcut and key[0] in ReservedShortcutKeys:
    return key & " is reserved for a game action; X cancels."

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
  root["version"] = %ShortcutSettingsVersion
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
    if root.kind != JObject or
        root["version"].getInt notin 1 .. ShortcutSettingsVersion or
        root["bindings"].kind != JObject:
      raise newException(ValueError, "Unsupported shortcut settings format.")
    let
      version = root["version"].getInt
      migrating = version < ShortcutSettingsVersion
      previousDefaults =
        if version >= 17: DefaultShortcuts
        elif version >= 9: PreviousArcherShortcuts
        elif version in 4 .. 8: PreviousProducerShortcuts
        elif version == 3: PreviousShortcuts
        else: LegacyShortcuts
    var
      custom: ShortcutActions
      defaultsUpdated = false
    for action in ShortcutAction:
      let savedName =
        if version < 14 and action == ResearchFleshBindShortcut and
            root["bindings"].hasKey("ResearchUnholyArmorShortcut"):
          "ResearchUnholyArmorShortcut"
        elif version < 14 and action == CastFleshBindShortcut and
            root["bindings"].hasKey("CastUnholyArmorShortcut"):
          "CastUnholyArmorShortcut"
        else: $action
      if root["bindings"].hasKey(savedName):
        var value = root["bindings"][savedName].getStr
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
      shortcutMigrationReport = "Updated default command bindings. "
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
          u.state != UnitDying and not u.state.isInsideBuilding:
        result = {BuildFarmShortcut .. BuildBlacksmithShortcut}
        result.incl RepairShortcut
        if world.canFoundTownHall(player):
          result.incl BuildTownHallShortcut
  for id in selected:
    let index = world.unitIndex(id)
    if index < 0: continue
    let unit = world.units[index]
    if unit.owner != player or unit.hp <= 0 or
        unit.state == UnitDying or unit.state.isInsideBuilding:
      continue
    result.incl HoldFireShortcut
    result.incl HoldPositionShortcut
    if unit.kind.canDodgeCatapultShots:
      result.incl SelfPreservationShortcut
    if unit.kind.canAttackOnMove:
      result.incl FireOnMoveShortcut
    if unit.kind == ClericUnit:
      result.incl AutoHealShortcut
      result.incl AutoRaiseShortcut
    if unit.kind == CatapultUnit:
      result = result + CatapultActions
    for spell in SpellKind:
      if unit.kind == spellCaster(spell):
        result.incl spellShortcut(spell)
  if result != {}:
    return
  for id in selected:
    let b = world.productionSite(id)
    if b.id == NoEntity or b.owner != player or b.hp <= 0 or b.state == BuildingDying:
      continue
    if b.state == BuildingUnderConstruction:
      result.incl CancelSiteShortcut
    if b.kind == TowerBuilding and b.towerUpgrade == NoTowerUpgrade:
      result.incl TowerGuardShortcut
      result.incl TowerCannonShortcut
      if b.towerUpgradeTarget != NoTowerUpgrade:
        result.incl CancelSiteShortcut
    for kind in UnitKind:
      if kind.isTrainable and unitOf(player, kind).trainedAt == b.kind:
        result.incl ShortcutAction(TrainPeonShortcut.ord + kind.ord)
    for kind in ResearchKind:
      if researchBuilding(kind) == b.kind:
        result.incl researchShortcut(kind)

proc selectedSpellCaster*(world: World, player: int32,
    selected: openArray[int32], spell: SpellKind): int32 =
  ## Chooses one ready caster; target spells validate their destination on click.
  result = NoEntity
  if world == nil or player < 0 or player >= world.players.len or
      world.researchLevel(player, spellResearch(spell)) == 0:
    return
  for id in selected:
    let index = world.unitIndex(id)
    if index < 0: continue
    let unit = world.units[index]
    if unit.owner != player or unit.kind != spellCaster(spell) or
        unit.hp <= 0 or unit.state == UnitDying or unit.state.isInsideBuilding or
        unit.mana < spellMana(spell):
      continue
    if spell == FleshBindSpell and unit.healCooldown > 0:
      continue
    if spell in {RaiseDeadSpell, SpidersSpell, DaemonSpell} and
        not world.canCast(player, id, spell.ord.int32):
      continue
    return id

proc selectedResearchProducer*(world: World, player: int32,
    selected: openArray[int32], kind: ResearchKind, deferred = false): int32 =
  ## Prefer a usable selected producer; retain a disabled card if all are busy.
  result = NoEntity
  for id in selected:
    let b = world.productionSite(id)
    if b.id == NoEntity or b.owner != player or b.hp <= 0 or b.state == BuildingDying or
        b.kind != researchBuilding(kind):
      continue
    if world.canRequestResearch(player, id, kind, deferred = deferred): return id
    if result == NoEntity: result = id

proc selectedTowerUpgradeProducer*(world: World, player: int32,
    selected: openArray[int32], kind: TowerUpgrade, deferred = false): int32 =
  ## Prefer a ready base Tower, then the first one upgrading or queued for this path.
  result = NoEntity
  if world == nil or player < 0 or player >= world.players.len or
      kind == NoTowerUpgrade:
    return
  var upgrading = NoEntity
  for id in selected:
    let b = world.productionSite(id)
    if b.id == NoEntity or b.owner != player or b.hp <= 0 or b.state == BuildingDying or
        b.kind != TowerBuilding or b.towerUpgrade != NoTowerUpgrade:
      continue
    if world.canRequestTowerUpgrade(player, id, kind, deferred = deferred):
      return id
    if upgrading == NoEntity and b.towerUpgradeTarget == kind:
      upgrading = id
    if result == NoEntity: result = id
  if upgrading != NoEntity: result = upgrading

proc performShortcut*(world: World, player: int32,
    selected: openArray[int32], action: ShortcutAction, deferred = false): bool =
  ## Applies a selected command through the shared gameplay submission path.
  if action notin world.contextualActions(player, selected): return false
  if action <= BuildBlacksmithShortcut:
    let kind = BuildingKind(action.ord)
    if not world.canPlanBuild(player, kind): return false
    pendingBuild = kind.ord.int32
    attackMoveArmed = false
    attackGroundArmed = false
    repairArmed = false
    castArmed = -1
    return true
  elif action <= TrainSummonShortcut:
    return world.queueSelectedTrain(player, selected,
      UnitKind(action.ord - TrainPeonShortcut.ord), deferred)
  elif action == RepairShortcut:
    repairArmed = not repairArmed
    pendingBuild = -1
    attackMoveArmed = false
    attackGroundArmed = false
    castArmed = -1
    return true
  elif action.isSpellShortcut:
    let
      spell = action.shortcutSpell
      caster = world.selectedSpellCaster(player, selected, spell)
    if caster == NoEntity: return false
    pendingBuild = -1
    attackMoveArmed = false
    attackGroundArmed = false
    repairArmed = false
    if spell in {RaiseDeadSpell, SpidersSpell, DaemonSpell}:
      castArmed = -1
      queueCast(player, caster, spell.ord.int32)
    else:
      castArmed = spell.ord.int32
    return true
  elif action == AttackGroundShortcut:
    return world.armSelectedAttackGround(player, selected)
  elif action in StanceActions:
    pendingBuild = -1
    attackMoveArmed = false
    attackGroundArmed = false
    repairArmed = false
    castArmed = -1
    if action == HoldPositionShortcut:
      return world.queueSelectedHoldPosition(player, selected,
        not world.selectedUnitsHoldPosition(player, selected))
    if action == SelfPreservationShortcut:
      return world.queueSelectedSelfPreservation(player, selected,
        world.selectedUnitStance(player, selected, SelfPreservationStance) != StanceOn)
    if action == AutoRaiseShortcut:
      return world.queueSelectedAutoRaise(player, selected,
        world.selectedUnitStance(player, selected, AutoRaiseStance) != StanceOn)
    if action == AutoHealShortcut:
      return world.queueSelectedAutoHeal(player, selected,
        world.selectedUnitStance(player, selected, AutoHealStance) != StanceOn)
    if action == FireOnMoveShortcut:
      return world.queueSelectedFireOnMove(player, selected,
        world.selectedUnitStance(player, selected, FireOnMoveStance) != StanceOn)
    return world.queueSelectedHoldFire(player, selected,
      not world.selectedUnitsHoldFire(player, selected))
  elif action == CancelSiteShortcut:
    for id in selected:
      let b = world.productionSite(id)
      if b.id != NoEntity and b.owner == player and b.hp > 0 and
          (b.state == BuildingUnderConstruction or
           (b.state == BuildingComplete and b.towerUpgradeTarget != NoTowerUpgrade)):
        queueCancel(player, id)
        result = true
  elif action.isTowerUpgradeShortcut:
    let kind = action.shortcutTowerUpgrade
    let id = world.selectedTowerUpgradeProducer(player, selected, kind,
      deferred = deferred)
    if id != NoEntity and
        world.canRequestTowerUpgrade(player, id, kind, deferred = deferred):
      queueUpgradeTower(player, id, kind.ord.int32, deferred = deferred)
      return true
  elif action.isResearchShortcut:
    let kind = action.shortcutResearch
    let id = world.selectedResearchProducer(player, selected, kind, deferred = deferred)
    if id != NoEntity and world.canRequestResearch(player, id, kind, deferred = deferred):
      queueResearch(player, id, kind, deferred = deferred)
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

proc consumeShortcut*(state: var ShortcutState, key: char) =
  ## Suppresses repeats of a key its caller handled, until it is released.
  state.held.incl key.toUpperAscii
  state.consumedKeys.incl key.toUpperAscii

proc buildMenuAction*(bindings: ShortcutBindings, key: char,
    actions: ShortcutActions): int =
  ## Finds the available construction command on a key, or -1.
  result = -1
  for action in actions * BuildMenuActions:
    if bindings[action] == $key.toUpperAscii:
      return action.ord

proc queuedProductionUsesKey*(bindings: ShortcutBindings, actions: ShortcutActions,
    key: string): bool =
  ## Production cards can queue work on a key shared with Cancel.
  for action in actions * {TrainPeonShortcut .. ResearchWindrunnerShortcut,
      ResearchRaiseDeadShortcut .. ResearchDaemonShortcut}:
    if bindings[action] == key: return true

proc pressShortcut*(state: var ShortcutState, bindings: ShortcutBindings,
    key: char, now: float64, gameplay = true, modified = false,
    actions: ShortcutActions = {ShortcutAction.low .. ShortcutAction.high}): ShortcutMatch =
  ## Matches direct producer commands or a command in the open Build menu.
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
    result.consumed = true
    state.consumedKeys.incl key
    # A choice keeps the menu open, so a refused building can be retried.
    result.action = bindings.buildMenuAction(key, actions)
    if result.action < 0:
      state.armed = false
    return
  if $key == bindings[BuildMenuShortcut] and
      actions * BuildMenuActions != {}:
    state.armed = true
    result.consumed = true
    state.consumedKeys.incl key
    return
  # Direct commands take priority over shared keys such as G and X.
  for candidates in [actions * DirectCommandActions,
      actions - (BuildMenuActions + DirectCommandActions + {BuildMenuShortcut})]:
    for action in candidates:
      if bindings[action] == $key:
        result.action = action.ord
        result.consumed = true
        state.consumedKeys.incl key
        return

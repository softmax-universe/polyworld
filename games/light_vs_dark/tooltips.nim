## Content-backed command cards. All geometry is in Silky layout space.
## Does not depend on the live match, HUD, graphics, or simulation state.

import std/[math, strutils]
import vmath, pixie, silky, fixxy
import polyworld/[gameuis, chrome]
import content, assets, passiveresearch

const TooltipDelay* = 0.5

type
  TooltipTargetKind* = enum
    NoCommandTooltip, BuildingCommandTooltip, UnitCommandTooltip,
    ResearchCommandTooltip, CancelCommandTooltip, RepairCommandTooltip,
    SpellCommandTooltip, TowerUpgradeCommandTooltip,
    WorkerBuildCommandTooltip, WorkerGatherCommandTooltip, WorkerBackCommandTooltip
    ClearRallyCommandTooltip, AttackMoveCommandTooltip, UnitFireModeTooltip, CatapultGroundCommandTooltip,
    HoldPositionCommandTooltip, StopCommandTooltip, FireOnMoveCommandTooltip,
    AutoHealCommandTooltip, AutoRaiseCommandTooltip, SelfPreservationCommandTooltip,
    RepeatTrainingCommandTooltip, CancelBuildWorkerCommandTooltip,
    UnitUpgradeBadgeTooltip
  TooltipTarget* = object
    kind*: TooltipTargetKind
    building*: BuildingKind
    unit*: UnitKind
    research*: ResearchKind
    spell*: SpellKind
    towerUpgrade*: TowerUpgrade
    producer*: int32
    player*: int32
    gatherWood*: bool
  DetailTooltip* = object
    title*, subtitle*, description*, requirements*, production*, unlocks*: string
    rows*: seq[tuple[label, value: string]]
    warningRows*: seq[int]
  TooltipHover* = object
    target*: TooltipTarget
    anchor: GameUiPanel
    panel*: GameUiPanel
    card: DetailTooltip
    icon: string
    tint: ColorRGBX
    started, lastTime: float64
    active, warm: bool
    visible*: bool

const NoTooltipTarget* = TooltipTarget(kind: NoCommandTooltip)

proc showCostShortfalls*(card: var DetailTooltip, gold, wood: int64) =
  ## Marks only costs the player cannot currently cover.
  for i, row in card.rows.mpairs:
    let shortfall = case row.label
      of "Gold": gold
      of "Wood": wood
      else: 0'i64
    if shortfall > 0:
      row.value.add " (need " & $shortfall & " more)"
      card.warningRows.add i

proc buildingTooltipTarget*(kind: BuildingKind, player = LightPlayer): TooltipTarget =
  TooltipTarget(kind: BuildingCommandTooltip, building: kind, player: player)

proc unitTooltipTarget*(kind: UnitKind, player = LightPlayer): TooltipTarget =
  TooltipTarget(kind: UnitCommandTooltip, unit: kind, player: player)

proc spellTooltipTarget*(kind: SpellKind, player = LightPlayer): TooltipTarget =
  ## Identifies one caster command without reading live simulation state.
  TooltipTarget(kind: SpellCommandTooltip, spell: kind, player: player)

proc towerUpgradeTooltipTarget*(kind: TowerUpgrade, player = LightPlayer,
    producer = NoEntity): TooltipTarget =
  ## Identifies a defensive path on one selected tower.
  TooltipTarget(kind: TowerUpgradeCommandTooltip, towerUpgrade: kind,
    player: player, producer: producer)

proc updateTooltipHover*(state: var TooltipHover, target: TooltipTarget,
    anchor: GameUiPanel, mouse: Vec2, now: float64): bool =
  ## Call once EVERY frame, including no-target frames. Use monotonic seconds.
  ## One HUD-wide warm state; cold dwell belongs to a stable target, not a pixel.
  if target.kind == NoCommandTooltip or not anchor.contains(mouse):
    state = default(TooltipHover)
    return false
  if not state.active or now < state.lastTime:
    state = TooltipHover(target: target, anchor: anchor,
      started: now, lastTime: now, active: true)
    return false
  if not state.warm and (state.target != target or state.anchor != anchor):
    state.started = now
  state.target = target
  state.anchor = anchor
  state.lastTime = now
  state.warm = state.warm or now - state.started >= TooltipDelay
  state.warm


proc clearTooltip*(state: var TooltipHover) =
  state = default(TooltipHover)

proc tooltipContains*(state: TooltipHover, mouse: Vec2): bool =
  state.visible and state.panel.contains(mouse)

proc number(value: float): string =
  result = formatFloat(value, ffDecimal, 2)
  while result.endsWith("0"):
    result.setLen(result.len - 1)
  if result.endsWith("."):
    result.setLen(result.len - 1)

proc tooltipSeconds*(ticks: int32): string =
  ## Readable real seconds, not accelerated world-clock time.
  number(ticks.float / TickRate.float) & "s"

proc tooltipBuildingName*(kind: BuildingKind, player: int32): string =
  case kind
  of TownHallBuilding: "Town Hall"
  of FarmBuilding: "Farm"
  of BarracksBuilding: "Barracks"
  of LumberMillBuilding: "Lumber Mill"
  of TowerBuilding: "Tower"
  of StablesBuilding: "Lizard Den"
  of ChurchBuilding: "Sanctum"
  of BlacksmithBuilding: "Blacksmith"
  of GoldMineBuilding: "Gold Mine"

proc requirementsText(kinds: set[BuildingKind], player: int32): string =
  var names: seq[string]
  for kind in kinds:
    names.add tooltipBuildingName(kind, player)
  if names.len == 0: "None"
  else: "Completed " & names.join(", ")

proc buildingDetails*(kind: BuildingKind, player = LightPlayer): DetailTooltip =
  let stats = BuildingTable[kind]
  result.title = tooltipBuildingName(kind, player)
  result.subtitle = if kind <= BuildableHigh: "Building" else: "Neutral resource"
  result.description =
    case kind
    of TownHallBuilding:
      "Trains workers and receives gold and wood. Keep the entire Town Hall outside the " & $TownHallMineRadius & "-tile circular zone around each gold mine's center."
    of FarmBuilding:
      "Adds food capacity so you can field more units. Food is supply capacity, not a harvested resource."
    of BarracksBuilding:
      "Your army's training site. Additional technology buildings unlock more unit types here."
    of LumberMillBuilding:
      "Receives harvested wood, unlocks military technology and researches Keenflight Arrows."
    of TowerBuilding:
      "A defensive foundation that cannot attack until upgraded. Choose one permanent weapon: a fast Guard Tower or a long-range Cannon Tower."
    of StablesBuilding:
      "Unlocks Riders at the Barracks together with a Blacksmith. This building does not train units itself."
    of ChurchBuilding:
      "Trains Necrolytes and Warlocks and researches their spells. Each caster has three spells; researching one unlocks it only for that caster type."
    of BlacksmithBuilding:
      "Unlocks advanced Barracks troops together with their other required buildings. Select it and open Upgrades to research Tempered Edges or Runed Plating."
    of GoldMineBuilding:
      "A neutral source of gold. Workers carry mined gold to the Town Hall."
  result.rows = @[
    ("Gold", $stats.gold),
    ("Wood", $stats.wood),
    ("Build time", tooltipSeconds(stats.buildTicks)),
    ("Health", $stats.hp & " HP"),
    ("Footprint", $stats.footprint.width & " x " & $stats.footprint.depth & " tiles"),
    ("Sight", $stats.sightTiles & " tiles")
  ]
  result.requirements = requirementsText(stats.requires, player)
  if stats.foodProvided > 0:
    result.rows.add ("Food capacity", "+" & $stats.foodProvided)
  var dropOff: seq[string]
  if stats.dropOffGold: dropOff.add "Gold"
  if stats.dropOffWood: dropOff.add "Wood"
  if dropOff.len > 0:
    result.rows.add ("Drop-off", dropOff.join(" + "))
  if stats.damage > 0:
    result.rows.add ("Damage", $stats.damage)
    result.rows.add ("Attack interval", tooltipSeconds(stats.cooldownTicks))
    result.rows.add ("Attack range", $stats.rangeTiles & " tiles")
  elif kind == TowerBuilding:
    result.rows.add ("Base armor", $towerUpgradeStats(NoTowerUpgrade).armor)
    result.rows.add ("Shield bonuses", "+" & $ResearchArmorPerTier & " / +" &
      $(ResearchArmorPerTier * BuildingArmorLevels))
    result.rows.add ("Weapon", "Upgrade required")
  var trains, unlocks: seq[string]
  for unit in UnitKind:
    let unitStats = unitOf(player, unit)
    if unit.isTrainable and unitStats.trainedAt == kind:
      trains.add UnitNames[unit]
    if kind in unitStats.requires:
      unlocks.add UnitNames[unit]
  for other in TownHallBuilding .. BuildableHigh:
    if kind in BuildingTable[other].requires:
      unlocks.add tooltipBuildingName(other, player)
  for research in ResearchKind:
    if researchBuilding(research) == kind:
      unlocks.add researchName(research)
  for upgrade in GuardTowerUpgrade .. CannonTowerUpgrade:
    if kind == TowerBuilding or kind in towerUpgradeStats(upgrade).requires:
      unlocks.add towerUpgradeName(upgrade)
  result.production = if trains.len > 0: trains.join(", ") else: "None"
  result.unlocks = if unlocks.len > 0: unlocks.join(", ") else: "None"

proc towerUpgradeDetails*(kind: TowerUpgrade,
    player = LightPlayer): DetailTooltip =
  ## Weapon prices and timing come from the same table as the simulation.
  let stats = towerUpgradeStats(kind)
  result.title = towerUpgradeName(kind)
  result.subtitle = "Exclusive tower upgrade"
  result.description = case kind
    of NoTowerUpgrade:
      "An unarmed defensive foundation. Choose Guard Tower or Cannon Tower to enable attacks."
    of GuardTowerUpgrade:
      "A fast defensive weapon. Enemy armor reduces basic damage; piercing ignores armor. Each hit rolls half to full damage after armor. This choice is permanent when complete; canceling gives no refund."
    of CannonTowerUpgrade:
      "A slow siege weapon with a minimum range. Each hit rolls half to full damage after enemy armor. Adjacent enemies take one third of their armor-adjusted damage roll. This choice is permanent when complete; canceling gives no refund."
  result.rows = @[
    ("Gold", $stats.gold),
    ("Wood", $stats.wood),
    ("Upgrade time", tooltipSeconds(stats.ticks)),
    ("Health", $stats.hp & " HP"),
    ("Base armor", $stats.armor),
    ("Shield bonuses", "+" & $ResearchArmorPerTier & " / +" &
      $(ResearchArmorPerTier * BuildingArmorLevels)),
    ("Basic damage", $stats.basic),
    ("Piercing damage", $stats.piercing),
    ("Damage vs 0 armor", $((stats.damage + 1) div 2) & "-" & $stats.damage),
    ("Attack interval", tooltipSeconds(stats.cooldownTicks)),
    ("Attack range", $stats.rangeTiles & " tiles")
  ]
  if stats.minRangeTiles > 0:
    result.rows.add ("Minimum range", $stats.minRangeTiles & " tiles")
  if stats.splashDivisor > 0:
    result.rows.add ("Adjacent splash", "1/" & $stats.splashDivisor &
      " damage; max " & $stats.splash)
  result.requirements = "Completed, idle, unupgraded Tower"
  if stats.requires != {}:
    result.requirements.add "; " & requirementsText(stats.requires, player)
  result.production = "Selected Tower"

proc unitDetails*(kind: UnitKind, player = LightPlayer): DetailTooltip =
  ## Unit stats use the same base values as training and combat.
  let stats = unitOf(player, kind)
  result.title = UnitNames[kind]
  result.subtitle = if kind.isTrainable: "Trainable unit" else: "Summoned unit"
  result.description =
    case kind
    of PeonUnit:
      "Mines gold, chops wood, constructs and repairs buildings. Can fight with a weak melee attack when ordered; otherwise flees when hurt. Carries resources more slowly. Delivers gold to Town Halls and wood to Town Halls or Lumber Mills."
    of SoldierUnit:
      "A frontline melee fighter. Body contact and melee hits slow enemy Riders' movement and attack rate for " &
        tooltipSeconds(SoldierContactSlowTicks) & ". Basic damage is reduced by enemy armor; piercing damage ignores armor."
    of ArcherUnit:
      "A ranged fighter whose piercing attacks ignore armor. Keep behind tougher troops."
    of MageUnit:
      "Uses the Warlock spellbook: Spiders, Poison Cloud and Daemon. Research each spell at a Sanctum. Attacks and spells spend its regenerating mana."
    of KnightUnit:
      "An armored Rider on a giant lizard who thrusts a long spear at nearby enemies. Basic damage is reduced by enemy armor; piercing damage ignores armor."
    of CatapultUnit:
      let diameter = number(2 * CatapultSplashRadius.toFloat64)
      "A wheeled catapult with basic damage reduced by armor. Piercing splash hits friendly and enemy units and hostile structures in a circle " &
        diameter & " tiles across. Fires from 4 to 8 tiles away. Automatic fire waits for friendlies to clear the circle. Explicit targets and Attack Ground allow risky shots. Hold Fire allows manual shots only."
    of ClericUnit:
      "Uses Raise Dead, Dark Vision and Flesh Bind, researched at a Sanctum. Auto Heal and Auto Raise start on and can be toggled off. Once researched, they heal nearby friendly units and raise nearby visible corpses without interrupting orders. Healing takes priority; raising spends 70 mana per corpse from the mana left."
    of SummonUnit:
      "A powerful Daemon created by a Warlock's researched spell. It consumes no food and is not trained at a building. Its magic decays, followed by its health."
    of SkeletonUnit:
      "A dead warrior raised by a Necrolyte. It consumes no food and cannot be trained. Its magic decays, followed by its health."
    of SpiderUnit:
      "A Spider summoned by a Warlock. It consumes no food and cannot be trained. Its magic decays, followed by its health."
  result.rows = @[
    ("Food used", $stats.food), ("Health", $stats.hp & " HP"),
    ("Armor", combatStatLabel(stats.armorTenths)),
    ("Sight", $stats.sightTiles & " tiles"),
    ("Move speed", number(toFloat32(passiveMoveSpeed(player, kind,
      default(array[ResearchKind, int32]))).float * TickRate.float) & " tiles/s")
  ]
  if kind.isTrainable:
    result.rows.insert(("Train time", tooltipSeconds(stats.trainTicks)), 0)
    result.rows.insert(("Wood", $stats.wood), 0)
    result.rows.insert(("Gold", $stats.gold), 0)
  else:
    let spell = case kind
      of SkeletonUnit: RaiseDeadSpell
      of SpiderUnit: SpidersSpell
      else: DaemonSpell
    result.rows.insert(("Creation", spellName(spell) & " spell"), 0)
    result.rows.insert(("Mana per creature", $spellMana(spell)), 1)
  if stats.basicTenths > 0 or stats.piercingTenths > 0:
    result.rows.add ("Basic damage", combatStatLabel(stats.basicTenths))
    result.rows.add ("Piercing damage", combatStatLabel(stats.piercingTenths))
    result.rows.add ("Attack interval", tooltipSeconds(stats.cooldownTicks))
    if kind == SoldierUnit:
      result.rows.add ("Unit attack range", number(SoldierSwordReach.toFloat64) & " tiles")
    else:
      result.rows.add ("Attack range", $stats.rangeTiles & " tiles")
    result.rows.add ("Miss chance", $stats.missPercent & "%")
  if kind in {ClericUnit, MageUnit}:
    result.rows.add ("Mana pool", $CasterMaxMana)
    result.rows.add ("Starting mana", $CasterStartingMana)
    result.rows.add ("Attack mana", $CasterAttackManaCost)
    result.rows.add ("Mana regen", "1 per " & tooltipSeconds(casterManaRegenInterval(kind)))
  if stats.splash > 0: result.rows.add ("Splash damage", $stats.splash)
  if kind == CatapultUnit:
    result.rows.add ("Minimum range", $CatapultMinRangeTiles & " tiles")
  if kind == PeonUnit:
    result.rows.add ("Combat", "Weak melee; explicit orders only")
    result.rows.add ("Carrying speed", number(toFloat32(passiveMoveSpeed(
      player, kind, default(array[ResearchKind, int32]), carrying = true)).float *
      TickRate.float) & " tiles/s")
    result.rows.add ("Gold per trip", $GoldPerTrip)
    result.rows.add ("Wood per trip", $WoodPerTrip)
    result.rows.add ("Repair", "Up to " & $WorkerRepairHp & " HP for " &
      $WorkerRepairGold & " gold + " & $WorkerRepairWood & " wood")
  if kind.isTrainable:
    result.production = tooltipBuildingName(stats.trainedAt, player)
    result.requirements = requirementsText(stats.requires, player)
  else:
    let spell = case kind
      of SkeletonUnit: RaiseDeadSpell
      of SpiderUnit: SpidersSpell
      else: DaemonSpell
    result.production = UnitNames[spellCaster(spell)] & " spell"
    result.requirements = "Research " & researchName(spellResearch(spell))

proc spellDetails*(kind: SpellKind, player = LightPlayer): DetailTooltip =
  ## Describes the caster spellbooks available to every player.
  let stats = spellStats(kind)
  result.title = spellName(kind)
  result.subtitle = UnitNames[stats.caster] & " spell"
  result.description = case kind
    of RaiseDeadSpell:
      "Raises up to three nearby visible, mature corpses as Skeletons. Mana is paid separately for each corpse successfully raised. Auto Raise starts on and can be toggled off; it raises nearby corpses without following them or interrupting orders. Auto Heal uses mana first."
    of DarkVisionSpell:
      "Reveals a small area anywhere on the map. Select this spell, then choose the ground to inspect."
    of FleshBindSpell:
      "Mends a friendly unit, including the caster, using mana for each HP restored. Select a visible injured unit in range. Auto Heal starts on and casts this spell nearby without interrupting orders; it can be toggled off."
    of SpidersSpell:
      "Summons up to four Spiders beside the caster, spending mana for each creature that can be placed."
    of PoisonCloudSpell:
      "Creates a lingering poisonous cloud at a ground target in range. Units and buildings in the cloud take damage, including your own."
    of DaemonSpell:
      "Summons one Daemon beside the caster. It requires no gold, wood, food or building production time."
  result.rows = @[("Mana", $stats.mana)]
  if kind == RaiseDeadSpell:
    result.rows[0].label = "Mana per corpse"
    result.rows.add ("1 / 2 / 3 corpses", $stats.mana & " / " &
      $(stats.mana * 2) & " / " & $(stats.mana * 3) & " mana")
  elif kind == SpidersSpell:
    result.rows[0].label = "Mana per creature"
  elif kind == FleshBindSpell:
    result.rows[0] = ("Mana per HP", combatStatLabel(FleshBindManaPerHpTenths))
    result.rows.add ("Mana rounding", "Round up to whole mana")
    result.rows.add ("Healing", "Up to " & $FleshBindMaxHeal & " HP per cast")
    result.rows.add ("Caster cooldown", tooltipSeconds(FleshBindCooldownTicks))
    result.rows.add ("Target cooldown", tooltipSeconds(FleshBindTargetCooldownTicks))
  elif kind == PoisonCloudSpell:
    result.rows.add ("Cooldown", tooltipSeconds(PoisonCloudCooldownTicks))
  if kind != FleshBindSpell:
    result.rows.add ("Cast time", tooltipSeconds(SpellWindupTicks))
  if kind == DarkVisionSpell:
    result.rows.add ("Range", "Anywhere on the map")
  elif kind == RaiseDeadSpell:
    result.rows.add ("Target", "Corpses within " & $stats.rangeTiles & " tiles")
  elif kind in {SpidersSpell, DaemonSpell}:
    result.rows.add ("Target", "Around the caster")
  else:
    result.rows.add ("Range", $stats.rangeTiles & " tiles")
  result.requirements = "Research " & researchName(stats.research) & " at " &
    tooltipBuildingName(researchBuilding(stats.research), player)
  result.production = UnitNames[stats.caster]


type TooltipPlacement* = object
  panel*: GameUiPanel
  scale*: float32

proc placeTooltip*(anchor: GameUiPanel, viewport, naturalSize: Vec2,
    avoid = GameUiPanel()): TooltipPlacement =
  ## Layout-space inputs: do NOT multiply by uiScale or use framebuffer pixels.
  ## Fit the card in the largest space clear of the command panel.
  const Margin = 8.0'f
  const Gap = 10.0'f
  let
    available = max(viewport - vec2(2 * Margin), vec2(0))
    low = vec2(Margin)
    high = low + available
    obstacle = if avoid.size == vec2(0): anchor else: avoid
    before = clamp(obstacle.origin - vec2(Gap), low, high)
    after = clamp(obstacle.origin + obstacle.size + vec2(Gap), low, high)
  if min(available.x, available.y) <= 0 or min(naturalSize.x, naturalSize.y) <= 0:
    return
  let spaces = [
    (low, vec2(high.x, before.y)),
    (low, vec2(before.x, high.y)),
    (vec2(low.x, after.y), high),
    (vec2(after.x, low.y), high)
  ]
  for side, (start, finish) in spaces:
    let room = finish - start
    let scale = min(1.0'f, min(room.x / naturalSize.x, room.y / naturalSize.y))
    if scale <= result.scale:
      continue
    let
      size = naturalSize * scale
      x = anchor.origin.x + (anchor.size.x - size.x) / 2
      y = anchor.origin.y
      at = case side
        of 0: vec2(x, finish.y - size.y)
        of 1: vec2(finish.x - size.x, y)
        of 2: vec2(x, start.y)
        else: vec2(start.x, y)
    result = TooltipPlacement(scale: scale,
      panel: GameUiPanel(origin: clamp(at, start, max(start, finish - size)),
        size: size))

proc wrapTooltipText*(text: string, width: float32,
    measure: proc(text: string): float32 {.closure.}): seq[string] =
  ## Wrap complete words using the actual atlas font's measured advances.
  var line: string
  for word in strutils.splitWhitespace(text):
    let candidate = if line.len > 0: line & " " & word else: word
    if line.len > 0 and measure(candidate) > width:
      result.add line
      line = word
    else:
      line = candidate
  if line.len > 0: result.add line

proc drawCommandTooltip*(sk: Silky, state: var TooltipHover,
    target: TooltipTarget, anchor: GameUiPanel, viewport: Vec2,
    now: float64, icon = "", tint = rgbx(255, 255, 255, 255),
    details = DetailTooltip(), avoid = GameUiPanel()): bool =
  ## Call once after the HUD, even when target == NoTooltipTarget (empty tab,
  ## off-slot, covered by a menu). `now` is wall/monotonic seconds, NOT match
  ## ticks. `anchor`, `viewport` and sk.mousePos are all layout-space values.
  ## `icon` is the same atlas key used for the hovered slot; tint is its team
  ## color without the unavailable-action dimming. Returns whether drawn.
  # Test the PREVIOUS final fitted panel before clearing anything or adopting
  # a covered anchor. Retain content, icon, tint AND anchor while over the card.
  let retain = state.tooltipContains(sk.mousePos) and
    now >= state.lastTime
  if retain:
    state.lastTime = now
  else:
    state.visible = false
    state.panel = GameUiPanel()
    if not state.updateTooltipHover(target, anchor, sk.mousePos, now):
      return false
    state.card =
      if details.title.len > 0: details
      elif target.kind == BuildingCommandTooltip: buildingDetails(target.building, target.player)
      elif target.kind == TowerUpgradeCommandTooltip:
        towerUpgradeDetails(target.towerUpgrade, target.player)
      else: unitDetails(target.unit, target.player)
    state.icon = icon
    state.tint = tint
  let
    card = state.card
    target = state.target
    anchor = state.anchor
    icon = state.icon
    tint = state.tint
  const
    Width = 420'f32
    TextWidth = Width - 32
    Gold = rgbx(247, 221, 143, 255)
    White = rgbx(236, 238, 244, 255)
    Muted = rgbx(166, 174, 190, 255)
    Warning = rgbx(255, 119, 109, 255)
  let
    lineHeight = max(16'f32, sk.getTextSize("Small", "Ag").y)
    rowHeight = lineHeight * 2 + 6
    rowCount = (card.rows.len + 1) div 2
    statsHeight = rowCount.float32 * rowHeight
  proc measure(text: string): float32 = sk.getTextSize("Small", text).x
  var sections: seq[tuple[text: string, gold: bool]]
  for line in wrapTooltipText(card.description, TextWidth, measure):
    sections.add (line, false)
  sections.add ("", false)
  for line in wrapTooltipText("Requires: " & card.requirements, TextWidth, measure):
    sections.add (line, true)
  let productionLabel = if target.kind == BuildingCommandTooltip: "Trains: "
    elif target.kind == ResearchCommandTooltip: "Research at: "
    elif target.kind == TowerUpgradeCommandTooltip: "Upgrade at: "
    else: "Trained at: "
  for line in wrapTooltipText(productionLabel & card.production, TextWidth, measure):
    sections.add (line, true)
  if card.unlocks.len > 0 and card.unlocks != "None":
    for line in wrapTooltipText("Unlocks: " & card.unlocks &
        " (other requirements may apply)", TextWidth, measure):
      sections.add (line, true)
  let
    naturalSize = vec2(Width, 112 + statsHeight + 18 + sections.len.float32 * lineHeight + 16)
    placement = placeTooltip(anchor, viewport, naturalSize, avoid)
  if placement.scale <= 0:
    state.clearTooltip()
    return false
  state.panel = placement.panel
  # Keep the final translation on the framebuffer grid for native glyphs.
  if placement.scale == 1:
    let pixels = state.panel.origin * sk.uiScale
    state.panel.origin = vec2(round(pixels.x), round(pixels.y)) / sk.uiScale
  state.visible = true
  # Draw in unscaled card coordinates then transform just its vertex span.
  # uiScale remains untouched; Silky applies HUD scaling once at endUi.
  sk.pushLayer(PopupsLayer)
  sk.pushRawClipRect(rect(vec2(0), naturalSize))
  let mark = sk.vertexMark()
  sk.draw9Patch("tooltip.9patch", sk.theme.tooltipPatch, vec2(0), naturalSize)
  let body = vec2(16)
  if icon.len > 0:
    sk.drawWellImage(GameUiPanel(origin: body, size: vec2(64)), icon,
      tint, iconSize = 64)
  let title = wrapTooltipText(card.title, TextWidth - 78,
    proc(text: string): float32 = sk.getTextSize("Bold", text).x).join("\n")
  discard sk.drawText("Bold", title, body + vec2(78, 2), White,
    maxWidth = TextWidth - 78, maxHeight = 48)
  sk.drawLabel(card.subtitle, body + vec2(78, 50), vec2(TextWidth - 78, 22), Gold, "Small")
  for i, row in card.rows:
    let at = body + vec2((i mod 2).float32 * (TextWidth / 2),
      96 + (i div 2).float32 * rowHeight)
    let warning = i in card.warningRows
    sk.drawLabel(row.label, at, vec2(TextWidth / 2 - 8, lineHeight),
      if warning: Warning else: Muted, "Small")
    sk.drawLabel(row.value, at + vec2(0, lineHeight),
      vec2(TextWidth / 2 - 8, lineHeight), if warning: Warning else: White, "Small")
  let sectionTop = body + vec2(0, 96 + statsHeight + 8)
  sk.drawRect(sectionTop, vec2(TextWidth, 1), rgbx(96, 90, 68, 255))
  for i, line in sections:
    sk.drawLabel(line.text, sectionTop + vec2(0, 10 + i.float32 * lineHeight),
      vec2(TextWidth, lineHeight), if line.gold: Gold else: White, "Small")
  for i in mark ..< sk.drawer.layers[PopupsLayer].len:
    template vertex: untyped = sk.drawer.layers[PopupsLayer][i]
    vertex.pos = state.panel.origin + vertex.pos * placement.scale
    vertex.clipPos = state.panel.origin + vertex.clipPos * placement.scale
    vertex.clipSize *= placement.scale
  sk.popClipRect()
  sk.popLayer()
  true

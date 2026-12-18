## Research command presentation only. Values come from authoritative helpers;
## this module neither changes a world nor submits commands.
import std/strutils
import chroma, pixie, silky, vmath, fixxy
import polyworld/[chrome, gameuis]
import assets, content, sim, tooltips, passiveresearch

const TemporaryResearchIcons*: array[ResearchKind, string] = [
  "bow", "attack", "armor", "speed_1x", "skull", "vision",
  "lvd_flesh_bind", "bow", "poison", "fire"]

type
  ResearchCard* = object
    name*, icon*, reason*: string
    level*, targetLevel*: int32
    maxLevel*: int32 = MaxResearchLevel
    gold*, wood*, ticks*, ticksRemaining*: int32
    active*, queued*, allowed*: bool
  UnitUpgradeBadge* = object
    kind*: ResearchKind
    name*, icon*, tierLabel*: string
    level*, maxLevel*: int32

proc researchIconKey*(kind: ResearchKind, tier: int32): string =
  ## Keeps colored research art distinct from action glyphs in the same atlas.
  "lvd_research_" & $kind.ord & "_" & $tier

proc paintSpider(icon: Image) =
  ## Places a legible eight-legged silhouette in the glowing eclipse.
  let
    legs = "M 61 66 L 43 48 L 30 48 L 22 59 M 60 69 L 38 60 L 28 67 L 24 78 " &
      "M 59 73 L 38 73 L 31 83 L 31 96 M 60 77 L 46 84 L 44 98 L 47 107 " &
      "M 67 66 L 85 48 L 98 48 L 106 59 M 68 69 L 90 60 L 100 67 L 104 78 " &
      "M 69 73 L 90 73 L 97 83 L 97 96 M 68 77 L 82 84 L 84 98 L 81 107"
    shell = newPath()
    highlight = newPath()
  shell.ellipse(64, 58, 15, 21)
  shell.ellipse(64, 77, 11, 10)
  highlight.ellipse(61, 52, 6, 10)
  icon.strokePath(legs, color(0.11, 0.02, 0.22), strokeWidth = 7,
    lineCap = RoundCap, lineJoin = RoundJoin)
  icon.strokePath(legs, color(0.78, 0.52, 1), strokeWidth = 3,
    lineCap = RoundCap, lineJoin = RoundJoin)
  icon.fillPath(shell, color(0.35, 0.14, 0.62))
  icon.strokePath(shell, color(0.89, 0.71, 1), strokeWidth = 2)
  icon.fillPath(highlight, color(0.65, 0.35, 0.94))

proc fleshBindIcon*(): Image =
  ## Shares one healing glyph across research, casting and the auto-heal toggle.
  result = newImage(128, 128)
  let healingCross = parsePath(
    "M 51 25 L 77 25 L 77 51 L 103 51 L 103 77 L 77 77 " &
    "L 77 103 L 51 103 L 51 77 L 25 77 L 25 51 L 51 51 Z")
  result.strokePath(healingCross, color(0.09, 0.20, 0.13), strokeWidth = 9)
  result.fillPath(healingCross, color(0.57, 0.88, 0.67))

proc addResearchIcons*(builder: AtlasBuilder) =
  ## Packs a separate illustrated icon for every available tier.
  for kind in ResearchKind:
    for tier in 1'i32 .. researchMaxLevel(kind):
      let icon =
        if kind == FleshBindResearch: fleshBindIcon()
        else: readImage(researchIconPath(kind, tier)).resize(128, 128)
      if kind == SpidersResearch:
        icon.paintSpider()
      if not builder.addImage(researchIconKey(kind, tier), icon):
        raise newException(ValueError, "The UI atlas is too small for research icons.")

proc researchTitle*(card: ResearchCard): string =
  if card.maxLevel == 1: return card.name
  let target = if card.targetLevel > 0: card.targetLevel
    else: min(card.level + 1, card.maxLevel)
  let numeral = case target
    of 1: "I"
    of 2: "II"
    of 3: "III"
    else: $target
  card.name & " " & numeral

proc researchEnabled*(card: ResearchCard): bool =
  card.allowed and card.level < card.maxLevel and not card.active and not card.queued

proc researchStatus*(card: ResearchCard): string =
  if card.level >= card.maxLevel:
    if card.maxLevel == 1: "LEARNED" else: "MAX LEVEL"
  elif card.queued: "QUEUED"
  elif card.active: "RESEARCHING"
  elif card.reason.len > 0: card.reason
  else: "RESEARCH"

proc researchProgress*(card: ResearchCard): float32 =
  if card.active and card.ticks > 0:
    clamp(1'f32 - card.ticksRemaining.float32 / card.ticks.float32, 0'f32, 1'f32)
  else: 0'f32

proc seconds(ticks, tickRate: int32): string =
  var text = formatFloat(max(0, ticks).float / max(1, tickRate).float, ffDecimal, 1)
  if text.endsWith(".0"): text.setLen(text.len - 2)
  text & "s"

proc researchCost*(card: ResearchCard, tickRate: int32): string =
  $card.gold & "g  " & $card.wood & "w  " & seconds(card.ticks, tickRate)

proc researchTiming*(card: ResearchCard, tickRate: int32): string =
  if card.active: seconds(card.ticksRemaining, tickRate) & " left"
  elif card.level >= card.maxLevel: "Complete"
  else: seconds(card.ticks, tickRate)

proc researchKinds*(w: World, player, buildingId: int32): seq[ResearchKind] =
  ## Never silently redirect research to another producer.
  let building = w.productionSite(buildingId)
  if building.id == NoEntity or building.owner != player or
      building.hp <= 0 or building.state == BuildingDying: return
  for kind in ResearchKind:
    if researchBuilding(kind) == building.kind: result.add kind

proc researchCard*(w: World, player, buildingId: int32,
    kind: ResearchKind, deferred = false): ResearchCard =
  result.name = researchName(kind)
  result.level = w.researchLevel(player, kind)
  result.maxLevel = researchMaxLevel(kind)
  let next = w.nextResearchLevel(player, kind, deferred)
  result.targetLevel = if next > 0: next else: min(result.level + 1, result.maxLevel)
  result.icon = researchIconKey(kind, result.targetLevel)
  let cost = researchStats(kind, result.targetLevel)
  result.gold = cost.gold
  result.wood = cost.wood
  result.ticks = cost.ticks
  result.allowed = w.canResearch(player, buildingId, kind, deferred)
  let building = w.productionSite(buildingId)
  if building.id == NoEntity or building.owner != player:
    result.reason = "Select your " & tooltipBuildingName(researchBuilding(kind), player)
    return
  if deferred:
    if result.allowed:
      result.reason = "Queue research"
    elif next == 0 and result.level < result.maxLevel:
      result.queued = true
    elif building.queuedProductionCount() >= QueueSlots:
      result.reason = "Queue full"
    return
  if building.state != BuildingComplete:
    result.reason = "Shift-click to queue"
  elif building.researchTicks > 0 and building.researchKind == kind:
    result.active = true
    result.targetLevel = building.researchLevel
    result.icon = researchIconKey(kind, result.targetLevel)
    result.ticks = building.researchTotal
    result.ticksRemaining = building.researchTicks
  elif w.researchInProgress(player, kind):
    result.reason = "Researching elsewhere"
  elif next == 0 and result.level < result.maxLevel:
    result.queued = true
  elif building.researchTicks > 0 or building.queueLength > 0:
    result.reason = "Building busy"
  elif not w.techMet(player, BuildingTable[building.kind].requires):
    result.reason = "Missing prerequisites"
  elif not result.allowed and result.level < result.maxLevel:
    result.reason = "Need resources"

proc researchQueueCard*(w: World, buildingId: int32): ResearchCard =
  ## Shows the selected producer's active tier, including visible inspection.
  let index = w.buildingIndex(buildingId)
  if index < 0: return
  let building = w.buildings[index]
  if building.owner < 0 or building.owner >= w.players.len or
    building.hp <= 0 or building.state != BuildingComplete or
    building.researchTicks <= 0:
      return
  result = w.researchCard(building.owner, buildingId, building.researchKind)
  result.level = clamp(building.researchLevel - 1, 0, result.maxLevel - 1)
  result.targetLevel = building.researchLevel
  result.icon = researchIconKey(building.researchKind, result.level + 1)

proc researchDetails*(kind: ResearchKind, player: int32, card: ResearchCard,
    temporaryIcon: bool): DetailTooltip =
  result.title = card.researchTitle
  result.subtitle =
    if card.maxLevel == 1: "Spell research"
    elif temporaryIcon: "Passive research - Temporary icon"
    else: "Passive research"
  result.description = case kind
    of KeenflightArrows:
      "Archers gain +" & $ArcherDamagePerTier & " piercing damage per tier (+" &
        $(2 * ArcherDamagePerTier) & " at II)."
    of TemperedEdges:
      let soldierBonus = combatStatLabel(2 * ResearchDamagePerTier * CombatStatScale +
        SoldierTemperedEdgesTierTwoBonusTenths)
      "Soldiers gain +2 basic damage at tier I and +" & soldierBonus &
        " total at tier II. Riders, Necrolytes and Warlocks gain +2 basic damage per tier (+4 at II)."
    of RunedPlating:
      "Units and owned buildings gain +2 armor per tier, up to +4 at tier II. Includes workers, casters, siege and summons; neutral gold mines receive no bonus."
    of WindrunnerTraining:
      var speeds: array[3, string]
      for level in 0 .. 2:
        var levels: array[ResearchKind, int32]
        levels[WindrunnerTraining] = level.int32
        let speed = toFloat64(passiveMoveSpeed(player, KnightUnit, levels)) *
          TickRate.float64
        speeds[level] = formatFloat(speed, ffDecimal, 2)
      "Rider top speed is " & speeds[0] & " tiles/s before research, " &
        speeds[1] & " at tier I and " & speeds[2] &
        " at tier II. Acceleration and braking rates stay the same."
    of RaiseDeadResearch:
      "Necrolytes learn Raise Dead: animate nearby visible, mature corpses as Skeletons for " &
        $spellMana(RaiseDeadSpell) & " mana per corpse. Auto Raise starts on and can be toggled off. It preserves orders and uses mana remaining after Auto Heal."
    of DarkVisionResearch:
      "Necrolytes learn Dark Vision: reveal a distant area for 50 mana."
    of FleshBindResearch:
      "Flesh Bind heals a nearby friendly unit for up to " &
        $FleshBindMaxHeal & " HP at " & combatStatLabel(FleshBindManaPerHpTenths) &
        " mana per HP (rounded up per cast). Necrolytes wait " &
        tooltipSeconds(FleshBindCooldownTicks) & " between casts. Each unit can receive " &
        "one heal every " & tooltipSeconds(FleshBindTargetCooldownTicks) &
        ". Auto Heal starts on and can be toggled off."
    of SpidersResearch:
      "Warlocks learn to summon up to four Spiders for 60 mana each. Summons use no food."
    of PoisonCloudResearch:
      "Warlocks learn to cast Poison Cloud for 50 mana. Each Warlock has a " &
        tooltipSeconds(PoisonCloudCooldownTicks) & " cooldown between clouds."
    of DaemonResearch:
      "Warlocks learn to summon a Daemon for 255 mana. Daemons use no food and have no gold purchase or training timer."
  result.description.add " Applies to your existing and newly trained units. Shift-click queues research. Gold and wood are charged when it starts. Canceling active research forfeits the investment."
  result.rows = @[("Completed tier", $card.level & "/" & $card.maxLevel),
    ("Status", card.researchStatus), ("Gold", $card.gold), ("Wood", $card.wood),
    ("Research time", seconds(card.ticks, TickRate)),
    ("Remaining", card.researchTiming(TickRate))]
  var needs = "Completed owned " & tooltipBuildingName(researchBuilding(kind), player)
  for required in BuildingTable[researchBuilding(kind)].requires:
    needs.add ", " & tooltipBuildingName(required, player)
  if card.level > 0 and card.level < card.maxLevel:
    needs.add "; preceding tier " & $card.level
  result.requirements = needs & "; idle building and sufficient gold. One active research per building; same upgrade cannot run twice for a player. No campaign gates."
  result.production = tooltipBuildingName(researchBuilding(kind), player)

proc selectedResearchStats*(w: World, player: int32,
    kind: UnitKind): array[4, string] =
  let
    stats = w.unitStats(player, kind)
    basic = combatStatLabel(stats.basicTenths)
    piercing = combatStatLabel(stats.piercingTenths)
    armor = combatStatLabel(stats.armorTenths)
    speed = w.unitMoveSpeed(player, kind).int64.float64 /
      FixedOne.int64.float64 * TickRate.float64
  if kind == PeonUnit:
    let carryingSpeed = toFloat64(passiveMoveSpeed(player, kind,
      w.players[player].researchLevels, carrying = true)) * TickRate.float64
    result = ["Attack: " & basic & " basic, " & piercing & " pierce",
      "Armor: " & armor,
      "Speed: " & formatFloat(speed, ffDecimal, 2) & " tiles/s",
      "Carrying: " & formatFloat(carryingSpeed, ffDecimal, 2) & " tiles/s"]
  else:
    result = ["Basic: " & basic, "Piercing: " & piercing,
      "Armor: " & armor,
      "Speed: " & formatFloat(speed, ffDecimal, 2) & " tiles/s"]

proc selectedBuildingResearchStats*(w: World, building: Building): string =
  ## Displays the selected structure's current shield research protection.
  "Armor: " & $w.buildingArmor(building)

proc researchPanels*(panel: GameUiPanel): array[3, GameUiPanel] =
  let width = max(0'f32, (panel.size.x - 12) / 3)
  for i in 0 ..< result.len:
    result[i] = GameUiPanel(origin: panel.origin + vec2(i.float32 * (width + 6), 0),
      size: vec2(width, panel.size.y))

proc drawResearchCard*(sk: Silky, panel: GameUiPanel, card: ResearchCard,
    tickRate: int32) =
  ## Small framed technology cards evoke classic RTS menus without copying art.
  ## Icon names are supplied by the game-owned research catalog.
  let ready = card.researchEnabled
  let edge = if ready: rgbx(231, 199, 118, 255) else: rgbx(71, 76, 85, 255)
  let text = rgbx(232, 232, 224, 255)
  let gold = rgbx(243, 215, 143, 255)
  sk.drawRect(panel.origin, panel.size, edge)
  sk.drawRect(panel.origin + vec2(1), panel.size - vec2(2), rgbx(28, 30, 35, 255))
  let iconAt = panel.origin + vec2((panel.size.x - 48) / 2, 5)
  sk.drawSprite(card.icon, iconAt, vec2(48),
    if ready: rgbx(250, 236, 204, 255) else: rgbx(132, 135, 139, 255))
  # Use two centered lines rather than ellipsizing the upgrade's identity.
  let textAt = panel.origin + vec2(4, 54)
  discard sk.drawText("Small", card.researchTitle, textAt, text,
    maxWidth = panel.size.x - 8, maxHeight = 38, wordWrap = true,
    hAlign = CenterAlign)
  sk.drawLabel("Level " & $card.level & "/" & $card.maxLevel,
    panel.origin + vec2(4, 92), vec2(panel.size.x - 8, 18), gold, "Small", CenterAlign)
  let cost = if card.level >= card.maxLevel: "Complete"
    else: $card.gold & "g / " & $card.wood & "w"
  sk.drawLabel(cost, panel.origin + vec2(4, 111), vec2(panel.size.x - 8, 17), text, "Small", CenterAlign)
  sk.drawLabel(card.researchTiming(tickRate), panel.origin + vec2(4, 128),
    vec2(panel.size.x - 8, 17), text, "Small", CenterAlign)
  let statusAt = panel.origin + vec2(3, panel.size.y - 16)
  # Preserve the complete reason in the tooltip; the slot itself is compact.
  sk.drawLabel(sk.fittedLabel(card.researchStatus, panel.size.x - 6, "Small"),
    statusAt, vec2(panel.size.x - 6, 15), gold, "Small", CenterAlign)
  if card.active:
    sk.drawRect(panel.origin + vec2(2, panel.size.y - 4),
      vec2(panel.size.x - 4, 3), rgbx(42, 44, 49, 255))
    sk.drawRect(panel.origin + vec2(2, panel.size.y - 4),
      vec2((panel.size.x - 4) * card.researchProgress, 3), gold)

proc selectedUnitUpgradeBadges*(w: World, player: int32,
    kind: UnitKind): seq[UnitUpgradeBadge] =
  ## Lists the upgrade icons and completed tiers visible on a selected unit.
  for research in unitUpgradeKinds(kind):
    let
      maxLevel = researchMaxLevel(research)
      level = clamp(w.researchLevel(player, research), 0'i32, maxLevel)
      artTier = if level > 0: level else: 1'i32
      tierLabel =
        if maxLevel <= 1:
          if level > 0: "1" else: ""
        else:
          $level
    result.add UnitUpgradeBadge(
      kind: research,
      name: researchName(research),
      icon: researchIconKey(research, artTier),
      tierLabel: tierLabel,
      level: level,
      maxLevel: maxLevel
    )

proc unitUpgradeBadgePanels*(origin: Vec2, maxWidth: float32,
    count: int): seq[GameUiPanel] =
  ## Lays out compact framed upgrade badges in one horizontal row.
  if count <= 0 or maxWidth <= 0:
    return
  const Gap = 4'f32
  let
    available = max(0'f32, maxWidth - Gap * float32(count - 1))
    side = min(36'f32, max(24'f32, floor(available / float32(count))))
  result = newSeq[GameUiPanel](count)
  for i in 0 ..< count:
    result[i] = GameUiPanel(
      origin: origin + vec2(float32(i) * (side + Gap), 0'f32),
      size: vec2(side, side)
    )

proc unitUpgradeTooltip*(badge: UnitUpgradeBadge, player: int32): DetailTooltip =
  ## Explains a unit's current upgrade or spell unlock in the selection HUD.
  var card = ResearchCard(
    name: badge.name,
    icon: badge.icon,
    level: badge.level,
    targetLevel: max(1'i32, badge.level),
    maxLevel: badge.maxLevel
  )
  result = researchDetails(badge.kind, player, card, temporaryIcon = false)
  result.title =
    if badge.maxLevel == 1:
      badge.name
    elif badge.level > 0:
      badge.name & " (Tier " & $badge.level & "/" & $badge.maxLevel & ")"
    else:
      badge.name & " (Unupgraded)"
  result.subtitle =
    if badge.maxLevel == 1:
      if badge.level > 0: "Unlocked spell" else: "Spell not researched"
    else:
      "Unit upgrade"
  result.rows = @[
    ("Level",
      if badge.maxLevel == 1:
        (if badge.level > 0: "Learned" else: "Not learned")
      else:
        $badge.level & " / " & $badge.maxLevel)
  ]
  result.requirements = ""
  result.production = tooltipBuildingName(researchBuilding(badge.kind), player)

proc drawUnitUpgradeBadges*(sk: Silky, origin: Vec2, maxWidth: float32,
    badges: openArray[UnitUpgradeBadge]): seq[GameUiPanel] =
  ## Draws framed upgrade icons with tier badges under a selected unit's stats.
  result = unitUpgradeBadgePanels(origin, maxWidth, badges.len)
  for i, badge in badges:
    let
      panel = result[i]
      upgraded = badge.level > 0
      maxed = badge.level >= badge.maxLevel
      edge =
        if maxed: rgbx(255, 214, 102, 255)
        elif upgraded: rgbx(218, 184, 104, 255)
        else: rgbx(68, 74, 84, 255)
      fill =
        if upgraded: rgbx(30, 32, 38, 255)
        else: rgbx(22, 24, 29, 255)
      iconTint =
        if upgraded: rgbx(255, 255, 255, 255)
        else: rgbx(92, 98, 108, 255)
    sk.drawRect(panel.origin, panel.size, edge)
    sk.drawRect(panel.origin + vec2(1), panel.size - vec2(2), fill)
    if badge.icon in sk.atlas.entries:
      sk.drawSprite(badge.icon, panel.origin + vec2(2),
        panel.size - vec2(4), iconTint)
    if badge.tierLabel.len > 0:
      let
        pill = vec2(14, 14)
        pillOrigin = panel.origin + panel.size - pill - vec2(1)
        pillText =
          if upgraded: rgbx(255, 224, 128, 255)
          else: rgbx(150, 156, 168, 255)
      sk.drawRect(pillOrigin, pill, rgbx(14, 16, 20, 235))
      sk.drawLabel(badge.tierLabel, pillOrigin, pill, pillText, "Small", CenterAlign)

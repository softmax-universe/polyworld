import std/[os, strutils, unittest]
import fixxy, vmath
import polyworld/gameuis
import ../[assets, content, tooltips]

proc row(card: DetailTooltip, label: string): string =
  for entry in card.rows:
    if entry.label == label:
      return entry.value

suite "LvD command tooltip content":
  test "Flesh Bind distinguishes caster and target cooldowns":
    let card = spellDetails(FleshBindSpell)
    check card.row("Caster cooldown") == tooltipSeconds(FleshBindCooldownTicks)
    check card.row("Target cooldown") == "0.5s"

  test "Poison Cloud shows the cooldown for one Warlock":
    let card = spellDetails(PoisonCloudSpell)
    check card.row("Cooldown") == tooltipSeconds(PoisonCloudCooldownTicks)
    check card.row("Cast time") == tooltipSeconds(SpellWindupTicks)
    check spellDetails(FleshBindSpell).row("Cast time") == ""
    check card.row("Mana") == $spellMana(PoisonCloudSpell)

  test "every buildable structure describes authoritative costs and footprint":
    for kind in TownHallBuilding .. BuildableHigh:
      let
        card = buildingDetails(kind, LightPlayer)
        stats = BuildingTable[kind]
      check card.title.len > 0
      check card.description.len > 20
      check card.row("Gold") == $stats.gold
      check card.row("Wood") == $stats.wood
      check card.row("Health") == $stats.hp & " HP"
      check card.row("Build time") == tooltipSeconds(stats.buildTicks)
      check card.row("Footprint") == $stats.footprint.width & " x " &
        $stats.footprint.depth & " tiles"
      check card.row("Sight") == $stats.sightTiles & " tiles"
      check card.requirements.len > 0

  test "production, unlocks, supply and weapons follow content tables":
    for player in [LightPlayer, DarkPlayer]:
      for kind in TownHallBuilding .. BuildableHigh:
        let card = buildingDetails(kind, player)
        let stats = BuildingTable[kind]
        for unit in UnitKind:
          let unitStats = unitOf(player, unit)
          if unit.isTrainable and unitStats.trainedAt == kind:
            check card.production.contains(UnitNames[unit])
          if kind in unitStats.requires:
            check card.unlocks.contains(UnitNames[unit])
        for other in TownHallBuilding .. BuildableHigh:
          if kind in BuildingTable[other].requires:
            check card.unlocks.contains(tooltipBuildingName(other, player))
        if stats.foodProvided > 0:
          check card.row("Food capacity") == "+" & $stats.foodProvided
        if stats.damage > 0:
          check card.row("Damage") == $stats.damage
          check card.row("Attack interval") == tooltipSeconds(stats.cooldownTicks)
          check card.row("Attack range") == $stats.rangeTiles & " tiles"
        else:
          check card.row("Damage") == ""
        if stats.dropOffGold: check card.row("Drop-off").contains("Gold")
        if stats.dropOffWood: check card.row("Drop-off").contains("Wood")
        for required in stats.requires:
          check card.requirements.contains(tooltipBuildingName(required, player))
    check buildingDetails(StablesBuilding, DarkPlayer).title == "Lizard Den"
    for player in [LightPlayer, DarkPlayer, 7'i32]:
      check buildingDetails(ChurchBuilding, player).title == "Sanctum"
    check buildingDetails(StablesBuilding).production == "None"
    check buildingDetails(ChurchBuilding).description.contains("Necrolyte")

  test "all players see the same unit stats, training and prerequisites":
    for player in [LightPlayer, DarkPlayer, 7'i32]:
      for kind in UnitKind:
        let stats = unitOf(player, kind)
        let card = unitDetails(kind, player)
        check card == unitDetails(kind, 0)
        check card.title == UnitNames[kind]
        check card.description.len > 20
        if kind.isTrainable:
          check card.row("Gold") == $stats.gold
          check card.row("Wood") == $stats.wood
          check card.row("Train time") == tooltipSeconds(stats.trainTicks)
          check card.production == tooltipBuildingName(stats.trainedAt, player)
        else:
          check card.row("Gold") == ""
          check card.row("Train time") == ""
          check card.row("Creation").contains("spell")
          check card.row("Mana per creature").len > 0
          check card.production.contains("spell")
        check card.row("Health") == $stats.hp & " HP"
        check card.row("Armor") == combatStatLabel(stats.armorTenths)
        if kind == PeonUnit:
          check card.row("Combat") == "Weak melee; explicit orders only"
        check card.row("Basic damage") == combatStatLabel(stats.basicTenths)
        check card.row("Piercing damage") == combatStatLabel(stats.piercingTenths)
        check card.row("Attack interval") == tooltipSeconds(stats.cooldownTicks)
        if kind == SoldierUnit:
          let reach = card.row("Unit attack range").splitWhitespace()
          require reach.len == 2
          check reach[1] == "tiles"
          check abs(parseFloat(reach[0]) - SoldierSwordReach.toFloat64) < 0.005
        else:
          check card.row("Attack range") == $stats.rangeTiles & " tiles"
        check card.row("Miss chance") == $stats.missPercent & "%"
        check card.row("Food used") == $stats.food
        check card.row("Sight") == $stats.sightTiles & " tiles"
        check card.row("Move speed").endsWith(" tiles/s")
        for required in stats.requires:
          check card.requirements.contains(tooltipBuildingName(required, player))
        if stats.splash > 0:
          check card.row("Splash damage") == $stats.splash
    let necrolyte = unitDetails(ClericUnit)
    check necrolyte.title == "Necrolyte"
    for spell in ["Raise Dead", "Dark Vision", "Flesh Bind"]:
      check necrolyte.description.contains(spell)
    check unitDetails(MageUnit).description.contains("Warlock")
    for kind in [ClericUnit, MageUnit]:
      check unitDetails(kind).row("Heal") == ""
      check unitDetails(kind).row("Mana pool") == $CasterMaxMana
      check unitDetails(kind).row("Starting mana") == $CasterStartingMana
      check unitDetails(kind).row("Attack mana") == $CasterAttackManaCost
    check unitDetails(CatapultUnit).description.contains("circle 2.4 tiles across")
    check unitDetails(CatapultUnit).description.contains("structures")
    check unitDetails(CatapultUnit).description.contains("basic damage reduced by armor")
    check unitDetails(CatapultUnit).description.contains("Piercing splash")
    check unitDetails(CatapultUnit).description.contains("friendly and enemy units")
    check unitDetails(CatapultUnit).description.contains("Hold Fire")
    check unitDetails(CatapultUnit).row("Minimum range") == "4 tiles"
    check unitDetails(PeonUnit).row("Gold per trip") == $GoldPerTrip
    check unitDetails(PeonUnit).row("Wood per trip") == $WoodPerTrip

suite "LvD tooltip hover timing":
  test "one global dwell stays warm across targets and motion until empty":
    var state: TooltipHover
    let
      farm = buildingTooltipTarget(FarmBuilding, 0)
      tower = buildingTooltipTarget(TowerBuilding, 0)
      anchor = GameUiPanel(origin: vec2(100), size: vec2(72))
      mouse = vec2(110)
    check not state.updateTooltipHover(farm, anchor, mouse, 10.0)
    check not state.updateTooltipHover(farm, anchor, mouse, 10.49)
    check state.updateTooltipHover(farm, anchor, mouse, 10.5)
    check state.updateTooltipHover(farm, anchor, mouse + vec2(1, 0), 10.6)
    check state.updateTooltipHover(unitTooltipTarget(PeonUnit), anchor, mouse, 10.7)
    check state.updateTooltipHover(TooltipTarget(kind: ResearchCommandTooltip,
      research: KeenflightArrows, producer: 42), anchor, mouse, 10.8)
    check state.updateTooltipHover(farm, anchor, mouse + vec2(1, 0), 11.1)
    check state.updateTooltipHover(tower, anchor, mouse + vec2(1, 0), 11.2)
    check state.updateTooltipHover(tower, anchor, mouse + vec2(1, 0), 11.7)
    check not state.updateTooltipHover(NoTooltipTarget, anchor, mouse, 11.8)
    check not state.updateTooltipHover(tower, anchor, mouse, 11.9)
    check not state.updateTooltipHover(tower, anchor, mouse, 2.0)
    check state.updateTooltipHover(tower, anchor, mouse, 2.5)
    check not state.updateTooltipHover(tower, anchor, vec2(0), 3.0)
    check not state.updateTooltipHover(tower, anchor, mouse, 3.1)
    check not state.updateTooltipHover(buildingTooltipTarget(TowerBuilding, 1), anchor, mouse, 4.0)
    check not state.updateTooltipHover(unitTooltipTarget(PeonUnit, 1), anchor, mouse, 4.1)
    let shifted = GameUiPanel(origin: vec2(99), size: vec2(72))
    check not state.updateTooltipHover(unitTooltipTarget(PeonUnit, 1), shifted, mouse, 5.0)
    check state.updateTooltipHover(unitTooltipTarget(PeonUnit, 1), shifted, mouse, 5.5)
    # A long frame isn't a non-tooltip region or a lifecycle event.
    check state.updateTooltipHover(unitTooltipTarget(PeonUnit, 1), shifted, mouse, 8.0)
    check state.updateTooltipHover(unitTooltipTarget(PeonUnit, 1), shifted, mouse, 8.5)

  test "cold motion inside one anchor preserves dwell; another target restarts it":
    var state: TooltipHover
    let anchor = GameUiPanel(origin: vec2(100), size: vec2(72))
    let a = buildingTooltipTarget(FarmBuilding)
    let b = unitTooltipTarget(PeonUnit)
    check not state.updateTooltipHover(a, anchor, vec2(110), 0)
    check not state.updateTooltipHover(a, anchor, vec2(120), 0.4)
    check state.updateTooltipHover(a, anchor, vec2(130), 0.5)
    state.clearTooltip()
    check not state.updateTooltipHover(a, anchor, vec2(110), 1)
    check not state.updateTooltipHover(b, anchor, vec2(110), 1.4)
    check not state.updateTooltipHover(b, anchor, vec2(120), 1.5)
    check state.updateTooltipHover(b, anchor, vec2(130), 1.91)

suite "LvD tooltip viewport placement":
  test "cards fit scaled viewports and prefer above bottom-right slots":
    for viewport in [vec2(1920, 1080), vec2(960, 540), vec2(480, 270), vec2(240, 135)]:
      let anchor = GameUiPanel(origin: viewport - vec2(82), size: vec2(72))
      for height in [350'f32, 550'f32, 720'f32]:
        let placement = placeTooltip(anchor, viewport, vec2(420, height))
        check placement.panel.inside(viewport)
        check placement.scale > 0
        check placement.scale <= 1
        check placement.panel.size == vec2(420, height) * placement.scale
        if height + 100 < viewport.y:
          check placement.panel.origin.y + placement.panel.size.y < anchor.origin.y
    let empty = placeTooltip(GameUiPanel(), vec2(0), vec2(420, 500))
    check empty.scale == 0

  test "word wrapping preserves all words and bounds each line":
    proc measure(text: string): float32 = text.len.float32 * 8
    let original = "Town Hall, Barracks, Lumber Mill and Blacksmith"
    let lines = wrapTooltipText(original, 112, measure)
    check lines.join(" ") == original
    for line in lines:
      check measure(line) <= 112

suite "LvD tooltip HUD integration":
  test "build and unit slots feed a single frame-ending tooltip call":
    let source = readFile(currentSourcePath().parentDir / "../ui.nim")
    check source.contains("buildingTooltipTarget(kind, player)")
    check source.contains("unitTooltipTarget(kind, player)")
    check source.contains("hoveredTarget = NoTooltipTarget")
    check source.count("sk.drawCommandTooltip(") == 1
    check source.contains("if playbackControlsVisible():")

  test "menu focus and match lifecycle explicitly clear global hover":
    let
      source = readFile(currentSourcePath().parentDir / "../graphics.nim")
      startup = source.split("hudNetwork = network\n")[1].split("  defer:")[0]
      cleanup = source.split("hudNetwork = nil\n")[1].split(
        "    window.onFrame = nil")[0]
    check startup.contains("resetHudTooltips()")
    check cleanup.contains("resetHudTooltips()")
    check source.contains("if matchMenu != HiddenMatchMenu:\n          resetHudTooltips()")
    check source.contains("if matchMenu != HiddenMatchMenu:\n        resetHudTooltips()")
    let
      focus = source.split("  window.onFocusChange = proc() =")[^1]
      lostFocus = focus.split("    if not window.focused:\n")[1].split(
        "  while ")[0]
    check lostFocus.contains("resetHudTooltips()")

when defined(tooltipRenderTest):
  import std/[math, tables, unicode]
  import pixie, silky
  import ../[skins, symbols]

  suite "LvD tooltip rendering":
    test "real themed draw is delayed and its vertices fit at every HUD scale":
      let window = newWindow("Tooltip regression", ivec2(960, 540), visible = false)
      window.makeContextCurrent()
      loadExtensions()
      let
        builder = newLvdArt(2048)
        badges = loadUnitSymbols()
      check builder.addImage(unitSymbolKey(PeonUnit), badges[PeonUnit])
      let sk = newLvdUi(window, builder)
      for scale in [0.5'f32, 1'f32, 2'f32]:
        sk.uiScale = scale
        sk.beginUi(window, window.size)
        let viewport = window.size.vec2 / scale
        let anchor = GameUiPanel(origin: viewport - vec2(82.25'f), size: vec2(72))
        sk.mousePos = anchor.origin + vec2(10)
        var state: TooltipHover
        let target = unitTooltipTarget(PeonUnit, DarkPlayer)
        check not sk.drawCommandTooltip(state, target, anchor, viewport, 10.0,
          unitSymbolKey(PeonUnit))
        check sk.drawer.layers[PopupsLayer].len == 0
        check sk.drawCommandTooltip(state, target, anchor, viewport, 10.5,
          unitSymbolKey(PeonUnit))
        check sk.drawer.layers[PopupsLayer].len > 0
        for vertex in sk.drawer.layers[PopupsLayer]:
          check vertex.pos.x >= 0
          check vertex.pos.y >= 0
          check vertex.pos.x <= viewport.x
          check vertex.pos.y <= viewport.y
        let popupVertices = sk.drawer.layers[PopupsLayer]
        var low = vec2(1e9)
        var high = vec2(-1e9)
        for vertex in popupVertices:
          low = min(low, vertex.pos)
          high = max(high, vertex.pos)
        # Previous-frame final fitted geometry must retain the same card, even
        # when a different live action is underneath the popup.
        sk.drawer.layers[PopupsLayer].setLen(0)
        sk.mousePos = (low + high) / 2
        check sk.drawCommandTooltip(state, buildingTooltipTarget(FarmBuilding),
          GameUiPanel(origin: low, size: high - low), viewport, 10.6)
        check sk.drawer.layers[PopupsLayer] == popupVertices
        sk.drawer.layers[PopupsLayer].setLen(0)
        check sk.drawCommandTooltip(state, NoTooltipTarget, GameUiPanel(), viewport, 10.7)
        check sk.drawer.layers[PopupsLayer] == popupVertices
        sk.mousePos = vec2(0)
        check not sk.drawCommandTooltip(state, NoTooltipTarget, GameUiPanel(), viewport, 10.8)
        sk.mousePos = anchor.origin + vec2(10)
        check not sk.drawCommandTooltip(state, target, anchor, viewport, 10.9)
        # The second letter of a known kerned pair must use its fractional
        # atlas variant even when the popup itself is scaled to fit.
        var sample: TooltipHover
        let
          details = DetailTooltip(title: "Kerning", description: "AV")
          font = sk.atlas.fonts["Small"]
          advance = sk.getTextSize("Small", "AV").x -
            sk.getTextSize("Small", "V").x
          rasterX = (16 + advance) * font.rasterScale
          variant = int((rasterX - floor(rasterX)) * font.subpixelSteps.float32)
        check advance < sk.getTextSize("Small", "A").x
        check variant > 0
        check not sk.drawCommandTooltip(sample, target, anchor, viewport, 20.0,
          details = details)
        check sk.drawCommandTooltip(sample, target, anchor, viewport, 20.5,
          details = details)
        var glyph: ptr LetterEntry
        require font.lookupLetter(Rune('V'), variant, glyph)
        var found = false
        for vertex in sk.drawer.layers[PopupsLayer]:
          if vertex.uv == vec2(glyph.x.float32, glyph.y.float32):
            found = true
            if sample.panel.size.x == 420:
              let pixels = vertex.pos * scale
              check abs(pixels.x - round(pixels.x)) < 0.001'f
              check abs(pixels.y - round(pixels.y)) < 0.001'f
        check found
        check sk.uiScale == scale
        check sk.currentDrawLayer == NormalLayer
        sk.endUi()
      window.close()

## Pixie posters using the game's army screenshots.
## nim c -r tools/lvd/stitch_poster.nim [docs/lvd-balance] [--tiers-only]
import std/[json, math, os, strutils, tables]
import pixie, chroma, vmath
import ../../games/light_vs_dark/content

const
  Margin = 56
  PanelGap = 24
  PanelWidth = 1106
  PanelHeader = 72
  RowHeight = 196
  GoalHeight = 164
  SkeletonHeight = 320
  Header = 196
  Footer = 112
  TierFooter = Footer + 28
  TierTwoHeader = 88
  TierTwoFooter = 28
  ArmyWidth = 388
  CenterWidth = 266

let
  background = parseHtmlColor("#0b1119")
  card = parseHtmlColor("#0e151f")
  white = parseHtmlColor("#eff3f9")
  muted = parseHtmlColor("#a4b3c8")
  gold = parseHtmlColor("#e5bf78")
  red = parseHtmlColor("#ff8290")
  redBackground = parseHtmlColor("#632332")
  green = parseHtmlColor("#8bdfb5")
  greenBackground = parseHtmlColor("#153f34")

var regular, bold: Font

type Panel = object
  name: string
  cases, goals: seq[JsonNode]
  skeletonCard: JsonNode

proc box(image: Image, x, y, width, height: int, tint: Color) =
  let ctx = newContext(image)
  ctx.fillStyle = tint
  ctx.fillRect(x.float32, y.float32, width.float32, height.float32)

proc text(image: Image, value: string, x, y, width: int, size: float32,
    tint = white, strong = false, centered = false) =
  let font = if strong: bold else: regular
  font.size = size
  font.paint.color = tint
  image.fillText(font.typeset(value, vec2(width.float32, 160),
    hAlign = if centered: CenterAlign else: LeftAlign),
    translate(vec2(x.float32, y.float32)))

proc whole(n: int): string =
  let raw = $n
  for i, ch in raw:
    if i > 0 and (raw.len - i) mod 3 == 0: result.add ','
    result.add ch

proc armyLabel(army: JsonNode): string =
  result = army["description"].getStr.replace(" → ", ": ")
  if army.hasKey("levels"):
    for kind, level in army["levels"]:
      let short = case kind
        of "TemperedEdges", "KeenflightArrows": "W"
        of "RunedPlating": "A"
        of "WindrunnerTraining": "S"
        else: ""
      if short.len > 0: result.add " " & short & $level.getInt
  elif army.hasKey("upgrade"):
    result.add " U" & $army["upgrade"].getInt

proc armyCard(image: Image, army: JsonNode, x, y: int, root: string, budgetMark = "") =
  image.box(x, y, ArmyWidth, RowHeight - 8, card)
  let shot = readImage(root / "armies" / army["image"].getStr)
  image.draw(shot.resize(336, 126), translate(vec2((x + 26).float32, y.float32)))
  image.text(army.armyLabel, x + 16, y + 124, ArmyWidth - 32, 24, strong = true)
  var price = whole(army["gold"].getInt) & "g  " & whole(army["wood"].getInt) & "w"
  if army["kind"].getStr == "Spiders": price = "summoned"
  elif army.getOrDefault("research_gold").getInt > 0: price.add " *"
  image.text(price, x + 16, y + 157, ArmyWidth - 32, 22, gold)
  if budgetMark.len > 0:
    let badgeX = x + ArmyWidth - 120
    image.text(budgetMark, badgeX, y + 112, 104, 52, gold, strong = true, centered = true)
    image.text("BUDGET", badgeX, y + 164, 104, 15, muted, strong = true, centered = true)

proc matchup(image: Image, spec: JsonNode, x, y: int, root: string, budgetMark = "") =
  let ax = x + 16
  let cx = ax + ArmyWidth + 16
  let bx = cx + CenterWidth + 16
  image.armyCard(spec["a"], ax, y, root, budgetMark)
  image.armyCard(spec["b"], bx, y, root)
  let passed = spec["passed"].getBool
  let tint = if passed: green else: red
  image.box(cx, y, CenterWidth, RowHeight - 8, if passed: greenBackground else: redBackground)
  image.box(cx, y, CenterWidth, 4, tint)
  let relation = case spec["goal"].getStr
    of "winA": "BEATS"
    of "surviveA": "LASTS 3 MIN"
    of "holdA": "HOLDS"
    else: "RESISTS"
  image.text(relation, cx + 10, y + 10, CenterWidth - 20, 22, white, centered = true)
  image.text(if passed: "PASS" else: "FAIL", cx + 10, y + 41,
    CenterWidth - 20, 36, tint, strong = true, centered = true)
  let first = spec["results"][0]
  let main = (if spec["results"].len > 1: "U0 " else: "") &
    $first["met"].getInt & "/" & $first["trials"].getInt & " ±" &
    $int(round(first["seed_sd"].getFloat * 100))
  image.text(main, cx + 10, y + 91, CenterWidth - 20, 22, centered = true)
  if spec["results"].len > 1:
    var higher: seq[string]
    for i in 1 ..< spec["results"].len:
      let r = spec["results"][i]
      higher.add "U" & $r["upgrade"].getInt & " " & $r["met"].getInt & "/" & $r["trials"].getInt
    image.text(higher.join("  ·  "), cx + 8, y + 123, CenterWidth - 16, 17, centered = true)
  image.text($int(round(first["median_seconds"].getFloat)) & "s", cx + 10,
    y + 153, CenterWidth - 20, 20, muted, centered = true)

proc panelHeight(panel: Panel): int =
  PanelHeader + panel.cases.len * RowHeight + panel.goals.len * GoalHeight +
    (if panel.skeletonCard.isNil: 0 else: SkeletonHeight)

proc goalCard(image: Image, goal: JsonNode, x, y: int) =
  image.box(x + 16, y, PanelWidth - 32, GoalHeight - 12, parseHtmlColor("#1b2533"))
  image.text(goal["title"].getStr, x + 36, y + 15, PanelWidth - 72, 29, strong = true)
  image.text(goal["status"].getStr, x + 36, y + 57, PanelWidth - 72, 21, gold)
  image.text(goal["description"].getStr, x + 36, y + 90, PanelWidth - 72, 21, muted)

proc skeletonCard(image: Image, goal: JsonNode, x, y: int, root: string) =
  let stats = unitOf(0, SkeletonUnit)
  let spell = spellStats(RaiseDeadSpell)
  let research = researchStats(spell.research, 1)
  image.box(x + 16, y, PanelWidth - 32, SkeletonHeight - 8, card)
  let shot = readImage(root / "armies" / "skeleton-card-a.png")
  image.draw(shot.resize(440, 165), translate(vec2((x + 31).float32, (y + 26).float32)))
  image.text($stats.hp & " HP  ·  " & $stats.sightTiles & "-tile sight  ·  " &
    $stats.food & " food", x + 31, y + 196, 440, 27, gold, strong = true, centered = true)
  image.text("Temporary summon", x + 31, y + 239, 440, 23, muted, centered = true)
  let tx = x + 495
  let tw = PanelWidth - 527
  image.text("Raise Dead", tx, y + 24, tw, 32, gold, strong = true)
  image.text(whole(research.gold) & "g research at the Sanctum", tx, y + 71, tw, 23)
  image.text($spell.mana & " mana per corpse  ·  " & $spell.rangeTiles & "-tile range",
    tx, y + 106, tw, 23)
  image.text("Up to 3 visible, mature corpses per cast", tx, y + 141, tw, 23)
  image.text("Auto Raise starts on and needs the research", tx, y + 176, tw, 23)
  image.text("COMBAT MATCHUP " & goal["status"].getStr, tx, y + 233, tw, 21, muted, strong = true)

proc towerBudgetMark(spec: JsonNode): string =
  case spec.getOrDefault("rule_id").getStr
  of "double-spending-towers": "2×"
  of "siege-towers": "½×"
  else: ""

proc drawPanel(image: Image, panel: Panel, x, top: int, root: string, layout: JsonNode,
    towerBudgets = false) =
  image.box(x, top + 8, PanelWidth, 2, parseHtmlColor("#465065"))
  image.text(panel.name.toUpperAscii, x + 16, top + 23, PanelWidth - 32, 32, gold, strong = true)
  for j, spec in panel.cases:
    let y = top + PanelHeader + j * RowHeight
    let budgetMark = if towerBudgets: towerBudgetMark(spec) else: ""
    image.matchup(spec, x, y, root, budgetMark)
    let row = %*{"id": spec["id"].getStr, "panel": panel.name,
      "x": x, "y": y, "width": PanelWidth, "height": RowHeight}
    if budgetMark.len > 0: row["attacker_budget"] = %budgetMark
    layout["cases"].add row
  var y = top + PanelHeader + panel.cases.len * RowHeight
  for goal in panel.goals:
    image.goalCard(goal, x, y)
    layout["design_goals"].add %*{"id": goal["id"].getStr, "panel": panel.name,
      "x": x + 16, "y": y, "width": PanelWidth - 32, "height": GoalHeight}
    y += GoalHeight
  if not panel.skeletonCard.isNil:
    image.skeletonCard(panel.skeletonCard, x, y, root)
    layout["design_goals"].add %*{"id": panel.skeletonCard["id"].getStr, "panel": panel.name,
      "x": x + 16, "y": y, "width": PanelWidth - 32, "height": SkeletonHeight}

proc sheetTitle(image: Image, title: string) =
  image.fill(background)
  image.text("LIGHT vs DARK  /  " & title, Margin, 24, image.width - Margin * 2, 42,
    gold, strong = true)

proc sheetHeader(image: Image, report: JsonNode, title: string, shown: int, subtitle = "") =
  let width = image.width - Margin * 2
  image.sheetTitle(title)
  var y = 84
  if subtitle.len > 0:
    image.text(subtitle, Margin, y - 2, width, 27)
    y += 38
  image.text("Game " & report["revision"].getStr & " · " & $shown &
    " matchups shown · 8 seeds × 2 sides · 180s limit", Margin, y, width, 23, muted)
  let legend = "RED: misses 75% at a shown level. GREEN: target met."
  image.text(legend & (if subtitle.len == 0: " GRAY: unmeasured." else: ""),
    Margin, y + 38, width, 21)
  image.text("Fractions = goal successes. 3 MIN = survive 180s or win earlier.",
    Margin, y + 69, width, 20, muted)

proc sheetFooter(image: Image, tier = 0) =
  let width = image.width - Margin * 2
  let top = image.height - (if tier == 0: Footer else: TierFooter)
  let prices = "g gold · w wood (half value) · * research included"
  image.text(prices & (if tier in {0, 3}: " · bare spiders: number test" else: ""),
    Margin, top + 12, width, 20, muted)
  let upgradeLegend = if tier == 0: "U/W/A/S: all/weapon/armor/riding"
    else: "U: passive upgrade level"
  image.text(upgradeLegend & " · ± seed SD (pp) · time: median",
    Margin, top + 44, width, 20, muted)
  let conditions = case tier
    of 1: "Open-field matches · Archer kiting enabled"
    of 3: "Warlocks summon then leave"
    else: "Mages summon then leave · Auto Heal ON"
  image.text(conditions & " · Full statistics: rules-table.html",
    Margin, top + 76, width, 20, muted)
  if tier != 0:
    image.text("Upgrade break-even: poster-upgrades-break-even.png",
      Margin, top + 108, width, 20, gold)

proc renderSheet(report: JsonNode, panels: seq[Panel], columns: int,
    root, name, title: string, overview = false) =
  let rows = (panels.len + columns - 1) div columns
  var rowHeights = newSeq[int](rows)
  for i, panel in panels: rowHeights[i div columns] = max(rowHeights[i div columns], panel.panelHeight)
  let width = Margin * 2 + columns * PanelWidth + (columns - 1) * PanelGap
  var height = Header + Footer + max(0, rows - 1) * PanelGap
  for h in rowHeights: height += h
  let image = newImage(width, height)
  var shown = 0
  for panel in panels: shown += panel.cases.len
  image.sheetHeader(report, title, shown)
  let layout = %*{"width": width, "height": height, "cases": [], "design_goals": []}
  for i, panel in panels:
    let x = Margin + (i mod columns) * (PanelWidth + PanelGap)
    var top = Header
    for row in 0 ..< i div columns: top += rowHeights[row] + PanelGap
    image.drawPanel(panel, x, top, root, layout)
  image.sheetFooter()
  image.writeFile(root / name)
  if overview:
    image.resize(1920, int(height.float * 1920 / width.float)).writeFile(root / "poster-preview.png")
    writeFile(root / "poster-layout.json", layout.pretty & "\n")
  echo root / name, " ", width, "×", height

proc renderTier(report: JsonNode, columns: openArray[seq[Panel]], root: string,
    tier: int, subtitle: string): JsonNode =
  let compact = tier == 2
  let headerHeight = if compact: TierTwoHeader else: Header + 38
  let width = Margin * 2 + columns.len * PanelWidth + (columns.len - 1) * PanelGap
  var height = 0
  var shown = 0
  for column in columns:
    var columnHeight = (column.len - 1) * PanelGap
    for panel in column:
      columnHeight += panel.panelHeight
      shown += panel.cases.len
    height = max(height, columnHeight)
  height += headerHeight + (if compact: TierTwoFooter else: TierFooter)
  let name = "poster-tier-" & $tier & ".png"
  let image = newImage(width, height)
  let title = "TIER " & $tier
  if compact: image.sheetTitle(title)
  else: image.sheetHeader(report, title, shown, subtitle)
  result = %*{"tier": tier, "image": name, "width": width, "height": height,
    "cases": [], "design_goals": []}
  for i, column in columns:
    let x = Margin + i * (PanelWidth + PanelGap)
    var top = headerHeight
    for panel in column:
      image.drawPanel(panel, x, top, root, result, towerBudgets = compact)
      top += panel.panelHeight + PanelGap
  if not compact: image.sheetFooter(tier)
  image.writeFile(root / name)
  echo root / name, " ", width, "×", height

proc renderTiers(report: JsonNode, root: string) =
  var
    swords = Panel(name: "Swords & archers")
    mixed = Panel(name: "Mixed armies")
    pushing = Panel(name: "Pushing & territory")
    riders = Panel(name: "Riders against foot troops")
    guards = Panel(name: "Guard towers")
    cannons = Panel(name: "Cannon towers")
    breaches = Panel(name: "Siege against towers")
    siege = Panel(name: "Catapults")
    healing = Panel(name: "Flesh Bind & healing")
    spiders = Panel(name: "Spiders · summoned units")
    spiderPackages = Panel(name: "Spiders · Warlock investment")
    daemons = Panel(name: "Daemons")
    skeletons = Panel(name: "Skeletons")
  for spec in report["cases"]:
    if not spec["poster"].getBool or spec.getOrDefault("archived").getBool or
        spec["section"].getStr == "Upgrade value": continue
    let id = spec["id"].getStr
    case spec["poster_panel"].getStr
    of "Healers": healing.cases.add spec
    of "Spiders & Daemons":
      if id.startsWith("daemon-"): daemons.cases.add spec
      elif id.startsWith("spider-package-"): spiderPackages.cases.add spec
      else: spiders.cases.add spec
    else:
      if id.startsWith("catapults"): breaches.cases.add spec
      elif id.startsWith("catapult"): siege.cases.add spec
      elif id.startsWith("guard-holds-") or id.endsWith("-take-guard"): guards.cases.add spec
      elif id.startsWith("cannon-holds-") or id.endsWith("-take-cannon"): cannons.cases.add spec
      elif id.startsWith("mixed-vs-"): mixed.cases.add spec
      elif spec["poster_panel"].getStr == "Cavalry / Riders": riders.cases.add spec
      elif spec["poster_panel"].getStr == "Archers & Soldiers": swords.cases.add spec
      else: raise newException(ValueError, "No battle tier for " & id)
  for goal in report["design_goals"]:
    if goal.getOrDefault("archived").getBool: continue
    case goal["id"].getStr
    of "territory":
      let note = goal.copy()
      note["description"] = %"Push archers back and threaten worker lines. The arena tracks survival and wins only."
      pushing.goals.add note
    of "frontline": mixed.goals.add goal
    of "healing-trio", "tech-progression": healing.goals.add goal
    of "skeletons": skeletons.skeletonCard = goal
    else: raise newException(ValueError, "No design tier for " & goal["id"].getStr)
  let tiers = newJArray()
  tiers.add renderTier(report, [@[swords, mixed, pushing]],
    root, 1, "Swords, archers, mixed armies & pushing")
  tiers.add renderTier(report, [@[riders, siege], @[guards, healing], @[cannons, breaches]],
    root, 2, "")
  tiers.add renderTier(report, [@[spiders, skeletons], @[spiderPackages, daemons]],
    root, 3, "Spiders, skeletons & daemons")
  writeFile(root / "poster-tiers-layout.json", tiers.pretty & "\n")

proc main() =
  let root = if paramCount() > 0: paramStr(1) else: "docs/lvd-balance"
  let report = parseFile(root / "report.json")
  regular = readFont("../polyworld_art/fonts/Rubik-Regular.ttf")
  bold = readFont("../polyworld_art/fonts/Rubik-Bold.ttf")
  renderTiers(report, root)
  if paramCount() > 1 and paramStr(2) == "--tiers-only": return
  var grouped: OrderedTable[string, Panel]
  for name in report["manifest"]["poster_panels"]:
    grouped[name.getStr] = Panel(name: name.getStr)
  for spec in report["cases"]:
    if spec["poster"].getBool: grouped[spec["poster_panel"].getStr].cases.add spec
  for goal in report["design_goals"]: grouped["Design goals"].goals.add goal
  var panels: seq[Panel]
  for panel in grouped.values: panels.add panel
  renderSheet(report, panels, 4, root, "poster.png", "ALL BALANCE RULES", overview = true)
  for panel in panels:
    let slug = panel.name.toLowerAscii.replace(" / ", "-").replace(" & ", "-").replace(" · ", "-").replace(" ", "-")
    renderSheet(report, @[panel], 1, root, "poster-" & slug & ".png", panel.name)
  # Retain existing shared links with the new concise layout.
  var mixed = Panel(name: "Mixed armies")
  for spec in report["cases"]:
    if spec["id"].getStr.startsWith("mixed-vs-"): mixed.cases.add spec
  renderSheet(report, @[grouped["Archers & Soldiers"]], 1, root, "poster-field-combat.png", "Archers & Soldiers")
  renderSheet(report, @[grouped["Towers & Siege"]], 1, root, "poster-tower-defenses.png", "Towers & Siege")
  renderSheet(report, @[grouped["Healers"], mixed], 2, root, "poster-healing-and-mixed-armies.png", "Healing & Mixed Armies")
  renderSheet(report, @[grouped["Upgrades · 15 troops"], grouped["Upgrades · 30 troops"]], 2, root, "poster-upgrade-value.png", "Upgrade Value")
  renderSheet(report, @[grouped["Spiders & Daemons"]], 1, root, "poster-tech-3-summons.png", "Spiders & Daemons")

main()

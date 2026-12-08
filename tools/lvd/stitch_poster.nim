## Pixie posters using the game's army screenshots.
## nim c -r tools/lvd/stitch_poster.nim [docs/lvd-balance] [--tiers-only]
import std/[json, math, os, sequtils, strutils, tables]
import pixie, chroma, vmath

const
  Margin = 56
  PanelGap = 24
  PanelWidth = 1106
  PanelHeader = 72
  RowHeight = 196
  GoalHeight = 164
  Header = 196
  Footer = 112
  TierFooter = Footer + 28
  CompactTierHeader = 88
  CompactTierFooter = 28
  ArmyWidth = 388
  CenterWidth = 266

let
  background = parseHtmlColor("#0b1119")
  card = parseHtmlColor("#0e151f")
  tierTwoBackground = parseHtmlColor("#0a0f17")
  tierTwoCard = parseHtmlColor("#0f1722")
  tierTwoHeading = parseHtmlColor("#1a2534")
  white = parseHtmlColor("#eff3f9")
  muted = parseHtmlColor("#a4b3c8")
  gold = parseHtmlColor("#e5bf78")
  goldBackground = parseHtmlColor("#463522")
  red = parseHtmlColor("#ff8290")
  redBackground = parseHtmlColor("#632332")
  tierTwoRedBackground = parseHtmlColor("#6d2737")
  green = parseHtmlColor("#8bdfb5")
  greenBackground = parseHtmlColor("#153f34")
  tierTwoGreenBackground = parseHtmlColor("#174539")

var regular, bold: Font

type Panel = object
  name, caption: string
  cases, goals: seq[JsonNode]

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

proc armyLabel(army: JsonNode, showInvestment: bool): string =
  result = army["description"].getStr.replace(" → ", ": ")
  if showInvestment and army["kind"].getStr == "Mages":
    result = result.replace(" mages", " warlocks").replace(" mage", " warlock")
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

proc armyCard(image: Image, army: JsonNode, x, y: int, root: string, budgetMark: string,
    showInvestment, tierTwo: bool) =
  image.box(x, y, ArmyWidth, RowHeight - 8, if tierTwo: tierTwoCard else: card)
  let shot = readImage(root / "armies" / army["image"].getStr)
  if tierTwo:
    # The game renders have an opaque matte. Match it to the brighter card.
    let matte = rgbx(14, 20, 28, 255)
    for pixel in shot.data.mitems:
      if pixel == matte: pixel = rgbx(15, 23, 34, 255)
  image.draw(shot.resize(336, 126), translate(vec2((x + 26).float32, y.float32)))
  let
    label = army.armyLabel(showInvestment)
    labelWidth = ArmyWidth - 32
  bold.size = 24
  let labelSize = min(24'f, floor(24'f * labelWidth.float32 / max(1'f, bold.layoutBounds(label).x)))
  image.text(label, x + 16, y + 124, labelWidth, labelSize, strong = true)
  var price = whole(army["gold"].getInt) & "g  " & whole(army["wood"].getInt) & "w"
  if army["kind"].getStr == "Spiders": price = "summoned"
  elif army.getOrDefault("research_gold").getInt > 0:
    price.add(if showInvestment: " · incl. research" else: " *")
  image.text(price, x + 16, y + 157, ArmyWidth - 32, 22, gold)
  if budgetMark.len > 0:
    let badgeX = x + ArmyWidth - 120
    image.text(budgetMark, badgeX, y + 112, 104, 52, gold, strong = true, centered = true)
    image.text("BUDGET", badgeX, y + 164, 104, 15, muted, strong = true, centered = true)

proc matchup(image: Image, spec: JsonNode, x, y: int, root: string, budgetMark: string,
    showInvestment, tierTwo: bool) =
  let ax = x + 16
  let cx = ax + ArmyWidth + 16
  let bx = cx + CenterWidth + 16
  image.armyCard(spec["a"], ax, y, root, budgetMark, showInvestment, tierTwo)
  image.armyCard(spec["b"], bx, y, root, "", showInvestment, tierTwo)
  let passed = spec["passed"].getBool
  let partial = showInvestment and not passed and spec["results"].getElems.anyIt(it["passed"].getBool)
  let (status, tint, fill) = if passed:
      ("PASS", green, (if tierTwo: tierTwoGreenBackground else: greenBackground))
    elif partial: ("PARTIAL", gold, goldBackground)
    else: ("FAIL", red, (if tierTwo: tierTwoRedBackground else: redBackground))
  image.box(cx, y, CenterWidth, RowHeight - 8, fill)
  image.box(cx, y, CenterWidth, 4, tint)
  let relation = case spec["goal"].getStr
    of "winA": "BEATS"
    of "surviveA": (if showInvestment: "OUTLASTS" else: "LASTS 3 MIN")
    of "holdA": "HOLDS"
    else: "RESISTS"
  image.text(relation, cx + 10, y + 10, CenterWidth - 20, 22, white, centered = true)
  image.text(status, cx + 10, y + 41, CenterWidth - 20, 36, tint,
    strong = true, centered = true)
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
  PanelHeader + panel.cases.len * RowHeight + panel.goals.len * GoalHeight

proc goalCard(image: Image, goal: JsonNode, x, y: int) =
  image.box(x + 16, y, PanelWidth - 32, GoalHeight - 12, parseHtmlColor("#1b2533"))
  image.text(goal["title"].getStr, x + 36, y + 15, PanelWidth - 72, 29, strong = true)
  image.text(goal["status"].getStr, x + 36, y + 57, PanelWidth - 72, 21, gold)
  image.text(goal["description"].getStr, x + 36, y + 90, PanelWidth - 72, 21, muted)

proc towerBudgetMark(spec: JsonNode): string =
  case spec.getOrDefault("rule_id").getStr
  of "double-spending-towers": "2×"
  of "triple-spending-towers": "3×"
  of "siege-towers": "½×"
  else: ""

proc drawPanel(image: Image, panel: Panel, x, top: int, root: string, layout: JsonNode,
    tierTwo = false, showInvestment = false) =
  if tierTwo:
    image.box(x + 16, top + 8, PanelWidth - 32, 52, tierTwoHeading)
    image.text(panel.name.toUpperAscii, x + 30, top + 17, PanelWidth - 60, 32, gold, strong = true)
  else:
    image.box(x, top + 8, PanelWidth, 2, parseHtmlColor("#465065"))
    image.text(panel.name.toUpperAscii, x + 16, top + 23, PanelWidth - 32, 32, gold, strong = true)
  if panel.caption.len > 0:
    image.text(panel.caption, x + PanelWidth - 388, top + 31, 370, 20, muted, centered = true)
  for j, spec in panel.cases:
    let y = top + PanelHeader + j * RowHeight
    let budgetMark = if tierTwo: towerBudgetMark(spec) else: ""
    image.matchup(spec, x, y, root, budgetMark, showInvestment, tierTwo)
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

proc sheetTitle(image: Image, title: string, fill = background) =
  image.fill(fill)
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
  image.text(prices & (if tier == 0: " · bare spiders: number test" else: ""),
    Margin, top + 12, width, 20, muted)
  let upgradeLegend = if tier == 0: "U/W/A/S: all/weapon/armor/riding"
    else: "U: passive upgrade level"
  image.text(upgradeLegend & " · ± seed SD (pp) · time: median",
    Margin, top + 44, width, 20, muted)
  let conditions = case tier
    of 1: "Open-field matches · Archer kiting enabled"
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
  let compact = tier in {2, 3}
  let headerHeight = if compact: CompactTierHeader else: Header + 38
  let width = Margin * 2 + columns.len * PanelWidth + (columns.len - 1) * PanelGap
  var height = 0
  var shown = 0
  for column in columns:
    var columnHeight = (column.len - 1) * PanelGap
    for panel in column:
      columnHeight += panel.panelHeight
      shown += panel.cases.len
    height = max(height, columnHeight)
  height += headerHeight + (if compact: CompactTierFooter else: TierFooter)
  let name = "poster-tier-" & $tier & ".png"
  let image = newImage(width, height)
  let title = "TIER " & $tier
  if compact:
    image.sheetTitle(title, if tier == 2: tierTwoBackground else: background)
    if subtitle.len > 0:
      image.text(subtitle, 690, 39, width - 690 - Margin, 23, muted)
  else: image.sheetHeader(report, title, shown, subtitle)
  result = %*{"tier": tier, "image": name, "width": width, "height": height,
    "cases": [], "design_goals": []}
  for i, column in columns:
    let x = Margin + i * (PanelWidth + PanelGap)
    var top = headerHeight
    for panel in column:
      image.drawPanel(panel, x, top, root, result, tierTwo = tier == 2,
        showInvestment = tier == 3)
      top += panel.panelHeight + PanelGap
  if not compact: image.sheetFooter(tier)
  image.writeFile(root / name)
  echo root / name, " ", width, "×", height

proc packageCaption(panel: Panel): string =
  if panel.cases.len == 0: return
  let first = panel.cases[0]
  let cap = first.getOrDefault("budget_gold_equivalent").getInt
  if cap > 0: result = whole(cap) & "g eq. cap"
  let unlock = first["a"].getOrDefault("unlock_gold").getInt
  if unlock > 0: result = whole(unlock) & "g unlock"
  let corpses = first["a"].getOrDefault("corpses").getInt
  if corpses > 0:
    if result.len > 0: result.add " · "
    result.add $corpses & " staged corpses"

proc renderTiers(report: JsonNode, root: string) =
  var
    swords = Panel(name: "Swords & archers")
    mixed = Panel(name: "Mixed armies")
    pushing = Panel(name: "Pushing & territory")
    riders = Panel(name: "Riders against foot troops")
    attackGuards = Panel(name: "Attacking Guard Towers")
    defendGuards = Panel(name: "Guard Towers Defending")
    attackCannons = Panel(name: "Attacking Cannon Towers")
    defendCannons = Panel(name: "Cannon Towers Defending")
    siege = Panel(name: "Catapults")
    healing = Panel(name: "Flesh Bind & healing")
    spiderPackages = Panel(name: "Spiders · Warlock investment")
    skeletonPackages = Panel(name: "Skeletons · Necrolyte investment")
    daemons = Panel(name: "Daemons")
  for spec in report["cases"]:
    if not spec["poster"].getBool or spec.getOrDefault("archived").getBool or
        spec["section"].getStr == "Upgrade value": continue
    let id = spec["id"].getStr
    case spec["poster_panel"].getStr
    of "Healers":
      healing.cases.add spec
      if id == "healer-screen-riders": healing.caption = "Hold Position · Soldier contact slow"
    of "Spiders & Daemons":
      if id.startsWith("daemon-"): daemons.cases.add spec
      elif id.startsWith("spider-package-"): spiderPackages.cases.add spec
      elif id.startsWith("skeleton-package-"): skeletonPackages.cases.add spec
      elif not id.startsWith("spiders4-"): raise newException(ValueError, "No summon panel for " & id)
    else:
      if towerBudgetMark(spec).len > 0:
        case spec["b"]["kind"].getStr
        of "GuardTowers": attackGuards.cases.add spec
        of "CannonTowers": attackCannons.cases.add spec
        else: raise newException(ValueError, "No defending tower for " & id)
      elif id.startsWith("catapult"): siege.cases.add spec
      elif id.startsWith("guard-holds-"): defendGuards.cases.add spec
      elif id.startsWith("cannon-holds-"): defendCannons.cases.add spec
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
    of "skeletons": discard
    else: raise newException(ValueError, "No design tier for " & goal["id"].getStr)
  spiderPackages.caption = spiderPackages.packageCaption
  skeletonPackages.caption = skeletonPackages.packageCaption
  daemons.caption = daemons.packageCaption
  let tiers = newJArray()
  tiers.add renderTier(report, [@[swords, mixed, pushing]],
    root, 1, "Swords, archers, mixed armies & pushing")
  tiers.add renderTier(report, [@[riders, siege, healing], @[defendGuards, attackGuards],
    @[defendCannons, attackCannons]], root, 2, "")
  let summonSubtitle = if spiderPackages.cases.anyIt(it["a"].hasKey("unlock_gold")):
      "Army costs shown · Spell unlocks already owned · OUTLASTS means survive 180s or win"
    else: ""
  tiers.add renderTier(report, [@[spiderPackages], @[skeletonPackages], @[daemons]], root, 3,
    summonSubtitle)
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
    if spec["poster"].getBool and not spec.getOrDefault("tier_only").getBool:
      grouped[spec["poster_panel"].getStr].cases.add spec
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

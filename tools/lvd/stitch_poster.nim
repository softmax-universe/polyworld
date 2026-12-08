## Complete, compact Pixie poster using the game's army screenshots.
## nim c -r tools/lvd/stitch_poster.nim [docs/lvd-balance]
import std/[json, math, os, strutils, tables]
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

proc armyCard(image: Image, army: JsonNode, x, y: int, root: string) =
  image.box(x, y, ArmyWidth, RowHeight - 8, card)
  let shot = readImage(root / "armies" / army["image"].getStr)
  image.draw(shot.resize(336, 126), translate(vec2((x + 26).float32, y.float32)))
  image.text(army.armyLabel, x + 16, y + 124, ArmyWidth - 32, 24, strong = true)
  var price = whole(army["gold"].getInt) & "g  " & whole(army["wood"].getInt) & "w"
  if army["kind"].getStr == "Spiders": price = "summoned"
  elif army.getOrDefault("research_gold").getInt > 0: price.add " *"
  image.text(price, x + 16, y + 157, ArmyWidth - 32, 22, gold)

proc matchup(image: Image, spec: JsonNode, x, y: int, root: string) =
  let ax = x + 16
  let cx = ax + ArmyWidth + 16
  let bx = cx + CenterWidth + 16
  image.armyCard(spec["a"], ax, y, root)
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
  PanelHeader + (if panel.goals.len > 0: panel.goals.len * GoalHeight else: panel.cases.len * RowHeight)

proc renderSheet(report: JsonNode, panels: seq[Panel], columns: int,
    root, name, title: string, overview = false) =
  let rows = (panels.len + columns - 1) div columns
  var rowHeights = newSeq[int](rows)
  for i, panel in panels: rowHeights[i div columns] = max(rowHeights[i div columns], panel.panelHeight)
  let width = Margin * 2 + columns * PanelWidth + (columns - 1) * PanelGap
  var height = Header + Footer + max(0, rows - 1) * PanelGap
  for h in rowHeights: height += h
  let image = newImage(width, height)
  image.fill(background)
  image.text("LIGHT vs DARK  /  " & title, Margin, 24, width - Margin * 2, 42, gold, strong = true)
  var shown = 0
  for panel in panels: shown += panel.cases.len
  image.text("Game " & report["revision"].getStr & " · " & $shown &
    " matchups shown · 8 seeds × 2 sides · 180s limit", Margin, 84, width - Margin * 2, 23, muted)
  image.text("RED: misses 75% at a shown level. GREEN: target met. GRAY: unmeasured.",
    Margin, 122, width - Margin * 2, 21)
  image.text("Fractions = goal successes. 3 MIN = survive 180s or win earlier.",
    Margin, 153, width - Margin * 2, 20, muted)
  var layout = %*{"width": width, "height": height, "cases": [], "design_goals": []}
  for i, panel in panels:
    let x = Margin + (i mod columns) * (PanelWidth + PanelGap)
    var top = Header
    for row in 0 ..< i div columns: top += rowHeights[row] + PanelGap
    image.box(x, top + 8, PanelWidth, 2, parseHtmlColor("#465065"))
    image.text(panel.name.toUpperAscii, x + 16, top + 23, PanelWidth - 32, 32, gold, strong = true)
    for j, spec in panel.cases:
      let y = top + PanelHeader + j * RowHeight
      image.matchup(spec, x, y, root)
      layout["cases"].add %*{"id": spec["id"].getStr, "panel": panel.name,
        "x": x, "y": y, "width": PanelWidth, "height": RowHeight}
    for j, goal in panel.goals:
      let y = top + PanelHeader + j * GoalHeight
      image.box(x + 16, y, PanelWidth - 32, GoalHeight - 12, parseHtmlColor("#1b2533"))
      image.text(goal["title"].getStr, x + 36, y + 15, PanelWidth - 72, 29, strong = true)
      image.text(goal["status"].getStr, x + 36, y + 57, PanelWidth - 72, 21, gold)
      image.text(goal["description"].getStr, x + 36, y + 90, PanelWidth - 72, 21, muted)
      layout["design_goals"].add %*{"id": goal["id"].getStr, "panel": panel.name,
        "x": x + 16, "y": y, "width": PanelWidth - 32, "height": GoalHeight}
  image.text("g gold · w wood (half value) · * research included · bare spiders: number test",
    Margin, height - 100, width - Margin * 2, 20, muted)
  image.text("U/W/A/S: all/weapon/armor/riding · ± seed SD (pp) · time: median",
    Margin, height - 68, width - Margin * 2, 20, muted)
  image.text("Mages summon then leave · Auto Heal ON · Full statistics: rules-table.html",
    Margin, height - 36, width - Margin * 2, 20, muted)
  image.writeFile(root / name)
  if overview:
    image.resize(1920, int(height.float * 1920 / width.float)).writeFile(root / "poster-preview.png")
    writeFile(root / "poster-layout.json", layout.pretty & "\n")
  echo root / name, " ", width, "×", height

proc main() =
  let root = if paramCount() > 0: paramStr(1) else: "docs/lvd-balance"
  let report = parseFile(root / "report.json")
  regular = readFont("../polyworld_art/fonts/Rubik-Regular.ttf")
  bold = readFont("../polyworld_art/fonts/Rubik-Bold.ttf")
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

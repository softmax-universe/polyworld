## Pixie-only poster compositor. Army images are game-engine screenshots.
## nim c -r tools/lvd/stitch_poster.nim [tmp/lvd-balance-poster]
import std/[json, math, os, strformat, strutils, tables]
import pixie, chroma, vmath

const
  Width = 1920
  Header = 400
  RowHeight = 380
  SectionHeight = 100
  Footer = 210
  Margin = 72
  Left = 592
  Middle = 544
  Gap = 24
  CenterX = Margin + Left + Gap
  RightX = CenterX + Middle + Gap

let
  background = parseHtmlColor("#0b1119")
  card = parseHtmlColor("#0e141c")
  white = parseHtmlColor("#eef1f8")
  muted = parseHtmlColor("#a4b3c8")
  gold = parseHtmlColor("#e5bf78")
  red = parseHtmlColor("#ff7a83")
  redBackground = parseHtmlColor("#651f2b")
  green = parseHtmlColor("#80d3ae")
  greenBackground = parseHtmlColor("#133b31")

var regular, bold: Font

proc box(image: Image, x, y, width, height: int, tint: Color) =
  let ctx = newContext(image)
  ctx.fillStyle = tint
  ctx.fillRect(x.float32, y.float32, width.float32, height.float32)

proc text(image: Image, value: string, x, y, width: int, size: float32,
    tint = white, strong = false, centered = false) =
  let font = if strong: bold else: regular
  font.size = size
  font.paint.color = tint
  let arrangement = font.typeset(value, vec2(width.float32, 250),
    hAlign = if centered: CenterAlign else: LeftAlign)
  image.fillText(arrangement, translate(vec2(x.float32, y.float32)))

proc whole(n: int): string =
  ## Group resource digits without depending on locale settings.
  let raw = $n
  for i, ch in raw:
    if i > 0 and (raw.len - i) mod 3 == 0: result.add ','
    result.add ch

proc armyCard(image: Image, army: JsonNode, x, y: int, root: string) =
  image.box(x, y, Left, RowHeight - 16, card)
  let screenshot = readImage(root / "armies" / army["image"].getStr)
  image.draw(screenshot.resize(Left, 222), translate(vec2(x.float32, y.float32)))
  image.text(army["description"].getStr, x + 20, y + 216, Left - 40, 31, strong = true)
  image.text(whole(army["gold"].getInt) & " gold  +  " & whole(army["wood"].getInt) & " wood",
    x + 20, y + 264, Left - 40, 27, gold)
  let equivalent = army["equivalent"].getFloat
  let equivalentText = if equivalent == equivalent.int.float: whole(equivalent.int) else: &"{equivalent:.1f}"
  var detail = equivalentText & " gold-equivalent"
  if army.getOrDefault("research_gold").getInt > 0:
    detail.add " · incl. " & whole(army["research_gold"].getInt) & " research"
  elif army["kind"].getStr == "Spiders":
    detail = "SUMMON TEST · no standalone price"
  image.text(detail, x + 20, y + 309, Left - 40, 21, muted)
  if army.hasKey("levels"):
    var label: seq[string]
    for kind, level in army["levels"]:
      let category = case kind
        of "TemperedEdges", "KeenflightArrows": "weapon"
        of "RunedPlating": "armor"
        of "WindrunnerTraining": "speed"
        else: kind
      label.add category & " " & $level.getInt
    image.text(label.join(" · ") & " · other research 0", x + 20, y + 338, Left - 40, 17, muted)
  elif army.hasKey("upgrade"):
    image.text("Passive upgrade level " & $army["upgrade"].getInt, x + 20, y + 338, Left - 40, 18, muted)

proc row(image: Image, spec: JsonNode, y: int, root: string) =
  image.armyCard(spec["a"], Margin, y, root)
  image.armyCard(spec["b"], RightX, y, root)
  let first = spec["results"][0]
  let passed = spec["passed"].getBool
  let tint = if passed: green else: red
  image.box(CenterX, y, Middle, RowHeight - 16, if passed: greenBackground else: redBackground)
  image.box(CenterX, y, Middle, 5, tint)
  image.text("WANTED: " & spec["goal_text"].getStr, CenterX + 18, y + 17, Middle - 36, 22, white, centered = true)
  image.text(if passed: "PASS TODAY" else: "FAIL TODAY", CenterX + 18, y + 54,
    Middle - 36, 54, tint, strong = true, centered = true)
  let title = spec["title"].getStr
  image.text(title, CenterX + 20, y + 126, Middle - 40, 21, white, centered = true)
  let
    met = first["met"].getInt
    trials = first["trials"].getInt
    rate = first["rate"].getFloat * 100
    lo = first["ci95"][0].getFloat * 100
    hi = first["ci95"][1].getFloat * 100
    sd = first["seed_sd"].getFloat * 100
    counts = first["outcome_counts"]
    wins = counts.getOrDefault("A").getInt
    losses = counts.getOrDefault("B").getInt
    timeouts = counts.getOrDefault("timeout").getInt
    draws = counts.getOrDefault("draw").getInt
    seconds = first["median_seconds"].getFloat
    percent = int(round(rate))
    lower = int(round(lo))
    upper = int(round(hi))
  let prefix = if spec["results"].len > 1: "U0 goal" else: "Goal"
  image.text(&"{prefix} {met}/{trials} ({percent}%) · 95% CI {lower}–{upper}%",
    CenterX + 14, y + 183, Middle - 28, 23, white, centered = true)
  image.text(&"Seed SD ±{sd:.1f} pp · median {seconds:.1f}s",
    CenterX + 14, y + 219, Middle - 28, 22, muted, centered = true)
  image.text(&"{wins} wins · {losses} losses · {timeouts} timeouts · {draws} draws",
    CenterX + 14, y + 254, Middle - 28, 20, white, centered = true)
  if spec["results"].len > 1:
    for i in 1 ..< spec["results"].len:
      let r = spec["results"][i]
      let upgrade = r["upgrade"].getInt
      let status = r["status"].getStr
      let n = r["met"].getInt
      let total = r["trials"].getInt
      let spread = r["seed_sd"].getFloat * 100
      image.text(&"U{upgrade}: {status} {n}/{total} · SD ±{spread:.1f} pp",
        CenterX + 14, y + 293 + (i - 1) * 29, Middle - 28, 19,
        if r["passed"].getBool: green else: red, centered = true)
  else:
    image.text("Exact research levels shown under each army",
      CenterX + 14, y + 313, Middle - 28, 18, muted, centered = true)

proc makePoster(report: JsonNode, cases: seq[JsonNode], root, name, title: string) =
  var sections = 0
  var section = ""
  for spec in cases:
    if spec["section"].getStr != section:
      section = spec["section"].getStr
      inc sections
  let image = newImage(Width, Header + sections * SectionHeight + cases.len * RowHeight + Footer)
  image.fill(background)
  image.text("LIGHT vs DARK  /  BALANCE CONTRACT", Margin, 42, Width - Margin * 2, 24, gold, strong = true)
  image.text(title, Margin, 92, Width - Margin * 2, 58, white, strong = true)
  let revision = report["revision"].getStr
  image.text(&"Game {revision} · 8 independent seeds × 2 sides · 180 simulation seconds",
    Margin, 179, Width - Margin * 2, 26, muted)
  image.text("RED = at least one shown upgrade level is below the 75% goal. PASS is observed; confidence intervals may remain wide.",
    Margin, 226, Width - Margin * 2, 24, white)
  image.text("Main result is U0 unless research is named. U1/U2 appear below. The audit values wood at half gold; totals show both resources.",
    Margin, 267, Width - Margin * 2, 23, muted)
  image.text("ARMY A", Margin + 20, 342, Left - 40, 23, gold, strong = true)
  image.text("REQUIRED OUTCOME / TODAY", CenterX, 342, Middle, 23, gold, strong = true, centered = true)
  image.text("ARMY B", RightX + 20, 342, Left - 40, 23, gold, strong = true)
  var y = Header
  section = ""
  for spec in cases:
    if spec["section"].getStr != section:
      section = spec["section"].getStr
      image.box(Margin, y + 14, Width - Margin * 2, 2, parseHtmlColor("#344154"))
      image.text(section.toUpperAscii, Margin, y + 35, Width - Margin * 2, 29, gold, strong = true)
      y += SectionHeight
    image.row(spec, y, root)
    y += RowHeight
  image.text("Timeout ≠ win. Holds/non-loss goals allow timeouts; outlast means survive 180s or win earlier.",
    Margin, y + 25, Width - Margin * 2, 24, white)
  image.text("Costs include named research, exclude existing production buildings. Full-mana mages summon once and leave; Auto Heal is on.",
    Margin, y + 70, Width - Margin * 2, 22, muted)
  image.text("Real game-model screenshots · Pixie composition · Exact rounding, all upgrade cases and 95% intervals: report.html / report.json",
    Margin, y + 112, Width - Margin * 2, 22, muted)
  image.writeFile(root / name)
  if name == "poster.png":
    image.subImage(0, 0, Width, min(1260, image.height)).writeFile(root / "poster-preview.png")
  echo root / name, " ", image.width, "×", image.height

proc main() =
  let root = if paramCount() > 0: paramStr(1) else: "tmp/lvd-balance-poster"
  let report = parseFile(root / "report.json")
  regular = readFont("../polyworld_art/fonts/Rubik-Regular.ttf")
  bold = readFont("../polyworld_art/fonts/Rubik-Bold.ttf")
  var cases: seq[JsonNode]
  var groups: OrderedTable[string, seq[JsonNode]]
  for spec in report["cases"]:
    if not spec["poster"].getBool: continue
    cases.add spec
    groups.mgetOrPut(spec["section"].getStr, @[]).add spec
  makePoster(report, cases, root, "poster.png", "Exact armies. Current balance.")
  for section, rows in groups:
    let name = "poster-" & section.toLowerAscii.replace(" ", "-") & ".png"
    makePoster(report, rows, root, name, section)

main()

## nim c -r tools/lvd/upgrade_break_even_poster.nim docs/lvd-balance/upgrade-break-even.json
import std/[json, os]
import pixie, chroma, vmath

const
  Width = 2460
  Margin = 60
  LabelWidth = 370
  ColumnGap = 18
  ColumnWidth = (Width - 2 * Margin - LabelWidth - 2 * ColumnGap) div 2
  RowsTop = 250
  RowHeight = 188
  FooterHeight = 176

let
  background = parseHtmlColor("#0b1119")
  card = parseHtmlColor("#131e2b")
  line = parseHtmlColor("#334458")
  white = parseHtmlColor("#eff3f9")
  muted = parseHtmlColor("#a4b3c8")
  gold = parseHtmlColor("#e5bf78")
  green = parseHtmlColor("#8bdfb5")
  belowTarget = parseHtmlColor("#596a84")
  untested = parseHtmlColor("#263546")

type Upgrade = object
  research, unit: string
  tiers: array[2, JsonNode]

var regular, bold: Font

proc box(image: Image, x, y, width, height: int, tint: Color) =
  let ctx = newContext(image)
  ctx.fillStyle = tint
  ctx.fillRect(x.float32, y.float32, width.float32, height.float32)

proc text(image: Image, value: string, x, y, width: int, size: float32,
    tint = white, strong = false, align = LeftAlign) =
  let font = if strong: bold else: regular
  font.size = size
  font.paint.color = tint
  image.fillText(font.typeset(value, vec2(width.float32, 96), hAlign = align),
    translate(vec2(x.float32, y.float32)))

proc goldAmount(n: int): string =
  let raw = $n
  for i, c in raw:
    if i > 0 and (raw.len - i) mod 3 == 0: result.add ','
    result.add c

proc effect(upgrade: Upgrade): string =
  case upgrade.research
  of "Keenflight Arrows": "Archer damage"
  of "Tempered Edges":
    if upgrade.unit == "Soldiers": "Swordsman damage" else: "Rider damage"
  of "Runed Plating": upgrade.unit[0 .. ^2] & " armor"
  of "Windrunner Training": "Rider speed"
  else: upgrade.unit

proc grouped(report: JsonNode): seq[Upgrade] =
  for row in report["rows"]:
    let
      research = row["upgrade"].getStr
      unit = row["unit"].getStr
      tier = row["tier"].getInt
    var index = -1
    for i, upgrade in result:
      if upgrade.research == research and upgrade.unit == unit:
        index = i
        break
    if index < 0:
      index = result.len
      result.add Upgrade(research: research, unit: unit)
    if tier notin 1 .. 2 or result[index].tiers[tier - 1] != nil:
      raise newException(ValueError, "Unexpected or duplicate upgrade tier for " & research & " / " & unit)
    result[index].tiers[tier - 1] = row

proc chart(image: Image, data: JsonNode, first, last, x, y, width: int) =
  var fill = newSeq[Color](last - first + 1)
  for tint in fill.mitems: tint = untested
  for point in data["series"]:
    let index = point["count"].getInt - first
    if index notin 0 .. fill.high:
      raise newException(ValueError, "Army size outside declared search range")
    fill[index] = case point["status"].getStr
      of "clears": green
      of "misses": belowTarget
      else: raise newException(ValueError, "Invalid army-size result")
  for i, tint in fill:
    let
      left = (i * width) div fill.len
      next = ((i + 1) * width) div fill.len
    image.box(x + left, y, max(1, next - left - 2), 17, tint)
  image.text($first, x, y + 22, 70, 20, muted)
  image.text($((first + last + 1) div 2), x + width div 2 - 35, y + 22, 70, 20, muted,
    align = CenterAlign)
  image.text($last, x + width - 70, y + 22, 70, 20, muted, align = RightAlign)

proc thresholdNote(data: JsonNode, count, last: int): string =
  let point = data["sustainedFrom"]
  if count == last:
    return "The first qualifying size is the largest tested."
  if point.kind == JNull:
    return "The largest tested size misses the target."
  let sustained = point.getInt
  if sustained == count:
    return "Every larger tested size also meets the target."
  if sustained == last:
    return "The largest tested size also meets the target."
  "All tested sizes " & $sustained & "–" & $last & " meet the target."

proc drawTier(image: Image, data: JsonNode, first, last, x, y: int) =
  if data == nil or data.kind == JNull:
    raise newException(ValueError, "Each upgrade and unit needs two tier results")
  image.box(x, y, ColumnWidth, RowHeight - 12, card)
  let
    left = x + 24
    contentWidth = ColumnWidth - 48
    extra = data["extraUnits"].getInt
    wood = data["researchWood"].getInt
    research = data["researchGold"].getInt.goldAmount & "g" &
      (if wood > 0: " + " & wood.goldAmount & "w" else: "") & " research"
    qualification = data["minimumCount"]
  if qualification.kind == JNull:
    let opponent = if extra == 0: "equal unit counts"
      elif extra == 1: "1 extra unit for the opponent"
      else: $extra & " extra units for the opponent"
    image.text("No qualifying size", left, y + 12, contentWidth, 37, white, true)
    image.text(research & "  ·  " & opponent, left, y + 60, contentWidth, 24, muted)
  else:
    let
      count = qualification.getInt
      matchup = $count & " vs " & $(count + extra)
      wins = $data["qualifyingWins"].getInt & "/" & $data["trials"].getInt & " wins"
    image.text(matchup, left, y + 5, contentWidth div 2, 55, green, true)
    image.text(wins & "  ·  " & research, left + contentWidth div 2, y + 25,
      contentWidth div 2, 26, white, true, RightAlign)
    image.text(data.thresholdNote(count, last), left, y + 61, contentWidth, 23, muted)
  image.chart(data, first, last, left, y + 111, contentWidth)

proc drawLegend(image: Image, x, y: int, tint: Color, value: string) =
  image.box(x, y + 6, 18, 18, tint)
  image.text(value, x + 28, y, 265, 23, muted)

proc main() =
  let source = if paramCount() > 0: paramStr(1) else: "docs/lvd-balance/upgrade-break-even.json"
  let
    report = parseFile(source)
    upgrades = report.grouped
    first = report["minimum"].getInt
    last = report["maximum"].getInt
    wins = report["requiredWins"].getInt
    trials = report["trials"].getInt
    tierOne = Margin + LabelWidth + ColumnGap
    tierTwo = tierOne + ColumnWidth + ColumnGap
    footer = RowsTop + RowHeight * upgrades.len
    height = footer + FooterHeight
    output = source.parentDir / "poster-upgrades-break-even.png"
  if first < 1 or last < first or upgrades.len == 0:
    raise newException(ValueError, "Expected upgrade data with a positive army-size range")
  regular = readFont("../polyworld_art/fonts/Rubik-Regular.ttf")
  bold = readFont("../polyworld_art/fonts/Rubik-Bold.ttf")

  let image = newImage(Width, height)
  image.fill(background)
  image.text("LIGHT vs DARK  /  BALANCE", Margin, 29, Width - 2 * Margin, 25, gold, true)
  image.text("When do upgrades pay off?", Margin, 65, Width - 2 * Margin, 64, white, true)
  image.text("Smallest upgraded force with at least " & $wins & " wins in " & $trials &
    " battles against the largest same-budget force of the same unit.", Margin, 145, Width - 2 * Margin, 31, muted)
  image.box(Margin, 201, Width - 2 * Margin, 2, line)
  image.text("UPGRADE / UNIT", Margin, 212, LabelWidth, 22, gold, true)
  image.text("LEVEL I vs BASE", tierOne + 24, 212, ColumnWidth - 48, 22, gold, true)
  image.text("LEVEL II vs LEVEL I", tierTwo + 24, 212, ColumnWidth - 48, 22, gold, true)

  for i, upgrade in upgrades:
    let
      y = RowsTop + i * RowHeight
      base = upgrade.tiers[0]
      unitCost = $base["unitGold"].getInt & "g" &
        (if base["unitWood"].getInt > 0: " + " & $base["unitWood"].getInt & "w" else: "")
    image.box(Margin, y, LabelWidth, RowHeight - 12, card)
    image.box(Margin, y, 4, RowHeight - 12, line)
    image.text(upgrade.effect, Margin + 22, y + 22, LabelWidth - 42, 32, white, true)
    image.text(upgrade.research, Margin + 22, y + 66, LabelWidth - 42, 25, gold)
    image.text(unitCost & " per unit", Margin + 22, y + 116, LabelWidth - 42, 21, muted)
    image.drawTier(upgrade.tiers[0], first, last, tierOne, y)
    image.drawTier(upgrade.tiers[1], first, last, tierTwo, y)

  image.box(Margin, footer + 7, Width - 2 * Margin, 2, line)
  image.drawLegend(Margin, footer + 22, green, "Meets the win target")
  image.drawLegend(Margin + 300, footer + 22, belowTarget, "Misses the target")
  for row in report["rows"]:
    if row["series"].len < last - first + 1:
      image.drawLegend(Margin + 600, footer + 22, untested, "Untested size")
      break
  image.text("In each matchup, the upgraded army is listed first. Each cell represents an army size from " &
    $first & " to " & $last & ".", Margin, footer + 62, Width - 2 * Margin, 23, muted)
  image.text("Costs count 2 wood as 1 gold. The opponent buys as many whole units as the same budget allows. Research buildings are assumed available.",
    Margin, footer + 96, Width - 2 * Margin, 23, muted)
  image.text($report["seedCount"].getInt & " seeds × " & $report["mirrors"].getInt &
    " sides. Open-field wins require elimination within " & $report["timeLimitSeconds"].getInt &
    "s. Trials stop once the win target becomes unreachable.",
    Margin, footer + 130, Width - 2 * Margin, 23, muted)
  image.writeFile(output)
  echo output, " ", Width, "×", height

main()

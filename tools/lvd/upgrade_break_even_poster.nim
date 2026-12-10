## nim c -r tools/lvd/upgrade_break_even_poster.nim docs/lvd-balance/upgrade-matchups.json
import std/[json, os, strutils]
import pixie, chroma, vmath
import upgrade_poster_rows

const
  Margin = 56
  SectionWidth = 1106
  SectionGap = 24
  ArmyWidth = 388
  ResultWidth = 266
  CardGap = 16
  HeaderHeight = 84
  SectionHeader = 65
  RowHeight = 233
  Width = 2 * Margin + 2 * SectionWidth + SectionGap

let
  background = parseHtmlColor("#0b1119")
  card = parseHtmlColor("#0e151f")
  line = parseHtmlColor("#465065")
  white = parseHtmlColor("#eff3f9")
  muted = parseHtmlColor("#a4b3c8")
  gold = parseHtmlColor("#e5bf78")
  green = parseHtmlColor("#8bdfb5")
  greenBackground = parseHtmlColor("#153f34")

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
  image.fillText(font.typeset(value, vec2(width.float32, max(94'f, size * 1.5'f)), hAlign = align),
    translate(vec2(x.float32, y.float32)))

proc whole(n: int): string =
  let raw = $n
  for i, ch in raw:
    if i > 0 and (raw.len - i) mod 3 == 0: result.add ','
    result.add ch

proc resources(gold, wood: int): string =
  gold.whole & "g" & (if wood > 0: "  " & wood.whole & "w" else: "")

proc art(image: Image, path: string, x, y, width, height: int) =
  image.draw(readImage(path).resize(width, height), translate(vec2(x.float32, y.float32)))

proc armyCard(image: Image, row: JsonNode, root: string, x, y, count: int, upgraded: bool) =
  let
    id = row["id"].getStr
    unit = row["unit"].getStr.toLowerAscii
    label = $count & " " & (if count == 1: unit[0 .. ^2] else: unit)
    unitGold = row["unitGold"].getInt * count
    unitWood = row["unitWood"].getInt * count
    researchGold = if upgraded: row["researchGold"].getInt else: 0
    researchWood = if upgraded: row["researchWood"].getInt else: 0
  image.box(x, y, ArmyWidth, 188, card)
  if upgraded:
    image.art(root / (id & "-a.png"), x + 16, y + 2, 286, 107)
    image.art(root / (id & "-icon.png"), x + 304, y + 22, 68, 68)
  else:
    image.art(root / (id & "-b.png"), x + 51, y + 2, 286, 107)
  image.text(label, x + 16, y + 106, ArmyWidth - 32, 29, strong = true)
  if upgraded:
    image.text("+" & resources(researchGold, researchWood) & " " & row["upgrade"].getStr,
      x + 16, y + 138, ArmyWidth - 32, 20, muted)
  image.text(resources(unitGold + researchGold, unitWood + researchWood),
    x + 16, y + 161, ArmyWidth - 32, 21, gold)

proc drawRow(image: Image, data: JsonNode, effect, root: string, x, y: int) =
  let left = x + CardGap
  let top = y + 33
  image.text(effect.toUpperAscii, left, y, SectionWidth - 2 * CardGap, 24, gold, strong = true)
  if data["id"].getStr.startsWith("archer-armor-"):
    image.text("Arrows pierce armor", left, y + 3, SectionWidth - 2 * CardGap,
      20, muted, align = RightAlign)
  let
    showsSpeed = data.hasKey("speedBefore")
    hasMajorityWin = not showsSpeed and data["count"].kind != JNull
    count = data["count"].getInt(data.getOrDefault("examinedThrough").getInt)
    opponentCount = data["opponentCount"].getInt(count + data.getOrDefault("extraUnits").getInt)
    center = left + ArmyWidth + CardGap
    right = center + ResultWidth + CardGap
  image.armyCard(data, root, left, top, count, upgraded = true)
  image.armyCard(data, root, right, top, opponentCount, upgraded = false)
  image.box(center, top, ResultWidth, 188, greenBackground)
  image.box(center, top, ResultWidth, 4, green)
  image.text(if hasMajorityWin: ">" else: "=", center, top + 4, ResultWidth, 110, green, strong = true,
    align = CenterAlign)
  if showsSpeed:
    let before = formatFloat(data["speedBefore"].getFloat, ffDecimal, 2)
    let after = formatFloat(data["speedAfter"].getFloat, ffDecimal, 2)
    image.text("Same damage & armor", center, top + 114, ResultWidth, 22, align = CenterAlign)
    image.text(before & " to " & after & " tiles/s", center, top + 147, ResultWidth, 21,
      muted, align = CenterAlign)
  elif hasMajorityWin:
    image.text($data["wins"].getInt & "/" & $data["trials"].getInt & " wins",
      center, top + 122, ResultWidth, 28, align = CenterAlign)
  else:
    image.text("No majority win", center, top + 114, ResultWidth, 25, align = CenterAlign)
    image.text("Through " & $count & " " & data["unit"].getStr.toLowerAscii,
      center, top + 147, ResultWidth, 21, muted, align = CenterAlign)

proc main() =
  let source = if paramCount() > 0: paramStr(1) else: "docs/lvd-balance/upgrade-matchups.json"
  let
    root = source.parentDir / "upgrade-armies"
    paths = [("archer-arrows", "Archer damage"), ("soldier-sword", "Swordsman damage"),
      ("soldier-armor", "Soldier armor"), ("archer-armor", "Archer armor"),
      ("rider-speed", "Rider speed")]
    height = HeaderHeight + SectionHeader + RowHeight * paths.len + 28
  regular = readFont("../polyworld_art/fonts/Rubik-Regular.ttf")
  bold = readFont("../polyworld_art/fonts/Rubik-Bold.ttf")
  let image = newImage(Width, height)
  image.fill(background)
  image.text("LIGHT vs DARK  /  UPGRADES", Margin, 24, Width - 2 * Margin, 42, gold,
    strong = true)
  var rows = newJObject()
  for row in upgradePosterRows(source):
    rows[row["id"].getStr] = row
  for tier in 1 .. 2:
    let x = Margin + (tier - 1) * (SectionWidth + SectionGap)
    image.box(x, HeaderHeight + 8, SectionWidth, 2, line)
    image.text("TIER " & $tier & " UPGRADES", x + CardGap, HeaderHeight + 20,
      SectionWidth - 2 * CardGap, 34, gold, strong = true)
    image.text(if tier == 1: "vs. base" else: "vs. Tier 1", x + CardGap, HeaderHeight + 27,
      SectionWidth - 2 * CardGap, 23, muted, align = RightAlign)
    for index, (path, effect) in paths:
      let y = HeaderHeight + SectionHeader + index * RowHeight
      image.drawRow(rows[path & "-" & $tier], effect, root, x, y)
  let output = source.parentDir / "poster-upgrades-break-even.png"
  image.writeFile(output)
  echo output, " ", Width, "×", height

main()

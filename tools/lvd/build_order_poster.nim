## nim c -r tools/lvd/build_order_poster.nim docs/lvd-balance/build-orders.json
import std/[algorithm, json, math, os, strutils, tables]
import pixie, chroma, vmath
import ../../games/light_vs_dark/content
import ../../games/light_vs_dark/assets as lvdAssets
import polyworld/assets as sharedAssets
import poster_theme

const
  Margin = 44
  Gap = 22
  Columns = 3
  CardWidth = 1030
  HeaderHeight = 137
  StepsTop = 166
  StepsPerRow = 9
  StepSize = 84
  StepStride = 107
  RowStride = 96

type
  Job = enum
    NoJob, Gold, Wood, ExpansionGold

  BuildStep = object
    action, item: string
    previous, assignment: Job
    count: int

  BuildCard = object
    id, title: string
    tier, halls: int
    seconds: float
    steps: seq[BuildStep]

var regular, bold: Font
var icons: Table[string, Image]

proc text(image: Image, value: string, x, y, width: int, size: float32,
    tint = posterText, strong = false, align = LeftAlign) =
  ## Fits names to the card and keeps icon counts legible.
  let font = if strong: bold else: regular
  font.size = size
  while font.layoutBounds(value).x > width.float32:
    font.size -= 1
  font.paint.color = tint
  image.fillText(font.typeset(value, vec2(width.float32, 100), hAlign = align),
    translate(vec2(x.float32, y.float32)))

proc icon(image: Image, path: string, x, y, size: int) =
  ## Draws a cached game portrait or ability icon.
  if path notin icons:
    icons[path] = readImage(path)
  image.draw(icons[path].resize(size, size), translate(vec2(x.float32, y.float32)))

proc job(name: string): Job =
  ## Maps the saved worker assignment to its resource badge.
  case name
  of "gold": Gold
  of "wood": Wood
  of "expansionGold": ExpansionGold
  else: NoJob

proc addStep(steps: var seq[BuildStep], action, item: string,
    assignment = NoJob, previous = NoJob) =
  ## Batches adjacent identical orders while preserving timeline order.
  let step = BuildStep(action: action, item: item, assignment: assignment,
    previous: previous, count: 1)
  if steps.len > 0:
    let last = steps[^1]
    if last.action == action and last.item == item and last.assignment == assignment and
        last.previous == previous:
      inc steps[^1].count
      return
  steps.add step

proc buildCard(goal: JsonNode): BuildCard =
  ## Projects the fastest measured opening onto a single timeline.
  let
    routes = goal["bestByEconomy"]
    oneHall = routes{"oneHall"}
    twoHalls = routes{"twoHalls"}
    preferred = if twoHalls != nil and
        (oneHall == nil or twoHalls["seconds"].getFloat < oneHall["seconds"].getFloat):
      twoHalls
    else:
      oneHall
    planId = preferred{"plan", "planId"}.getStr
  var measured: JsonNode
  for run in goal["runs"]:
    if run["planId"].getStr == planId and run["completed"].getBool:
      measured = run
      break
  if measured == nil:
    raise newException(ValueError, "Missing completed opening for " & goal["id"].getStr)
  result.id = goal["id"].getStr
  result.title = goal["title"].getStr
  result.halls = measured["finalCounts"]["TownHallBuilding"].getInt
  result.seconds = measured["seconds"].getFloat
  result.tier = case result.id
    of "archers", "soldiers": 1
    of "spiders", "daemon": 3
    else: 2
  var workerJobs: Table[int, Job]
  for event in measured["events"]:
    let
      action = event["kind"].getStr
      item = event{"item"}.getStr
    if action in ["build", "research", "upgrade", "cast", "train"]:
      let assignment = if item == $PeonUnit: event{"job"}.getStr.job else: NoJob
      result.steps.addStep(action, item, assignment)
    elif action in ["scout", "gather"]:
      let assignment = item.job
      if assignment == NoJob:
        continue
      let
        worker = event["worker"].getInt
        previous = workerJobs.getOrDefault(worker)
      if previous == NoJob and event["tick"].getInt == 0:
        result.steps.addStep("assign", $PeonUnit, assignment)
      elif previous != NoJob and previous != assignment:
        result.steps.addStep("switch", $PeonUnit, assignment, previous)
      workerJobs[worker] = assignment

proc stepArt(step: BuildStep): string =
  ## Uses build and upgrade portraits, and the game's spell art.
  case step.action
  of "build":
    lvdAssets.buildingPortraitPath(LightPlayer, parseEnum[BuildingKind](step.item))
  of "upgrade":
    lvdAssets.towerUpgradePortraitPath(parseEnum[TowerUpgrade](step.item))
  of "train", "assign", "switch":
    lvdAssets.unitPortraitPath(LightPlayer, parseEnum[UnitKind](step.item))
  of "research":
    lvdAssets.researchIconPath(parseEnum[ResearchKind](step.item), 1)
  of "cast":
    lvdAssets.researchIconPath(spellResearch(parseEnum[SpellKind](step.item)), 1)
  else:
    raise newException(ValueError, "Unknown build step " & step.action)

proc rightArrow(image: Image, x, y: int, length = 14) =
  ## Connects one icon to the next in reading order.
  let ctx = newContext(image)
  ctx.lineWidth = 2.5
  ctx.strokeStyle = posterGold
  let tip = vec2((x + length).float32, y.float32)
  ctx.beginPath()
  ctx.moveTo(vec2(x.float32, y.float32))
  ctx.lineTo(tip)
  ctx.moveTo(tip + vec2(-5, -5))
  ctx.lineTo(tip)
  ctx.lineTo(tip + vec2(-5, 5))
  ctx.stroke()

proc resourceIcon(assignment: Job): string =
  ## Returns the badge shown on an assigned worker.
  case assignment
  of Gold: sharedAssets.IconDir / "gold.png"
  of Wood: sharedAssets.IconDir / "wood.png"
  of ExpansionGold: lvdAssets.buildingPortraitPath(LightPlayer, GoldMineBuilding)
  else: raise newException(ValueError, "Worker icon needs a resource")

proc drawStep(image: Image, step: BuildStep, x, y: int) =
  ## Labels training, worker switches, and casts on the relevant icon.
  image.posterFrame(x, y, StepSize, StepSize)
  image.icon(step.stepArt, x + 6, y + 6, StepSize - 12)
  if step.action == "train":
    image.posterResult(x + 4, y + 4, 23, 23, passed = true)
    image.text("+", x + 4, y + 1, 23, 20, posterGreen, strong = true, align = CenterAlign)
  if step.action == "switch":
    image.posterHeader(x + 4, y + 54, 76, 26)
    image.icon(step.previous.resourceIcon, x + 6, y + 52, 28)
    image.rightArrow(x + 36, y + 67, length = 12)
    image.icon(step.assignment.resourceIcon, x + 50, y + 52, 28)
  elif step.assignment != NoJob:
    image.icon(step.assignment.resourceIcon, x + 47, y + 46, 34)
  if step.action == "cast":
    image.posterResult(x + 4, y + 54, 26, 26, passed = true)
    let ctx = newContext(image)
    let center = vec2((x + 17).float32, (y + 67).float32)
    ctx.fillStyle = posterGreen
    ctx.beginPath()
    ctx.moveTo(center + vec2(0, -9))
    ctx.lineTo(center + vec2(3, -3))
    ctx.lineTo(center + vec2(9, 0))
    ctx.lineTo(center + vec2(3, 3))
    ctx.lineTo(center + vec2(0, 9))
    ctx.lineTo(center + vec2(-3, 3))
    ctx.lineTo(center + vec2(-9, 0))
    ctx.lineTo(center + vec2(-3, -3))
    ctx.closePath()
    ctx.fill()
  if step.count > 1:
    image.posterHeader(x + 47, y + 4, 33, 24)
    image.text("×" & $step.count, x + 47, y + 6, 33, 16, posterGold,
      strong = true, align = CenterAlign)

proc finishTime(seconds: float): string =
  ## Formats the measured match-clock completion time.
  let tenths = int(round(seconds * 10))
  $(tenths div 600) & ":" & align($(tenths div 10 mod 60), 2, '0') & "." & $(tenths mod 10)

proc cardHeight(card: BuildCard): int =
  ## Leaves enough space for every row of the timeline.
  StepsTop + ((card.steps.len + StepsPerRow - 1) div StepsPerRow) * RowStride + 18

proc drawCard(image: Image, card: BuildCard, root: string, x, y, height: int) =
  ## Renders the goal and measured finish above the icon timeline.
  image.posterWindow(x, y, CardWidth, height)
  image.text("TIER " & $card.tier, x + 24, y + 17, 180, 18, posterGold, strong = true)
  let formation = readImage(root / (card.id & ".png"))
  formation.matchPosterMatte(rgbx(28, 28, 29, 255))
  image.draw(formation.resize(335, 126),
    translate(vec2((x + (CardWidth - 335) div 2).float32, (y + 46).float32)))
  image.text(card.title, x + 24, y + 41, CardWidth - 288, 36, strong = true)
  let timeX = x + CardWidth - 242
  image.text(card.seconds.finishTime, timeX, y + 22, 212, 52, posterGreen,
    strong = true, align = RightAlign)
  image.text($card.halls & (if card.halls == 1: " HALL" else: " HALLS"),
    timeX, y + 88, 212, 18, posterMuted, align = RightAlign)
  for index, step in card.steps:
    let
      row = index div StepsPerRow
      column = index mod StepsPerRow
      count = min(StepsPerRow, card.steps.len - row * StepsPerRow)
      atX = x + 34 + column * StepStride
      atY = y + StepsTop + row * RowStride
    image.drawStep(step, atX, atY)
    if column + 1 < count:
      image.rightArrow(atX + StepSize + 4, atY + StepSize div 2)

proc main() =
  ## Renders the compact build poster from the saved game measurements.
  let source = if paramCount() > 0: paramStr(1) else: "docs/lvd-balance/build-orders.json"
  let report = parseFile(source)
  let root = source.parentDir / "build-armies"
  regular = readFont(sharedAssets.DefaultFontPath)
  bold = readFont(sharedAssets.BoldFontPath)
  var goals = initTable[string, JsonNode]()
  for goal in report["goals"]:
    goals[goal["id"].getStr] = goal
  var cards: seq[BuildCard]
  for id in ["archers", "soldiers", "mixed", "riders", "guard-towers", "cannon-towers",
      "catapults", "spiders", "daemon"]:
    cards.add goals[id].buildCard
  cards.sort(proc(a, b: BuildCard): int = cmp(a.seconds, b.seconds))
  var rowHeights = newSeq[int]((cards.len + Columns - 1) div Columns)
  for i, card in cards:
    rowHeights[i div Columns] = max(rowHeights[i div Columns], card.cardHeight)
  var height = HeaderHeight + 18
  for rowHeight in rowHeights:
    height += rowHeight + Gap
  let
    width = Columns * CardWidth + (Columns - 1) * Gap + 2 * Margin
  loadPosterTheme()
  let image = newImage(width, height)
  image.fill(posterBackground)
  image.posterLogo(Margin, 9, 112)
  image.text("BUILD ORDERS", Margin + 166, 24, 740, 54, strong = true)
  image.text("Battle Map · 1v1 · Read left to right, then down · + means train",
    Margin + 170, 89, 840, 22, posterMuted)
  var top = HeaderHeight
  for i, card in cards:
    image.drawCard(card, root, Margin + (i mod Columns) * (CardWidth + Gap),
      top, rowHeights[i div Columns])
    if (i + 1) mod Columns == 0:
      top += rowHeights[i div Columns] + Gap
  let target = source.parentDir / "poster-build-orders.png"
  image.writeFile(target)
  echo target, " ", width, "×", height

main()

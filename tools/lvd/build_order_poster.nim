## nim c -r tools/lvd/build_order_poster.nim docs/lvd-balance/build-orders.json
import std/[json, os, strutils, tables]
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
  StepsTop = 224
  StepsPerRow = 7
  StepSize = 100
  StepStride = 129
  WorkerSize = 64

type
  Job = enum
    NoJob, Gold, Wood, ExpansionGold

  BuildStep = object
    action, item: string
    count: int

  BuildCard = object
    id, title: string
    tier: int
    steps: seq[BuildStep]
    opening, trainees: array[Job, int]
    switches: array[Job, array[Job, int]]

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

proc buildCard(goal: JsonNode): BuildCard =
  ## Projects the fastest measured opening onto its build and worker summaries.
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
  result.tier = case result.id
    of "archers", "soldiers": 1
    of "spiders", "daemon": 3
    else: 2
  var workerJobs: Table[int, Job]
  for event in measured["events"]:
    let
      action = event["kind"].getStr
      item = event{"item"}.getStr
    if action in ["build", "research", "upgrade", "cast"] or
        (action == "train" and item == $MageUnit):
      if result.steps.len > 0 and result.steps[^1].action == action and
          result.steps[^1].item == item:
        inc result.steps[^1].count
      else:
        result.steps.add BuildStep(action: action, item: item, count: 1)
    elif action == "train" and item == $PeonUnit:
      let assignment = event{"job"}.getStr.job
      if assignment != NoJob:
        inc result.trainees[assignment]
    elif action in ["scout", "gather"]:
      let assignment = item.job
      if assignment == NoJob:
        continue
      let
        worker = event["worker"].getInt
        previous = workerJobs.getOrDefault(worker)
      if previous == NoJob and event["tick"].getInt == 0:
        inc result.opening[assignment]
      elif previous != NoJob and previous != assignment:
        inc result.switches[previous][assignment]
      workerJobs[worker] = assignment

proc stepArt(step: BuildStep): string =
  ## Uses build and upgrade portraits, and the game's spell art.
  case step.action
  of "build":
    lvdAssets.buildingPortraitPath(LightPlayer, parseEnum[BuildingKind](step.item))
  of "upgrade":
    lvdAssets.towerUpgradePortraitPath(parseEnum[TowerUpgrade](step.item))
  of "train":
    lvdAssets.unitPortraitPath(LightPlayer, parseEnum[UnitKind](step.item))
  of "research":
    lvdAssets.researchIconPath(parseEnum[ResearchKind](step.item), 1)
  of "cast":
    lvdAssets.researchIconPath(spellResearch(parseEnum[SpellKind](step.item)), 1)
  else:
    raise newException(ValueError, "Unknown build step " & step.action)

proc leftArrow(image: Image, x, y: int) =
  ## Connects one icon to the next in reading order.
  let ctx = newContext(image)
  ctx.lineWidth = 2.5
  ctx.strokeStyle = posterGold
  let tip = vec2(x.float32, y.float32)
  ctx.beginPath()
  ctx.moveTo(tip + vec2(16, 0))
  ctx.lineTo(tip)
  ctx.moveTo(tip + vec2(5, -5))
  ctx.lineTo(tip)
  ctx.lineTo(tip + vec2(5, 5))
  ctx.stroke()

proc drawStep(image: Image, step: BuildStep, x, y: int) =
  ## Shows one order and marks repeated commands and summoning casts.
  image.posterFrame(x, y, StepSize, StepSize)
  image.icon(step.stepArt, x + 6, y + 6, StepSize - 12)
  if step.action == "cast":
    image.posterResult(x + 4, y + 68, 28, 28, passed = true)
    let ctx = newContext(image)
    let center = vec2((x + 18).float32, (y + 82).float32)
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
    image.posterHeader(x + 56, y + 4, 41, 28)
    image.text("×" & $step.count, x + 56, y + 6, 41, 18, posterGold,
      strong = true, align = CenterAlign)

proc worker(image: Image, assignment: Job, x, y, count: int) =
  ## Layers the resource icon onto the worker portrait.
  let resource = case assignment
    of Gold: sharedAssets.IconDir / "gold.png"
    of Wood: sharedAssets.IconDir / "wood.png"
    of ExpansionGold: lvdAssets.buildingPortraitPath(LightPlayer, GoldMineBuilding)
    else: raise newException(ValueError, "Worker icon needs a resource")
  image.posterFrame(x, y, WorkerSize, WorkerSize)
  image.icon(lvdAssets.unitPortraitPath(LightPlayer, PeonUnit), x + 4, y + 4, WorkerSize - 8)
  image.icon(resource, x + 34, y + 33, 34)
  if count > 0:
    image.text($count, x + WorkerSize + 6, y + 15, 20, 22, strong = true)

proc workerGroup(image: Image, assignments: array[Job, int], label: string, right, y: int) =
  ## Shows the opening split or where newly trained workers should gather.
  var cursor = right
  for assignment in Gold .. ExpansionGold:
    let count = assignments[assignment]
    if count > 0:
      cursor -= 93
      image.worker(assignment, cursor, y + 26, count)
  if cursor < right:
    image.text(label, cursor, y, right - cursor, 18, posterMuted)

iterator workerSwitches(card: BuildCard): tuple[previous, assignment: Job, count: int] =
  ## Lists worker transfers with at least one recorded reassignment.
  for previous in Gold .. ExpansionGold:
    for assignment in Gold .. ExpansionGold:
      let count = card.switches[previous][assignment]
      if count > 0:
        yield (previous, assignment, count)

proc drawCard(image: Image, card: BuildCard, root: string, x, y, height, rows: int) =
  ## Renders the goal, its ordered tech icons, and its worker assignments.
  image.posterWindow(x, y, CardWidth, height)
  image.text("TIER " & $card.tier, x + 24, y + 17, 180, 18, posterGold, strong = true)
  let formation = readImage(root / (card.id & ".png"))
  formation.matchPosterMatte(rgbx(28, 28, 29, 255))
  image.draw(formation.resize(440, 165),
    translate(vec2((x + (CardWidth - 440) div 2).float32, (y + 66).float32)))
  image.text(card.title, x + 24, y + 41, CardWidth - 48, 36, strong = true)
  for index, step in card.steps:
    let
      row = index div StepsPerRow
      column = index mod StepsPerRow
      count = min(StepsPerRow, card.steps.len - row * StepsPerRow)
      lineWidth = (count - 1) * StepStride + StepSize
      atX = x + (CardWidth + lineWidth) div 2 - StepSize - column * StepStride
      atY = y + StepsTop + row * (StepSize + 10)
    image.drawStep(step, atX, atY)
    if column + 1 < count:
      image.leftArrow(atX - 23, atY + StepSize div 2)
  let workerY = y + StepsTop + rows * (StepSize + 10) + 9
  image.workerGroup(card.opening, "Starting workers", x + CardWidth - 25, workerY)
  image.workerGroup(card.trainees, "Train workers", x + 2 * CardWidth div 3 - 9, workerY)
  let switchRight = x + CardWidth div 3 - 20
  var switchTop = workerY + 26
  for (previous, assignment, count) in card.workerSwitches:
    image.worker(previous, switchRight - 91, switchTop, count)
    image.leftArrow(switchRight - 117, switchTop + 32)
    image.worker(assignment, switchRight - 187, switchTop, 0)
    switchTop += WorkerSize + 10
  if switchTop > workerY + 26:
    image.text("Later switch", switchRight - 187, workerY, 187, 18, posterMuted)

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
  var stepRows = 1
  var switchRows = 1
  for id in ["archers", "soldiers", "mixed", "riders", "guard-towers", "cannon-towers",
      "catapults", "spiders", "daemon"]:
    let card = goals[id].buildCard
    cards.add card
    stepRows = max(stepRows, (card.steps.len + StepsPerRow - 1) div StepsPerRow)
    var switches = 0
    for transfer in card.workerSwitches:
      inc switches
    switchRows = max(switchRows, switches)
  let
    cardHeight = StepsTop + stepRows * (StepSize + 10) + 119 +
      (switchRows - 1) * (WorkerSize + 10)
    width = Columns * CardWidth + (Columns - 1) * Gap + 2 * Margin
    height = HeaderHeight + ((cards.len + Columns - 1) div Columns) * (cardHeight + Gap) + 18
  loadPosterTheme()
  let image = newImage(width, height)
  image.fill(posterBackground)
  image.posterLogo(Margin, 9, 112)
  image.text("BUILD ORDERS", Margin + 166, 24, 740, 54, strong = true)
  image.text("Battle Map · 1v1 · Read each build from right to left",
    Margin + 170, 89, 840, 22, posterMuted)
  for i, card in cards:
    image.drawCard(card, root, Margin + (i mod Columns) * (CardWidth + Gap),
      HeaderHeight + (i div Columns) * (cardHeight + Gap), cardHeight, stepRows)
  let target = source.parentDir / "poster-build-orders.png"
  image.writeFile(target)
  echo target, " ", width, "×", height

main()

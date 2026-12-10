## nim c -r tools/lvd/build_order_poster.nim docs/lvd-balance/build-orders.json
import std/[json, math, os, strutils, tables]
import pixie, chroma, vmath

const
  Margin = 56
  Gap = 28
  CardWidth = 1300
  HeaderHeight = 176
  CardHeader = 294
  FormationWidth = 520
  FormationHeight = 195
  LineHeight = 34
  ColumnWidth = (CardWidth - 3 * Gap) div 2
  FooterHeight = 108

let
  background = parseHtmlColor("#0b1119")
  card = parseHtmlColor("#141e2b")
  rule = parseHtmlColor("#354456")
  white = parseHtmlColor("#eff3f9")
  muted = parseHtmlColor("#b2bfd1")
  gold = parseHtmlColor("#e5bf78")
  green = parseHtmlColor("#8bdfb5")

type
  Step = object
    action, item: string
    first, last: float
    count: int

  BuildCard = object
    id, title, tag, note: string
    hallCount: int
    measured: float
    comparison: string
    production, economy: seq[Step]

var regular, bold: Font

proc box(image: Image, x, y, width, height: int, tint: Color) =
  let ctx = newContext(image)
  ctx.fillStyle = tint
  ctx.fillRect(x.float32, y.float32, width.float32, height.float32)

proc text(image: Image, value: string, x, y, width: int, size: float32,
    tint = white, strong = false) =
  let font = if strong: bold else: regular
  font.size = size
  while font.layoutBounds(value).x > width.float32:
    font.size -= 1
  font.paint.color = tint
  image.fillText(font.typeset(value, vec2(width.float32, 100)),
    translate(vec2(x.float32, y.float32)))

proc clock(seconds: float, tenths = false): string =
  let deciseconds = int(round(seconds * 10))
  let whole = if tenths: deciseconds div 10 else: int(seconds)
  result = $(whole div 60) & ":" & align($(whole mod 60), 2, '0')
  if tenths: result.add "." & $(deciseconds mod 10)

proc itemName(item: string): string =
  case item
  of "PeonUnit": "Worker"
  of "ClericUnit": "Necrolyte"
  of "MageUnit": "Warlock"
  of "KnightUnit": "Rider"
  of "StablesBuilding": "Lizard Den"
  of "LumberMillBuilding": "Lumber Mill"
  of "TownHallBuilding": "Town Hall"
  of "SpidersResearch", "SpidersSpell": "Summon Spiders"
  of "DaemonResearch", "DaemonSpell": "Summon Daemon"
  of "FleshBindResearch": "Flesh Bind"
  of "GuardTowerUpgrade": "Guard Tower"
  of "CannonTowerUpgrade": "Cannon Tower"
  else: item.replace("Building", "").replace("Unit", "")

proc addStep(steps: var seq[Step], event: JsonNode, action, item: string) =
  let second = event["second"].getFloat
  if steps.len > 0 and steps[^1].action == action and steps[^1].item == item:
    inc steps[^1].count
    steps[^1].last = second
  else:
    steps.add Step(action: action, item: item, first: second, last: second, count: 1)

proc hallLabel(count: int): string =
  if count == 1: "1 HALL" else: "2 HALLS"

proc routeWorker(steps: var seq[Step], jobs: var Table[int, string],
    event: JsonNode, job, destination, resource: string) =
  let worker = event["worker"].getInt
  let previous = jobs.getOrDefault(worker)
  if previous == job: return
  if previous.len == 0:
    steps.addStep(event, "Send", destination)
  else:
    let origin = if previous == "expansionGold": "expansion gold" else: previous
    steps.addStep(event, "Switch", "from " & origin & " to " & resource)
  jobs[worker] = job

proc buildCard(goal: JsonNode): BuildCard =
  let economy = goal["bestByEconomy"]
  let oneHall = economy.getOrDefault("oneHall")
  let twoHalls = economy.getOrDefault("twoHalls")
  if oneHall == nil and twoHalls == nil:
    raise newException(ValueError, "No completed result for " & goal["id"].getStr)
  let expand = twoHalls != nil and
    (oneHall == nil or twoHalls["seconds"].getFloat < oneHall["seconds"].getFloat)
  let preferred = if expand: twoHalls else: oneHall
  let alternate = if expand: oneHall else: twoHalls
  result.hallCount = if expand: 2 else: 1
  let planId = preferred["plan"]["planId"].getStr
  let runs = goal["runs"]
  var measured: JsonNode
  for run in runs:
    if run["planId"].getStr == planId and run["completed"].getBool:
      measured = run
      break
  if measured == nil or measured["finalCounts"]["TownHallBuilding"].getInt != result.hallCount:
    raise newException(ValueError, "Missing completed replay for " & goal["id"].getStr)
  result.id = goal["id"].getStr
  result.title = goal["title"].getStr
  let tier = case result.id
    of "archers", "soldiers": 1
    of "spiders", "daemon": 3
    else: 2
  result.tag = "TIER " & $tier
  let planned = goal["plannedSeconds"].getFloat
  result.measured = measured["seconds"].getFloat
  let trials = goal.getOrDefault("testedCandidates").getInt(runs.len)
  result.note = "MODEL " & planned.clock(tenths = true) & " · " & $trials & " tested"
  if alternate != nil:
    result.comparison = hallLabel(3 - result.hallCount) & "  " &
      alternate["seconds"].getFloat.clock(tenths = true)
  var gatheringJobs: Table[int, string]
  for event in measured["events"]:
    let kind = event["kind"].getStr
    let item = event.getOrDefault("item").getStr
    case kind
    of "build", "train", "research", "upgrade", "cast":
      if kind == "train" and item == "PeonUnit":
        let label = if event.getOrDefault("job").getStr == "expansionGold":
          "worker at expansion Hall"
        else: "worker"
        result.economy.addStep(event, "Train", label)
      elif kind == "build" and item == "TownHallBuilding":
        let location = "(" & $event["x"].getInt & ", " & $event["y"].getInt & ")"
        result.production.addStep(event, "Build", "expansion Town Hall at " & location)
      else:
        result.production.addStep(event, kind.capitalizeAscii, item.itemName)
    of "move":
      if item != "MageUnit":
        let destination = item.itemName & " to (" & $event["x"].getInt & ", " & $event["y"].getInt & ")"
        result.production.addStep(event, "Move", destination)
    of "gather":
      let resource = if item == "expansionGold": "expansion mine #" & $event["target"].getInt
        else: item
      let destination = if item == "gold": "to main mine" else: "to " & resource
      result.economy.routeWorker(gatheringJobs, event, item, destination, resource)
    of "scout":
      if item == "wood":
        result.economy.routeWorker(gatheringJobs, event, item, "toward trees", item)
      else:
        result.economy.addStep(event, "Send", "toward the " & item)
    else: discard

proc s(value: JsonNode, key, fallback: string): string =
  value.getOrDefault(key).getStr(fallback)

proc n(value: JsonNode, key: string, fallback: int): int =
  value.getOrDefault(key).getInt(fallback)

proc stepLabel(step: Step): string =
  result = step.action & " "
  if step.action in ["Send", "Switch"]:
    result.add $step.count & (if step.count == 1: " worker " else: " workers ") & step.item
  else:
    if step.count > 1: result.add $step.count & "× "
    result.add step.item

proc drawSteps(image: Image, steps: seq[Step], title: string, x, y: int) =
  image.text(title, x, y, ColumnWidth, 23, gold, strong = true)
  for i, step in steps:
    let baseline = y + 38 + i * LineHeight
    var timing = step.first.clock
    if timing != step.last.clock: timing.add "–" & step.last.clock
    image.text(timing, x, baseline, 118, 20, muted)
    image.text(step.stepLabel, x + 124, baseline - 2, ColumnWidth - 124, 25)

proc drawCard(image: Image, data: BuildCard, root: string, x, y, height: int) =
  image.box(x, y, CardWidth, height, card)
  image.box(x, y, CardWidth, 3, rule)
  image.text(data.tag, x + Gap, y + 20, CardWidth - Gap * 2, 20, gold,
    strong = true)
  let timingX = x + CardWidth - Gap - 275
  image.text(data.title, x + Gap, y + 49, timingX - x - Gap * 2, 39, strong = true)
  let formation = readImage(root / (data.id & ".png"))
  image.draw(formation.resize(FormationWidth, FormationHeight),
    translate(vec2((x + Gap).float32, (y + 91).float32)))
  image.text(data.hallCount.hallLabel & "  " & data.measured.clock(tenths = true), timingX,
    y + 42, 275, 36, green, strong = true)
  if data.comparison.len > 0:
    image.text(data.comparison, timingX, y + 94, 275, 25, gold)
  image.text(data.note, timingX, y + 140, 275, 20, muted)
  image.box(x + Gap, y + CardHeader - 14, CardWidth - 2 * Gap, 2, rule)
  image.drawSteps(data.production, "BUILD ORDER", x + Gap, y + CardHeader)
  image.drawSteps(data.economy, "MINE · WOOD · WORKERS", x + 2 * Gap + ColumnWidth,
    y + CardHeader)

proc main() =
  let source = if paramCount() > 0: paramStr(1) else: "docs/lvd-balance/build-orders.json"
  let report = parseFile(source)
  let scenario = report["scenario"]
  let root = source.parentDir / "build-armies"
  regular = readFont("../polyworld_art/fonts/Rubik-Regular.ttf")
  bold = readFont("../polyworld_art/fonts/Rubik-Bold.ttf")
  var goals = initTable[string, JsonNode]()
  for goal in report["goals"]:
    goals[goal["id"].getStr] = goal
  var cards: seq[BuildCard]
  for id in ["archers", "soldiers", "mixed", "riders", "guard-towers", "cannon-towers",
      "catapults", "spiders", "daemon"]:
    cards.add goals[id].buildCard
  let width = 2 * CardWidth + 2 * Margin + Gap
  var height = HeaderHeight + FooterHeight
  var rowHeights: seq[int]
  for i in countup(0, cards.high, 2):
    let left = max(cards[i].economy.len, cards[i].production.len)
    let right = if i < cards.high: max(cards[i + 1].economy.len, cards[i + 1].production.len) else: 0
    let rowHeight = CardHeader + 45 + LineHeight * max(left, right) + Gap
    rowHeights.add rowHeight
    height += rowHeight + Gap
  let image = newImage(width, height)
  image.fill(background)
  image.text("LIGHT vs DARK  /  BUILD ORDERS", Margin, 27, width - 2 * Margin, 54, white,
    strong = true)
  let start = scenario.s("map", "Battle Map") & " · 1v1 · Seed " & $scenario.n("seed", 42) &
    " · Idle opponent · " & $scenario.n("startingWorkers", 5) & " workers · " &
    $scenario.n("startingGold", 1000) & " gold · " & $scenario.n("startingWood", 400) & " wood"
  image.text(start, Margin, 104, width - 2 * Margin, 27, gold)
  var top = HeaderHeight
  for i, rowHeight in rowHeights:
    let paired = 2 * i < cards.high
    image.drawCard(cards[2 * i], root, if paired: Margin else: (width - CardWidth) div 2,
      top, rowHeight)
    if paired:
      image.drawCard(cards[2 * i + 1], root, Margin + CardWidth + Gap, top, rowHeight)
    top += rowHeight + Gap
  image.text("Each card shows the fastest measured build. The alternate Town Hall count appears where measured.",
    Margin, top + 2, width - 2 * Margin, 25, white)
  image.text("Times use the match clock. Farms are included wherever the build needs food capacity.",
    Margin, top + 42, width - 2 * Margin, 23, muted)
  let target = source.parentDir / "poster-build-orders.png"
  image.writeFile(target)
  echo target, " ", width, "×", height

main()

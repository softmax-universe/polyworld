## What a bot seat's policy observes, as the player's cogent reads it: the
## view holds what the program itself read on the same tick and nothing the
## fog hides, and reading it changes nothing in the match.
import std/[json, strutils, unittest]
import bassy
import polyworld/policyhosts
import ../[bots, cogentseats, multiplayer, presets, sim]

const
  # Copies what it observes into globals and arrays, and gives no orders.
  Watcher = """
dim ids(8)
dim kinds(8)
dim xs(8)
dim ys(8)
dim hps(8)
seenGold = gold
seenWood = wood
seenCount = obsCount
seenHomeX = homeX
seenEnemy = enemyPlayer
seenEnemyHomeX = enemyHomeX
seenTick = worldTick
index = 0
while index < 8
  ids(index) = obsId(index)
  kinds(index) = obsKind(index)
  xs(index) = obsX(index)
  ys(index) = obsY(index)
  hps(index) = obsHp(index)
  index = index + 1
wend
"""

proc smallMatch(sources: openArray[string]): Game =
  var config = defaultConfig(sources.len)
  config.maxTicks = 4000
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
    expansions: 0)
  config.players.setLen(sources.len)
  newLocalMatch(config, sources)

proc value(view: BotView, name: string): int32 =
  for entry in view.data:
    if entry.name == name:
      return entry.value
  raise newException(KeyError, name)

suite "LvD bot view":
  test "the view is what the program read on the same tick":
    let game = smallMatch(["", Watcher])
    var view: BotView
    proc decide(w: World) =
      game.runBotDecisions()
      # The program gave no orders, so the world is as it saw it.
      view = game.observe(1)
    for _ in 0 ..< 3:
      game.world.tickWorld(decide)
    let runtime = game.brains[1].runtime
    proc global(name: string): int32 = runtime.getGlobal(name)
    check view.tick == 3 and global("seenTick") == 3
    check view.value("gold") == global("seenGold")
    check view.value("wood") == global("seenWood")
    check view.value("obsCount") == global("seenCount")
    check view.entities.len == int(global("seenCount"))
    check view.value("homeX") == global("seenHomeX")
    check view.value("enemyPlayer") == global("seenEnemy")
    check view.value("enemyHomeX") == global("seenEnemyHomeX")
    check view.value("selfPlayer") == 1
    check view.entities.len >= 8
    let arrays = readGlobals(runtime, @["ids", "kinds", "xs", "ys", "hps"],
      8, 4096)["arrays"]
    for index in 0 ..< 8:
      let entity = view.entities[index]
      check arrays["ids"][index].getInt == entity.id
      check arrays["kinds"][index].getInt == entity.kind
      check arrays["xs"][index].getInt == entity.x
      check arrays["ys"][index].getInt == entity.y
      check arrays["hps"][index].getInt == entity.hp

  test "the fog hides from the view what it hides from the program":
    let game = smallMatch(["", Watcher])
    proc decide(w: World) = game.runBotDecisions()
    game.world.tickWorld(decide)
    let view = game.observe(1)
    var own, foreign = 0
    for entity in view.entities:
      if entity.kind == ObservedBuilding or entity.kind == ObservedUnit:
        if entity.owner == 1: inc own
        elif entity.owner >= 0: inc foreign
    check own > 0
    # The other player starts across the map, out of sight.
    check foreign == 0

  test "reading the view changes nothing in the match":
    proc final(observing: bool): uint64 =
      let game = smallMatch(["", Watcher])
      proc decide(w: World) = game.runBotDecisions()
      for _ in 0 ..< 200:
        game.world.tickWorld(decide)
        if observing:
          discard game.observe(1)
          discard game.observe(0)
      game.stateHash()
    check final(true) == final(false)

proc refused(kind: string, action: proc()): bool =
  try:
    action()
  except SeatError as problem:
    result = problem.kind == kind

suite "LvD bot view for the cogent":
  test "a watched seat is viewed, and only a seat this client runs":
    resetSeats()
    check watchedView() == %*{"seat": nil}
    check refused("not_found", proc() = watchSeat(1))
    check refused("invalid", proc() = discard seatView())
    let game = smallMatch(["", Watcher])
    proc decide(w: World) = game.runBotDecisions()
    watchSeats(game)
    game.world.tickWorld(decide)
    check refused("forbidden", proc() = watchSeat(0))
    check refused("forbidden", proc() = discard seatView(0))
    check refused("forbidden", proc() = discard seatMap(0))
    check refused("not_found", proc() = watchSeat(7))
    check watchedSeat() == -1
    # A pull names its seat and needs no watch.
    check seatView(1)["seat"].getInt == 1
    watchSeat(1)
    let view = watchedView()
    check view == seatView() and view["tick"].getInt == 1
    check view["data"]["selfPlayer"].getInt == 1
    check view["data"]["gold"].getInt == game.world.players[1].gold
    check view["fields"].len == 12 and view["fields"][4].getStr == "x"
    check view["entities"].len == view["data"]["obsCount"].getInt
    check view["entities"][0].len == 12
    check view["research"].len > 0 and view["unit_limit"].getInt > 0
    check not view.hasKey("cut")

    # What does not fit is cut from the end and counted.
    let small = seatView(1, 2000)
    check len($small) <= 2000 and small["cut"].getInt > 0
    check small["entities"].len + small["cut"].getInt == view["entities"].len

    # Waiting messages are read and left for the program.
    check tellSeat(1, "hold") == 1
    check watchedView()["mailbox"] == %*{"unread": 1,
      "messages": [{"from": 1, "text": "hold"}]}
    check botSeats()[0].unread == 1

    # The map, tile by tile.
    let
      map = seatMap(1)
      size = map["size"].getInt
    check size == 90 and map["passable"].getStr.len == size * size
    check map["explored"].getStr.len == size * size
    check '1' in map["visible"].getStr and '0' in map["visible"].getStr

    # Looking back: the programs do not run there.
    game.historyPlayback = true
    check refused("failed", proc() = discard seatView(1))
    check refused("failed", proc() = discard seatMap(1))
    check watchedView() == %*{"seat": 1, "paused": "history"}
    game.historyPlayback = false

    # Stopping, and a new match, leave no seat watched.
    watchSeat(-1)
    check watchedView() == %*{"seat": nil}
    watchSeat(1)
    let next = smallMatch(["", Watcher])
    watchSeats(next)
    check watchedSeat() == -1 and watchedView() == %*{"seat": nil}
    resetSeats()

  test "the legend names every kind":
    let legend = viewLegend()
    check "0 PeonUnit" in legend and "8 GoldMineBuilding" in legend
    check "UnitDying" in legend and "BuildingComplete" in legend

  test "the cogent's guide fits a registration":
    # AIDE 2 takes a guide of at most 32 KiB. The sensors' and actuators'
    # descriptions hold the detail.
    const guideBytes = staticRead("../cogentguide.md").len
    check guideBytes <= 32 * 1024

  test "a map too large to send whole is refused":
    var config = defaultConfig(2)
    config.maxTicks = 100
    config.mapSettings = MapSettings(layout: RandomLayout, size: 420,
      expansions: 0)
    config.players.setLen(2)
    let game = newLocalMatch(config, ["", Watcher])
    watchSeats(game)
    check refused("failed", proc() = discard seatMap(1))
    resetSeats()

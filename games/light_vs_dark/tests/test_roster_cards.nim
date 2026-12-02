import std/[sequtils, unittest]
import bumpy, silky, vmath
import ../[lobbies, factions, presets]

suite "LvD roster card layout and faction colors":
  test "player cards use the same dimensions as GotA seats":
    let layout = LobbyLayout(left: vec2(32, 150), leftWidth: 930)
    check rosterCardSize(layout) == vec2(435, 78)
    check rosterCardPosition(layout, 1, 0) == rosterCardPosition(layout, 0, 0) + vec2(455, 0)
    for index in 0 ..< 64:
      check rosterCardPosition(layout, index, 0) ==
        layout.left + vec2((20 + (index mod 2) * 455).float32, (132 + (index div 2) * 88).float32)
    check rosterCardPosition(layout, 63, 0) == layout.left + vec2(475, 2860)

  test "scroll reaches the last seat without overlapping fixed controls":
    for panelHeight in [622.0'f, 712.0'f, 820.0'f]:
      let layout = LobbyLayout(left: vec2(32, 150), leftWidth: 930,
        panelHeight: panelHeight)
      let viewport = rosterViewport(layout)
      check viewport.xy == rosterCardPosition(layout, 0)
      check viewport.y + viewport.h < rosterControlsPosition(layout).y
      for count in [1, 2, 3, 10, 63, 64]:
        let height = rosterContentHeight(count)
        let scroll = rosterScrollPosition(layout, height, 10000)
        let last = rosterCardPosition(layout, count - 1, scroll)
        check last.y >= viewport.y
        check last.y + rosterCardSize(layout).y <= viewport.y + viewport.h
        check rosterScrollPosition(layout, height, -100) == 0
      check rosterScrollPosition(layout, rosterContentHeight(2), 10000) == 0
      check rosterContentHeight(0) == 0
      check rosterContentHeight(63) == rosterContentHeight(64)
      let middleScroll = rosterScrollPosition(layout, rosterContentHeight(64), 88)
      check rosterCardPosition(layout, 2, middleScroll) == viewport.xy
      check rosterOwnsScroll(layout, rosterContentHeight(64), viewport.xy + vec2(10))
      check not rosterOwnsScroll(layout, rosterContentHeight(2), viewport.xy + vec2(10))
      check not rosterOwnsScroll(layout, rosterContentHeight(64), rosterControlsPosition(layout) + vec2(10))

  test "roster clip excludes hidden seats and leaves controls outside":
    let layout = LobbyLayout(left: vec2(32, 150), leftWidth: 930, panelHeight: 712)
    let sk = Silky()
    sk.pushClipRect(rect(0, 0, 1514, 970))
    sk.pushRosterClip(layout)
    check overlaps(rosterCardPosition(layout, 0) + vec2(10), sk.clipRect)
    check not overlaps(rosterCardPosition(layout, 63) + vec2(10), sk.clipRect)
    check not overlaps(rosterControlsPosition(layout) + vec2(10), sk.clipRect)
    # A partially visible row must not receive input below the viewport,
    # including the Add player button underneath its un-clipped rectangle.
    let controls = rosterControlsPosition(layout) + vec2(10)
    check overlaps(controls, rect(rosterCardPosition(layout, 8), rosterCardSize(layout)))
    check not overlaps(controls, sk.clipRect)
    let last = rosterCardPosition(layout, 63,
      rosterScrollPosition(layout, rosterContentHeight(64), 10000))
    check overlaps(last + vec2(10), sk.clipRect)
    check overlaps(last + rosterCardSize(layout) - vec2(1), sk.clipRect)
    sk.popClipRect()
    check overlaps(rosterControlsPosition(layout) + vec2(10), sk.clipRect)
    sk.popClipRect()

  test "fixed teams use distinct sections without changing seat numbers":
    var config = defaultConfig(6)
    config.teamCount = 3
    config.diplomacySettings.teams = @[1'i32, 0, 0, 1, 0, 2]
    let grid = config.rosterGrid()
    check grid.headings.mapIt(it.team) == @[0, 1, 2]
    check grid.cards.mapIt(it.seat) == @[1, 2, 4, 0, 3, 5]
    check grid.cards.mapIt(it.column) == @[0, 1, 0, 0, 1, 0]
    check grid.cards[3].offsetY > grid.cards[2].offsetY + 78
    config.assignTeam(1, 2)
    check config.rosterGrid().cards.mapIt(it.seat) == @[2, 4, 0, 3, 1, 5]
    config.diplomacySettings.enabled = true
    let flat = config.rosterGrid()
    check flat.headings.len == 0
    check flat.cards.mapIt(it.seat) == @[0, 1, 2, 3, 4, 5]
    check flat.height == rosterContentHeight(6)

  test "group headings count toward scrolling and card hit-testing":
    let
      layout = LobbyLayout(left: vec2(32, 150), leftWidth: 930, panelHeight: 712)
      grid = LvdConfig(playerCount: 64).rosterGrid()
      last = grid.cards[^1]
      scroll = rosterScrollPosition(layout, grid.height, 10000)
      firstHeading = rosterViewport(layout).xy + vec2(10)
      lastPoint = rosterCardPosition(layout, last, scroll) + vec2(10)
    check rosterOwnsScroll(layout, grid.height, firstHeading)
    check not rosterCardHit(layout, grid.cards[0], 0, firstHeading)
    check not rosterCardHit(layout, last, 0, rosterCardPosition(layout, last) + vec2(10))
    check rosterCardHit(layout, last, scroll, lastPoint)
    check teamBadgeHit(layout, last, scroll, teamBadgeRect(layout, last, scroll).xy + vec2(4))

  test "card colors match the seeded in-game faction order":
    for seed in [0'i32, 47, 2026]:
      let order = factionOrder(seed.int64)
      var config = LvdConfig(playerCount: 64)
      config.seed = seed
      config.diplomacySettings.enabled = true
      let colors = config.rosterColors()
      for player in 0 ..< 64:
        check colors[player] == FactionColors[order[Faction(player mod FactionFiles.len)]]

  test "a two-team setup previews the warm and cool seat colors":
    var config = defaultConfig(6)
    config.teamCount = 2
    config.diplomacySettings.teams = @[]
    check config.rosterColors() == @[FactionColors[Alizarin], FactionColors[PeterRiver],
      FactionColors[Carrot], FactionColors[Amethyst], FactionColors[SunFlower],
      FactionColors[WetAsphalt]]

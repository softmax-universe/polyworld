## Production HUD draw commands and context priority, without a GL context.
## This is geometry/state coverage, not a gameplay screenshot.
import std/[importutils, math, os, strutils, tables]
import pixie, silky, silky/drawers/ogl, vmath
import polyworld/chrome
import ../app, ../paths, ../core/[explanations, sim]
import ../play as tableplay
import ../ui/[amethyst, cardfaces, hud, uiscale]

privateAccess(Silky)

var
  game = newGame(Archer, Mage, 42)
  play = initTablePlay(1)
play.resetTable()
play.statusMessage = "Your turn. Select a card to play."
doAssert matchContextCopy(play, game).detail == "Select a card to play."

play.pendingTargeting = true
play.pendingCard = baseCardNamed("Bolt")
let targeting = matchContextCopy(play, game)
doAssert targeting.title.contains("Choose")
doAssert targeting.detail.contains("Bolt:")
doAssert not targeting.detail.contains("Select a card to play")
doAssert targeting.helper.contains("cancel")
play.pendingChoices = @[optionChoice(0)]
doAssert matchContextCopy(play, game) == ("", "", "")
play.pendingChoices.setLen(0)

play.tossPicking = true
play.tossPicks = @[0]
game.pendingToss = PendingToss(player: 0, count: 2,
  source: "Test discard", text: "Discard 2 cards.")
let discarding = matchContextCopy(play, game)
doAssert discarding.title.contains("2 cards (1 chosen)")
doAssert discarding.detail.startsWith("Test discard:")
play.tossPicking = false
play.pendingTargeting = false
play.selectedAttackers = @[1]
doAssert matchContextCopy(play, game).title == "Choose an attack target"
play.selectedAttackers.setLen(0)
play.attackChain = @[AttackLunge()]
doAssert matchContextCopy(play, game).title == "Attacking"
game.gameOver = true
doAssert matchContextCopy(play, game) == ("", "", "")
game.gameOver = false
play.selectedAttackers.setLen(0)
play.attackChain.setLen(0)

setCurrentDir(polyworldRoot())
let cardAssets = artworkRoot() / "cards"
initCardAssets(cardAssets)
let
  builder = buildUiAtlas(cardAssets)
  sk = Silky(atlas: builder.atlas, drawer: Drawer(), inFrame: true)
  heading = sk.atlas.fonts["Heading"]
  classFont = sk.atlas.fonts["Class"]
sk.pushClipRect(rect(0, 0, 2400, 1500))

proc clear() =
  for layer in sk.drawer.layers.mitems:
    layer.setLen(0)

proc references(key: string): bool =
  let entry = sk.atlas.entries[key]
  for vertex in sk.drawer.layers[0]:
    if vertex.uv == vec2(entry.x.float32, entry.y.float32):
      return true

proc positions(key: string): seq[Vec2] =
  let entry = sk.atlas.entries[key]
  for vertex in sk.drawer.layers[0]:
    if vertex.uv.x >= entry.x.float32 and vertex.uv.y >= entry.y.float32 and
        vertex.uv.x <= (entry.x + entry.width).float32 and
        vertex.uv.y <= (entry.y + entry.height).float32:
      result.add vertex.pos

proc drawnBounds(points: seq[Vec2]): Rect =
  doAssert points.len > 0
  var left, top = high(float32)
  var right, bottom = low(float32)
  for point in points:
    left = min(left, point.x); top = min(top, point.y)
    right = max(right, point.x); bottom = max(bottom, point.y)
  rect(left, top, right - left, bottom - top)

block:
  let area = rect(1800, 1200, 460, 126)
  clear()
  sk.paintAmethystTurnButton(area, "End turn", Interaction.None)
  let
    face = positions("amethyst/face/button-turn-gold")
    frame = positions("amethyst/frame/button-turn-gold")
  doAssert face.len > 0 and frame.len > 0
  doAssert not references("amethyst/glow/button-turn-gold")
  for state in [Hovered, Held, Disabled]:
    clear()
    sk.paintAmethystTurnButton(area, "End turn", state)
    doAssert positions("amethyst/face/button-turn-gold") == face
    doAssert positions("amethyst/frame/button-turn-gold") == frame
    doAssert references("amethyst/glow/button-turn-gold") == (state != Disabled)
    doAssert references("amethyst/light/button-turn-gold") == (state != Disabled)

for available in [320'f32, 560, 920]:
  clear()
  let area = matchTurnRect(1200, available)
  doAssert area.w <= available and abs(area.h - 124.8'f32) < 0.001
  if available == 920:
    doAssert abs(area.w - 728'f32) < 0.001, "Turn box must be 30% wider"
  doAssert area.y + area.h + 8 < MatchContextTop
  doAssert turnSealCounterRect(area).w == turnSealCounterRect(area).h
  sk.drawMatchTurnHeader(1200, available, 123, "Long player name's turn", true)
  doAssert references("amethyst/frame/match-turn-seal")
  doAssert not references("amethyst/frame/dropdown")
  doAssert not references("hud/turn-plaque")
  for vertex in sk.drawer.layers[0]:
    doAssert vertex.pos.x >= area.x - 4 and vertex.pos.x <= area.x + area.w + 4
    doAssert vertex.pos.y >= area.y - 4 and vertex.pos.y <= area.y + area.h + 4

for mirrored in [false, true]:
  for dead in [false, true]:
    for active in [false, true]:
      clear()
      game.players[0].dead = dead
      sk.drawMatchPlayerPanel(vec2(24, 18), game.players[0],
        "A very long player name", active, mirrored, 0)
      doAssert references("amethyst/frame/match-player")
      doAssert references("amethyst/face/match-player")
      doAssert not references("amethyst/frame/panel")
      doAssert references("amethyst/light/match-player") == (active and not dead)
      doAssert references("amethyst/match-class/class-archer")
      doAssert not references("amethyst/icon/class-archer")
      doAssert not references("hud/player-panel")
      doAssert not references("hud/class-archer")
      doAssert references("amethyst/match-stat/life-heart") == not dead
      doAssert not references("hud/life-heart")
game.players[0].dead = false

block:
  var frame, face: seq[Vec2]
  for mirrored in [false, true]:
    for active in [false, true]:
      clear()
      sk.drawMatchPlayerPanel(vec2(24, 18), game.players[0], "Row", active, mirrored, 0)
      if frame.len == 0:
        frame = positions("amethyst/frame/match-player")
        face = positions("amethyst/face/match-player")
      doAssert positions("amethyst/frame/match-player") == frame
      doAssert positions("amethyst/face/match-player") == face
      let
        heart = drawnBounds(positions("amethyst/match-stat/life-heart"))
        glyph = drawnBounds(positions("amethyst/match-class/class-archer"))
        orb = drawnBounds(positions("amethyst/match-stat/energy-gem"))
        rim = drawnBounds(frame)
      doAssert heart.w == round(88 * MatchPlayerPanelScale * 1.15'f)
      doAssert heart.h == heart.w
      doAssert heart.w == round(glyph.w * 1.15'f), "Heart must be 15% larger"
      doAssert orb.w == round(36 * MatchPlayerPanelScale)
      doAssert orb.w ==
        sk.atlas.entries["amethyst/match-stat/energy-gem"].width.float32
      doAssert abs(MatchPlayerPanelWidth - 578) < 0.001 and
        abs(MatchPlayerPanelHeight - 119) < 0.001
      doAssert abs(rim.w - (680 + 24 * AmethystPlayerScale) * 0.85'f32) < 0.001,
        "Frame and native caps must shrink uniformly"
      doAssert abs(heart.x + heart.w * 0.5'f32 - (24 + MatchPlayerPanelWidth * 0.5'f32)) < 0.001
  let original = game.players[0]
  for (energy, capacity) in [(0, 1), (1, 2), (7, 10), (12, 12)]:
    for mirrored in [false, true]:
      clear()
      game.players[0].energy = energy
      game.players[0].totalEnergy = capacity
      sk.drawMatchPlayerPanel(vec2(24, 18), game.players[0], "Row", false, mirrored, 0)
      doAssert positions("amethyst/match-stat/energy-ready").len == (if capacity <= 10: energy * 6 else: 0)
      doAssert positions("amethyst/match-stat/energy-spent").len == (if capacity <= 10: (capacity - energy) * 6 else: 0)
      doAssert positions("amethyst/match-stat/energy-locked").len == (if capacity <= 10: (10 - capacity) * 6 else: 0)
      for vertex in sk.drawer.layers[0]:
        doAssert vertex.pos.x >= 20 and vertex.pos.x <= 24 + MatchPlayerPanelWidth + 4
        doAssert vertex.pos.y >= 14 and vertex.pos.y <= 18 + MatchPlayerPanelHeight + 4
  for life in [1, 9, 20, 99, 100, 1000, 100000]:
    for mirrored in [false, true]:
      clear()
      game.players[0].life = life
      sk.drawMatchPlayerPanel(vec2(24, 18), game.players[0], "Row", false, mirrored, 0)
      let heart = drawnBounds(positions("amethyst/match-stat/life-heart"))
      var digits: seq[Vec2]
      for vertex in sk.drawer.layers[0]:
        if vertex.color != AmethystIvory or
          vertex.pos.x < heart.x or vertex.pos.x > heart.x + heart.w:
            continue
        for fontName, font in sk.atlas.fonts:
          if not fontName.startsWith("Amethyst"):
            continue
          for digit in "0123456789":
            let
              entry = font.entries[$digit][0]
              right = entry.x.float32 + entry.boundsWidth * font.rasterScale
              bottom = entry.y.float32 + entry.boundsHeight * font.rasterScale
            if vertex.uv.x >= entry.x.float32 and
              vertex.uv.y >= entry.y.float32 and
              vertex.uv.x <= right and vertex.uv.y <= bottom:
                digits.add vertex.pos
                break
      doAssert digits.len == ($life).len * 6
      let ink = drawnBounds(digits)
      doAssert ink.x >= heart.x + heart.w * 0.18'f32
      doAssert ink.x + ink.w <= heart.x + heart.w * 0.82'f32
      doAssert ink.y >= heart.y + heart.h * 0.2'f32
      doAssert ink.y + ink.h <= heart.y + heart.h * 0.65'f32,
        "Life text must stay in the heart's broad interior"
  game.players[0] = original

block:
  for view in [vec2(2400, 1500), vec2(1920, 1200)]:
    for count in [2, 4, 7]:
      var previousBottom = 0'f32
      for i in 0 ..< count:
        let area = matchPlayerPanelColumnRect(view, count, i, view.y - 160)
        doAssert area.origin.x + area.size.x == view.x - 24
        doAssert area.size == vec2(578, 119)
        doAssert area.origin.y > previousBottom
        doAssert area.origin.y + area.size.y <= view.y - 160
        previousBottom = area.origin.y + area.size.y
  clear()
  sk.drawRect(vec2(1000, 1000), vec2(12), AmethystIvory)
  let first = sk.drawer.layers[0][0].pos
  sk.drawMatchPlayerPanel(vec2(24, 18), game.players[0], "Row", true, false, 0)
  doAssert sk.drawer.layers[0][0].pos == first, "Panel scaling must not affect other HUD draws"

for available in [320'f32, 560, 920]:
  for targeting in [false, true]:
    clear()
    play.pendingTargeting = targeting
    play.statusMessage = "A lengthy resolved-card status message that must wrap " &
      "inside its own compact message surface without spilling into the scene."
    sk.drawMatchContext(1200, available, play, game)
    doAssert references("amethyst/frame/match-hint")
    doAssert references("amethyst/face/match-hint")
    doAssert not references("amethyst/frame/dropdown")
    doAssert not references("amethyst/frame/match-turn-seal")
    doAssert positions("amethyst/frame/match-hint").len == 54
    doAssert positions("amethyst/face/match-hint").len == 54
    doAssert not references("hud/notice")
    for vertex in sk.drawer.layers[0]:
      doAssert vertex.pos.x.classify notin {fcNan, fcInf, fcNegInf}
      doAssert abs(vertex.pos.x - 1200) <= min(820'f32, available) * 0.5'f32 + 4
      doAssert vertex.pos.y >= MatchContextTop - 4 and
        vertex.pos.y < MatchContextTop + 308
    # Each line is centered across the panel, and the block's ink sits as
    # far from the panel's top as from its bottom.
    let layout = sk.matchContextLayout(1200, available, play, game)
    doAssert layout.lines.len > 0
    var
      top = high(float32)
      bottom = low(float32)
    for line in layout.lines:
      let ink = sk.amethystLabelInk(line.text, line.area, line.font,
        textScale = line.textScale)
      doAssert ink.w > 0 and ink.h > 0
      doAssert abs((ink.x - layout.area.x) -
        (layout.area.x + layout.area.w - ink.x - ink.w)) < 0.01, line.text
      top = min(top, ink.y)
      bottom = max(bottom, ink.y + ink.h)
    doAssert abs((top - layout.area.y) -
      (layout.area.y + layout.area.h - bottom)) < 0.01
block:
  let
    view = vec2(2400, 1500)
    card = cardReadingRect(view)
    inline = sk.cardHintLayout(@[RangedMechanic], card, view)
  doAssert inline.runs[0].text == "Ranged:"
  doAssert inline.runs[0].color == AmethystEdge
  doAssert inline.runs[1].color == AmethystIvory
  doAssert inline.runs[0].baseline.y == inline.runs[1].baseline.y,
    "Description must begin on the title's baseline"
  doAssert inline.runs[0].textScale < 0.72'f32 and inline.runs[1].textScale < 1
  var words: seq[string]
  for run in inline.runs:
    words.add run.text
  doAssert words.join(" ") == "Ranged: " & Explanations[RangedMechanic]
  clear()
  sk.drawCardHints(inline)
  doAssert references("amethyst/frame/match-hint")
  doAssert not references("amethyst/frame/panel")

block:
  # The builder uses the shared hint renderer beside or below its preview.
  # Exercise both placements without card-face textures, which require GL.
  let preview = UiRect(origin: vec2(1720, 40), size: vec2(320, 455))
  for name in ["Sharpshooter", "Post"]:
    let card = baseCardNamed(name)
    for beside in [0'f32, 320]:
      let layout = sk.cardHintLayout(card.mechanics(), preview,
        besideWidth = beside)
      doAssert layout.bounds.xy == preview.origin +
        (if beside > 0: vec2(preview.size.x + 14, 0)
        else: vec2(0, preview.size.y + 14))
      clear()
      sk.drawCardHints(layout)
      doAssert positions("amethyst/frame/match-hint").len == 54
      doAssert positions("amethyst/face/match-hint").len == 54
      doAssert not references("amethyst/frame/panel")
  clear()
  sk.drawCardHints(sk.cardHintLayout(baseCardNamed("Bear").mechanics(), preview))
  doAssert not references("amethyst/frame/match-hint"),
    "Cards without mechanics must not produce an empty hint panel"

block:
  let
    oldMode = uiScaleMode
    oldPercent = uiScalePercent
    oldReference = uiScaleReference
  var allMechanics: seq[Mechanic]
  for mechanic in Mechanic:
    allMechanics.add mechanic
  for percent in [0, 100, 200, 300, 400]:
    uiScaleMode = if percent == 0: AutoUiScale else: CustomUiScale
    uiScalePercent = max(25, percent)
    for density in [1'f32, 2]:
      for points in [vec2(800, 600), vec2(600, 1000), vec2(1280, 900),
          vec2(1920, 1080), vec2(2560, 1440)]:
        let view = points * density / cacUiScale(points * density, HudCanvas, density)
        for detail in ["Row · Archer · Turn 12",
            "A player with an unusually long display name · Warrior · Turn 123"]:
          let layout = sk.matchResultLayout(view, detail)
          doAssert layout.outer.x >= 11.99 and layout.outer.y >= 11.99
          doAssert layout.outer.x + layout.outer.w <= view.x - 11.99
          doAssert layout.outer.y + layout.outer.h <= view.y - 11.99
          # Centered on the screen, not on the board beside the panels.
          doAssert abs(layout.outer.x + layout.outer.w * 0.5'f32 - view.x * 0.5'f32) < 0.01
          doAssert abs(layout.outer.y + layout.outer.h * 0.5'f32 - view.y * 0.5'f32) < 0.01
          doAssert abs(layout.glyph.w / layout.glyph.h - 1) < 0.001
          doAssert layout.heading.y > layout.glyph.y + layout.glyph.h
          doAssert layout.title.y >= layout.heading.y + layout.heading.h
          doAssert layout.detail.y > layout.divider.y + layout.divider.h
        for anchor in [vec2(0), view * 0.5'f32, view, vec2(-100, view.y + 100)]:
          for label in ["Deck 20", "Discard 1000000"]:
            let area = sk.matchPileTooltipRect(view, anchor, label)
            doAssert area.x >= 12 and area.y >= 12
            doAssert area.x + area.w <= view.x - 11.999'f32
            doAssert area.y + area.h <= view.y - 11.999'f32
        for mirrored in [false, true]:
          var card = cardReadingRect(view)
          if mirrored:
            card.origin.x = view.x - 28 - card.size.x
          for mechanics in [@[RangedMechanic], @[HiddenMechanic, LastsMechanic], allMechanics]:
            let layout = sk.cardHintLayout(mechanics, card, view)
            doAssert layout.bounds.x >= 4 and layout.bounds.y >= 4
            doAssert layout.bounds.x + layout.bounds.w <= view.x - 4
            doAssert layout.bounds.y + layout.bounds.h <= view.y - 4
            var titles = 0
            for run in layout.runs:
              if run.font == "AmethystAction":
                inc titles
              doAssert run.baseline.x >= layout.bounds.x + 17
              doAssert run.baseline.x + sk.getTextSize(run.font, run.text).x * run.textScale <=
                layout.bounds.x + layout.bounds.w - 17
              doAssert run.baseline.y >= layout.bounds.y + 17
              doAssert run.baseline.y <= layout.bounds.y + layout.bounds.h - 12
            doAssert titles == mechanics.len, "No mechanic may be omitted to fit"
  uiScaleMode = oldMode
  uiScalePercent = oldPercent
  uiScaleReference = oldReference
block:
  for view in [vec2(2400, 1500), vec2(278, 208)]:
    for discarded in [false, true]:
      for anchor in [vec2(0), view * 0.5'f32, view]:
        clear()
        doAssert sk.drawMatchPileTooltip(view, anchor, discarded, 12345)
        doAssert references("amethyst/frame/match-hint")
        doAssert references("amethyst/face/match-hint")
        doAssert not references("amethyst/frame/dropdown")
        doAssert positions("amethyst/frame/match-hint").len == 54
        doAssert positions("amethyst/face/match-hint").len == 54
        for vertex in sk.drawer.layers[0]:
          doAssert vertex.pos.x >= 8 and vertex.pos.y >= 8
          doAssert vertex.pos.x <= view.x - 8 and vertex.pos.y <= view.y - 8
  clear()
  let
    view = vec2(2400, 1500)
    area = sk.matchPileTooltipRect(view, view, "Deck 20")
    avoid = UiRect(origin: area.xy + vec2(5), size: vec2(100, 30))
  sk.mousePos = vec2(20, 20)
  doAssert not sk.drawMatchPileTooltip(view, view, false, 20, avoid, true)
  doAssert sk.drawer.layers[0].len == 0, "Clamped tooltip must avoid the card inspector"
  sk.mousePos = avoid.origin + vec2(1)
  doAssert not sk.drawMatchPileTooltip(view, vec2(400, 500), false, 20, avoid, true)
  doAssert sk.drawer.layers[0].len == 0, "Inspector hover must continue to suppress pile labels"
block:
  var resultGame = newGame(Archer, Mage, 42)
  clear()
  sk.drawMatchResult(vec2(2400, 1500), resultGame, 0, ["Row", "Player 2"])
  doAssert sk.drawer.layers[0].len == 0, "No result before game over"
  resultGame.gameOver = true
  resultGame.turnNumber = 12
  for winner in [0, 1]:
    resultGame.winner = winner
    for viewer in [0, 1, -1]:
      let copy = matchResultCopy(resultGame, viewer, ["Row", "Player 2"])
      doAssert copy.title == (if viewer < 0:
          (if winner == 0: "Row wins" else: "Player 2 wins")
        elif viewer == winner: "Victory" else: "Defeat")
      doAssert copy.detail.contains("Turn 12")
      for view in [vec2(2400, 1500), vec2(278, 208)]:
        clear()
        sk.drawMatchResult(view, resultGame, viewer, ["Row", "Player 2"])
        doAssert positions("amethyst/result-frame/0").len == 6
        doAssert references("amethyst/face/match-result")
        doAssert positions("amethyst/result-divider/0").len == 6
        doAssert references("amethyst/match-class/" & HudClassIcon[resultGame.players[winner].heroClass])
        doAssert not references("amethyst/frame/panel")
        for i, tile in AmethystResultFrameTiles:
          if tile.file.len > 0:
            doAssert positions("amethyst/result-frame/" & $i).len == 6
        doAssert positions("amethyst/face/match-result").len == 90
        for vertex in sk.drawer.layers[0]:
          doAssert vertex.pos.x >= 11.9 and vertex.pos.y >= 11.9
          doAssert vertex.pos.x <= view.x - 11.9 and vertex.pos.y <= view.y - 11.9
  doAssert resultGame.gameOver and resultGame.turnNumber == 12 and resultGame.winner == 1
doAssert sk.atlas.fonts["Heading"] == heading
doAssert sk.atlas.fonts["Class"] == classFont
echo "Match HUD states, inline colored card hints, viewport fit through 400% UI size, raster glyphs and frozen binder styling passed."

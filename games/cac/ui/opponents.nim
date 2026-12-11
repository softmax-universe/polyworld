## Single Player's bot catalog and editable battle lineup.
import std/strutils
import bumpy, pixie, silky, vmath, windy
import polyworld/sounds
import ../app, ../core/[core, cardset, decks], ../scene/cardrenderer,
  amethyst, carousel, decksscreen, singleplayer, navigation

const
  MaxOpponents* = 6
  RowHeight = 148'f32
  RowStep = 170'f32
  Glyphs = ["class-archer", "class-warrior", "class-mage"]
  Portraits = ["Sniper", "Commander", "Study"]

type
  OpponentChoice* = object
    heroClass*: HeroClass
    profile*: int
  OpponentsScreen* = object of CarouselState
    initialized*: bool
    profiles*: seq[string]
    lineup*: seq[OpponentChoice]
    selectedRow*: int = -1
    actionFocus: int = -1
    scroll: FrameState
    revealLineup: bool
  OpponentsAction* = enum
    OpponentsStay, OpponentsBack, OpponentsStart
  OpponentsLayout* = object
    summary*, catalogHeading*, carousel*, hitArea*, previous*, next*, add*: Rect
    lineupHeading*, lineup*, back*, start*: Rect

proc initOpponents*(profiles: openArray[string]): OpponentsScreen =
  result = OpponentsScreen(initialized: true, profiles: @profiles, scroll: FrameState())
  result.resetCarousel(Warrior.ord)

proc addOpponent*(state: var OpponentsScreen, heroClass: HeroClass,
    profile = -1): bool =
  if state.lineup.len >= MaxOpponents or state.profiles.len == 0: return false
  var picked = profile
  if picked < 0: picked = state.profiles.find($heroClass & " bot")
  picked = clamp(picked, 0, state.profiles.high)
  state.lineup.add OpponentChoice(heroClass: heroClass, profile: picked)
  state.selectedRow = state.lineup.high
  state.revealLineup = true
  true

proc removeOpponent*(state: var OpponentsScreen, index: int): bool =
  if index notin 0 ..< state.lineup.len: return false
  state.lineup.delete(index)
  state.selectedRow = min(state.selectedRow, state.lineup.high)
  true

proc canStart*(state: OpponentsScreen): bool =
  if state.lineup.len notin 1 .. MaxOpponents: return false
  for opponent in state.lineup:
    if opponent.profile notin 0 ..< state.profiles.len: return false
  true

proc opponentsLayout*(view: Vec2): OpponentsLayout =
  let
    footer = view.y - 160
    width = view.x - 140
  let navigation = navigationLayout(view)
  result.back = navigation.back
  result.start = navigation.footerAction(580)
  if view.x >= 1800:
    let leftWidth = width * 0.53'f32
    result.summary = rect(70, 218, min(580'f32, view.x * 0.5'f32 - 710), 96)
    result.catalogHeading = rect(80, 330, leftWidth - 80, 72)
    result.carousel = rect(40, 355, leftWidth + 30, footer - 560)
    result.lineupHeading = rect(70 + leftWidth + 80, 330,
      width - leftWidth - 80, 72)
    result.lineup = rect(result.lineupHeading.x, 455,
      result.lineupHeading.w, footer - 545)
  else:
    result.summary = rect(70, 330, width, 96)
    result.catalogHeading = rect(80, 452, width - 20, 72)
    let height = min(820'f32, (footer - 510) * 0.44'f32)
    result.carousel = rect(40, 510, view.x - 80, height)
    result.lineupHeading = rect(70, result.carousel.y + height + 235, width, 72)
    result.lineup = rect(70, result.lineupHeading.y + 100, width,
      footer - result.lineupHeading.y - 180)
  let middle = result.carousel.y + result.carousel.h * 0.5'f32
  result.previous = rect(result.carousel.x + 12, middle - 42, 84, 84)
  result.next = rect(result.carousel.x + result.carousel.w - 96, middle - 42, 84, 84)
  result.hitArea = rect(0, result.carousel.y,
    if view.x >= 1800: result.lineup.x - 30 else: view.x, result.carousel.h)
  result.add = rect(result.carousel.x + result.carousel.w * 0.5'f32 - 290,
    result.carousel.y + result.carousel.h + 70, 580, 100)

proc drawOpponents*(app: App, state: var OpponentsScreen, deck: SavedDeck,
    time: float32): OpponentsAction =
  let
    sk = app.sk
    window = app.window
    view = app.beginSinglePlayer()
    baseLayout = opponentsLayout(view)
    enabled = true
    navigation = sk.navigationLayout(window)
  var layout = baseLayout
  layout.back = navigation.back
  layout.start = navigation.footerAction(580)
  let step = sk.drawSingleBreadcrumb(window, vec2(view.x * 0.5'f32, 218),
    ChooseOpponents, enabled)
  if step == ChooseDeck.ord: result = OpponentsBack
  # Compact read-only reminder of the player's chosen deck.
  sk.drawAmethystHintPanel(layout.summary, faceAlpha = 0.65)
  sk.drawDeckArt(deck.faceCard,
    rect(layout.summary.xy + vec2(5), vec2(96, layout.summary.h - 10)), 15)
  sk.drawAmethystLabel("Your deck: " & deck.displayName,
    rect(layout.summary.xy + vec2(116, 8), vec2(layout.summary.w - 132, 44)),
    textScale = 0.68, align = LeftAlign)
  sk.drawAmethystLabel($deck.heroClass,
    rect(layout.summary.xy + vec2(116, 54), vec2(layout.summary.w - 132, 30)),
    font = "AmethystHelper", textScale = 0.85, color = AmethystMuted, align = LeftAlign)
  sk.drawAmethystLabel("Choose an opponent", layout.catalogHeading,
    font = "AmethystTitle", textScale = 0.85, align = LeftAlign)
  sk.drawAmethystLabel("Battle lineup", layout.lineupHeading,
    font = "AmethystTitle", textScale = 0.85, align = LeftAlign)
  if view.x >= 1800:
    sk.drawRect(vec2(layout.lineup.x - 44, layout.lineupHeading.y),
      vec2(1.5, layout.lineup.y + layout.lineup.h - layout.lineupHeading.y),
      amethystTint(AmethystEdge, 0.4))
  var catalog: seq[CarouselCard]
  for hero in HeroClass:
    catalog.add CarouselCard(art: baseCardNamed(Portraits[hero.ord]), title: $hero,
      glyph: Glyphs[hero.ord])
  sk.drawSelectionCarousel(window, state, catalog, layout.carousel, layout.hitArea,
    layout.previous, layout.next, time, enabled)
  if enabled and window.buttonPressed[KeyTab]:
    let reverse = window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]
    state.actionFocus = if state.actionFocus < 0:
      (if reverse: 2 else: 0) else: (state.actionFocus + (if reverse: 2 else: 1)) mod 3
  let full = state.lineup.len >= MaxOpponents
  if sk.amethystButton(window, layout.add,
      if full: "Lineup full" else: "+ Add " & $HeroClass(state.selected),
      enabled = enabled and not full and state.profiles.len > 0,
      focused = state.actionFocus == 1):
    discard state.addOpponent(HeroClass(state.selected))
  if state.scroll == nil: state.scroll = FrameState()
  let contentHeight = max(0'f32, state.lineup.len.float32 * RowStep - (RowStep - RowHeight))
  if state.revealLineup:
    state.scroll.scrollPos.y = max(0'f32, contentHeight - layout.lineup.h)
    state.revealLineup = false
  if enabled:
    sk.scrollFrame(window, state.scroll, layout.lineup, vec2(layout.lineup.w, contentHeight))
  sk.pushClipRect(layout.lineup)
  var remove = -1
  for index, opponent in state.lineup:
    let row = rect(layout.lineup.x,
      layout.lineup.y + index.float32 * RowStep - state.scroll.scrollPos.y,
      layout.lineup.w - 20, RowHeight)
    if row.y + row.h < layout.lineup.y or row.y > layout.lineup.y + layout.lineup.h: continue
    let
      erase = rect(row.x + row.w - 96, row.y + (row.h - 72) * 0.5'f32, 72, 72)
      body = rect(row.xy, vec2(row.w - 116, row.h))
      hit = sk.interact(body, enabled)
    if hit.isReleased(window): state.selectedRow = index
    sk.drawAmethystHintPanel(row, faceAlpha = 0.72)
    sk.drawDeckArt(baseCardNamed(Portraits[opponent.heroClass.ord]),
      rect(row.xy + vec2(8), vec2(186, row.h - 16)), 18)
    if state.selectedRow == index:
      sk.roundedStroke(row, 22, 3, amethystTint(AmethystEdge, 0.95))
      sk.drawAmethystFrameHighlight(AmethystHintPanel.id, row, scale = AmethystHintScale)
    sk.drawAmethystLabel(state.profiles[opponent.profile],
      rect(row.x + 218, row.y + 18, row.w - 334, 60),
      textScale = 1, align = LeftAlign)
    sk.drawAmethystGlyph(Glyphs[opponent.heroClass.ord], rect(row.x + 220, row.y + 90, 34, 34))
    sk.drawAmethystLabel($opponent.heroClass,
      rect(row.x + 270, row.y + 84, row.w - 386, 44),
      font = "AmethystHelper", textScale = 1, color = AmethystMuted, align = LeftAlign)
    let removal = sk.interact(erase, enabled)
    sk.drawRoundRemoveControl(erase, removal in {Hovered, Pressed, Held, Released}, cross = true)
    if removal.isReleased(window):
      remove = index
      playSound(ClickSound)
  sk.popClipRect()
  if remove >= 0: discard state.removeOpponent(remove)
  if state.lineup.len == 0:
    sk.drawAmethystLabel("Add an opponent to begin.",
      rect(layout.lineup.xy + vec2(20, 40), vec2(layout.lineup.w - 40, 70)),
      font = "AmethystHelper", color = AmethystMuted)
  let ruleY = layout.back.y + layout.back.h * 0.5'f32
  sk.drawRect(vec2(layout.back.x + layout.back.w + 72, ruleY),
    vec2(max(0'f32, layout.start.x - layout.back.x - layout.back.w - 144), 1.5),
    amethystTint(AmethystEdge, 0.55))
  if sk.drawNavigationBack(window, enabled, focused = state.actionFocus == 0) or
      (enabled and window.buttonPressed[KeyEscape]): result = OpponentsBack
  if sk.amethystButton(window, layout.start, "Start battle", kind = AmethystDefault,
      enabled = enabled and state.canStart and deck.isPlayable,
      focused = state.actionFocus == 2, textScale = navigation.unit,
      scale = AmethystArtScale * navigation.unit) or
      (enabled and state.canStart and deck.isPlayable and state.actionFocus < 0 and
        window.buttonReleased[KeyEnter]): result = OpponentsStart
  sk.endUiWithFaces()

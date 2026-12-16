## The screen-space HUD every game mode draws with: panels, the turn header,
## prompts, buttons, the card inspector and the pile tooltip. No world or
## camera state.
import std/[math, options, os, strformat, strutils, tables]
import chroma, pixie, silky, vmath, windy
import ../core/[explanations, sim], cardfaces, ../scene/cardrenderer, ../play,
  ../scene/table, ../vfx/vfxrenderer
import polyworld/chrome
import amethyst, uiscale

const
  PlayerPanelWidth* = 680.0'f32
  PlayerPanelHeight* = 140.0'f32
  MatchPlayerPanelScale* = 0.85'f32
  HeartSize = 88.0'f * 1.15'f
  MatchPlayerPanelWidth* = PlayerPanelWidth * MatchPlayerPanelScale
  MatchPlayerPanelHeight* = PlayerPanelHeight * MatchPlayerPanelScale

type
  UiRect* = object
    origin*: Vec2
    size*: Vec2

proc contains*(rect: UiRect, point: Vec2): bool =
  point.x >= rect.origin.x and
    point.y >= rect.origin.y and
    point.x <= rect.origin.x + rect.size.x and
    point.y <= rect.origin.y + rect.size.y

proc classUiColor*(heroClass: HeroClass): ColorRGBX =
  case heroClass
  of Archer:
    rgbx(70, 205, 102, 255)
  of Warrior:
    rgbx(226, 74, 61, 255)
  of Mage:
    rgbx(76, 121, 236, 255)

const HudCanvas* = vec2(2400, 1500)
  ## The view the match HUD is laid out in.

proc hudScale*(window: Window): float32 =
  ## Applies the shared UI size preference to the card table's reference HUD.
  cacUiScale(window, HudCanvas)

proc hudSize*(window: Window): Vec2 =
  window.size.vec2 / max(hudScale(window), 0.01'f32)

const
  HudIvory* = rgbx(244, 228, 192, 255)
  HudMuted* = rgbx(178, 177, 161, 255)
  HudGold* = rgbx(215, 181, 112, 255)
  HudHelperY* = 324'f32
  HudClassInk*: array[HeroClass, ColorRGBX] = [
    rgbx(142, 199, 146, 255), rgbx(227, 127, 104, 255),
    rgbx(156, 175, 234, 255)]
  HudClassIcon*: array[HeroClass, string] = [
    "class-archer", "class-warrior", "class-mage"]

proc addCacHudAssets*(sources: AtlasSources, cardRoot: string) =
  ## Reads the HUD vectors and typeface once for native rendering at each zoom.
  let hudRoot = cardRoot.parentDir / "ui/hud"
  for name in ["player-panel", "class-archer", "class-warrior", "class-mage",
      "life-heart", "energy-gem", "energy-glow", "energy-ready", "energy-spent", "energy-locked",
      "turn-plaque", "turn-active", "turn-waiting", "button", "button-hover",
      "button-disabled", "pile-label", "notice", "status-line"]:
    let svg = readFile(hudRoot / (name & ".svg"))
    sources.addSvg("hud/" & name, svg)
    # Match panels use smaller icons and a different palette.
    var match = svg
    let side = case name
      of "life-heart": HeartSize
      of "energy-gem": 36.0'f
      of "energy-ready": 22.0'f
      of "energy-spent":
        match = svg.replace("#243a3f", "#6f627f").replace("#729591", "#b2a2c4").
          replace("#84988c", "#d2bedf")
        22.0'f
      of "energy-locked":
        match = svg.replace("#121a1e", "none").replace("#444b48", "#91839f").
          replace("#49514d", "none")
        22.0'f
      else:
        continue
    sources.addSvg("amethyst/match-stat/" & name, match,
      vec2(side * MatchPlayerPanelScale))
  let heading = readTypeface(cardRoot / "fonts/Grenze-SemiBold.ttf")
  sources.addFont(heading, "Display", 94)
  sources.addFont(heading, "TurnState", 45)
  sources.addFont(heading, "Prompt", 32)
  sources.addFont(heading, "Heading", 36)
  sources.addFont(heading, "Class", 32)
  sources.addFont(heading, "Number", 48)
  sources.addFont(heading, "Action", 48)

proc hudSprite*(sk: Silky, name: string, origin, size: Vec2,
    tint = rgbx(255, 255, 255, 255), flipX = false) =
  ## Keeps native HUD sprites pixel-aligned and supports mirrored panels.
  let key = "hud/" & name
  if not flipX:
    sk.drawSprite(key, origin, size, tint)
    return
  let
    entry = sk.atlas.entries[key]
    uvX = entry.x + entry.width
  sk.drawQuad(
    origin,
    size,
    vec2(uvX.float32, entry.y.float32),
    vec2(-entry.width.float32, entry.height.float32),
    tint
  )

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(int, cacTouchHidesPreview, (), {
    var touch = window.cacTouch;
    return touch && touch.active && !touch.holding ? 1 : 0;
  });
  """.}
  proc cacTouchHidesPreview(): cint {.importc, nodecl.}

proc previewHidden*(): bool =
  ## On a touchscreen, a card's large preview shows only while a finger is
  ## held on it: a tap plays the card instead (see web/shell.html). With a
  ## mouse, hovering shows it.
  when defined(emscripten):
    cacTouchHidesPreview() != 0
  else:
    false

proc finishRect*(window: Window): UiRect =
  UiRect(origin: vec2(hudSize(window).x - 496, hudSize(window).y - 194),
    size: vec2(460, 126))

proc menuButtonRect*(window: Window): UiRect =
  ## The MENU button: END TURN's mirror in the bottom left, smaller. It
  ## opens the battle menu where there is no Escape key.
  const Size = vec2(322, 88)  ## END TURN's art at 70%.
  let finish = finishRect(window)
  UiRect(origin: vec2(hudSize(window).x - finish.origin.x - finish.size.x,
    finish.origin.y + finish.size.y - Size.y), size: Size)

proc overHudButton*(window: Window, point: Vec2, endTurn = true): bool =
  ## Whether `point` is on MENU or, when shown, END TURN: a click there
  ## presses the button, never the table under it.
  menuButtonRect(window).contains(point) or
    (endTurn and finishRect(window).contains(point))

const
  HandMargin* = 0.01'f32
    ## The share of the screen's width a hand stays in from either side.
  ButtonGap = 16'f32 ## How far a hand stays from a corner button.

proc endTurnCorner*(window: Window): Vec2 =
  ## Where END TURN and the hint under it start, with a gap, as a share of
  ## the screen: the hand stays clear of the corner from there (fitHand).
  (finishRect(window).origin - vec2(ButtonGap)) / hudSize(window)

proc menuCorner*(window: Window): Vec2 =
  ## Where the MENU button ends on the right and starts on top, with a gap,
  ## as a share of the screen: the hand stays clear of the bottom left
  ## corner up to there (fitHand).
  let menu = menuButtonRect(window)
  (vec2(menu.origin.x + menu.size.x + ButtonGap, menu.origin.y - ButtonGap)) /
    hudSize(window)

proc drawButton*(sk: Silky, window: Window, rect: UiRect, label: string,
    enabled = true): bool =
  let hovered = rect.contains(sk.mousePos)
  sk.hudSprite(if not enabled: "button-disabled"
    elif hovered: "button-hover" else: "button", rect.origin, rect.size)
  sk.drawLabel(label, rect.origin + vec2(18, 0), rect.size - vec2(36, 0),
    if enabled: HudIvory else: HudMuted, "Action", CenterAlign)
  enabled and hovered and window.buttonPressed[MouseLeft]

proc drawMenuButton*(sk: Silky, window: Window, enabled = true): bool =
  ## The MENU button. True when it is pressed.
  drawButton(sk, window, menuButtonRect(window), "MENU", enabled)

proc drawEndTurnButton*(sk: Silky, window: Window, label: string,
    enabled: bool): bool =
  ## The end-turn button, with Enter as its shortcut while it is enabled.
  ## True when the turn should end this frame.
  let
    finish = finishRect(window)
    clicked = drawButton(sk, window, finish, label, enabled = enabled)
    shortcut = when defined(cacLayoutTuning): false
      else: window.buttonPressed[KeyEnter]
  sk.drawLabel(if enabled: "Press Enter" else: "",
    finish.origin + vec2(0, finish.size.y + 6), vec2(finish.size.x, 32),
    HudMuted, "Small", CenterAlign)
  clicked or (enabled and shortcut)

proc paintMatchAction(sk: Silky, window: Window, bounds: UiRect,
    label: string, kind: AmethystButtonKind, enabled, inputEnabled: bool,
    enterShortcut = false): bool =
  ## Match-only material. Keep the original press activation and hit bounds;
  ## an animation/input lock suppresses feedback without claiming disability.
  let
    acceptsInput = enabled and inputEnabled
    hovered = acceptsInput and bounds.contains(sk.mousePos)
    interaction =
      if not enabled: Disabled
      elif hovered and window.buttonDown[MouseLeft]: Held
      elif hovered: Hovered
      else: Interaction.None
    shortcut = when defined(cacLayoutTuning): false
      else: enterShortcut and window.buttonPressed[KeyEnter]
  if enterShortcut:
    sk.paintAmethystTurnButton(rect(bounds.origin, bounds.size), label,
      interaction, keyHeld = acceptsInput and window.buttonDown[KeyEnter])
  else:
    sk.paintAmethystButton(rect(bounds.origin, bounds.size), label, interaction,
      kind = kind)
  acceptsInput and ((hovered and window.buttonPressed[MouseLeft]) or shortcut)

proc drawMatchMenuButton*(sk: Silky, window: Window,
    inputEnabled = true): bool =
  result = sk.paintMatchAction(window, menuButtonRect(window), "Menu",
    AmethystSecondary, enabled = true, inputEnabled = inputEnabled)

proc drawMatchEndTurnButton*(sk: Silky, window: Window, label: string,
    enabled, inputEnabled: bool): bool =
  let finish = finishRect(window)
  result = sk.paintMatchAction(window, finish, label, AmethystDefault,
    enabled, inputEnabled, enterShortcut = true)

proc cardReadingRect*(view: Vec2): UiRect =
  let height = max(120'f32, min(850'f32, view.y - 360))
  UiRect(origin: vec2(28, 198),
    size: vec2(height * CardFaceWidth.float32 / CardFaceHeight.float32, height))

proc cardReadingRect*(window: Window): UiRect =
  cardReadingRect(hudSize(window))

const
  ExplanationGap = 14'f32  ## Between the inspected card and its explanations.
  ExplanationPadding = 20'f32
  ExplanationSpacing = 12'f32  ## Between one explanation and the next.
  ExplanationsReserve = 350'f32
    ## The room the multiplayer column keeps under the inspected card for
    ## its explanations, gap included: two, the most a base card has.

proc wrappedLines(sk: Silky, font, text: string, width: float32): seq[string] =
  ## `text` broken between words into lines no wider than `width`.
  for word in text.split(' '):
    if result.len > 0 and
        sk.getTextSize(font, result[^1] & " " & word).x <= width:
      result[^1].add " " & word
    else:
      result.add word

proc drawRuleExplanations(sk: Silky, mechanics: seq[Mechanic], origin: Vec2,
    width: float32) =
  ## A panel `width` wide from `origin` down: each mechanic's name, then
  ## what it means.
  if mechanics.len == 0:
    return
  let
    textWidth = width - ExplanationPadding * 2
    nameHeight = sk.getTextSize("Prompt", "A").y
    lineHeight = sk.getTextSize("Small", "A").y
  var
    entries: seq[seq[string]]
    height = ExplanationPadding * 2 +
      float32(mechanics.len - 1) * ExplanationSpacing
  for mechanic in mechanics:
    entries.add sk.wrappedLines("Small", Explanations[mechanic], textWidth)
    height += nameHeight + entries[^1].len.float32 * lineHeight
  # The HUD notices' dark slate, framed by their gold hairline.
  const Edge = rgbx(164, 134, 82, 255)
  sk.drawRect(origin, vec2(width, height), rgbx(12, 19, 23, 232))
  sk.drawRect(origin, vec2(width, 2), Edge)
  sk.drawRect(origin + vec2(0, height - 2), vec2(width, 2), Edge)
  sk.drawRect(origin, vec2(2, height), Edge)
  sk.drawRect(origin + vec2(width - 2, 0), vec2(2, height), Edge)
  var at = origin + vec2(ExplanationPadding, ExplanationPadding)
  for index, mechanic in mechanics:
    discard sk.drawText("Prompt", $mechanic, at, HudGold)
    at.y += nameHeight
    for line in entries[index]:
      discard sk.drawText("Small", line, at, HudIvory)
      at.y += lineHeight
    at.y += ExplanationSpacing

type
  CardHintStyle* = enum
    LegacyCardHints, AmethystCardHints
  CardHintRun* = object
    text*, font*: string
    baseline*: Vec2
    textScale*: float32
    color*: ColorRGBX
  CardHintLayout* = object
    bounds*: Rect
    runs*: seq[CardHintRun]

proc measureCardHints(sk: Silky, mechanics: seq[Mechanic],
    width: float32, scale = 1'f32): CardHintLayout =
  const Padding = 18'f32
  let
    inner = width - Padding * 2
    titleScale = 0.5'f32 * scale
    bodyScale = 0.78'f32 * scale
    lineHeight = 26'f32 * scale
    spacing = 10'f32 * scale
    ascent = max(sk.atlas.fonts["AmethystAction"].ascent * titleScale,
      sk.atlas.fonts["AmethystHelper"].ascent * bodyScale)
    space = sk.getTextSize("AmethystHelper", " ").x * bodyScale
  var y = Padding
  for index, mechanic in mechanics:
    let title = $mechanic & ":"
    result.runs.add CardHintRun(text: title, font: "AmethystAction",
      baseline: vec2(Padding, y + ascent), textScale: titleScale,
      color: AmethystEdge)
    var
      x = sk.getTextSize("AmethystAction", title).x * titleScale + space
      line = ""
    for word in strutils.splitWhitespace(Explanations[mechanic]):
      let candidate = if line.len == 0: word else: line & " " & word
      if x + sk.getTextSize("AmethystHelper", candidate).x * bodyScale > inner:
        if line.len > 0:
          result.runs.add CardHintRun(text: line, font: "AmethystHelper",
            baseline: vec2(Padding + x, y + ascent), textScale: bodyScale,
            color: AmethystIvory)
        y += lineHeight
        x = 0
        line = word
      else:
        line = candidate
    if line.len > 0:
      result.runs.add CardHintRun(text: line, font: "AmethystHelper",
        baseline: vec2(Padding + x, y + ascent), textScale: bodyScale,
        color: AmethystIvory)
    y += lineHeight
    if index < mechanics.high:
      y += spacing
  result.bounds = rect(0, 0, width, max(44'f32, y + Padding))

proc cardHintsFit(sk: Silky, layout: CardHintLayout,
    height: float32): bool =
  if layout.bounds.h > height:
    return false
  for run in layout.runs:
    if run.baseline.x + sk.getTextSize(run.font, run.text).x * run.textScale >
        layout.bounds.w - 18 + 0.001'f32:
      return false
  true

proc cardHintLayout*(sk: Silky, mechanics: seq[Mechanic],
    card: UiRect, viewport = vec2(0), besideWidth = 0'f32): CardHintLayout =
  ## Shared by match and menu previews. Prefer below the preview; short
  ## views use the free side of the card.
  ## Fit the full copy rather than clipping or dropping mechanics.
  if mechanics.len == 0:
    return
  const Margin = 12'f32
  let bounded = viewport.x > 0 and viewport.y > 0
  var
    width = max(240'f32, if besideWidth > 0: besideWidth else: card.size.x)
    origin = card.origin + (if besideWidth > 0: vec2(card.size.x + ExplanationGap, 0)
      else: vec2(0, card.size.y + ExplanationGap))
  if bounded:
    width = min(width, viewport.x - Margin * 2)
  result = sk.measureCardHints(mechanics, width)
  if bounded:
    if origin.y + result.bounds.h > viewport.y - Margin:
      let
        left = card.origin.x - ExplanationGap - Margin
        right = viewport.x - Margin - card.origin.x - card.size.x - ExplanationGap
        side = max(left, right)
      if side >= max(96'f32, min(240'f32, viewport.x * 0.35'f32)):
        width = min(max(320'f32, width), side)
        result = sk.measureCardHints(mechanics, width)
        origin = vec2(if right >= left: card.origin.x + card.size.x + ExplanationGap
          else: card.origin.x - ExplanationGap - width, card.origin.y)
    var scale = 1'f32
    # Extra mechanics gained during play also have to fit at large UI sizes.
    while not sk.cardHintsFit(result, viewport.y - Margin * 2) and scale > 0.2'f32:
      scale *= 0.9'f32
      result = sk.measureCardHints(mechanics, width, scale)
    origin.x = clamp(origin.x, Margin, viewport.x - Margin - result.bounds.w)
    origin.y = clamp(origin.y, Margin, viewport.y - Margin - result.bounds.h)
  result.bounds.xy = origin
  for run in result.runs.mitems:
    run.baseline += origin

proc drawCardHints*(sk: Silky, layout: CardHintLayout) =
  if layout.runs.len == 0:
    return
  sk.drawAmethystHintPanel(layout.bounds)
  for run in layout.runs:
    sk.drawAmethystInlineText(run.text, run.font, run.baseline, run.textScale, run.color)

proc drawCardReading*(sk: Silky, rect: UiRect, card: Card, power = -1,
    toughness = -1, rules: seq[RuleLine] = @[], extraCost = 0,
    besideWidth = 0'f32, tint = rgbx(255, 255, 255, 255),
    hintStyle = LegacyCardHints, hintViewport = vec2(0)): bool =
  ## The large preview of the inspected card, in `rect`, with what its
  ## mechanics mean underneath, or beside it, `besideWidth` wide, when that
  ## is set. A minion in play passes its live stats (toughness >= 0), and
  ## any card in play its changed rules. True when the preview is shown.
  when defined(takeScreenshot):
    if getEnv("CAC_CAPTURE_NO_HOVER") == "1":
      return false
  let live = card.kind == Minion and toughness >= 0
  sk.drawFace(FaceState(card: card,
    power: if live: power else: -1,
    toughness: if live: toughness else: -1,
    rules: rules, extraCost: extraCost), rect.origin, rect.size, tint)
  # What its printed rules mean, and those it gained.
  var shown = card.rules
  for line in rules:
    if line.change == GainedRule:
      shown.add line.rule
  if hintStyle == AmethystCardHints:
    sk.drawCardHints(sk.cardHintLayout(shown.mechanics(),
      rect, hintViewport, besideWidth))
  elif besideWidth > 0:
    sk.drawRuleExplanations(shown.mechanics(),
      rect.origin + vec2(rect.size.x + ExplanationGap, 0), besideWidth)
  else:
    sk.drawRuleExplanations(shown.mechanics(),
      rect.origin + vec2(0, rect.size.y + ExplanationGap), rect.size.x)
  true

proc drawCardReading*(sk: Silky, window: Window, inspected: InspectedCard):
    bool =
  ## The duel's preview, on the left of the screen.
  sk.drawCardReading(cardReadingRect(window), inspected.card,
    inspected.power, inspected.toughness, inspected.rules, inspected.extraCost,
    hintStyle = AmethystCardHints, hintViewport = hudSize(window))

const
  ChooseCardHeight* = 820'f32  ## The offered cards, as tall as the screen allows.
  ChooseCardGap* = 56'f32

proc chooseCardRects*(window: Window, count: int): seq[UiRect] =
  ## Where the offered branches sit: one card each, in a centered row.
  if count <= 0:
    return
  let
    screen = hudSize(window)
    height = max(260'f32, min(ChooseCardHeight, screen.y - 520))
    width = height * CardFaceWidth.float32 / CardFaceHeight.float32
    span = count.float32 * width + float32(count - 1) * ChooseCardGap
    left = (screen.x - span) * 0.5'f32
    top = (screen.y - height) * 0.5'f32 - 20
  for index in 0 ..< count:
    result.add UiRect(
      origin: vec2(left + index.float32 * (width + ChooseCardGap), top),
      size: vec2(width, height))

proc chooseCancelRect*(window: Window): UiRect =
  let screen = hudSize(window)
  UiRect(origin: vec2(screen.x * 0.5'f32 - 230, screen.y - 196),
    size: vec2(460, 126))

proc hoveredChooseOption*(sk: Silky, window: Window, count: int): int =
  ## The offered card under the cursor, or -1 between and around them.
  result = -1
  for index, rect in chooseCardRects(window, count):
    if rect.contains(sk.mousePos):
      return index

proc scaled(rect: UiRect, factor: float32): UiRect =
  ## Grown or shrunk about its own centre.
  let grow = rect.size * (factor - 1) * 0.5'f32
  UiRect(origin: rect.origin - grow, size: rect.size * factor)

proc eased(t: float32): float32 =
  ## Fast out, settling in: 0 at 0, 1 at 1.
  let clamped = clamp(t, 0, 1)
  1 - pow(1 - clamped, 3)

proc drawChooseScreen*(sk: Silky, window: Window, card: Card,
    options: seq[Card], hovered: int, picked: Option[int],
    appear, sincePick: float32): bool =
  ## Dims the table and offers one card per branch, rising as they appear.
  ## The picked one grows and takes the table while the rest fade. True
  ## when the cancel button was clicked.
  let
    screen = hudSize(window)
    rects = chooseCardRects(window, options.len)
    leaving =
      if picked.isSome: eased(sincePick / ChoosePickSeconds) else: 0'f32
    opened = eased(appear / ChooseAppearSeconds)
  sk.drawRect(vec2(0, 0), screen,
    rgbx(4, 6, 10, uint8(170 * opened * (1 - leaving))))
  sk.drawAmethystLabel(if picked.isSome: card.name else: "Choose one",
    rect(24, rects[0].origin.y - 92, screen.x - 48, 64),
    font = "AmethystTitle", textScale = 0.8)
  for index, rect in rects:
    let
      arrive = eased((appear - index.float32 * 0.07'f32) / ChooseAppearSeconds)
      taken = picked == some(index)
      fade =
        if picked.isNone: arrive
        elif taken: 1 - leaving * 0.25'f32
        else: (1 - leaving) * 0.6'f32
      grow =
        if taken: 1 + leaving * 0.18'f32
        elif picked.isSome: 1 - leaving * 0.08'f32
        elif index == hovered: 1.05'f32
        else: 1'f32
      lift = (1 - arrive) * 70'f32
      placed = UiRect(origin: rect.origin + vec2(0, lift), size: rect.size)
      shown = placed.scaled(grow)
      alpha = uint8(clamp(fade, 0, 1) * 255)
    if index == hovered and picked.isNone:
      # A gold edge under the card the cursor is over.
      let frame = shown.scaled(1.035'f32)
      sk.drawRect(frame.origin, frame.size, rgbx(215, 181, 112, alpha))
    sk.drawFlatFace(options[index], shown.origin, shown.size,
      rgbx(255, 255, 255, alpha))
  if picked.isSome:
    return false
  sk.paintMatchAction(window, chooseCancelRect(window), "Cancel",
    AmethystSecondary, enabled = true, inputEnabled = true)

proc drawHudNotice*(sk: Silky, rect: UiRect) =
  sk.hudSprite("notice", rect.origin, rect.size)

proc drawPlayerPanel*(sk: Silky, origin: Vec2, player: PlayerState,
    name: string, active, mirrored: bool, time: float32) =
  ## One player's class, life and energy. The mirrored version reads from
  ## the right edge of the screen.
  let
    alignment = if mirrored: RightAlign else: LeftAlign
    # A four-second breath; only opacity changes, so the gems stay steady.
    glow = rgbx(255, 255, 255, uint8(135 + 65 * sin(time * PI.float32 / 2)))
    energyX = if mirrored: 30'f32 else: 438'f32
  template panelX(x, width: float32): float32 =
    (if mirrored: PlayerPanelWidth - x - width else: x)
  # A dead player's panel is dimmed, and says so where the class was.
  let shade =
    if player.dead: rgbx(165, 165, 172, 255) else: rgbx(255, 255, 255, 255)
  sk.hudSprite("player-panel", origin, vec2(PlayerPanelWidth, PlayerPanelHeight),
    tint = shade, flipX = mirrored)
  sk.hudSprite(HudClassIcon[player.heroClass], origin + vec2(panelX(14, 90), 4),
    vec2(90, 124), tint = shade)
  let nameFont =
    if sk.getTextSize("Heading", name).x <= 176: "Heading"
    else: "Small"
  sk.drawLabel(sk.fittedLabel(name, 176, nameFont),
    origin + vec2(panelX(124, 176), 19), vec2(176, 43),
    if player.dead: HudMuted else: HudIvory, nameFont, alignment)
  if player.dead:
    sk.drawLabel("Dead", origin + vec2(panelX(124, 176), 66),
      vec2(176, 42), HudMuted, "Class", alignment)
    return
  sk.drawLabel(player.heroClass.className(), origin + vec2(panelX(124, 176), 66),
    vec2(176, 42), HudClassInk[player.heroClass], "Class", alignment)
  if active:
    sk.drawRect(origin + vec2(panelX(124, 156), 118), vec2(156, 1), rgbx(207, 167, 93, 160))
  sk.hudSprite("life-heart", origin + vec2(panelX(306, 104), 16), vec2(104))
  sk.drawLabel($player.life, origin + vec2(panelX(311, 94), 24), vec2(94, 65),
    HudIvory, "Number", CenterAlign)
  sk.hudSprite("energy-glow", origin + vec2(energyX - 24, 5), vec2(81), glow)
  sk.hudSprite("energy-gem", origin + vec2(energyX, 29), vec2(33))
  sk.drawLabel($player.energy & " / " & $player.totalEnergy,
    origin + vec2(energyX + 47, 21), vec2(158, 50), HudIvory, "Heading")
  # Reserve all ten slots. Earned but spent gems are visibly different from
  # future capacity; totals above ten retain the exact numeric meter.
  if player.totalEnergy <= 10:
    for i in 0 ..< 10:
      let sprite = if i < player.energy: "energy-ready"
        elif i < player.totalEnergy: "energy-spent" else: "energy-locked"
      let dot = origin + vec2(energyX + 2 + i.float32 * 21, 88)
      if i < player.energy:
        sk.hudSprite("energy-glow", dot - vec2(11), vec2(40), glow)
      sk.hudSprite(sprite, dot, vec2(18))

proc drawPlayerPanel*(sk: Silky, window: Window, game: GameState,
    playerIndex: int, human: bool, time: float32,
    names: openArray[string] = []) =
  ## The duel's two panels, in the top corners.
  sk.drawPlayerPanel(
    vec2(if playerIndex == 0: 24'f32
      else: hudSize(window).x - PlayerPanelWidth - 24, 18),
    game.players[playerIndex],
    if playerIndex in 0 ..< names.len and names[playerIndex].len > 0:
        names[playerIndex]
      elif human: (if playerIndex == 0: "YOU" else: "OPPONENT")
      else: "PLAYER " & $(playerIndex + 1),
    playerIndex == game.currentPlayer, playerIndex == 1, time)

proc playerPanelColumnX*(window: Window): float32 =
  ## The left edge of the right-hand column of player panels.
  hudSize(window).x - PlayerPanelWidth - 24

proc playerPanelColumnRect*(window: Window, count, index: int,
    bottom: float32): UiRect =
  ## Panel `index` of `count`, down the right edge of the screen: a fixed
  ## gap apart, the column centered between the top and `bottom`.
  const
    Margin = 18'f32
    Gap = 24'f32
  let
    height = count.float32 * PlayerPanelHeight + (count - 1).float32 * Gap
    top = Margin + (bottom - Margin - height) * 0.5'f32
  UiRect(
    origin: vec2(playerPanelColumnX(window),
      top + index.float32 * (PlayerPanelHeight + Gap)),
    size: vec2(PlayerPanelWidth, PlayerPanelHeight))

proc cardReadingColumnRect*(window: Window, bottom: float32): UiRect =
  ## The preview over the right-hand column of player panels: the same size
  ## as the duel's, flush with the panels' right edge. It and the room for
  ## its explanations are centered on the column's space between the top
  ## and `bottom`.
  const Margin = 18'f32
  let size = cardReadingRect(window).size
  UiRect(
    origin: vec2(playerPanelColumnX(window) + PlayerPanelWidth - size.x,
      max(Margin, Margin +
        (bottom - Margin - size.y - ExplanationsReserve) * 0.5'f32)),
    size: size)

proc drawPlayerPanelColumn*(sk: Silky, window: Window,
    players: openArray[PlayerState], current, human: int, bottom: float32,
    time: float32, names: openArray[string] = []) =
  ## Any number of players, in the right-hand version of the panel, down the
  ## right edge of the screen. `human` is the seat labeled YOU, or -1.
  for i, player in players:
    sk.drawPlayerPanel(
      playerPanelColumnRect(window, players.len, i, bottom).origin, player,
      if i in 0 ..< names.len and names[i].len > 0: names[i]
        elif i == human: "YOU" else: "PLAYER " & $(i + 1),
      i == current, true, time)

proc drawMatchPlayerPanel*(sk: Silky, origin: Vec2, player: PlayerState,
    name: string, active, mirrored: bool, time: float32) =
  ## Lay out the panel at its final scale before snapping text and symbols.
  const Scale = MatchPlayerPanelScale
  template panelRect(pos, size: Vec2): Rect =
    rect(origin + pos * Scale, size * Scale)
  template panelX(x, width: float32): float32 =
    (if mirrored: PlayerPanelWidth - x - width else: x)
  let
    alignment = if mirrored: RightAlign else: LeftAlign
    opacity = if player.dead: 0.5'f32 else: 1'f32
    energyX = panelX(444, 212)
    nameScale = min(0.8'f32, max(0.55'f32,
      140 / max(1'f32, sk.getTextSize("AmethystAction", name).x)))
    glow = rgbx(255, 255, 255, uint8(135 + 65 * sin(time * PI.float32 / 2)))
  sk.drawAmethystPlayerPanel(
    rect(origin, vec2(MatchPlayerPanelWidth, MatchPlayerPanelHeight)),
    active and not player.dead,
    opacity,
    AmethystPlayerScale * Scale
  )
  sk.drawMatchClassGlyph(HudClassIcon[player.heroClass],
    panelRect(vec2(panelX(20, 88), 14), vec2(88, 112)), opacity)
  sk.drawAmethystLabel(name,
    panelRect(vec2(panelX(120, 142), 24), vec2(142, 44)),
    textScale = nameScale * Scale, align = alignment, disabled = player.dead)
  sk.drawAmethystLabel(
    if player.dead: "Dead" else: player.heroClass.className(),
    panelRect(vec2(panelX(120, 142), 79), vec2(142, 32)),
    font = "AmethystHelper",
    textScale = 0.9'f * Scale,
    align = alignment,
    disabled = player.dead,
    color = HudClassInk[player.heroClass]
  )
  if player.dead:
    return
  let
    lifeText = $player.life
    energyText = $player.energy & " / " & $player.totalEnergy
    lifeScale = min(0.56'f32, 48 / max(1'f32, sk.getTextSize("AmethystTitle", lifeText).x))
    energyScale = min(0.78'f32, 166 / max(1'f32, sk.getTextSize("AmethystAction", energyText).x))
  sk.drawMatchStatGlyph("life-heart",
    panelRect(vec2(panelX((PlayerPanelWidth - HeartSize) * 0.5'f32, HeartSize),
      (PlayerPanelHeight - HeartSize) * 0.5'f32), vec2(HeartSize)))
  sk.drawAmethystLabel(lifeText,
    panelRect(vec2(panelX(314, 52), 44), vec2(52, 34)),
    font = "AmethystTitle", textScale = lifeScale * Scale)
  sk.hudSprite(
    "energy-glow",
    origin + vec2(energyX - 14, 14) * Scale,
    vec2(64) * Scale,
    glow
  )
  sk.drawMatchStatGlyph("energy-gem", panelRect(vec2(energyX, 28), vec2(36)))
  sk.drawAmethystLabel(energyText,
    panelRect(vec2(energyX + 48, 24), vec2(166, 48)),
    textScale = energyScale * Scale, align = LeftAlign)
  if player.totalEnergy <= 10:
    for i in 0 ..< 10:
      let
        sprite = if i < player.energy: "energy-ready"
          elif i < player.totalEnergy: "energy-spent" else: "energy-locked"
        dot = vec2(energyX + i.float32 * 21, 84)
      if i < player.energy:
        sk.hudSprite("energy-glow",
          origin + (dot - vec2(8)) * Scale, vec2(32) * Scale, glow)
      sk.drawMatchStatGlyph(sprite, panelRect(dot, vec2(22)))

proc matchPlayerPanelColumnX*(view: Vec2): float32 =
  view.x - MatchPlayerPanelWidth - 24

proc matchPlayerPanelColumnX*(window: Window): float32 =
  matchPlayerPanelColumnX(hudSize(window))

proc matchPlayerPanelColumnRect*(view: Vec2, count, index: int,
    bottom: float32): UiRect =
  const
    Margin = 18'f32
    Gap = 24'f32
  let
    height = count.float32 * MatchPlayerPanelHeight + (count - 1).float32 * Gap
    top = Margin + (bottom - Margin - height) * 0.5'f32
  UiRect(origin: vec2(matchPlayerPanelColumnX(view),
    top + index.float32 * (MatchPlayerPanelHeight + Gap)),
    size: vec2(MatchPlayerPanelWidth, MatchPlayerPanelHeight))

proc matchPlayerPanelColumnRect*(window: Window, count, index: int,
    bottom: float32): UiRect =
  matchPlayerPanelColumnRect(hudSize(window), count, index, bottom)

proc drawMatchPlayerPanel*(sk: Silky, window: Window, game: GameState,
    playerIndex: int, human: bool, time: float32,
    names: openArray[string] = []) =
  sk.drawMatchPlayerPanel(
    vec2(if playerIndex == 0: 24'f32
      else: hudSize(window).x - MatchPlayerPanelWidth - 24, 18),
    game.players[playerIndex],
    if playerIndex in 0 ..< names.len and names[playerIndex].len > 0:
      names[playerIndex]
    elif human: (if playerIndex == 0: "YOU" else: "OPPONENT")
    else: "PLAYER " & $(playerIndex + 1),
    playerIndex == game.currentPlayer, playerIndex == 1, time)

proc drawMatchPlayerPanelColumn*(sk: Silky, window: Window,
    players: openArray[PlayerState], current, human: int, bottom: float32,
    time: float32, names: openArray[string] = []) =
  for i, player in players:
    sk.drawMatchPlayerPanel(
      matchPlayerPanelColumnRect(window, players.len, i, bottom).origin, player,
      if i in 0 ..< names.len and names[i].len > 0: names[i]
      elif i == human: "YOU" else: "PLAYER " & $(i + 1),
      i == current, true, time)

proc drawTurnHeader*(sk: Silky, centerX, statusWidth: float32,
    turnNumber: int, label: string, active: bool, status: string) =
  ## The turn plaque and status line, centered on `centerX`. `active`
  ## lights the plaque for the human's own turn.
  let origin = vec2(centerX - 364, 12)
  sk.hudSprite("turn-plaque", origin, vec2(728, 224))
  sk.drawLabel("TURN " & $turnNumber, origin + vec2(52, 16),
    vec2(624, 114), HudIvory, "Display", CenterAlign)
  sk.hudSprite(if active: "turn-active" else: "turn-waiting",
    origin + vec2(72, 144), vec2(584, 86))
  let labelFont =
    if sk.getTextSize("TurnState", label).x <= 528: "TurnState"
    else: "Prompt"
  sk.drawLabel(sk.fittedLabel(label, 528, labelFont),
    origin + vec2(100, 144), vec2(528, 86),
    if active: rgbx(42, 32, 18, 255) else: HudGold,
    labelFont, CenterAlign)
  if status.len > 0:
    sk.hudSprite("status-line",
      vec2(centerX - statusWidth * 0.5'f32 - 16, 258),
      vec2(statusWidth + 32, 50))
  sk.drawLabel(sk.fittedLabel(status, statusWidth, "Small"),
    vec2(centerX - statusWidth * 0.5'f32, 266),
    vec2(statusWidth, 34), HudIvory, "Small", CenterAlign)

proc drawTurnHeader*(sk: Silky, window: Window, game: GameState,
    human: bool, status: string, names: openArray[string] = []) =
  ## The duel's header, centered between its two corner panels.
  let yourTurn = human and game.currentPlayer == 0
  sk.drawTurnHeader(hudSize(window).x * 0.5'f32,
    min(920'f32, hudSize(window).x - (PlayerPanelWidth + 52) * 2),
    game.turnNumber,
    if game.gameOver: "MATCH COMPLETE"
      elif game.currentPlayer in 0 ..< names.len:
        game.playerName(game.currentPlayer, names) & "'s turn"
      elif human: (if yourTurn: "YOUR TURN" else: "OPPONENT'S TURN")
      else: "PLAYER " & $(game.currentPlayer + 1) & "'S TURN",
    yourTurn and not game.gameOver, status)

const MatchTurnScale* = 1.3'f32

proc matchTurnRect*(centerX, availableWidth: float32): Rect =
  let width = max(240'f32, min(560'f32 * MatchTurnScale, availableWidth))
  rect(centerX - width * 0.5'f32, 18, width, 96 * MatchTurnScale)

const MatchContextTop* = 18 + 96 * MatchTurnScale + 18

proc drawMatchTurnHeader*(sk: Silky, centerX, statusWidth: float32,
    turnNumber: int, label: string, active: bool) =
  ## The plain silver seal and plaque use their own painted passive frame.
  let
    area = matchTurnRect(centerX, statusWidth)
    sizeScale = area.h / 96
    seal = turnSealCounterRect(area)
    number = $turnNumber
    numberArea = rect(seal.x + 12 * sizeScale, seal.y + 41 * sizeScale,
      seal.w - 24 * sizeScale, 38 * sizeScale)
    numberScale = min(0.62'f32 * sizeScale,
      (numberArea.w - 4 * sizeScale) /
        max(1'f32, sk.getTextSize("AmethystTitle", number).x))
    caption = case label
      of "YOUR TURN": "Your turn"
      of "OPPONENT'S TURN": "Opponent's turn"
      of "MATCH COMPLETE": "Match complete"
      else: label
  sk.drawAmethystTurnSeal(area)
  sk.drawAmethystLabel("TURN", rect(seal.x + 10 * sizeScale,
    seal.y + 22 * sizeScale, seal.w - 20 * sizeScale, 18 * sizeScale),
    textScale = 0.36'f32 * sizeScale)
  sk.drawAmethystLabel(number, numberArea, font = "AmethystTitle",
    textScale = numberScale)
  sk.drawAmethystLabel(caption, turnSealCaptionRect(area),
    textScale = 0.72'f32 * sizeScale,
    color = if active: AmethystIvory else: AmethystMuted)

proc drawMatchTurnHeader*(sk: Silky, window: Window, game: GameState,
    human: bool, names: openArray[string] = []) =
  let yourTurn = human and game.currentPlayer == 0
  sk.drawMatchTurnHeader(hudSize(window).x * 0.5'f32,
    min(920'f32, hudSize(window).x - (MatchPlayerPanelWidth + 52) * 2),
    game.turnNumber,
    if game.gameOver: "MATCH COMPLETE"
      elif game.currentPlayer in 0 ..< names.len:
        game.playerName(game.currentPlayer, names) & "'s turn"
      elif human: (if yourTurn: "YOUR TURN" else: "OPPONENT'S TURN")
      else: "PLAYER " & $(game.currentPlayer + 1) & "'S TURN",
    yourTurn and not game.gameOver)

proc matchContextCopy*(play: TablePlay, game: GameState):
    tuple[title, detail, helper: string] =
  ## One message surface. Action prompts replace status chatter instead of
  ## repeating it in a banner, a status strip and the screen's bottom edge.
  if game.gameOver or play.choosing:
    return
  if play.tossPicking:
    let pending = game.pendingToss
    result.title = if pending.count == 1: "Choose a card to discard"
      else: &"Discard {pending.count} cards ({play.tossPicks.len} chosen)"
    result.detail = &"{pending.source}: {pending.text}"
    result.helper = "Select cards in your hand. Click the board to clear your picks."
  elif play.pendingTargeting:
    let
      card = play.pendingCard
      rules = if play.pendingTrigger: game.waitingTriggerRules().rules else: card.rules
      step = play.pendingPicks.len
      board = game.boardCards()
      count = rules.targetCount(play.pendingPicks, board)
      prompt = rules.targetPrompt(card, step, play.pendingPicks, board)
      source = if play.pendingTrigger: game.waitingTriggerName() else: card.name
    result.title = prompt.choose & (if count > 1: &" ({step + 1} of {count})" else: "")
    result.detail = &"{source}: {prompt.rule}"
    result.helper = if play.pendingTrigger: "Click the empty board for no target."
      elif card.kind != Spell: "Right-click or the empty board: no target."
      else: "Click the empty board to cancel."
  elif play.attackActive or play.selectedAttackers.len > 0:
    result.title = if play.attackActive: "Attacking" else: "Choose an attack target"
    result.detail = if play.attackActive: "Your minions are attacking."
      else: "Select more of your minions, or an enemy minion or hero."
    if not play.attackActive:
      result.helper = "Right-click to cancel."
  else:
    result.detail = if play.statusMessage == "Your turn. Select a card to play.":
        "Select a card to play."
      else: play.statusMessage

type
  MatchContextLine* = object
    text*, font*: string
    area*: Rect  ## The row the line's ink is centered in.
    textScale*: float32
    color*: ColorRGBX
  MatchContextLayout* = object
    area*: Rect  ## The hint panel.
    lines*: seq[MatchContextLine]

proc matchContextLayout*(sk: Silky, centerX, availableWidth: float32,
    play: TablePlay, game: GameState): MatchContextLayout =
  ## The prompt under the turn header: its panel, and each line centered
  ## across it, with the block's ink centered on the panel's height.
  let (title, detail, helper) = matchContextCopy(play, game)
  if title.len + detail.len + helper.len == 0:
    return
  let
    maxWidth = max(240'f32, min(820'f32, availableWidth))
    measured = max(sk.getTextSize("AmethystAction", title).x * 0.72'f32,
      max(sk.getTextSize("AmethystHelper", detail).x,
        sk.getTextSize("AmethystHelper", helper).x * 0.84'f32))
    width = min(maxWidth, max(320'f32, measured + 48))
    inner = width - 48
    titleLines = sk.wrappedLines("AmethystAction", title, inner / 0.72'f32)
    detailLines = sk.wrappedLines("AmethystHelper", detail, inner)
    helperLines = sk.wrappedLines("AmethystHelper", helper, inner / 0.84'f32)
    titleHeight = if title.len > 0: titleLines.len.float32 * 40 + 6 else: 0'f32
    detailHeight = if detail.len > 0: detailLines.len.float32 * 32 else: 0'f32
    helperHeight = if helper.len > 0: helperLines.len.float32 * 28 + 10 else: 0'f32
    height = 40 + titleHeight + detailHeight + helperHeight
    area = rect(centerX - width * 0.5'f32, MatchContextTop, width, height)
  result.area = area
  var y = area.y + 20
  proc addRows(result: var MatchContextLayout, lines: seq[string], font: string,
      rowHeight, textScale: float32, color: ColorRGBX, y: var float32) =
    for line in lines:
      result.lines.add MatchContextLine(text: line, font: font,
        area: rect(area.x + 24, y, inner, rowHeight), textScale: textScale,
        color: color)
      y += rowHeight
  if title.len > 0:
    result.addRows(titleLines, "AmethystAction", 40, 0.72, AmethystIvory, y)
    y += 6
  if detail.len > 0:
    result.addRows(detailLines, "AmethystHelper", 32, 1, AmethystIvory, y)
  if helper.len > 0:
    y += 10
    result.addRows(helperLines, "AmethystHelper", 28, 0.84, AmethystMuted, y)
  # The rows leave more room above the first line's ink than below the
  # last one's: center what is actually painted.
  var
    top = high(float32)
    bottom = low(float32)
  for line in result.lines:
    let ink = sk.amethystLabelInk(line.text, line.area, line.font,
      textScale = line.textScale)
    if ink.h > 0:
      top = min(top, ink.y)
      bottom = max(bottom, ink.y + ink.h)
  if top <= bottom:
    let shift = area.y + (area.h - (bottom - top)) * 0.5'f32 - top
    for line in result.lines.mitems:
      line.area.y += shift

proc drawMatchContext*(sk: Silky, centerX, availableWidth: float32,
    play: TablePlay, game: GameState) =
  let layout = sk.matchContextLayout(centerX, availableWidth, play, game)
  if layout.lines.len == 0:
    return
  sk.drawAmethystHintPanel(layout.area)
  for line in layout.lines:
    sk.drawAmethystLabel(line.text, line.area, font = line.font,
      textScale = line.textScale, color = line.color)

proc drawMatchContext*(sk: Silky, window: Window, play: TablePlay,
    game: GameState) =
  sk.drawMatchContext(hudSize(window).x * 0.5'f32,
    min(920'f32, hudSize(window).x - (MatchPlayerPanelWidth + 52) * 2), play, game)

proc drawTossPrompt*(sk: Silky, window: Window, play: TablePlay,
    game: GameState, centerX = hudSize(window).x * 0.5'f32) =
  ## What to discard, while the human is choosing.
  if not play.tossPicking:
    return
  let
    pending = game.pendingToss
    accent = HudClassInk[game.players[pending.player].heroClass]
    ask =
      if pending.count == 1: "Choose a card to discard."
      else: &"Choose {pending.count} cards to discard " &
        &"({play.tossPicks.len} of {pending.count} chosen)."
    banner = UiRect(
      origin: vec2(centerX - 430, HudHelperY),
      size: vec2(860, 112)
    )
  sk.drawHudNotice(banner)
  sk.drawLabel(ask, banner.origin + vec2(22, 10),
    vec2(banner.size.x - 44, 30), accent, "Prompt", CenterAlign)
  sk.drawLabel(&"{pending.source}: {pending.text}",
    banner.origin + vec2(22, 46), vec2(banner.size.x - 44, 28),
    HudIvory, "Small", CenterAlign)
  sk.drawLabel("Click cards in your hand. Click the board to clear your picks.",
    banner.origin + vec2(22, 76), vec2(banner.size.x - 44, 28),
    HudMuted, "Small", CenterAlign)

proc drawTargetPrompt*(sk: Silky, window: Window, play: TablePlay,
    game: GameState, centerX = hudSize(window).x * 0.5'f32) =
  ## What to target, while the human is choosing: the rule's own words.
  if not play.pendingTargeting or play.choosing:
    return
  let
    card = play.pendingCard
    rules =
      if play.pendingTrigger: game.waitingTriggerRules().rules
      else: card.rules
    step = play.pendingPicks.len
    board = game.boardCards()
    count = rules.targetCount(play.pendingPicks, board)
    # The rules' own text: "Choose a minion." for "Deal 1 damage to
    # a minion."
    prompt = rules.targetPrompt(card, step, play.pendingPicks, board)
    accent =
      HudClassInk[game.players[game.actingPlayer()].heroClass]
    progress = if count > 1: &" ({step + 1} of {count})" else: ""
    source =
      if play.pendingTrigger: game.waitingTriggerName() else: card.name
    hint =
      if play.pendingTrigger:
        "Click the empty board for no target."
      elif card.kind != Spell:
        "Right-click or the empty board: no target."
      else:
        "Click the empty board to cancel."
    banner = UiRect(
      origin: vec2(
        centerX - 430,
        HudHelperY
      ),
      size: vec2(860, 112)
    )
  sk.drawHudNotice(banner)
  sk.drawLabel(
    prompt.choose & progress,
    banner.origin + vec2(22, 10),
    vec2(banner.size.x - 44, 30),
    accent,
    "Prompt",
    CenterAlign
  )
  sk.drawLabel(
    &"{source}: {prompt.rule}",
    banner.origin + vec2(22, 46),
    vec2(banner.size.x - 44, 28),
    HudIvory,
    "Small",
    CenterAlign
  )
  sk.drawLabel(
    hint,
    banner.origin + vec2(22, 76),
    vec2(banner.size.x - 44, 28),
    HudMuted,
    "Small",
    CenterAlign
  )

proc drawCombatPrompt*(sk: Silky, window: Window, play: TablePlay,
    game: GameState, centerX = hudSize(window).x * 0.5'f32) =
  ## What to attack, while the human's attackers are selected.
  if play.selectedAttackers.len == 0 or play.pendingTargeting:
    return
  let
    accent =
      HudClassInk[game.players[game.currentPlayer].heroClass]
    instruction =
      if play.attackActive: "Attacking!"
      else:
        "Click more of your minions, or an enemy minion or hero. " &
          "Right-click cancels."
    banner = UiRect(
      origin: vec2(
        centerX - 430,
        HudHelperY
      ),
      size: vec2(860, 84)
    )
  sk.drawHudNotice(banner)
  sk.drawLabel(
    "COMBAT",
    banner.origin + vec2(22, 10),
    vec2(banner.size.x - 44, 30),
    accent,
    "Prompt",
    CenterAlign
  )
  sk.drawLabel(
    instruction,
    banner.origin + vec2(22, 46),
    vec2(banner.size.x - 44, 28),
    HudIvory,
    "Small",
    CenterAlign
  )

type MatchResultLayout* = object
  outer*, body*, glyph*, heading*, title*, divider*, detail*: Rect
  scale*, artScale*: float32
  lines*: seq[string]

proc matchResultCopy*(game: GameState, humanSeat: int,
    names: openArray[string] = []): tuple[title, detail: string] =
  if not game.gameOver or game.winner notin 0 ..< game.players.len:
    return
  let
    name = game.playerName(game.winner, names)
    detail = game.players[game.winner].heroClass.className() & " · Turn " & $game.turnNumber
  result.title = if humanSeat >= 0:
      (if game.winner == humanSeat: "Victory" else: "Defeat")
    else: name & " wins"
  result.detail = if humanSeat >= 0: name & " · " & detail else: detail

proc matchResultLayout*(sk: Silky, view: Vec2, centerX: float32,
    detail: string): MatchResultLayout =
  const Width = 720'f32
  let
    skin = AmethystResultPanel
    headingTop = max(30'f32, (AmethystResultCrest[1] + AmethystResultCrest[3] -
      skin.body[1]).float32 * AmethystResultScale + 8)
    titleTop = headingTop + 28
    dividerTop = titleTop + 68
    detailTop = dividerTop + 36
    lines = sk.wrappedLines("AmethystHelper", detail, (Width - 64) / 0.85'f32)
    detailHeight = max(30'f32, lines.len.float32 * 30)
    height = max(230'f32, detailTop + detailHeight + 20)
    fullWidth = Width + (skin.width - skin.body[2]).float32 * AmethystResultScale
    fullHeight = height + (skin.height - skin.body[3]).float32 * AmethystResultScale
    scale = min(1'f32, min((view.x - 24) / fullWidth, (view.y - 24) / fullHeight))
    outerSize = vec2(fullWidth, fullHeight) * scale
    outerOrigin = vec2(clamp(centerX - outerSize.x * 0.5'f32, 12'f32,
      view.x - 12 - outerSize.x), (view.y - outerSize.y) * 0.5'f32)
    origin = outerOrigin + vec2(skin.body[0].float32, skin.body[1].float32) *
      AmethystResultScale * scale
  result.outer = rect(outerOrigin, outerSize)
  result.body = rect(origin, vec2(Width, height) * scale)
  result.scale = scale
  result.artScale = AmethystResultScale * scale
  result.glyph = amethystResultGlyphRect(result.body, result.artScale)
  result.heading = rect(origin + vec2(32, headingTop) * scale, vec2(Width - 64, 24) * scale)
  result.title = rect(origin + vec2(32, titleTop) * scale, vec2(Width - 64, 64) * scale)
  result.divider = rect(origin + vec2((Width - 200) * 0.5'f32, dividerTop) * scale,
    vec2(200, 24) * scale)
  result.detail = rect(origin + vec2(32, detailTop) * scale, vec2(Width - 64, detailHeight) * scale)
  result.lines = lines

proc drawMatchResult*(sk: Silky, view: Vec2, game: GameState, humanSeat: int,
    centerX: float32, names: openArray[string] = []) =
  let copy = matchResultCopy(game, humanSeat, names)
  if copy.title.len == 0:
    return
  let layout = sk.matchResultLayout(view, centerX, copy.detail)
  sk.drawAmethystResultPanel(layout.body, layout.artScale)
  sk.drawMatchClassGlyph(HudClassIcon[game.players[game.winner].heroClass],
    layout.glyph)
  sk.drawAmethystLabel("MATCH ENDED", layout.heading, font = "AmethystHelper",
    textScale = 0.72'f32 * layout.scale, color = AmethystMuted)
  sk.drawAmethystLabel(copy.title, layout.title, font = "AmethystTitle",
    textScale = min(0.9'f32 * layout.scale, layout.title.w * 0.98'f32 /
      max(1'f32, sk.getTextSize("AmethystTitle", copy.title).x)))
  sk.drawAmethystResultDivider(layout.divider)
  for i, line in layout.lines:
    sk.drawAmethystLabel(line, rect(layout.detail.x,
      layout.detail.y + i.float32 * 30 * layout.scale, layout.detail.w, 30 * layout.scale),
      font = "AmethystHelper", textScale = 0.85'f32 * layout.scale, color = AmethystMuted)

when defined(cacUiReview) and defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(int, cacResultReview, (), {
    if (typeof window === 'undefined') return 0;
    var value = new URLSearchParams(window.location.search).get('hud-result');
    return value === 'victory' ? 1 : value === 'defeat' ? 2 : value === 'spectator' ? 3 : 0;
  });
  """.}
  proc cacResultReview(): cint {.importc, nodecl.}

proc drawMatchResult*(sk: Silky, window: Window, play: TablePlay,
    game: GameState, humanSeat: int,
    centerX = hudSize(window).x * 0.5'f32, names: openArray[string] = []) =
  ## Result presentation still waits for the real final animations to settle.
  when defined(cacUiReview) and defined(emscripten):
    let mode = cacResultReview()
    if mode > 0:
      var initialized {.global.}: bool
      var fixture {.global.}: GameState
      if not initialized:
        fixture = newGame(Archer, Mage, 42)
        initialized = true
      fixture.gameOver = true
      fixture.turnNumber = 12
      fixture.winner = if mode == 2: 1 else: 0
      sk.drawMatchResult(hudSize(window), fixture, if mode == 3: -1 else: 0,
        centerX, ["Row", "Player 2"])
      return
  if game.gameOver and play.presentationIdle(game):
    sk.drawMatchResult(hudSize(window), game, humanSeat, centerX, names)

proc matchPileTooltipRect*(sk: Silky, view, anchor: Vec2, label: string): Rect =
  const Margin = 12'f32
  let
    width = min(max(154'f32, sk.getTextSize("AmethystHelper", label).x * 0.84'f32 + 32),
      view.x - Margin * 2)
    height = min(44'f32, view.y - Margin * 2)
  rect(clamp(anchor.x - width * 0.5'f32, Margin, view.x - width - Margin),
    clamp(anchor.y - height * 0.5'f32, Margin, view.y - height - Margin), width, height)

proc drawMatchPileTooltip*(sk: Silky, view, anchor: Vec2, discarded: bool,
    count: int, avoid = UiRect(), avoiding = false): bool =
  if avoiding and avoid.contains(sk.mousePos):
    return false
  let
    label = (if discarded: "Discard " else: "Deck ") & $count
    area = sk.matchPileTooltipRect(view, anchor, label)
  if avoiding and area.x < avoid.origin.x + avoid.size.x and
      area.x + area.w > avoid.origin.x and
      area.y < avoid.origin.y + avoid.size.y and
      area.y + area.h > avoid.origin.y:
    return false
  sk.drawAmethystHintPanel(area)
  sk.drawAmethystLabel(label, rect(area.xy + vec2(8, 0), area.wh - vec2(16, 0)),
    font = "AmethystHelper", textScale = min(0.84'f32,
      (area.w - 16) / max(1'f32, sk.getTextSize("AmethystHelper", label).x)))
  true

proc drawPileTooltip*(sk: Silky, window: Window,
    pile: tuple[found: bool, player: int, discarded: bool, count: int,
      anchor: Vec3],
    viewProjection: Mat4, avoid = UiRect(), avoiding = false) =
  ## How many cards the hovered deck or discard pile holds, above the pile.
  ## The inspector blocks hover beneath it and labels across its card.
  if not pile.found:
    return
  discard sk.drawMatchPileTooltip(hudSize(window),
    screenPosition(window, pile.anchor, viewProjection) / hudScale(window),
    pile.discarded, pile.count, avoid, avoiding)

proc addHudHalo*(renderer: var VfxRenderer, window: Window, rect: UiRect,
    time: float32) =
  ## The hovered card's glow (addCardGlow) around a HUD rectangle. Draw it
  ## before post.present, so it blooms the same.
  const HudPixelsPerUnit = 75'f32
    ## The glow reaches as far around a panel as around a card in hand.
  let
    scale = hudScale(window)
    pulse = 0.88'f32 + 0.12'f32 * sin(time * 5)
  renderer.addHudHalo(rect.origin * scale, rect.size * scale,
    HudPixelsPerUnit * scale, HoverGold, pulse * 0.2875'f32)

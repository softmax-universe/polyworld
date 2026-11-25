## The deck builder's right column: the card previewer of the match HUD at
## the top, then the deck being built: its class, its count, and a line per
## card, cheapest first for the deck's hero. Clicking a line takes a copy
## out; the class combo changes the hero, and so what off-class cards cost.
import
  std/[math, options, unicode],
  bumpy, chroma, pixie, silky, vmath, windy,
  polyworld/[chrome, sounds],
  ../core/[core, cardset, decks], cardfaces, decksscreen, frontendassets, hud,
  silkyfaces

const
  PreviewShare = 0.42'f32  ## Of the column's height, for the previewed card.
  PreviewGap = 28'f32  ## Between the previewer and the deck list.
  HeaderHeight = 72'f32  ## The class combo and the count.
  MessageHeight = 44'f32
  LineHeight = DeckLineHeight.float32
  LineGap = 6'f32
  ComboWidth = 330'f32
  OptionHeight = 70'f32
  MessageSeconds = 2.6
  LineSlate = rgbx(14, 22, 30, 255)
  LineRim = rgbx(164, 134, 82, 255)
  ErrorInk = rgbx(236, 112, 98, 255)
  Classes = [Archer, Warrior, Mage]

type
  PanelChange* = enum
    NothingChanged, ClassChanged, CardRemoved

  DeckPanel* = object
    previewed: Option[Card]  ## The card last pointed at; it stays shown.
    choosing*: bool  ## The class combo is open.
    scroll: FrameState
    message: string
    messageAt: float

proc notify*(panel: var DeckPanel, message: string, now: float) =
  ## Shows `message` under the deck's header for a moment.
  panel.message = message
  panel.messageAt = now

proc ink(color: ColorRGBX, opacity: float32): ColorRGBX = faded(color, opacity)

proc previewHeight(column: Rect): float32 =
  ## The previewed card's height: half the column wide, at most.
  max(260, min(column.h * PreviewShare,
    column.w * 0.5'f32 * CardFaceHeight / CardFaceWidth))

proc drawPreview(sk: Silky, panel: DeckPanel, column: Rect,
    heroClass: HeroClass) =
  ## The previewer: the card last pointed at, as the match HUD shows one,
  ## its explanations beside it.
  let
    height = previewHeight(column)
    card = UiRect(origin: column.xy,
      size: vec2(height * CardFaceWidth / CardFaceHeight, height))
    beside = column.w - card.size.x - 14
  if panel.previewed.isNone:
    sk.drawSprite("deck-pocket", card.origin, card.size,
      rgbx(200, 200, 200, 200))
    sk.drawLabel("Point at a card to read it", card.origin +
      vec2(card.size.x + 24, card.size.y * 0.5'f32 - 24),
      vec2(max(0, beside - 10), 48), HudMuted, "Prompt")
    return
  let shown = panel.previewed.get
  discard sk.drawCardReading(card, shown,
    extraCost = shown.extraCost(heroClass, 0),
    besideWidth = if beside >= 240: beside else: 0)

proc drawCenteredValue(sk: Silky, value: string, area: Rect, tint: ColorRGBX,
    align = CenterAlign) =
  ## Centre the visible digits top to bottom, rather than the font's padded
  ## line box, and across as `align` says.
  let font = sk.atlas.fonts["Class"]
  var
    top = high(float32)
    bottom = low(float32)
    glyph: ptr LetterEntry
  for rune in value.runes:
    if font.lookupLetter(rune, 0, glyph) and glyph.boundsHeight > 0:
      top = min(top, glyph.boundsY)
      bottom = max(bottom, glyph.boundsY + glyph.boundsHeight)
  if top > bottom:
    return
  let baseline = area.y + (area.h - (bottom - top)) * 0.5'f32 - top
  discard sk.drawText("Class", value, vec2(area.x, baseline - font.ascent),
    tint, maxWidth = area.w, clip = false, hAlign = align)

proc countChipSize*(sk: Silky): Vec2 =
  ## A card count's chip: one size whatever it holds, round-ended.
  vec2(sk.widestCount("Class") + DeckCountRadius.float32 * 2,
    DeckLineHeight.float32 - DeckCountInset.float32 * 2)

proc drawCountChip*(sk: Silky, at: Vec2, copies: int, opacity = 1'f32) =
  ## How many copies of a card the deck holds, on its chip from `at`: in
  ## the deck list's rows, and on the binder's cards.
  # The "x" and the number are set apart, each centred top to bottom on
  # its own letters: a small x sits in the middle, not on the digits' line.
  # Together they are centred across the chip as the widest count would be,
  # the number left-aligned after the x, so the x's line up.
  const Gap = 3'f32  ## Between the x and the number.
  let
    size = sk.countChipSize()
    tint = ink(HudGold, opacity)
    cross = sk.getTextSize("Class", "x").x
    number = sk.widestCount("Class", prefix = "")
    left = at.x + (size.x - cross - Gap - number) * 0.5'f32
  sk.drawPill(rect(at, size), ink(rgbx(8, 12, 16, 200), opacity))
  sk.drawCenteredValue("x", rect(left, at.y, cross, size.y), tint, LeftAlign)
  sk.drawCenteredValue($copies, rect(left + cross + Gap, at.y, number,
    size.y), tint, LeftAlign)

proc drawLineBand(sk: Silky, area: Rect, uv, uvSize: Vec2, tint: ColorRGBX,
    radius: float32) =
  ## Clip the illustration and its fade to the row's round right end.
  let mapping = uvSize / area.wh
  proc mapped(at: Vec2): Vec2 = uv + (at - area.xy) * mapping
  proc piece(part: Rect) =
    sk.drawQuad(part.xy, part.wh, uv + (part.xy - area.xy) * mapping,
      part.wh * mapping, tint)
  piece(rect(area.x, area.y, area.w - radius, area.h))
  piece(rect(area.x + area.w - radius, area.y + radius, radius,
    area.h - radius * 2))
  for (pivot, startAngle) in [
      (vec2(area.x + area.w - radius, area.y + radius), PI.float32 * 1.5),
      (vec2(area.x + area.w - radius, area.y + area.h - radius), 0'f32)]:
    var previous = pivot + vec2(cos(startAngle), sin(startAngle)) * radius
    for step in 1 .. 12:
      let
        angle = startAngle + PI.float32 * 0.5'f32 * step.float32 / 12
        current = pivot + vec2(cos(angle), sin(angle)) * radius
      sk.drawTriangle([pivot, previous, current],
        [mapped(pivot), mapped(previous), mapped(current)], [tint, tint, tint])
      previous = current

proc drawLine(sk: Silky, area: Rect, line: DeckLine, surcharged,
    hovered: bool, opacity: float32) =
  ## A card of the deck on one line, as its face would be: the slate frame,
  ## its art behind, the cost crystal and the name, and its copies.
  # The gold rim is the row's pill; the slate, a pill set inside it.
  const Rim = 2'f32
  let
    rim = if hovered: HudGold else: LineRim
    white = ink(rgbx(255, 255, 255, 255), opacity)
    inner = rect(area.x + Rim, area.y + Rim, area.w - Rim * 2,
      area.h - Rim * 2)
    artArea = rect(area.x + area.w * 0.38'f32, inner.y,
      inner.x + inner.w - area.x - area.w * 0.38'f32, inner.h)
  sk.drawPill(area, ink(rim, opacity))
  sk.drawPill(inner, ink(LineSlate, opacity))
  let key = line.card.artKey
  if key in sk.atlas.entries:
    # A band across the illustration, a little above its middle.
    let
      art = sk.atlas.entries[key]
      band = min(art.height.float32,
        art.width.float32 * artArea.h / artArea.w)
      top = art.y.float32 + (art.height.float32 - band) * 0.42'f32
    sk.drawLineBand(artArea, vec2(art.x.float32, top),
      vec2(art.width.float32, band),
      ink(if hovered: rgbx(255, 255, 255, 255) else: rgbx(215, 215, 215,
        255), opacity), inner.h * 0.5'f32)
    let fade = sk.atlas.entries["deck-line-fade"]
    sk.drawLineBand(artArea, vec2(fade.x.float32, fade.y.float32),
      vec2(fade.width.float32, fade.height.float32), white,
      inner.h * 0.5'f32)
  let crystal = rect(area.x + 6, area.y + (area.h - 46) * 0.5'f32, 46, 46)
  sk.drawSprite("face/icon/energy", crystal.xy, crystal.wh, white)
  sk.drawCenteredValue($line.cost, crystal,
    ink(parseHtmlColor(if surcharged: DebuffedInk else: CostInk).rgbx,
      opacity))
  # The count's chip sits inside the row's round right end.
  let
    chip = sk.countChipSize()
    inset = DeckCountInset.float32
  sk.drawLabel(sk.fittedLabel(line.card.name, area.w - 72 - chip.x - 16,
    "Class"), vec2(area.x + 64, area.y), vec2(area.w - 72 - chip.x - 16,
    area.h), ink(HudIvory, opacity), "Class")
  sk.drawCountChip(vec2(area.x + area.w - chip.x - inset, area.y + inset),
    line.copies, opacity)

proc drawClassFace(sk: Silky, area: Rect, heroClass: HeroClass,
    tint: ColorRGBX) =
  ## A class's icon and name, as the combo and its options show them.
  sk.hudSprite(HudClassIcon[heroClass], vec2(area.x + 18,
    area.y + (area.h - 47) * 0.5'f32), vec2(34, 47), tint)
  sk.drawLabel(heroClass.className(), vec2(area.x + 66, area.y),
    vec2(area.w - 110, area.h), faded(HudClassInk[heroClass],
    tint.a.float32 / 255), "Heading")

proc drawDeckPanel*(sk: Silky, window: Window, panel: var DeckPanel,
    deck: var SavedDeck, column: Rect, opacity: float32, interactive: bool,
    pointed: Option[Card], now: float): PanelChange =
  ## The right column, faded to `opacity`, answering the pointer when
  ## `interactive`. `pointed` is the binder's card under the pointer, for
  ## the previewer. Changes `deck` as the player asks.
  if pointed.isSome:
    panel.previewed = pointed
  if opacity >= 1:
    sk.drawPreview(panel, column, deck.heroClass)
  let
    top = column.y + previewHeight(column) + PreviewGap
    header = rect(column.x, top, column.w, HeaderHeight)
    combo = rect(column.x, top, min(ComboWidth, column.w * 0.6'f32),
      HeaderHeight)
    list = rect(column.x, top + HeaderHeight + MessageHeight, column.w,
      column.y + column.h - top - HeaderHeight - MessageHeight)
    lines = deck.lines
    white = ink(rgbx(255, 255, 255, 255), opacity)

  # The header: the class combo, and how full the deck is.
  let comboHit = sk.interact(combo, interactive and not panel.choosing)
  sk.hudSprite(if comboHit in {Hovered, Pressed, Held, Released}:
    "button-hover" else: "button", combo.xy, combo.wh, white)
  sk.drawClassFace(combo, deck.heroClass, white)
  sk.drawSprite("deck-chevron", vec2(combo.x + combo.w - 50,
    combo.y + (combo.h - 30) * 0.5'f32), vec2(30, 30), ink(HudGold, opacity))
  if comboHit.isReleased(window):
    panel.choosing = true
    playSound(ClickSound)
  let count = deck.cardCount
  sk.drawLabel($count & " / " & $DeckSize, vec2(combo.x + combo.w + 20,
    header.y), vec2(header.x + header.w - combo.x - combo.w - 20, header.h),
    ink(if count == DeckSize: HudGold else: HudIvory, opacity), "Heading",
    RightAlign)
  sk.drawLabel("CARDS", vec2(combo.x + combo.w + 20, header.y + header.h - 8),
    vec2(header.x + header.w - combo.x - combo.w - 20, 28),
    ink(HudMuted, opacity), "Prompt", RightAlign)
  if panel.message.len > 0 and now - panel.messageAt < MessageSeconds:
    let fade = clamp(float32((MessageSeconds - (now - panel.messageAt)) /
      0.5), 0, 1)
    sk.drawLabel(panel.message, vec2(column.x, top + HeaderHeight + 6),
      vec2(column.w, MessageHeight - 6), ink(ErrorInk, opacity * fade),
      "Prompt")

  # The lines, scrolling when they outgrow the column.
  if panel.scroll == nil:
    panel.scroll = FrameState()
  let content = vec2(list.w, lines.len.float32 * (LineHeight + LineGap))
  if interactive and not panel.choosing:
    sk.frameScrollbars(window, panel.scroll, list, content, vec2(1))
  if lines.len == 0:
    sk.drawLabel("Click cards in the binder to add them.", list.xy +
      vec2(0, 8), vec2(list.w, 48), ink(HudMuted, opacity), "Prompt")
  sk.pushClipRect(list)
  let width = if content.y > list.h: list.w - 18 else: list.w
  for index, line in lines:
    let area = rect(list.x, list.y + index.float32 * (LineHeight + LineGap) -
      panel.scroll.scrollPos.y, width, LineHeight)
    if area.y > list.y + list.h or area.y + area.h < list.y:
      continue
    let
      hit = sk.interact(area, interactive and not panel.choosing)
      hovered = hit in {Hovered, Pressed, Held, Released}
    if hovered:
      panel.previewed = some(line.card)
    sk.drawLine(area, line, line.cost > line.card.energyCost, hovered,
      opacity)
    if hit.isReleased(window) and deck.removeCard(line.card.name):
      playSound(CancelSound)
      result = CardRemoved
  sk.popClipRect()

  # The combo's choices, over everything, while it is open.
  if panel.choosing:
    sk.pushLayer(PopupsLayer)
    let options = rect(combo.x, combo.y + combo.h + 4, combo.w,
      OptionHeight * Classes.len.float32 + 16)
    # A click outside the choices closes them.
    let outside = sk.interact(rect(vec2(0), vec2(100000)), true)
    sk.hudSprite("notice", options.xy, options.wh)
    var picked = false
    for index, heroClass in Classes:
      let
        area = rect(options.x + 8, options.y + 8 + index.float32 *
          OptionHeight, options.w - 16, OptionHeight)
        hit = sk.interact(area, true)
      if hit in {Hovered, Pressed, Held, Released} or
          heroClass == deck.heroClass:
        sk.drawRect(area.xy, area.wh, if heroClass == deck.heroClass:
          rgbx(48, 40, 24, 200) else: rgbx(30, 38, 46, 200))
      sk.drawClassFace(area, heroClass, rgbx(255, 255, 255, 255))
      if hit.isReleased(window):
        picked = true
        panel.choosing = false
        playSound(SelectSound)
        if heroClass != deck.heroClass:
          deck.heroClass = heroClass
          result = ClassChanged
    if not picked and (outside.isReleased(window) or
        window.buttonPressed[KeyEscape]):
      panel.choosing = false
    sk.popLayer()

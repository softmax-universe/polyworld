## The deck builder's right column: the card previewer of the match HUD at
## the top, then the deck being built: its class, its count, and a line per
## card, cheapest first for the deck's hero. Clicking a line takes a copy
## out; the class combo changes the hero, and so what off-class cards cost.
import
  std/[math, options, unicode],
  bumpy, chroma, pixie, silky, vmath, windy,
  polyworld/[chrome, sounds],
  ../core/[core, cardset, decks], cardfaces, decksscreen, frontendassets, hud,
  silkyfaces, amethyst

const
  PreviewShare = 0.42'f32  ## Of the column's height, for the previewed card.
  PreviewGap = 28'f32  ## Between the previewer and the deck list.
  HeaderHeight = 72'f32  ## The class combo and the count.
  MessageHeight = 44'f32
  LineHeight = DeckLineHeight.float32
  LineGap = 6'f32
  ComboWidth = 330'f32
  OptionHeight = 70'f32
  ComboArtScale = 1.1'f32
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
    comboFocused: bool
    choice: int
    keyboardChoice: bool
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
    besideWidth = if beside >= 240: beside else: 0,
    hintStyle = AmethystCardHints)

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

proc drawReadOnlyDeckLine*(sk: Silky, area: Rect, line: DeckLine,
    highlighted = false) =
  ## The editor's existing row artwork, without any edit interaction.
  sk.drawLine(area, line, line.cost > line.card.energyCost, highlighted, 1)

proc drawClassFace(sk: Silky, area: Rect, heroClass: HeroClass,
    opacity: float32, menu = false) =
  ## A class's icon and name, as the combo and its options show them.
  let left = if menu: 32'f32 else: 18'f32
  sk.drawAmethystGlyph(
    ["class-archer", "class-warrior", "class-mage"][heroClass.ord],
    rect(area.x + left, area.y + (area.h - 38) * 0.5'f32, 38, 38), opacity)
  sk.drawAmethystLabel(heroClass.className(),
    rect(area.x + left + 50, area.y, area.w - left - 102, area.h),
    opacity = opacity, align = LeftAlign, textScale = 34'f32 / 44)

proc classComboMenuRect*(combo: Rect, view: Vec2): Rect =
  ## Prefer below the combo, then above it, keeping the painted popup in view.
  let
    width = min(combo.w, max(1'f32, view.x - 16))
    height = min(OptionHeight * Classes.len.float32 + 16, max(1'f32, view.y - 16))
    below = combo.y + combo.h + 6
    top = if below + height <= view.y - 8: below else: combo.y - height - 6
  rect(clamp(combo.x, 8, max(8'f32, view.x - width - 8)),
    clamp(top, 8, max(8'f32, view.y - height - 8)), width, height)

proc drawDeckPanel*(sk: Silky, window: Window, panel: var DeckPanel,
    deck: var SavedDeck, column: Rect, opacity: float32, interactive: bool,
    pointed: Option[Card], now: float): PanelChange =
  ## The right column, faded to `opacity`, answering the pointer when
  ## `interactive`. `pointed` is the binder's card under the pointer, for
  ## the previewer. Changes `deck` as the player asks.
  if pointed.isSome:
    panel.previewed = pointed
  let
    top = column.y + previewHeight(column) + PreviewGap
    header = rect(column.x, top, column.w, HeaderHeight)
    combo = rect(column.x, top, min(ComboWidth, column.w * 0.6'f32),
      HeaderHeight)
    list = rect(column.x, top + HeaderHeight + MessageHeight, column.w,
      column.y + column.h - top - HeaderHeight - MessageHeight)
    lines = deck.lines
    view = window.size.vec2 / sk.uiScale
    menu = classComboMenuRect(combo, view)

  template behindClassMenu(paint: untyped) =
    # The low-alpha menu reveals the sky, not other UI. Clip the preview and
    # deck rows out of its bounds rather than adding an opaque menu face.
    if panel.choosing:
      for clip in [rect(0, 0, view.x, menu.y),
          rect(0, menu.y + menu.h, view.x, max(0'f32, view.y - menu.y - menu.h)),
          rect(0, menu.y, menu.x, menu.h),
          rect(menu.x + menu.w, menu.y,
            max(0'f32, view.x - menu.x - menu.w), menu.h)]:
        if clip.w > 0 and clip.h > 0:
          sk.pushClipRect(clip)
          paint
          sk.popClipRect()
    else:
      paint

  # The header: the class combo, and how full the deck is.
  var openedNow = false
  if window.buttonPressed[KeyTab] or
      (window.buttonPressed[MouseLeft] and not panel.choosing and
        not sk.mousePos.overlaps(combo)):
    panel.comboFocused = false
  let comboHit = sk.interact(combo, interactive and not panel.choosing)
  if interactive and not panel.choosing and (comboHit.isReleased(window) or
      (panel.comboFocused and (window.buttonPressed[KeyDown] or
        window.buttonReleased[KeyEnter] or window.buttonReleased[KeySpace]))):
    panel.choosing = true
    panel.comboFocused = true
    panel.choice = deck.heroClass.ord
    panel.keyboardChoice = not comboHit.isReleased(window)
    openedNow = true
    playSound(ClickSound)
  if opacity >= 1:
    behindClassMenu:
      sk.drawPreview(panel, column, deck.heroClass)
  # This supplied frame has an intact lower rim. Keep it in both states;
  # opening the popup changes its chevron, not the painted frame geometry.
  sk.drawAmethystSkin("combo-open", combo, opacity, scale = ComboArtScale)
  if comboHit in {Hovered, Pressed, Held, Released} or panel.comboFocused:
    sk.drawAmethystFrameHighlight("combo-open", combo, opacity,
      scale = ComboArtScale)
  sk.drawClassFace(combo, deck.heroClass, opacity)
  sk.drawAmethystGlyph(if panel.choosing: "chevron-up" else: "chevron-down",
    rect(combo.x + combo.w - 42, combo.y + (combo.h - 24) * 0.5'f32, 24, 24),
    opacity)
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
    behindClassMenu:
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
    behindClassMenu:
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
    behindClassMenu:
      sk.drawLine(area, line, line.cost > line.card.energyCost, hovered,
        opacity)
    if hit.isReleased(window) and deck.removeCard(line.card.name):
      playSound(CancelSound)
      result = CardRemoved
  sk.popClipRect()

  # The combo's choices, over everything, while it is open.
  if panel.choosing:
    sk.pushLayer(PopupsLayer)
    let
      options = menu
      rowHeight = (options.h - 16) / Classes.len.float32
    # A click outside the choices closes them.
    let outside = sk.interact(rect(vec2(0), vec2(100000)), true)
    sk.drawAmethystSkin("dropdown", options, scale = ComboArtScale)
    if not openedNow:
      if window.buttonPressed[KeyUp] or window.buttonPressed[KeyDown]:
        panel.choice = (panel.choice +
          (if window.buttonPressed[KeyUp]: Classes.len - 1 else: 1)) mod Classes.len
        panel.keyboardChoice = true
    var picked = -1
    for index, heroClass in Classes:
      let
        area = rect(options.x + 8, options.y + 8 + index.float32 *
          rowHeight, options.w - 16, rowHeight)
        hit = sk.interact(area, true)
        hovered = hit in {Hovered, Pressed, Held, Released}
        selected = heroClass == deck.heroClass
      if selected or hovered:
        sk.drawAmethystSkin(if selected: "menu-row-selected" else: "menu-row-hover",
          area, scale = ComboArtScale)
      if selected:
        sk.drawAmethystGlyph("marker-menu",
          rect(area.x + 9, area.y + (area.h - 34) * 0.5'f32, 10, 34))
        sk.drawAmethystGlyph("check-selected",
          rect(area.x + area.w - 33, area.y + (area.h - 22) * 0.5'f32, 25, 22))
        if hovered:
          sk.drawAmethystFrameHighlight("menu-row-selected", area,
            scale = ComboArtScale)
      sk.drawClassFace(area, heroClass, 1, menu = true)
      if panel.keyboardChoice and panel.choice == index:
        sk.drawAmethystFocus(area, scale = 0.65)
      if not openedNow and (hit.isReleased(window) or
          (panel.keyboardChoice and panel.choice == index and
            (window.buttonReleased[KeyEnter] or window.buttonReleased[KeySpace]))):
        picked = index
    if picked >= 0:
      panel.choosing = false
      playSound(SelectSound)
      if Classes[picked] != deck.heroClass:
        deck.heroClass = Classes[picked]
        result = ClassChanged
    elif not openedNow and (outside.isReleased(window) or
        window.buttonPressed[KeyEscape] or not interactive):
      panel.choosing = false
      if outside.isReleased(window):
        panel.comboFocused = false
    sk.popLayer()

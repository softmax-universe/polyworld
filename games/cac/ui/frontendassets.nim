## Shared menu chrome with the Cards and Casters moonlit table backdrop.
import
  std/[os, strutils, tables],
  pixie, pixie/fileformats/svg, silky, vmath,
  polyworld/[assets, common, lobbies, menus],
  ../baseset, ../paths, amethystart, amethystmaterial, binderart, cardfaces,
  silkyfaces

const
  FrontendBackgroundPath* =
    DataRoot & "/cac/loading/source/moonlit-table.png"
  FrontendBackgroundWidth = 1672

const HomeTileCards* = ["Commander", "Rally", "Study"]
  ## The cards whose art the Home screen's tiles show, in the tiles' order:
  ## Single Player, Multiplayer and Decks.

proc homeTileKey*(name: string): string =
  ## A Home tile's art in the UI atlas: its card's illustration, under the
  ## key the card's face draws it from.
  for card in baseCards:
    if card.name == name:
      return card.artKey
  raise newException(MenusError, "No card for a Home tile: " & name)

proc homeIconSvg(paths: string): string =
  ## A white outline icon on a 24-unit grid, drawn as the Decks screen's
  ## trash icon is.
  """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96"
    viewBox="0 0 24 24" fill="none" stroke="#ffffff" stroke-width="2"
    stroke-linecap="round" stroke-linejoin="round">""" & paths & "</svg>"

const HomeIcons = [
  ("home-replays", """<path d="M4 6h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2
    0 0 1-2-2V8a2 2 0 0 1 2-2z"/><path d="M16 10.5l5.25-3.06a.5.5 0 0 1
    .75.43v8.26a.5.5 0 0 1-.78.42L16 13"/>"""),
  ("home-settings", """<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0
    1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0
    0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0
    0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2
    0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1
    1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0
    0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0
    0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2
    2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>"""),
  ("home-exit", """<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/>
    <path d="M16 17l5-5-5-5"/><path d="M21 12H9"/>"""),
  ("home-player", """<circle cx="12" cy="8" r="5"/>
    <path d="M20 21a8 8 0 0 0-16 0"/>""")]
  ## The Home screen's corner icons: a video camera for Replays, a gear for
  ## Settings, a way out for Exit, and the player beside their name.

const
  WordmarkSvg = staticRead("../web/loading/cnc-wordmark.svg")
    ## The game's logo, as the browser's loading screen shows it.
  HomeLogoPixels = 1000
    ## How wide the Home screen's logo is rendered, before it is cropped:
    ## about as wide as it draws on a Retina display, and nearly all the
    ## room the UI atlas has left (1100 doesn't fit).

proc wordmarkImage*(width: int): Image =
  ## The logo, rendered `width` pixels wide and cropped to what it draws.
  ## Pixie skips the SVG's gold gradient and drop shadow, so they are
  ## painted here.
  const
    GoldGroup = """<g fill="url(#gold)" filter="url(#shadow)">"""
    Gold = [("#fff1ce", 0'f32), ("#eed49c", 0.6'f32), ("#c39a56", 1'f32)]
  let start = WordmarkSvg.find(GoldGroup)
  if start < 0:
    raise newException(MenusError, "The logo's lettering has changed")
  let
    finish = WordmarkSvg.find("</g>", start) + "</g>".len
    header = WordmarkSvg[0 .. WordmarkSvg.find('>')]
    lettering = header & "<g fill=\"#fff\">" &
      WordmarkSvg[start + GoldGroup.len ..< finish] & "</svg>"
    rest = WordmarkSvg[0 ..< start] & WordmarkSvg[finish .. ^1]
    natural = parseSvg(rest)
    scale = width.float32 / natural.width.float32
    height = int(natural.height.float32 * scale + 0.5'f32)
    mask = parseSvg(lettering, width, height).newImage()
  # The gradient spans the lettering's height, as the SVG's bounding-box
  # units do.
  var
    top = height
    bottom = 0
  for y in 0 ..< height:
    for x in 0 ..< width:
      if mask.unsafe[x, y].a > 0:
        top = min(top, y)
        bottom = max(bottom, y)
        break
  let paint = newPaint(LinearGradientPaint)
  paint.gradientHandlePositions = @[vec2(0, top.float32),
    vec2(0, bottom.float32 + 1)]
  for (color, position) in Gold:
    paint.gradientStops.add ColorStop(color: parseHtmlColor(color),
      position: position)
  let gold = newImage(width, height)
  gold.fill(paint)
  gold.draw(mask, blendMode = MaskBlend)
  let whole = parseSvg(rest, width, height).newImage()
  whole.draw(gold.shadow(vec2(0, 3 * scale), 0, 2 * scale,
    rgba(5, 11, 18, 204)))
  whole.draw(gold)
  # Cropped to what's drawn, with room for the shadow's soft edge.
  var
    left = width
    right = 0
    upper = height
    lower = 0
  for y in 0 ..< height:
    for x in 0 ..< width:
      if whole.unsafe[x, y].a > 8:
        left = min(left, x)
        right = max(right, x)
        upper = min(upper, y)
        lower = max(lower, y)
  let pad = int(2 * scale)
  left = max(0, left - pad)
  upper = max(0, upper - pad)
  right = min(width - 1, right + pad)
  lower = min(height - 1, lower + pad)
  whole.subImage(left, upper, right - left + 1, lower - upper + 1)

proc addHomeTiles(builder: AtlasBuilder) =
  ## Packs the tiles' art now, so the UI atlas has it even where card faces
  ## aren't added; addFaceAssets then finds it already packed. Then the
  ## corner icons and the logo.
  for name in HomeTileCards:
    for card in baseCards:
      if card.name == name and card.artKey notin builder.atlas.entries and
          not builder.addImage(card.artKey, card.cardArtImage()):
        raise newException(MenusError,
          "The UI atlas is too small for the Home screen's tiles")
  for (name, paths) in HomeIcons:
    if not builder.addImage(name, decodeImage(homeIconSvg(paths))):
      raise newException(MenusError,
        "The UI atlas is too small for the Home screen's icons")
  if not builder.addImage("home-wordmark", wordmarkImage(HomeLogoPixels)):
    raise newException(MenusError,
      "The UI atlas is too small for the Home screen's logo")

const
  DeckPocketSize* = vec2(300, 425)
    ## The New Deck pocket and the hover glow are drawn at a card's
    ## proportions (600 x 850), at half size.
  DeckGlowMargin* = 34'f32  ## The glow's reach past the card on each side.
  DeckLineHeight* = 54  ## A deck row of the deck builder's list.
  DeckCountInset* = 8  ## Between a row's edge and its count's chip.
  DeckLineRadius* = DeckLineHeight div 2  ## Deck rows end in semicircles.
  DeckCountRadius* = (DeckLineHeight - DeckCountInset * 2) div 2
    ## The count's chip is round-ended too.
  TrashIconSvg = """<svg xmlns="http://www.w3.org/2000/svg" width="96"
    height="96" viewBox="0 0 24 24" fill="none" stroke="#ffffff"
    stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
    <path d="M3 6h18"/><path d="M8 6V4a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2"/>
    <path d="M5 6l1 14a2 2 0 0 0 2 2h8a2 2 0 0 0 2-2l1-14"/>
    <path d="M10 11v6"/><path d="M14 11v6"/></svg>"""

var widestCounts: Table[string, float32]

proc widestCount*(sk: Silky, font: string, prefix = "x"): float32 =
  ## The width of the widest card count, "x1" to "x40" (a deck's level-up
  ## cards take any number), so a count's frame keeps one size and place
  ## whatever it holds. With no `prefix`, the widest number alone.
  let key = font & "/" & prefix
  if key notin widestCounts:
    var widest = 0'f32
    for copies in 1 .. DeckSize:
      widest = max(widest, sk.getTextSize(font, prefix & $copies).x)
    widestCounts[key] = widest
  widestCounts[key]

proc drawPill*(sk: Silky, area: Rect, color: ColorRGBX) =
  ## A bar ending in semicircles, `area.h` round: the halves of the trash
  ## button's disc for its ends, and a rectangle between. It needs no image
  ## of its own in the UI atlas, which has no room to spare in the browser.
  let
    disc = sk.atlas.entries["deck-disc"]
    radius = area.h * 0.5'f32
    # The disc's circle, inset 2 texels in its 128: its left and right
    # halves.
    corner = vec2(disc.x.float32 + 2, disc.y.float32 + 2)
    half = vec2(disc.width.float32 * 0.5'f32 - 2, disc.height.float32 - 4)
  sk.drawQuad(area.xy, vec2(radius, area.h), corner, half, color)
  sk.drawRect(vec2(area.x + radius, area.y),
    vec2(max(0, area.w - radius * 2), area.h), color)
  sk.drawQuad(vec2(area.x + area.w - radius, area.y), vec2(radius, area.h),
    corner + vec2(half.x, 0), half, color)

const ChevronSvg = """<svg xmlns="http://www.w3.org/2000/svg" width="48"
  height="48" viewBox="0 0 24 24" fill="none" stroke="#ffffff"
  stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round">
  <path d="M6 9l6 6 6-6"/></svg>"""

proc addDeckAssets(builder: AtlasBuilder) =
  ## The Decks screen's own images: the trash icon and the round button it
  ## sits on, the dashed pocket of the New Deck slot, and the glow under a
  ## hovered deck.
  proc add(name: string, image: Image) =
    if not builder.addImage(name, image):
      raise newException(MenusError,
        "The UI atlas is too small for the Decks screen")
  add("deck-trash", decodeImage(TrashIconSvg))
  let disc = newImage(128, 128)
  disc.fillPath(block:
    let path = newPath()
    path.circle(64, 64, 62)
    path, rgba(255, 255, 255, 255))
  add("deck-disc", disc)
  let
    pocket = newImage(DeckPocketSize.x.int, DeckPocketSize.y.int)
    inner = rect(3, 3, DeckPocketSize.x - 6, DeckPocketSize.y - 6)
    context = newContext(pocket)
  context.fillStyle = rgba(8, 12, 20, 150)
  context.fillRoundedRect(inner, 15)
  context.strokeStyle = rgba(215, 181, 112, 255)
  context.lineWidth = 3
  context.setLineDash(@[16'f32, 10])
  context.strokeRoundedRect(inner, 15)
  add("deck-pocket", pocket)
  add("deck-chevron", decodeImage(ChevronSvg))
  # The fade over a deck line's art: the line's slate, thinning to the right.
  let fade = newImage(256, 4)
  fade.fill(block:
    let paint = newPaint(LinearGradientPaint)
    paint.gradientHandlePositions = @[vec2(0, 0), vec2(256, 0)]
    paint.gradientStops = @[
      ColorStop(color: color(0.055, 0.086, 0.118, 1), position: 0),
      ColorStop(color: color(0.055, 0.086, 0.118, 0.85), position: 0.35),
      ColorStop(color: color(0.055, 0.086, 0.118, 0.1), position: 1)]
    paint)
  add("deck-line-fade", fade)
  let glow = newImage(int(DeckPocketSize.x + DeckGlowMargin * 2),
    int(DeckPocketSize.y + DeckGlowMargin * 2))
  glow.fillPath(block:
    let path = newPath()
    path.roundedRect(rect(DeckGlowMargin, DeckGlowMargin, DeckPocketSize.x,
      DeckPocketSize.y), 15, 15, 15, 15)
    path, rgba(255, 255, 255, 255))
  glow.blur(DeckGlowMargin * 0.55)
  add("deck-glow", glow)

proc addAmethystAssets(builder: AtlasBuilder) =
  let root = amethystRoot()
  for name in AmethystSettingsAssets:
    if not builder.addImage("amethyst/settings/" & name,
        readImage(root / "settings" / (name & ".png")), pixelScale = 2):
      raise newException(MenusError, "Settings controls do not fit the UI atlas")
  for skin in AmethystSkins:
    let frame = readImage(root / skin.frame)
    if skin.id in ["button-primary-normal", "button-primary-prominent",
        "button-secondary-compact", "button-destructive-normal", "button-icon-normal"]:
      if not builder.addImage("amethyst/glow/" & skin.id, amethystButtonGlow(frame)):
        raise newException(MenusError, "Button glow does not fit the UI atlas")
    if skin.id == "button-primary-focus":
      # Keep the supplied OUTER focus paint independent of the body skin.
      # Alpha-isolate its inner octagon; the remaining pixels are original
      # artwork, including the dark gap. Hover/press may then coexist with it.
      let
        left = skin.body[0] - 1
        top = skin.body[1] - 1
        right = skin.body[0] + skin.body[2]
        bottom = skin.body[1] + skin.body[3]
        cut = 19
      for y in 0 ..< frame.height:
        for x in 0 ..< frame.width:
          if x >= left and x <= right and y >= top and y <= bottom and
              x + y >= left + top + cut and
              x - y >= left - bottom + cut and
              x - y <= right - top - cut and
              x + y <= right + bottom - cut:
            frame[x, y] = rgbx(0, 0, 0, 0)
    if not builder.addImage("amethyst/frame/" & skin.id, frame):
      raise newException(MenusError, "Amethyst frames do not fit the UI atlas")
    if skin.id != "button-primary-focus" and
        not builder.addImage("amethyst/face/" & skin.id,
          amethystFaceImage(skin, readImage(root / skin.face))):
      raise newException(MenusError, "Amethyst faces do not fit the UI atlas")
  let
    turn = amethystTurnSkin()
    turnFrame = amethystGoldFrame(readImage(root / turn.frame))
  for skin in [AmethystTurnSeal, AmethystHintPanel, AmethystPlayerPanel]:
    for (layer, file) in [("frame", skin.frame), ("face", skin.face)]:
      if not builder.addImage("amethyst/" & layer & "/" & skin.id,
          readImage(root / file)):
        raise newException(MenusError, "Match panel material does not fit the UI atlas")
  if not builder.addImage("amethyst/face/" & AmethystResultPanel.id,
      readImage(root / AmethystResultPanel.face)):
    raise newException(MenusError, "Result face does not fit the UI atlas")
  for i, tile in AmethystResultFrameTiles:
    if tile.file.len > 0 and not builder.addImage("amethyst/result-frame/" & $i,
        readImage(root / tile.file)):
      raise newException(MenusError, "Result frame pieces do not fit the UI atlas")
  for i, tile in AmethystResultDividerTiles:
    if not builder.addImage("amethyst/result-divider/" & $i, readImage(root / tile.file)):
      raise newException(MenusError, "Result divider does not fit the UI atlas")
  if not builder.addImage("amethyst/light/" & AmethystPlayerPanel.id,
      amethystPlayerLight(readImage(root / AmethystPlayerPanel.frame))):
    raise newException(MenusError, "Player rim light does not fit the UI atlas")
  if not builder.addImage("amethyst/frame/" & turn.id,
      turnFrame) or
      not builder.addImage("amethyst/face/" & turn.id,
        amethystFaceImage(turn, readImage(root / turn.face), gold = true)) or
      not builder.addImage("amethyst/glow/" & turn.id, amethystTurnGlow(turnFrame)) or
      not builder.addImage("amethyst/light/" & turn.id, amethystTurnLight(turnFrame)):
    raise newException(MenusError, "Amethyst turn action does not fit the UI atlas")
  for icon in AmethystIcons:
    if not builder.addImage("amethyst/icon/" & icon,
        readImage(root / "icons/1x" / (icon & ".png"))):
      raise newException(MenusError, "Amethyst glyphs do not fit the UI atlas")
  for icon in AmethystMatchClassIcons:
    if not builder.addImage("amethyst/match-class/" & icon,
        readImage(root / "icons/hd" / (icon & ".png"))):
      raise newException(MenusError, "Match class glyphs do not fit the UI atlas")
  for (name, pixels) in [("life-heart", 416), ("energy-gem", 144),
      ("energy-ready", 72), ("energy-spent", 72), ("energy-locked", 72)]:
    # Larger match symbols keep the original SVG silhouettes crisp. Frozen
    # hud/* entries retain their original pixels and colors for other paths.
    var source = readFile(artworkRoot() / "ui/hud" / (name & ".svg"))
    if name == "energy-spent":
      source = source.replace("#243a3f", "#6f627f").replace("#729591", "#b2a2c4").
        replace("#84988c", "#d2bedf")
    elif name == "energy-locked":
      source = source.replace("#121a1e", "none").replace("#444b48", "#91839f").
        replace("#49514d", "none")
    if not builder.addImage("amethyst/match-stat/" & name,
        newImage(parseSvg(source, pixels, pixels))):
      raise newException(MenusError, "Match life/energy glyphs do not fit the UI atlas")
  let font = root / "fonts/Gelasio-Bold.ttf"
  builder.addFont(font, "AmethystAction", 44, pixelScale = 2)
  builder.addFont(font, "AmethystTitle", 60, pixelScale = 2)
  builder.addFont(DefaultFontPath, "AmethystInput", 36, pixelScale = 2)
  builder.addFont(DefaultFontPath, "AmethystHelper", 26,
    chars = AsciiGlyphs & @["·"], pixelScale = 2)
  if not builder.addImage("amethyst/clear-textbox", newImage(32, 32)):
    raise newException(MenusError, "Amethyst editor does not fit the UI atlas")

proc addFrontendAssets*(builder: AtlasBuilder) =
  ## Adds the Home tiles' art, display type, lobby fonts and the table
  ## backdrop.
  builder.addLobbyFonts()
  builder.addFont(DefaultFontPath, "MenuDefault", 18)
  builder.addFont(BoldFontPath, "MenuHeading", 32)
  builder.addFont(DefaultFontPath, "MenuHud", 15)
  builder.addFont(DefaultFontPath, "MenuSmall", 12)
  let displayFont = artworkRoot() / "cards/fonts/Grenze-SemiBold.ttf"
  builder.addFont(displayFont, "HomeTitle", 60)
  builder.addFont(displayFont, "MenuDisplay", 34)
  # Home's name pill and corner button captions.
  builder.addFont(displayFont, "HomeSmall", 24)
  builder.addHomeTiles()
  let
    original = readImage(FrontendBackgroundPath)
    ratio = min(1.0, FrontendBackgroundWidth.float / original.width.float)
    background = original.resize(
      max(1, int(original.width.float * ratio)),
      max(1, int(original.height.float * ratio))
    )
    shade = newImage(256, 256)
    gradient = newPaint(RadialGradientPaint)
  gradient.gradientHandlePositions = @[
    vec2(128, 128), vec2(256, 128), vec2(128, 256)
  ]
  gradient.gradientStops = @[
    ColorStop(color: color(0, 0, 0, 0.68), position: 0),
    ColorStop(color: color(0, 0, 0, 0.42), position: 0.5),
    ColorStop(color: color(0, 0, 0, 0), position: 1)
  ]
  shade.fill(gradient)
  if not builder.addImage("home-background", background):
    raise newException(MenusError,
      "The UI atlas is too small for the menu background")
  if not builder.addImage("home-shade", shade):
    raise newException(MenusError,
      "The UI atlas is too small for the menu shade")
  builder.addDeckAssets()
  builder.addBinderArt()
  builder.addAmethystAssets()

## Shared menu chrome with the Cards and Casters moonlit table backdrop.
import
  std/[os, tables],
  pixie, silky, vmath,
  polyworld/[assets, common, lobbies, menus],
  ../baseset, ../paths, binderart

const
  FrontendBackgroundPath* =
    DataRoot & "/cac/loading/source/moonlit-table.png"
  FrontendBackgroundWidth = 1672

proc addHomeButton(builder: AtlasBuilder, name: string) =
  ## Trims transparent margins while preserving the generated button face.
  var picture = readImage(menuArtworkRoot() / (name & ".png"))
  var
    left = picture.width
    top = picture.height
    right, bottom: int
  for y in 0 ..< picture.height:
    for x in 0 ..< picture.width:
      if picture[x, y].a > 200:
        left = min(left, x)
        top = min(top, y)
        right = max(right, x)
        bottom = max(bottom, y)
  if left > right or top > bottom:
    raise newException(MenusError, "Empty CaC menu button: " & name)
  let padding = max(1, picture.width div 200)
  left = max(0, left - padding)
  top = max(0, top - padding)
  right = min(picture.width - 1, right + padding)
  bottom = min(picture.height - 1, bottom + padding)
  picture = picture.subImage(left, top, right - left + 1, bottom - top + 1)
  let ratio = min(1.0, 768.0 / picture.width.float)
  picture = picture.resize(
    max(1, int(picture.width.float * ratio)),
    max(1, int(picture.height.float * ratio))
  )
  if not builder.addImage("home-" & name, picture):
    raise newException(MenusError, "The UI atlas is too small for menu buttons")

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

proc addFrontendAssets*(builder: AtlasBuilder) =
  ## Adds CaC button artwork, display type, lobby fonts and the table backdrop.
  builder.addLobbyFonts()
  builder.addFont(DefaultFontPath, "MenuDefault", 18)
  builder.addFont(BoldFontPath, "MenuHeading", 32)
  builder.addFont(DefaultFontPath, "MenuHud", 15)
  builder.addFont(DefaultFontPath, "MenuSmall", 12)
  let displayFont = artworkRoot() / "cards/fonts/Grenze-SemiBold.ttf"
  builder.addFont(displayFont, "HomeTitle", 60)
  builder.addFont(displayFont, "HomeButton", 32)
  builder.addFont(displayFont, "MenuDisplay", 34)
  builder.addHomeButton("button-primary")
  builder.addHomeButton("button-secondary")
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

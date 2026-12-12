from polyworld/renderer import beginGameUi
## The Home screen: over the moonlit table, three large illustrated tiles
## on the left (Single Player, Multiplayer, Decks), the game's logo fading
## in beside them, and round icon buttons in the top-right corner
## (Replays, Settings, Exit) beside the player's name.
import
  std/tables,
  bumpy, chroma, pixie, silky, vmath, windy,
  polyworld/[chrome, gameuis, homes, sounds, webfields],
  ui/[amethyst, frontendassets, hud, navigation, uiscale]

type CacHomeAction* = enum
  CacStayHome, CacPlaySingle, CacPlayMultiplayer, CacOpenDecks,
  CacOpenReplays, CacOpenSettings, CacExitGame,
  CacEditName  ## The player's name, top right, was clicked.
  CacSaveName  ## The inline name editor was submitted or lost focus.
  CacRetryReplaySave  ## Retry saving the replays that failed to save.

type HomeNameEditor* = object
  active*: bool
  draft*: string

type HomeEntry = object
  label: string
  action: CacHomeAction
  image: string
    ## A tile's card (see HomeTileCards), or a corner button's icon.

const
  MenuCanvas = vec2(2400, 1500)
    ## The view the screen is laid out in, as the Decks screen is.
  PortraitCanvas = vec2(1200, 1500)
  SmallestView = vec2(800, 760)
    ## The fewest UI units the screen fits in: the name and the corner
    ## buttons side by side, and tiles 300 across under them.
  Margin = 34'f32  ## Between the screen's edges and what is drawn.
  BarTop = 20'f32
  BarHeight = 86'f32  ## The row of the corner buttons.
  TileGap = 20'f32
  LogoWidth = 680'f32  ## The logo at its largest.
  SideLogo = 360'f32
    ## The narrowest the logo goes beside the tiles; narrower screens show
    ## it above them.
  SmallestTile = 300'f32
    ## A tile's narrowest under the logo; narrower, the logo isn't shown.
  LogoDelay = 0.15'f32  ## Seconds after the screen appears.
  LogoFade = 0.9'f32  ## Seconds the logo takes to fade in.
  TileAspect = 2'f32  ## A tile's width over its height.
  ArtFocus = 0.3'f32
    ## Where a tile crops its card art from, between its top (0) and its
    ## bottom (1): faces sit in the upper half.
  DiscSize = 72'f32  ## A corner button.
  DiscGap = 14'f32
  ChipHeight = 56'f32  ## The player's name.
  ChipWidth = 270'f32
  HomeNameField* = "home-player-name"
  Ring = 2'f32  ## The gold rim of a corner button or the name.
  Edge = 2'f32  ## The rim of a tile.
  Slate = rgbx(10, 15, 22, 235)
  BandInk = rgbx(4, 7, 12, 190)  ## The band a tile's label sits on.
  Shadow = rgbx(4, 8, 13, 230)
  IdleIcon = rgbx(214, 205, 182, 255)
  ErrorInk = rgbx(236, 112, 98, 255)
  Tiles = [
    HomeEntry(label: "Single Player", action: CacPlaySingle,
      image: HomeTileCards[0]),
    HomeEntry(label: "Multiplayer", action: CacPlayMultiplayer,
      image: HomeTileCards[1]),
    HomeEntry(label: "Decks", action: CacOpenDecks, image: HomeTileCards[2])]
  Corner =
    when defined(emscripten):
      [HomeEntry(label: "Settings", action: CacOpenSettings,
        image: "home-settings")]
    else:
      [HomeEntry(label: "Replays", action: CacOpenReplays,
        image: "home-replays"),
        HomeEntry(label: "Exit", action: CacExitGame, image: "home-exit"),
        HomeEntry(label: "Settings", action: CacOpenSettings,
          image: "home-settings")]

proc dimmed(color: ColorRGBX, opacity: float32): ColorRGBX =
  ## The colour at `opacity` of its alpha, premultiplied as silky draws it.
  rgbx(uint8(color.r.float32 * opacity), uint8(color.g.float32 * opacity),
    uint8(color.b.float32 * opacity), uint8(color.a.float32 * opacity))

proc shadowedLabel(sk: Silky, text: string, area: Rect, ink: ColorRGBX,
    font: string, align = LeftAlign) =
  ## A label over art, with a dark copy under it to keep it legible.
  let drop = max(2'f32, sk.getTextSize(font, "M").y * 0.04'f32)
  sk.drawLabel(text, area.xy + vec2(0, drop), area.wh, Shadow, font, align)
  sk.drawLabel(text, area.xy, area.wh, ink, font, align)

proc tileFont(height: float32): string =
  ## The Grenze size that suits a tile `height` units tall: about a ninth
  ## of it.
  if height >= 800: "Display"  # 94 units
  elif height >= 510: "HomeTitle"  # 60
  elif height >= 410: "Action"  # 48
  elif height >= 310: "Heading"  # 36
  else: "Prompt"  # 32

proc drawTile(sk: Silky, area: Rect, entry: HomeEntry,
    active, pressed: bool) =
  ## Card art, cropped to the tile's shape, with its label on a dimmed band
  ## at the bottom.
  let
    inset = 0'f32
    box = rect(area.x + inset, area.y + inset, area.w - inset * 2,
      area.h - inset * 2)
  if active:
    # The deck screen's glow, stretched from a card's shape to the tile's.
    let reach = vec2(DeckGlowMargin * box.w / DeckPocketSize.x,
      DeckGlowMargin * box.h / DeckPocketSize.y)
    sk.drawSprite("deck-glow", box.xy - reach, box.wh + reach * 2,
      dimmed(HudGold, 0.85))
  let
    art = sk.atlas.entries[homeTileKey(entry.image)]
    whole = vec2(art.width.float32, art.height.float32)
    # The middle of the art, as wide for its height as the tile.
    shown =
      if box.w / box.h >= whole.x / whole.y:
        vec2(whole.x, whole.x * box.h / box.w)
      else:
        vec2(whole.y * box.w / box.h, whole.y)
    corner = vec2(art.x.float32, art.y.float32) +
      (whole - shown) * vec2(0.5'f32, ArtFocus)
    shade = 200'u8
  sk.drawQuad(box.xy, box.wh, corner, shown, rgbx(shade, shade, shade, 255))
  let
    font = tileFont(box.h)
    lineHeight = sk.getTextSize(font, entry.label).y
    band = lineHeight * 1.45'f32
    bandTop = box.y + box.h - band
    rim = dimmed(HudGold, 0.5)
    pad = box.w * 0.07'f32
  sk.drawRect(vec2(box.x, bandTop), vec2(box.w, band), BandInk)
  sk.drawRect(vec2(box.x, bandTop), vec2(box.w, 1), dimmed(rim, 0.8))
  sk.shadowedLabel(sk.fittedLabel(entry.label, box.w - pad * 2, font),
    rect(box.x + pad, bandTop, box.w - pad * 2, band),
    rgbx(226, 216, 192, 255), font)
  # The frame: a thin rim, gold when the tile has the focus.
  sk.drawRect(box.xy, vec2(box.w, Edge), rim)
  sk.drawRect(vec2(box.x, box.y + box.h - Edge), vec2(box.w, Edge), rim)
  sk.drawRect(box.xy, vec2(Edge, box.h), rim)
  sk.drawRect(vec2(box.x + box.w - Edge, box.y), vec2(Edge, box.h), rim)

proc drawDisc(sk: Silky, center: Vec2, entry: HomeEntry,
    active, pressed: bool) =
  ## A round corner button: its icon on slate inside a gold rim, and its
  ## name under it while it is hovered or has the focus.
  let
    size = DiscSize
    icon = size * 0.52'f32
  sk.drawSprite("deck-disc", center - vec2(size * 0.5'f32), vec2(size),
    dimmed(HudGold, 0.6))
  sk.drawSprite("deck-disc", center - vec2(size * 0.5'f32 - Ring),
    vec2(size - Ring * 2), Slate)
  sk.drawSprite(entry.image, center - vec2(icon * 0.5'f32), vec2(icon),
    IdleIcon)
  if active:
    sk.shadowedLabel(entry.label,
      rect(center.x - DiscSize, center.y + DiscSize * 0.5'f32 + 3,
        DiscSize * 2, 30), HudIvory, "HomeSmall", CenterAlign)

type HomeLayout* = object
  ## Where the Home screen draws what it draws, in UI units.
  logo*: Rect  ## Right of the tiles, or above them; empty if not shown.
  tiles*: array[Tiles.len, Rect]
  corner*: array[Corner.len, Rect]  ## Replays, Settings, Exit on desktop.
  chip*: Rect  ## The player's name.
  retry*: Rect  ## Retry saving replays, when some failed to save.
  noticeRoom*: float32  ## The widest an error can be, at the bottom right.

const
  RetrySize = vec2(340, 64)
  NoticeHeight = 52'f32
  FooterGap = 10'f32
  BesideTiles = 420'f32
    ## The room right of the tiles that the notice and the retry need, or
    ## they go under the tiles.

proc homeLayout*(sk: Silky, view: Vec2, notice = false,
    retry = false): HomeLayout =
  ## Lays the screen out in a `view` of that many UI units, with room for
  ## an error `notice` and the replay `retry` when they show.
  let
    discsWidth = Corner.len.float32 * DiscSize +
      float32(Corner.len - 1) * DiscGap
    cornerLeft = view.x - Margin - discsWidth
  for index in 0 ..< Corner.len:
    result.corner[index] = rect(
      cornerLeft + index.float32 * (DiscSize + DiscGap),
      BarTop + (BarHeight - DiscSize) * 0.5'f32, DiscSize, DiscSize)
  result.chip = rect(cornerLeft - DiscGap - ChipWidth,
    BarTop + (BarHeight - ChipHeight) * 0.5'f32, ChipWidth, ChipHeight)
  # The tiles share the height under the corner buttons' top, as wide as
  # their shape allows; a narrow screen makes them narrower, and shorter to
  # keep it. They start under the buttons if they'd reach under those.
  let
    right = view.x - Margin
    barBottom = BarTop + BarHeight
    footer =
      (if retry: RetrySize.y + FooterGap else: 0'f32) +
      (if notice: NoticeHeight + FooterGap else: 0'f32)
    art = sk.atlas.entries["home-wordmark"]
    aspect = art.width.float32 / art.height.float32
  var tilesTop = BarTop + (BarHeight - DiscSize) * 0.5'f32
  proc tileSize(top, bottom, availableWidth: float32): Vec2 =
    let
      tall = max(64'f32, (bottom - top - TileGap * 2) / 3)
      width = min(tall * TileAspect, availableWidth)
    vec2(width, min(tall, width / TileAspect))
  let availableWidth = view.x - Margin * 2
  var tile = tileSize(tilesTop, view.y - Margin, availableWidth)
  if Margin + tile.x + TileGap > result.chip.x:
    tilesTop = max(tilesTop, barBottom + TileGap * 0.5'f32)
    tile = tileSize(tilesTop, view.y - Margin, availableWidth)
  # The logo, centred right of the tiles and above where an error and the
  # replay retry show, so they don't move it. Without room there, it goes
  # above the tiles, if they stay big enough under it.
  let
    sideLeft = Margin + tile.x + TileGap
    sideTop = barBottom + TileGap * 0.5'f32
    sideBottom = view.y - Margin -
      (RetrySize.y + NoticeHeight + FooterGap * 2)
    sideWidth = min(LogoWidth, min((right - sideLeft) * 0.85'f32,
      (sideBottom - sideTop) * aspect))
  if sideWidth >= SideLogo:
    let size = vec2(sideWidth, sideWidth / aspect)
    result.logo = rect((sideLeft + right - size.x) * 0.5'f32,
      (sideTop + sideBottom - size.y) * 0.5'f32, size.x, size.y)
  else:
    let
      width = min(LogoWidth, min(view.x - Margin * 2,
        view.y * 0.22'f32 * aspect))
      above = rect((view.x - width) * 0.5'f32, sideTop, width,
        width / aspect)
      besideTop = tilesTop
    tilesTop = above.y + above.h + TileGap
    let under = tileSize(tilesTop, view.y - Margin, availableWidth)
    if under.x >= SmallestTile:
      result.logo = above
      tile = under
    else:
      tilesTop = besideTop
  if footer > 0 and right - (Margin + tile.x + TileGap) < BesideTiles:
    # Too narrow beside the tiles: a strip under them.
    tile = tileSize(tilesTop, view.y - Margin - footer, availableWidth)
    result.noticeRoom = view.x - Margin * 2
  else:
    result.noticeRoom = right - (Margin + tile.x + TileGap * 2)
  for index in 0 ..< Tiles.len:
    result.tiles[index] = rect(Margin,
      tilesTop + index.float32 * (tile.y + TileGap), tile.x, tile.y)
  result.retry = rect(right - RetrySize.x, view.y - Margin - RetrySize.y,
    RetrySize.x, RetrySize.y)

proc drawHomeNameChip*(sk: Silky, window: Window, chip: Rect,
    playerName: string, editor: ptr HomeNameEditor = nil): CacHomeAction =
  ## Keep the existing pill while editing its text directly. A blur or Enter
  ## requests a save; Escape restores the displayed name without saving.
  let
    interaction = sk.interact(chip, true)
    pointed = interaction in {Hovered, Pressed, Held, Released}
    iconSize = ChipHeight * 0.5'f32
    textLeft = chip.x + ChipHeight * 0.3'f32 + iconSize + 8
    textWidth = chip.x + chip.w - textLeft - 12
    field = rect(textLeft, chip.y, textWidth, chip.h)
  var started, selectOnStart: bool
  if editor != nil and not editor.active:
    # A real transparent field covers the pill on touch browsers so the
    # original tap opens the keyboard, including a tap on the player icon.
    var shown = playerName
    sk.at = chip.xy
    let touchFocused = sk.webField(window, HomeNameField, shown, chip.wh)
    if touchFocused or interaction.isReleased(window):
      editor.active = true
      editor.draft = shown
      started = true
      if HomeNameField notin textBoxStates:
        textBoxStates[HomeNameField] = TextBoxState(singleLine: true)
      let state = textBoxStates[HomeNameField]
      state.setText(editor.draft)
      state.scrollPos = vec2(0)
      state.focus(sk, window, HomeNameField)
      if not touchFocused:
        selectOnStart = true
      result = CacEditName
      playSound(ClickSound)
  let active = pointed or (editor != nil and editor.active)
  sk.hoverSound(GameUiPanel(origin: chip.xy, size: chip.wh))
  sk.drawPill(chip, dimmed(HudGold, 0.6))
  sk.drawPill(rect(chip.x + Ring, chip.y + Ring, chip.w - Ring * 2,
    chip.h - Ring * 2), Slate)
  sk.drawSprite("home-player", vec2(chip.x + ChipHeight * 0.3'f32,
    chip.y + (ChipHeight - iconSize) * 0.5'f32), vec2(iconSize),
    IdleIcon)
  if editor != nil and editor.active:
    sk.amethystNameField(window, HomeNameField, editor.draft, field, "HomeSmall")
    let state = textBoxStates[HomeNameField]
    if selectOnStart:
      # Apply after the textbox processes a press/release in the same frame.
      state.selectAll()
    if started or (window.buttonPressed[MouseLeft] and sk.mousePos.overlaps(chip)):
      # The icon and the pill's padding also belong to this field.
      if not state.focused:
        state.focus(sk, window, HomeNameField)
    if window.buttonPressed[KeyEscape]:
      state.focused = false
      editor.active = false
      editor.draft = playerName
    elif state.submitted or window.buttonPressed[KeyEnter] or not state.focused:
      state.focused = false
      editor.active = false
      result = CacSaveName
  else:
    let label = if playerName.len == 0: "Player" else: playerName
    sk.drawLabel(sk.fittedLabel(label, textWidth, "HomeSmall"), field.xy,
      field.wh, if active: HudIvory else: rgbx(226, 216, 192, 255), "HomeSmall")
    if editor == nil and interaction.isReleased(window):
      result = CacEditName
      playSound(ClickSound)

proc drawCacHome*(sk: Silky, window: Window, focus: var int,
    playerName = "", notice = "", retryPending = false,
    shownFor = LogoDelay + LogoFade,
    nameEditor: ptr HomeNameEditor = nil): CacHomeAction =
  ## Draws the Home screen and returns what the player chose: a tile, a
  ## corner button (also reached with Up, Down, Tab and Enter, in that
  ## order), their name, or retrying failed replay saves. `notice` is an
  ## error to show; `retryPending` offers the retry. `shownFor` is how many
  ## seconds the screen has been showing: the logo fades in.
  let
    size = window.size.vec2
    canvas = if size.x < size.y * 1.1'f32: PortraitCanvas else: MenuCanvas
  # A large UI zoom in a small window zooms only as far as the screen
  # still fits.
  sk.uiScale = min(cacUiScale(window, canvas),
    min(size.x / SmallestView.x, size.y / SmallestView.y))
  sk.beginGameUi(window, window.size)
  sk.textStyle = "LobbyBody"
  sk.drawHomeBackground(window)
  let
    view = size / sk.uiScale
    layout = sk.homeLayout(view, notice.len > 0, retryPending)
    count = Tiles.len + Corner.len
    naming = nameEditor != nil and nameEditor.active
  if layout.logo.w > 0:
    let
      fade = clamp((shownFor - LogoDelay) / LogoFade, 0, 1)
      opacity = fade * fade * (3 - 2 * fade)
    if opacity > 0:
      sk.drawSprite("home-wordmark", layout.logo.xy, layout.logo.wh,
        dimmed(rgbx(255, 255, 255, 255), opacity))

  focus = clamp(focus, 0, count - 1)
  if not naming and window.buttonPressed[KeyUp]:
    focus = (focus + count - 1) mod count
    playSound(SelectSound)
  if not naming and (window.buttonPressed[KeyDown] or window.buttonPressed[KeyTab]):
    focus = (focus + 1) mod count
    playSound(SelectSound)
  for index in 0 ..< count:
    let
      tile = index < Tiles.len
      entry = if tile: Tiles[index] else: Corner[index - Tiles.len]
      area = if tile: layout.tiles[index] else: layout.corner[index - Tiles.len]
      interaction = sk.interact(area, entry.action != CacOpenSettings)
      hovered = interaction in {Hovered, Pressed, Held, Released}
    if hovered and window.mouseDelta != ivec2(0):
      focus = index
    sk.hoverSound(GameUiPanel(origin: area.xy, size: area.wh))
    let
      active = hovered or (not naming and focus == index)
      pressed = interaction in {Pressed, Held}
    if tile:
      sk.drawTile(area, entry, active, pressed)
    elif entry.action == CacOpenSettings:
      if sk.drawSettingsGear(window, focused = not naming and focus == index):
        result = CacOpenSettings
    else:
      sk.drawDisc(area.xy + area.wh * 0.5'f32, entry, active, pressed)
    # isReleased also takes a tap: iPad Safari presses and releases in one
    # frame.
    if interaction.isReleased(window) or
        (not naming and focus == index and window.buttonPressed[KeyEnter]):
      result = entry.action
      playSound(ClickSound)

  let nameAction = sk.drawHomeNameChip(window, layout.chip, playerName, nameEditor)
  if nameAction != CacStayHome:
    result = nameAction

  # The replay retry and errors, bottom right, beside or under the tiles.
  var bottom = view.y - Margin
  if retryPending:
    let
      area = layout.retry
      interaction = sk.interact(area, true)
      hovered = interaction in {Hovered, Pressed, Held, Released}
    sk.paintAmethystButton(area, "Retry saving replay", interaction,
      kind = AmethystSecondary, textScale = 0.8, scale = 1)
    if interaction.isReleased(window):
      result = CacRetryReplaySave
      playSound(ClickSound)
    bottom = area.y - FooterGap
  if notice.len > 0:
    let
      text = sk.fittedLabel(notice, layout.noticeRoom - 36, "Prompt")
      width = sk.getTextSize("Prompt", text).x + 36
      area = rect(view.x - Margin - width, bottom - NoticeHeight, width,
        NoticeHeight)
    sk.drawPill(area, Slate)
    sk.drawLabel(text, area.xy + vec2(18, 0), area.wh - vec2(36, 0),
      ErrorInk, "Prompt", CenterAlign)

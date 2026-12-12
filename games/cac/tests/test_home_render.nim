## The Home screen's tiles, corner buttons and name answer clicks, taps and
## the keyboard, and stay on screen, apart, with the logo clear of them and
## fading in, in landscape and portrait windows and at a large UI zoom. Needs a window and the art checkout:
## nim c -r games/cac/tests/test_home_render.nim
import
  std/[importutils, os],
  bumpy, opengl, pixie, silky, vmath, windy/internal,
  polyworld/[chrome, viewers],
  ../[homes, paths], ../ui/[frontendassets, hud, navigation]

privateAccess(Window)

proc inside(area: Rect, view: Vec2): bool =
  area.x >= 0 and area.y >= 0 and area.x + area.w <= view.x and
    area.y + area.h <= view.y

proc verifyHome(size: IVec2, screenshot = "", zoom = 0) =
  let
    savedMode = uiScaleMode
    savedPercent = uiScalePercent
  if zoom > 0:
    uiScaleMode = CustomUiScale
    uiScalePercent = zoom
  defer:
    uiScaleMode = savedMode
    uiScalePercent = savedPercent
  let window = newWindow("CaC home test", size, visible = false)
  defer:
    window.close()
  when defined(windows):
    # Decorated windows are constrained by the desktop work area.
    window.style = Undecorated
    window.size = size
    doAssert window.size == size
  window.makeContextCurrent()
  loadExtensions()
  let art = newHudArt(4096)
  art.addFrontendAssets()
  let sources = newHudSources(art)
  sources.addDefaultFonts()
  sources.addFrontendSources()
  sources.addCacHudAssets(artworkRoot() / "cards")
  let sk = newHudUi(window, sources)
  var framebuffer, texture: GLuint
  glGenFramebuffers(1, framebuffer.addr)
  glGenTextures(1, texture.addr)
  glBindTexture(GL_TEXTURE_2D, texture)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x.GLsizei,
    size.y.GLsizei, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
    GL_TEXTURE_2D, texture, 0)
  doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
  defer:
    glBindFramebuffer(GL_FRAMEBUFFER, 0)
    glDeleteTextures(1, texture.addr)
    glDeleteFramebuffers(1, framebuffer.addr)

  var focus = 0
  proc frame(point = vec2(-100), pressed = false, released = false,
      key = ButtonUnknown, notice = "", retry = false,
      shownFor = 10'f32): CacHomeAction =
    ## One Home frame after the given input, as the menu loop draws it.
    window.state.perFrame = PerFrame()
    window.state.buttonDown = {}
    window.state.mousePos = (point * sk.uiScale).ivec2
    window.state.mousePrevPos = window.state.mousePos
    if pressed:
      window.state.perFrame.buttonPressed.incl MouseLeft
      window.state.buttonDown.incl MouseLeft
    if released:
      window.state.perFrame.buttonReleased.incl MouseLeft
    if key != ButtonUnknown:
      window.state.perFrame.buttonPressed.incl key
    result = sk.drawCacHome(window, focus, "Player One", notice, retry,
      shownFor)
    sk.endUi()

  proc click(area: Rect, retry = false): CacHomeAction =
    ## A press, then a release, in the middle of `area`.
    let middle = area.xy + area.wh * 0.5'f32
    discard frame(middle, pressed = true, retry = retry)
    frame(middle, released = true, retry = retry)

  proc tap(area: Rect): CacHomeAction =
    ## A touchscreen tap: the press and the release in one frame.
    frame(area.xy + area.wh * 0.5'f32, pressed = true, released = true)

  doAssert frame() == CacStayHome
  let
    view = window.size.vec2 / sk.uiScale
    layout = sk.homeLayout(view)
  block:
    # The logo shows, on screen and clear of the rest: beside the tiles,
    # which then start level with the corner buttons (or under them if
    # they'd reach under the name), or above them.
    let logo = layout.logo
    doAssert logo.w > 0 and logo.inside(view)
    doAssert not logo.overlaps(layout.chip)
    for area in layout.corner:
      doAssert not logo.overlaps(area)
    for tile in layout.tiles:
      doAssert not logo.overlaps(tile)
    if logo.x >= layout.tiles[0].x + layout.tiles[0].w:
      doAssert abs(layout.tiles[0].y - layout.corner[0].y) < 0.5'f32 or
        layout.tiles[0].y >= layout.chip.y + layout.chip.h
    else:
      doAssert logo.y + logo.h <= layout.tiles[0].y
    for index, tile in layout.tiles:
      doAssert tile.inside(view)
      doAssert tile.w >= tile.h * 1.95'f32 and tile.w >= 280
      if index > 0:
        doAssert tile.y >= layout.tiles[index - 1].y + layout.tiles[index - 1].h
    for area in layout.corner:
      doAssert area.inside(view)
      doAssert area.x >= layout.chip.x + layout.chip.w
    # The tiles stay clear of the name and the corner buttons.
    let cornerBottom = layout.corner[0].y + layout.corner[0].h
    for tile in layout.tiles:
      doAssert tile.x + tile.w <= layout.chip.x or tile.y >= cornerBottom
    doAssert layout.chip.inside(view)
    doAssert layout.retry.inside(view)
    # An error and the replay retry go beside the tiles, or under them.
    let busy = sk.homeLayout(view, notice = true, retry = true)
    doAssert busy.noticeRoom >= 380
    for tile in busy.tiles:
      doAssert tile.inside(view)
      doAssert tile.x + tile.w + 20 <= view.x - 34 - busy.noticeRoom or
        tile.y + tile.h <= busy.retry.y - 52 - 10
    # They don't move the logo, or reach it.
    let noticeArea = rect(view.x - 34 - busy.noticeRoom,
      busy.retry.y - 10 - 52, busy.noticeRoom, 52)
    doAssert busy.logo.w == 0 or not busy.logo.overlaps(noticeArea)
    doAssert busy.logo.w == 0 or not busy.logo.overlaps(busy.retry)
    if busy.logo.x >= busy.tiles[0].x + busy.tiles[0].w:
      doAssert busy.logo == layout.logo

  doAssert click(layout.tiles[0]) == CacPlaySingle
  doAssert click(layout.tiles[1]) == CacPlayMultiplayer
  doAssert click(layout.tiles[2]) == CacOpenDecks
  doAssert tap(layout.tiles[1]) == CacPlayMultiplayer
  doAssert click(layout.corner[0]) == CacOpenReplays
  doAssert click(layout.corner[1]) == CacExitGame
  # Settings is the gear every screen shows, top right.
  doAssert tap(sk.navigationLayout(window).gear) == CacOpenSettings
  doAssert click(layout.chip) == CacEditName
  # The retry answers only while it shows. Without it the tiles may reach
  # its place.
  var clear = true
  for tile in layout.tiles:
    if tile.overlaps(layout.retry):
      clear = false
  if clear:
    doAssert click(layout.retry) == CacStayHome
  doAssert click(layout.retry, retry = true) == CacRetryReplaySave

  # The keyboard walks the tiles, then the corner buttons, and wraps.
  focus = 0
  doAssert frame(key = KeyUp) == CacStayHome
  doAssert focus == 5
  doAssert frame(key = KeyEnter) == CacOpenSettings
  doAssert frame(key = KeyTab) == CacStayHome
  doAssert focus == 0
  doAssert frame(key = KeyEnter) == CacPlaySingle
  for expected in [CacPlayMultiplayer, CacOpenDecks, CacOpenReplays,
      CacExitGame]:
    discard frame(key = KeyDown)
    doAssert frame(key = KeyEnter) == expected

  # The logo fades in: not drawn as the screen appears, drawn later.
  proc logoPixel(shownFor: float32): ColorRGBX =
    focus = 0
    discard frame(shownFor = shownFor)
    let at = ((layout.logo.xy + layout.logo.wh * vec2(0.5'f32, 0.45'f32)) *
      sk.uiScale).ivec2
    glReadPixels(at.x.GLint, (size.y - 1 - at.y).GLint, 1, 1, GL_RGBA,
      GL_UNSIGNED_BYTE, result.addr)
  let
    hidden = logoPixel(0)
    shown = logoPixel(10)
  doAssert hidden != shown
  doAssert logoPixel(0.1) == hidden

  if screenshot.len > 0:
    focus = 4
    discard frame(notice = "Could not save the replay: disk full",
      retry = true)
    let image = newImage(size.x, size.y)
    glReadPixels(0, 0, size.x.GLsizei, size.y.GLsizei,
      GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
    image.flipVertical()
    createDir(screenshot.parentDir)
    image.writeFile(screenshot)

let shots = getEnv("CAC_HOME_SCREENSHOTS")
proc shot(name: string): string =
  if shots.len > 0: shots / name else: ""

verifyHome(ivec2(1280, 900), shot("home-1280x900.png"))
verifyHome(ivec2(1920, 1080), shot("home-1920x1080.png"))
verifyHome(ivec2(3200, 2000))
verifyHome(ivec2(5120, 2880))  # Past the 100% cap, at any density.
verifyHome(ivec2(900, 1400), shot("home-900x1400.png"))
verifyHome(ivec2(1170, 2532), shot("home-1170x2532.png"))
verifyHome(ivec2(800, 600), shot("home-800x600.png"))
verifyHome(ivec2(1000, 900), shot("home-1000x900.png"))
verifyHome(ivec2(800, 600), shot("home-800x600-zoom300.png"), zoom = 300)
echo "Home tiles, corner buttons, name, taps, keyboard and layouts passed."

## Shared graphical viewer bootstrap for Polyworld games.

import gameviews
import
  std/[algorithm, math, os, strutils, times],
  chroma, opengl, pixie, silky, vmath, windy,
  actioncam, assets, fullscreens, player, screenshots

export screenshots

when defined(emscripten):
  {.emit: "#include <emscripten.h>".}

const
  HudSkinDir* = currentSourcePath().parentDir / "skin"
  Skin = block:
    var
      paths: seq[string]
      entries: seq[tuple[name, svg: string]]
    for kind, path in walkDir(HudSkinDir):
      if kind == pcFile and path.endsWith(".svg"):
        paths.add path
    paths.sort()
    for path in paths:
      let name = path.splitFile.name
      when defined(embedViewer):
        if name.startsWith("home-"):
          continue
      entries.add (name, staticRead(path))
    for name in HudSvgIcons:
      entries.add (name, staticRead(HudIconDir / (name & ".svg")))
    entries
  DefaultWindowSize* = ivec2(1920, 1080)
  HudIconSize = 64
  SplashName* = "logo"
  SplashSeconds* = 3.0
    ## How long the theme logo stays up while the client finishes loading.

type Splash* = object
  ## Wall-clock start of one loading splash.
  startedAt*: float64
  name*: string

when defined(emscripten) and not defined(embedViewer):
  # Hidden tabs never fire requestAnimationFrame, so the timeout keeps
  # networked and bot games ticking in the background.
  {.emit: """
  EM_ASYNC_JS(void, polyworldWaitForDisplay, (), {
    await new Promise(function(resolve) {
      requestAnimationFrame(resolve);
      setTimeout(resolve, 100);
    });
  });
  """.}
  proc polyworldWaitForDisplay() {.importc, nodecl.}

proc waitForDisplay*() =
  ## Paces a browser game loop to the display's refresh. windy's pollEvents
  ## only yields a setTimeout(0), so without this the game renders frames
  ## the browser never shows and stalls when the GPU queue fills up.
  when defined(emscripten) and not defined(embedViewer):
    polyworldWaitForDisplay()

type ViewingClock* = object
  last: float64
  hidden: bool

proc viewingDelta*(clock: var ViewingClock, window: Window): float32 =
  ## Measures visible wall time without counting time spent in hidden tabs.
  var
    now = epochTime()
    hidden = false
  when defined(emscripten):
    {.emit: """
    `now` = EM_ASM_DOUBLE({
      if (!Module.directorClock) {
        var c = Module.directorClock = {};
        c.hidden = document.hidden;
        c.last = performance.now();
        c.elapsed = 0;
        c.sample = function() {
          var now = performance.now();
          if (!c.hidden) c.elapsed += now - c.last;
          c.last = now;
          c.hidden = document.hidden;
        };
        document.addEventListener('visibilitychange', c.sample);
      }
      Module.directorClock.sample();
      return Module.directorClock.elapsed / 1000;
    });
    `hidden` = EM_ASM_INT({ return document.hidden ? 1 : 0; });
    """.}
  else:
    when compiles(window.minimized):
      hidden = window.minimized
    when compiles(window.visible):
      hidden = hidden or not window.visible
  if clock.last > 0 and not hidden and not clock.hidden:
    result = max(now - clock.last, 0).float32
  clock.last = now
  clock.hidden = hidden
  if captureActive():
    result = 1.0'f / 60

proc damping*(rate, dt: float32): float32 =
  ## Returns a frame-rate-independent exponential easing fraction.
  1.0'f32 - exp(-rate * dt)

proc shortestTurn*(current, target: float32): float32 =
  ## Returns the shortest signed turn between two yaw angles.
  var delta = target - current
  while delta > PI.float32:
    delta -= (2 * PI).float32
  while delta < -PI.float32:
    delta += (2 * PI).float32
  delta

proc addThemeLogo*(builder: AtlasBuilder, path: string) =
  ## Packs one game's theme logo for the loading splash.
  if not builder.addImage(SplashName, readImage(path)):
    raise newException(
      ValueError,
      "the UI atlas is too small for the theme logo"
    )

proc addDefaultFonts*(
    builder: AtlasBuilder | AtlasSources, subpixelText = false
) =
  ## Adds the shared HUD type ramp used by every graphical client.
  let steps = if subpixelText: 4 else: 0
  for (path, name, size) in [(BoldFontPath, "H1", 32.0'f),
      (DefaultFontPath, "Default", 18.0'f), (BoldFontPath, "Bold", 18.0'f),
      (DefaultFontPath, "Hud", 15.0'f), (DefaultFontPath, "Small", 12.0'f)]:
    when builder is AtlasSources:
      builder.addFont(path, name, size, subpixelSteps = steps)
    else:
      let density = if subpixelText: 2.0'f else: 1.0'f
      builder.addFont(
        path,
        name,
        size,
        subpixelSteps = steps,
        pixelScale = density
      )
  builder.addFont(MonoFontPath, "Mono", 18.0)

proc addGameIcons(builder: AtlasBuilder) =
  ## Packs the painted game icons without duplicating the vector controls.
  for file in walkDir(IconDir):
    if not file.path.endsWith(".png"):
      continue
    let name = splitFile(file.path).name
    if name in HudSvgIcons:
      continue
    let icon = readImage(file.path).resize(HudIconSize, HudIconSize)
    if not builder.addImage(name, icon):
      raise newException(
        ValueError,
        "the UI atlas is too small for HUD icons"
      )

proc newHudArt*(size = 2048): AtlasBuilder =
  ## Keeps packed game artwork at its original resolution across zoom levels.
  result = newAtlasBuilder(size, 4)
  result.addDir(UiDir, UiDir)
  result.addGameIcons()

proc newHudSources*(
    art: AtlasBuilder, homeButtons = false, homeButtonHeight = 76
): AtlasSources =
  ## Adds the shared SVG controls to a game's fixed artwork before its fonts.
  result = newAtlasSources(art, 2)
  for (name, svg) in Skin:
    if name.startsWith("home-button-"):
      if homeButtons:
        result.addSvg(name, svg, vec2(480, homeButtonHeight.float32))
    else:
      result.addSvg(name, svg)
    # A few icons appear in multiple fixed-size slots on the same screen.
    template variant(side: int) =
      ## Renders a second size directly from the original outline.
      result.addSvg(name & "." & $side, svg, vec2(side.float32))
    case name
    of "chevron_down":
      variant(22)
    of "status":
      variant(20)
      variant(24)
    of "cross", "character":
      variant(32)
    of "link", "search":
      variant(28)
    of "settings":
      variant(28)
      variant(32)
      variant(60)
    of "units":
      variant(36)
      variant(38)
    of "loop":
      variant(14)
      variant(26)
    else:
      discard

proc newHudUi*(
    window: Window, sources: AtlasSources, scale = 1.0'f
): Silky =
  ## Uses the SVG corner radii for the fixed edges of each nine-patch.
  result = newSilky(window, sources, scale)
  result.theme.windowPatch = 9
  result.theme.headerPatch = 7
  result.theme.framePatch = 7
  result.theme.buttonPatch = 7
  result.theme.dropdownPatch = 7
  result.theme.textboxPatch = 5
  result.theme.tooltipPatch = 5
  result.theme.scrollbarPatch = 7
  result.theme.scrollbarTrackPatch = 5
  result.theme.progressBarPatch = 5
  result.theme.scrubberPatch = 5

proc gameWindowSize*(width, height: int32): IVec2 =
  ## Returns a requested window size, or the shared default.
  if width > 0 and height > 0:
    ivec2(width, height)
  else:
    DefaultWindowSize

proc newGameWindow*(
    title: string,
    size = DefaultWindowSize,
    vsync = true,
    msaa = msaaDisabled,
    visible = true
): Window =
  ## Creates the viewer and GL context, keeping screenshot captures hidden.
  result = newWindow(
    title,
    size,
    visible = visible and not captureActive(),
    vsync = vsync and not captureActive(),
    msaa = msaa
  )
  result.prepareDesktopFullscreen()
  result.makeContextCurrent()
  loadExtensions()

proc drawSplash*(
    sk: Silky,
    window: Window,
    name = SplashName
) =
  ## Draws the theme logo centered on a black frame.
  sk.beginUi(window, window.size)
  sk.clearScreen(rgbx(0, 0, 0, 255))
  if name in sk.atlas.entries:
    let
      uv = sk.atlas.entries[name]
      src = vec2(uv.width.float32, uv.height.float32)
      view = window.viewSize.vec2 / sk.uiScale
      area = view * 0.78
      scale = min(area.x / max(src.x, 1), area.y / max(src.y, 1))
      dest = src * scale
      pos = (view - dest) * 0.5
    sk.drawQuad(
      pos,
      dest,
      vec2(uv.x.float32, uv.y.float32),
      src,
      rgbx(255, 255, 255, 255)
    )
  sk.endUi()
  window.swapBuffers()
  pollEvents()

proc startSplash*(
    sk: Silky,
    window: Window,
    name = SplashName
): Splash =
  ## Shows the splash and starts the hold clock.
  result.startedAt = epochTime()
  result.name = name
  drawSplash(sk, window, name)

proc holdSplash*(
    sk: Silky,
    window: Window,
    splash: Splash,
    seconds = SplashSeconds
) =
  ## Keeps the splash up until the hold time elapses.
  if captureActive() or defined(emscripten):
    drawSplash(sk, window, splash.name)
  else:
    while epochTime() - splash.startedAt < seconds:
      if window.closeRequested:
        quit(0)
      drawSplash(sk, window, splash.name)
      sleep(10)

var
  presentDeadline = 0.0
  presentPaceHz = 0

proc presentFrame*(window: Window, paceHz = 60) =
  ## Swaps the back buffer, then waits so presents stay on one cadence.
  ## ProMotion vsync alone flips between 8.33 ms and 16.67 ms.
  window.swapBuffers()
  if paceHz <= 0 or captureActive():
    presentDeadline = 0
    presentPaceHz = 0
    return
  if paceHz != presentPaceHz:
    presentDeadline = 0
    presentPaceHz = paceHz
  let
    step = 1.0 / paceHz.float64
    now = epochTime()
  if presentDeadline <= 0 or now > presentDeadline + step * 2:
    presentDeadline = now + step
    return
  let remain = presentDeadline - now
  if remain > 0.001:
    sleep(int(remain * 1000.0))
  presentDeadline += step

proc frameDelta*(
    lastFrameTime: var float64,
    captureStep = 1.0'f32 / 60.0'f32
): float32 =
  ## Returns clamped wall-clock dt, or a fixed step when capturing.
  let now = epochTime()
  result = clamp(now - lastFrameTime, 0.0, 0.1).float32
  lastFrameTime = now
  if captureActive():
    result = captureStep

proc simulationActive*(transport: Player): bool =
  ## Returns whether presentation should advance on this frame.
  transport.playing or transport.targetTick >= 0

proc atLiveTickCap*(tick, maximumTicks: int32, live: bool): bool =
  ## Returns whether a live match has used its configured tick budget.
  live and maximumTicks > 0 and tick >= maximumTicks

proc applyScreenshotCamera*(cameraDistance: var float32) =
  ## Overrides camera distance from CAM_DIST when capturing.
  if captureActive():
    if existsEnv("CAM_DIST"):
      cameraDistance = getEnv("CAM_DIST").parseFloat.float32

type ScreenshotTarget* = object
  ## Owns a native offscreen color and depth target for hidden capture windows.
  framebuffer*, texture*, depth*: GLuint
  size*: IVec2

proc releaseScreenshotTarget*(target: var ScreenshotTarget) =
  ## Releases capture attachments while their owning GL context is current.
  if target.depth != 0:
    glDeleteRenderbuffers(1, target.depth.addr)
  if target.texture != 0:
    glDeleteTextures(1, target.texture.addr)
  if target.framebuffer != 0:
    glDeleteFramebuffers(1, target.framebuffer.addr)
  target = ScreenshotTarget()

proc beginScreenshotFrame*(
  target: var ScreenshotTarget, window: Window, enabled = captureActive()
): GLuint =
  ## Binds a complete hidden-window target without relying on its drawable.
  if not enabled:
    return 0
  let size = window.size
  if size.x <= 0 or size.y <= 0:
    raise newException(ScreenshotError, "Screenshot window has no drawable size")
  if target.framebuffer == 0 or target.size != size:
    target.releaseScreenshotTarget()
    glGenFramebuffers(1, target.framebuffer.addr)
    glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
    glGenTextures(1, target.texture.addr)
    glBindTexture(GL_TEXTURE_2D, target.texture)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x.GLsizei,
      size.y.GLsizei, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
      GL_TEXTURE_2D, target.texture, 0)
    glGenRenderbuffers(1, target.depth.addr)
    glBindRenderbuffer(GL_RENDERBUFFER, target.depth)
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8,
      size.x.GLsizei, size.y.GLsizei)
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT,
      GL_RENDERBUFFER, target.depth)
    if glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE:
      target.releaseScreenshotTarget()
      raise newException(ScreenshotError,
        "Unable to allocate screenshot framebuffer")
    target.size = size
  else:
    glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
  glViewport(0, 0, size.x.GLsizei, size.y.GLsizei)
  target.framebuffer

proc writeScreenshot*(window: Window, path: string) =
  ## Writes the current draw target and creates its parent directory if needed.
  if path.len == 0:
    raise newException(ScreenshotError, "Screenshot output path is empty")
  let
    size = window.size
    image = newImage(size.x, size.y)
    directory = path.parentDir
  var
    previousRead, drawing, readBuffer, packAlignment: GLint
  glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, previousRead.addr)
  glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, drawing.addr)
  glBindFramebuffer(GL_READ_FRAMEBUFFER, drawing.GLuint)
  glGetIntegerv(GL_READ_BUFFER, readBuffer.addr)
  glGetIntegerv(GL_PACK_ALIGNMENT, packAlignment.addr)
  defer:
    glPixelStorei(GL_PACK_ALIGNMENT, packAlignment)
    glReadBuffer(readBuffer.GLenum)
    glBindFramebuffer(GL_READ_FRAMEBUFFER, previousRead.GLuint)
  glReadBuffer(if drawing == 0: GL_BACK else: GL_COLOR_ATTACHMENT0)
  glPixelStorei(GL_PACK_ALIGNMENT, 1)
  glReadPixels(0, 0, size.x.GLsizei, size.y.GLsizei,
    GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
  image.flipVertical()
  try:
    if directory.len > 0:
      createDir(directory)
    image.writeFile(path)
  except CatchableError as error:
    raise newException(ScreenshotError,
      "Could not save screenshot: " & error.msg)

proc captureFrame*(
  window: Window, frame: var int, waitFrames = DefaultScreenshotFrames,
  defaultPath = "screenshot.png"
): bool =
  ## Saves the selected rendered frame and lets the game perform normal cleanup.
  if not captureActive():
    return false
  if captureFinished():
    return true
  inc frame
  if not captureDue(frame, waitFrames):
    return false
  let path = capturePath(defaultPath)
  window.writeScreenshot(path)
  finishCapture()
  echo "Saved screenshot: ", path
  true

proc captureScreenshot*(
  window: Window, frame: var int, waitFrames: int, defaultPath: string
) =
  ## Preserves the standalone developer capture hook that exits after saving.
  if captureFrame(window, frame, waitFrames, defaultPath):
    quit(0)

proc reportReplayFrame*(tick, mismatches: int32) =
  ## Reports browser readiness and divergence after presenting a game frame.
  when defined(emscripten):
    {.emit: """
    EM_ASM({
      if (Module.polyworldFrame) Module.polyworldFrame($0, $1);
    }, `tick`, `mismatches`);
    """.}

proc reportDirectorFrame*(cam: ActionCam, transport: Player,
    distance: float32, mismatches: int32) =
  ## Exposes viewer diagnostics only in browser acceptance test builds.
  when defined(emscripten) and defined(directorProbe):
    let
      enabled = cam.enabled
      locked = cam.locked
      id = cam.director.subject.id
      floor = cam.director.subject.floor
      time = cam.director.time
      overview = cam.director.overview
      finalResults = cam.director.finalResults
      playing = transport.playing
      seeking = transport.targetTick >= 0
      tick = transport.tick
      speed = transport.speed
    {.emit: """
    EM_ASM({
      Module.directorProbe = (Object.freeze({
        enabled: !!$0, locked: !!$1, id: $2, floor: $3, time: $4,
        overview: !!$5, finalResults: !!$6, playing: !!$7,
        seeking: !!$8, tick: $9, speed: $10, distance: $11, mismatches: $12
      }));
    }, `enabled`, `locked`, `id`, `floor`, `time`, `overview`,
      `finalResults`, `playing`, `seeking`, `tick`, `speed`, `distance`,
      `mismatches`);
    """.}

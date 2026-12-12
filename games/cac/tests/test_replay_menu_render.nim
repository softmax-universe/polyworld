import
  std/[importutils, os, times],
  opengl, pixie, silky, vmath, windy/internal,
  polyworld/[actioncam, assets, chrome, gameuis, homes, player, viewers],
  ../[replaylibraries, replaymenus], ../core/replays,
  ../ui/[frontendassets, navigation, replaychrome, transitions]

privateAccess(Window)

when defined(emscripten):
  {.emit: "#include <emscripten.h>".}

proc verifyReplayMenu(requestedSize: IVec2, screenshot: string, zoom = 0) =
  ## Exercises production replay controls with real UI input and rendering.
  let
    savedMode = uiScaleMode
    savedPercent = uiScalePercent
  if zoom > 0:
    uiScaleMode = CustomUiScale
    uiScalePercent = zoom
  defer:
    uiScaleMode = savedMode
    uiScalePercent = savedPercent
  let window = newWindow("CaC replay browser test", requestedSize, visible = false)
  let size = window.size
  defer:
    window.close()
  window.makeContextCurrent()
  loadExtensions()
  let art = newHudArt(4096)
  art.addFrontendAssets()
  let sources = newHudSources(art)
  sources.addFont(DefaultFontPath, "Default", 18)
  sources.addFrontendSources()
  let sk = newHudUi(window, sources)
  var
    browser = ReplayBrowserUi()
    entries: seq[ReplayEntry]
    framebuffer, texture: GLuint
  for index in 0 ..< 12:
    entries.add ReplayEntry(
      path: "/test/cac-" & $index & ".replay",
      name: "CaC match " & $(index + 1),
      modified: fromUnix(1795200000 - int64(index * 3600)),
      gameVersion: ReplayGameVersion,
      ticks: 120 + index * 12,
      playable: true
    )
  entries[1].playable = false
  entries[1].gameVersion = ReplayGameVersion - 1
  entries[1].problem = "Game version " & $entries[1].gameVersion &
    " (requires " & $ReplayGameVersion & ")"
  entries[3].ticks = 1
  entries[2].playable = false
  entries[2].problem = "The replay file is incomplete."
  glGenFramebuffers(1, framebuffer.addr)
  glGenTextures(1, texture.addr)
  glBindTexture(GL_TEXTURE_2D, texture)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x.GLsizei, size.y.GLsizei,
    0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
    GL_TEXTURE_2D, texture, 0)
  doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
  defer:
    glBindFramebuffer(GL_FRAMEBUFFER, 0)
    glDeleteTextures(1, texture.addr)
    glDeleteFramebuffers(1, framebuffer.addr)

  proc input(point = vec2(-100), pressed = false, released = false,
      key = ButtonUnknown) =
    ## Updates only the transient events consumed by the real menu widgets.
    window.state.perFrame = PerFrame()
    window.state.buttonDown = {}
    window.state.mousePos =
      when defined(emscripten): (point * sk.uiScale / window.contentScale).ivec2
      else: (point * sk.uiScale).ivec2
    window.state.mousePrevPos = window.state.mousePos
    if pressed:
      window.state.perFrame.buttonPressed.incl MouseLeft
      window.state.buttonDown.incl MouseLeft
    if released:
      window.state.perFrame.buttonReleased.incl MouseLeft
    if key != ButtonUnknown:
      window.state.perFrame.buttonPressed.incl key

  proc render(point = vec2(-100), pressed = false, released = false,
      key = ButtonUnknown): ReplayBrowserResult =
    ## Renders the browser without performing its returned filesystem actions.
    input(point, pressed, released, key)
    result = sk.drawReplayBrowser(window, browser, entries,
      "User folder / Polyworld / Cards and Casters / Replays")
    sk.endUi()

  proc click(point: Vec2): ReplayBrowserResult =
    ## Sends a complete mouse press and release through the renderer.
    discard render(point, pressed = true)
    render(point, released = true)

  discard render()
  var layout = replayBrowserLayout(window.size.vec2 / sk.uiScale)
  layout.back = sk.navigationLayout(window).back
  doAssert layout.back.y + layout.back.h < window.size.y.float32 / sk.uiScale
  doAssert layout.folderButton.x + layout.folderButton.w < layout.refresh.x
  doAssert layout.panel.y + layout.panel.h < layout.back.y
  let watch = layout.rows.xy + vec2(layout.rows.w - 96, 48)
  let live = click(watch)
  doAssert live.action == PlayReplay and live.path == entries[0].path
  doAssert click(watch + vec2(0, ReplayRowHeight)).action == StayReplayBrowser
  doAssert click(watch + vec2(0, ReplayRowHeight * 2)).action == StayReplayBrowser
  discard render(key = KeyDown)
  doAssert browser.selectedPath == entries[0].path
  discard render(key = KeyDown)
  doAssert browser.selectedPath == entries[3].path
  doAssert render(key = KeyEnter).path == entries[3].path
  for index in 0 ..< 10:
    discard render(key = KeyDown)
  doAssert browser.selectedPath == entries[^1].path
  doAssert browser.scroll.scrollPos.y > 0
  doAssert render(key = KeyEnter).path == entries[^1].path
  doAssert click(layout.importButton.xy + vec2(60, 20)).action == ImportReplayFile
  doAssert click(layout.folderButton.xy + vec2(70, 20)).action == OpenReplayFolder
  doAssert click(layout.refresh.xy + vec2(70, 20)).action == RefreshReplays
  doAssert click(layout.back.xy + vec2(70, 20)).action == BackFromReplays
  doAssert render(key = KeyEscape).action == BackFromReplays
  browser = ReplayBrowserUi()
  discard render()
  if screenshot.len > 0:
    let image = newImage(size.x, size.y)
    glReadPixels(0, 0, size.x.GLsizei, size.y.GLsizei,
      GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
    image.flipVertical()
    createDir(screenshot.parentDir)
    image.writeFile(screenshot)
  entries.setLen(0)
  browser.selectedPath = "/test/no-longer-present.replay"
  doAssert render(key = KeyEnter).action == StayReplayBrowser
  doAssert browser.selectedPath.len == 0
  doAssert click(layout.importButton.xy + vec2(60, 20)).action == ImportReplayFile
  var saveReplay = false

  proc renderSaveOption(pressed = false, released = false,
      enabled = true): bool =
    ## Sends real pointer input through the shared recording preference.
    input(vec2(90, 90), pressed, released)
    sk.beginUi(window, window.size)
    sk.textStyle = "LobbyBody"
    result = sk.drawReplaySaveOption(window, vec2(80, 80), saveReplay, enabled)
    sk.endUi()

  sk.resetInteractions()
  discard renderSaveOption()
  doAssert not renderSaveOption(pressed = true)
  doAssert renderSaveOption(released = true)
  doAssert saveReplay
  discard renderSaveOption(enabled = false)
  doAssert not renderSaveOption(pressed = true, enabled = false)
  doAssert not renderSaveOption(released = true, enabled = false)
  doAssert saveReplay
  discard renderSaveOption()
  doAssert not renderSaveOption(pressed = true)
  doAssert renderSaveOption(released = true)
  doAssert not saveReplay

  # Exercise the shared transport with CaC's presentation installed. The
  # actual widgets must retain play/pause, frame stepping, speed and seeking.
  var
    transport = initPlayer(live = false, durationTicks = 100)
    camera = initActionCam()
    follow = false
  transport.sync(40, 100, false)
  sk.uiScale = size.x.float32 / 2400
  let bar = GameUiPanel(origin: vec2(28, size.y.float32 / sk.uiScale - 140),
    size: vec2(2344, TransportHeight))
  let slots = bar.transportPanels(tickLabelW = 250)

  proc renderTransport(point = vec2(-100), pressed = false) =
    input(point, pressed = pressed)
    sk.beginPixelUi(window)
    sk.drawHomeBackground(window)
    transport.drawTransport(sk, window, bar, camera, follow,
      style = replayTransportStyle())
    sk.endUi()

  renderTransport()
  renderTransport(slots.controls[2].origin + vec2(32), pressed = true)
  doAssert not transport.playing
  renderTransport()
  renderTransport(slots.controls[2].origin + vec2(32), pressed = true)
  doAssert transport.playing
  renderTransport()
  renderTransport(slots.controls[3].origin + vec2(32), pressed = true)
  doAssert not transport.playing and transport.targetTick == 41
  renderTransport()
  renderTransport(slots.speeds[2].origin + vec2(32), pressed = true)
  doAssert transport.speed == 4
  renderTransport()
  renderTransport(slots.loop.origin + vec2(32), pressed = true)
  doAssert not transport.repeating
  # Derive the precise tick label width used by the renderer for scrub clicks.
  let actualSlots = bar.transportPanels(tickLabelW = max(178'f32,
    sk.getTextSize("AmethystHelper", "Tick 100 / 100").x + 16))
  renderTransport(actualSlots.scrub.origin +
    vec2(actualSlots.scrub.size.x * 0.75'f32, 12), pressed = true)
  doAssert transport.targetTick in 74 .. 75
  renderTransport()
  if screenshot.len > 0:
    let image = newImage(size.x, size.y)
    glReadPixels(0, 0, size.x.GLsizei, size.y.GLsizei,
      GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
    image.flipVertical()
    image.writeFile(screenshot.parentDir / "cac-replay-transport.png")

  # Exercise the real GPU compositor against known colors, including its
  # first and middle frames. This catches upside-down or incomplete copies,
  # an incorrect blend equation, and a fade that never releases input.
  var fade: ScreenFade
  defer: fade.close()
  proc centerPixel(): array[4, uint8] =
    glReadPixels(size.x div 2, size.y div 2, 1, 1, GL_RGBA,
      GL_UNSIGNED_BYTE, result[0].addr)
  glClearColor(1, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  fade.present(size, "red", 1)
  glClearColor(0, 0, 1, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  fade.present(size, "blue", 2)
  doAssert centerPixel()[0] > 250 and centerPixel()[2] < 5
  doAssert fade.drawActive(size, 2 + UiFadeSeconds * 0.5)
  let middle = centerPixel()
  doAssert middle[0] in 125'u8 .. 130'u8 and middle[2] in 125'u8 .. 130'u8
  doAssert not fade.drawActive(size, 2 + UiFadeSeconds + 0.01)
  doAssert glGetError() == GL_NO_ERROR

verifyReplayMenu(ivec2(1280, 900),
  getEnv("CAC_REPLAY_MENU_SCREENSHOT", "/tmp/cac-replay-browser.png"))
verifyReplayMenu(ivec2(800, 600), "")
verifyReplayMenu(ivec2(800, 600), "", zoom = 300)
echo "Replay browser mouse, keyboard, disabled versions, and scrolling passed."
when defined(emscripten):
  proc publishReviewResult() =
    {.emit: """
    EM_ASM({
      Module.cacReplayTestsPassed = true;
      document.body.replaceChildren();
      document.body.style.cssText = 'margin:0;background:#080710;color:#faf2da';
      var status = document.createElement('p');
      status.textContent = 'Replay browser and playback control checks passed.';
      document.body.appendChild(status);
      for (var file of ['/tmp/cac-replay-browser.png', '/tmp/cac-replay-transport.png']) {
        var img = document.createElement('img');
        img.src = URL.createObjectURL(new Blob([FS.readFile(file)], {type:'image/png'}));
        img.style.cssText = 'display:block;width:100%;max-width:1280px';
        document.body.appendChild(img);
      }
    });
    """.}
  publishReviewResult()

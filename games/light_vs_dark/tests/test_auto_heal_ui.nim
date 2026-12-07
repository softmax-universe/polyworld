## Real HUD rendering/clicks for Flesh Bind and its default-on Auto Heal control.
import std/[importutils, os]
import windy/internal
import ../presets, trafficfixture
include ../graphics
privateAccess(Window)

proc main() =
  run = newLocalMatch(defaultConfig(2), ["", ""])
  run.world = trafficFixture(0, "open").world
  run.networked = true
  let
    first = run.world.spawnUnit(0, ClericUnit, tile2(24, 25))
    second = run.world.spawnUnit(0, ClericUnit, tile2(25, 25))
    warlock = run.world.spawnUnit(0, MageUnit, tile2(26, 25))
  options.playerSlot = 1
  viewMode = 1
  selectedIds = @[first]
  primaryId = first
  transport = initPlayer(live = true, durationTicks = TickRate * 60)
  window = newWindow("LvD Flesh Bind", ivec2(1280, 900), visible = false)
  defer: window.close()
  window.makeContextCurrent()
  loadExtensions()
  pollEvents()
  var framebuffer, texture: GLuint
  glGenFramebuffers(1, framebuffer.addr)
  glGenTextures(1, texture.addr)
  glBindTexture(GL_TEXTURE_2D, texture)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, window.size.x, window.size.y,
    0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
    texture, 0)
  doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
  defer:
    glDeleteTextures(1, texture.addr)
    glDeleteFramebuffers(1, framebuffer.addr)
  let builder = buildUiAtlas(factionOrder(run.mapSeed.int64))
  sk = newSilky(window, builder.atlasImage, builder.atlas)
  sk.applyThemePatches()
  sk.uiScale = gameUiScale(window)
  var actionCam = initActionCam(subjectMode = true)
  let colors = @[rgbx(230, 100, 100, 255), rgbx(100, 100, 230, 255)]

  proc frame(slot = -1) =
    let palette = currentLayout(window).buildCommandPanel().buildPanels(
      4, reserveFooter = true)
    if slot >= 0:
      window.state.mousePos = ((palette.slots[slot].origin +
        palette.slots[slot].size / 2) * sk.uiScale).ivec2
      window.state.perFrame = PerFrame(buttonPressed: {MouseLeft})
    glClearColor(0.04, 0.05, 0.07, 1)
    glClear(GL_COLOR_BUFFER_BIT)
    sk.beginUi(window, window.size)
    drawUi(sk, window, transport, cameraTarget, cameraDistance, viewMode,
      primaryId, selectedIds, followSelection, actionCam, colors)
    sk.endUi()
    window.state.perFrame = PerFrame()

  proc accept() =
    run.flushPlayerCommands()
    doAssert run.submissions.len == 1
    doAssert run.submissions[0].kind == ActionAutoHeal
    doAssert run.submissions[0].entityId == first
    doAssert run.world.applyReplayAction(run.submissions[0])
    run.submissions.setLen(0)

  doAssert run.world.units[run.world.unitIndex(first)].autoHeal
  frame()
  frame(3)
  accept()
  doAssert not run.world.units[run.world.unitIndex(first)].autoHeal
  frame(3)
  accept()
  doAssert run.world.units[run.world.unitIndex(first)].autoHeal

  run.world.players[0].researchLevels[FleshBindResearch] = 1
  frame(2)
  doAssert castArmed == FleshBindSpell.ord
  doAssert run.submissions.len == 0
  castArmed = -1
  doAssert run.world.applyAutoHeal(0, second, false)
  selectedIds = @[first, second, warlock]
  doAssert run.world.selectedUnitStance(0, selectedIds, AutoHealStance) == StanceMixed
  frame()
  selectedIds = @[warlock]
  primaryId = warlock
  doAssert AutoHealShortcut notin run.world.contextualActions(0, selectedIds)
  frame()
  if existsEnv("LVD_HEAL_PREVIEW"):
    selectedIds = @[first]
    primaryId = first
    run.world.players[0].researchLevels[RaiseDeadResearch] = 1
    run.world.players[0].researchLevels[DarkVisionResearch] = 1
    window.state.mousePos = ivec2(0)
    resetHudTooltips()
    frame()
    let screenshot = newImage(window.size.x, window.size.y)
    glReadPixels(0, 0, window.size.x, window.size.y, GL_RGBA, GL_UNSIGNED_BYTE,
      screenshot.data[0].addr)
    screenshot.flipVertical()
    let
      panel = currentLayout(window).buildCommandPanel()
      at = panel.origin * sk.uiScale
      size = panel.size * sk.uiScale
    screenshot.subImage(at.x.int, at.y.int, size.x.int,
      size.y.int).writeFile(getEnv("LVD_HEAL_PREVIEW"))
  echo "Flesh Bind HUD and default-on Auto Heal click checks passed"

main()

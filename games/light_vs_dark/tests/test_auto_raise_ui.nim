## Actual HUD verifies independent Auto Raise/Auto Heal controls and manual Raise Dead.
import std/importutils
import windy/internal
import ../[presets, tooltips], trafficfixture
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
  window = newWindow("LvD Auto Raise", ivec2(1280, 900), visible = false)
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
  let builder = buildGameArt(factionOrder(run.mapSeed.int64))
  sk = newLvdUi(window, builder)
  sk.uiScale = gameUiScale(window)
  var actionCam = initActionCam(subjectMode = true)
  let colors = @[rgbx(230, 100, 100, 255), rgbx(100, 100, 230, 255)]

  proc frame(slot = -1) =
    let palette = currentLayout(window).buildCommandPanel().buildPanels(
      5, reserveFooter = true)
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

  proc accept(kind: uint8, enabled: bool) =
    run.flushPlayerCommands()
    doAssert run.submissions.len == 1
    let action = run.submissions[0]
    doAssert action.kind == kind and action.entityId == first
    doAssert action.first == int32(enabled)
    doAssert run.world.applyReplayAction(action)
    run.submissions.setLen(0)

  let caster = run.world.units[run.world.unitIndex(first)]
  doAssert caster.autoRaise and caster.autoHeal
  frame()
  frame(4)
  accept(ActionAutoRaise, false)
  doAssert not caster.autoRaise and caster.autoHeal
  frame(3)
  accept(ActionAutoHeal, false)
  doAssert not caster.autoRaise and not caster.autoHeal
  frame(4)
  accept(ActionAutoRaise, true)
  doAssert caster.autoRaise and not caster.autoHeal
  frame(4)
  accept(ActionAutoRaise, false)

  # Manual raising stays available while the automatic toggle is off.
  let corpseId = run.world.spawnUnit(0, SoldierUnit, tile2(24, 26))
  run.world.damageEntity(corpseId, 10000)
  let corpse = run.world.units[run.world.unitIndex(corpseId)]
  corpse.deathTicks = CorpseTicks - CorpseDelayTicks
  run.world.players[0].researchLevels[RaiseDeadResearch] = 1
  run.world.rebuildVision()
  doAssert run.world.canCast(0, first, RaiseDeadSpell.ord.int32)
  let mana = caster.mana
  frame(0)
  run.flushPlayerCommands()
  doAssert run.submissions.len == 1
  doAssert run.submissions[0].kind == ActionCast
  doAssert run.submissions[0].first == RaiseDeadSpell.ord
  doAssert caster.mana == mana
  doAssert run.world.applyReplayAction(run.submissions[0])
  doAssert caster.mana == mana
  # Keep the other Necrolyte from raising this corpse automatically.
  doAssert run.world.applyAutoRaise(0, second, false)
  for _ in 0 ..< SpellWindupTicks: run.world.tickWorld(nil)
  doAssert run.world.applyAutoRaise(0, second, true)
  doAssert caster.mana == mana - spellMana(RaiseDeadSpell)
  doAssert not caster.autoRaise
  run.submissions.setLen(0)

  selectedIds = @[first, second, warlock]
  doAssert run.world.selectedUnitStance(0, selectedIds, AutoRaiseStance) == StanceMixed
  frame()
  selectedIds = @[warlock]
  primaryId = warlock
  doAssert AutoRaiseShortcut notin run.world.contextualActions(0, selectedIds)
  frame()
  let details = spellDetails(RaiseDeadSpell)
  doAssert ("Mana per corpse", "70") in details.rows
  doAssert ("1 / 2 / 3 corpses", "70 / 140 / 210 mana") in details.rows
  echo "Auto Raise HUD, independent healing toggle and manual per-corpse cast checks passed"

main()

## Tests the real HUD mouse path on a layout too short for the full tooltip.
import std/[importutils, math, os]
import opengl
import windy/internal
import ../[presets, skins], trafficfixture, constructionfixture
include ../ui

privateAccess(Window)

options.playerSlot = 1
uiScaleMode = CustomUiScale
uiScalePercent = 175
run = newLocalMatch(defaultConfig(2), ["", ""])
run.world = trafficFixture(0, "open").world
run.world.players[0].gold = 20000
run.world.players[0].wood = 20000
let tower = run.world.addFixtureBuilding(0, TowerBuilding, 22, 20)
discard run.world.addFixtureBuilding(0, BarracksBuilding, 28, 20)
discard run.world.addFixtureBuilding(0, BlacksmithBuilding, 28, 26)
var
  primaryId = tower
  selectedIds = @[tower]
  viewMode = 1'i32
  transport = initPlayer(live = true, durationTicks = 3600, playing = true)
  followSelection = false

let window = newWindow("Tower upgrade UI", ivec2(1280, 900), visible = false)
window.makeContextCurrent()
loadExtensions()
pollEvents()
# Keep the same cramped framebuffer layout on standard and Retina displays.
uiScalePercent = round(175'f / window.uiDensity).int
let
  atlas = newLvdArt(4096)
  factionList = factionOrder(run.mapSeed.int64)
  towerPortrait = readImage(buildingPortraitPath(factionList[Faction.low],
    TowerBuilding))
doAssert atlas.addImage(buildingPortraitKey(0, TowerBuilding), towerPortrait)
atlas.addTowerUpgradePortraits(0, factionList[Faction.low])
let sk = newLvdUi(window, atlas)
sk.uiScale = gameUiScale(window)
var director = initActionCam(subjectMode = true)
let colors = @[rgbx(230, 100, 100, 255), rgbx(100, 100, 230, 255)]
var framebuffer, texture: GLuint
glGenFramebuffers(1, framebuffer.addr)
glGenTextures(1, texture.addr)
glBindTexture(GL_TEXTURE_2D, texture)
glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, window.size.x, window.size.y,
  0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0)
doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE

proc frame(at: Vec2, press: set[Button] = {}) =
  ## Injects mouse input while drawing the real command grid and tooltip.
  window.state.mousePos = ivec2((at.x * sk.uiScale).int32,
    (at.y * sk.uiScale).int32)
  window.state.perFrame = PerFrame(buttonPressed: press)
  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  sk.beginUi(window, window.size)
  drawUi(sk, window, transport, vec3(0), 45, viewMode, primaryId, selectedIds,
    followSelection, director, colors)
  sk.endUi()
  window.state.perFrame = PerFrame()

proc portraitPixels(slot: GameUiPanel): seq[uint8] =
  ## Samples inside the border and progress bar, where the portrait is drawn.
  let
    origin = (slot.origin + vec2(6)) * sk.uiScale
    size = (slot.size - vec2(12)) * sk.uiScale
    width = size.x.int32
    height = size.y.int32
  result.setLen(width * height * 4)
  glReadPixels(origin.x.int32, window.size.y - origin.y.int32 - height,
    width, height, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)

proc portraitBrightness(pixels: openArray[uint8]): int =
  ## Compares different slots despite fractional pixel alignment at this scale.
  for i, value in pixels:
    if i mod 4 != 3: result += value.int

sk.beginUi(window, window.size)
let build = sk.beginFrame(currentLayout(window).buildCommandPanel()).buildPanels(2)
sk.endUi()
let guard = build.slots[0].origin + vec2(32)
let cannon = build.slots[1].origin + vec2(32)
frame(guard, {MouseLeft})
doAssert run.world.purchaseFeedback(0) ==
  "Requires " & tooltipBuildingName(LumberMillBuilding, 0)
flushPlayerCommands(run)
let index = run.world.buildingIndex(tower)
doAssert run.world.buildings[index].towerUpgradeTicks == 0

discard run.world.addFixtureBuilding(0, LumberMillBuilding, 18, 24)
for (kind, at) in [(GuardTowerUpgrade, guard), (CannonTowerUpgrade, cannon)]:
  let slot = build.slots[kind.ord - GuardTowerUpgrade.ord]
  resetHudTooltips()
  frame(vec2(0))
  let readyPortrait = portraitPixels(slot)
  frame(at)
  doAssert portraitPixels(slot) == readyPortrait
  sleep(550)
  frame(at)
  doAssert commandHover.visible and commandHover.target.towerUpgrade == kind
  for slot in 0 .. 1:
    let tile = build.slots[slot]
    for corner in [tile.origin, tile.origin + tile.size - vec2(1)]:
      doAssert not commandHover.tooltipContains(corner)
  frame(at, {MouseLeft})
  flushPlayerCommands(run)
  doAssert run.world.buildings[index].towerUpgradeTarget == kind
  doAssert run.world.buildings[index].towerUpgradeTicks > 0
  # Cancel appears in the footer while the upgrade cards stay in place.
  let activeSlot = slot
  frame(vec2(0))
  let activePortrait = portraitPixels(activeSlot)
  doAssert activePortrait.portraitBrightness >= readyPortrait.portraitBrightness * 9 div 10
  frame(activeSlot.origin + vec2(32))
  doAssert portraitPixels(activeSlot) == activePortrait
  resetHudTooltips()
  frame(build.footer[0].origin + vec2(32), {MouseLeft})
  flushPlayerCommands(run)
  doAssert run.world.buildings[index].towerUpgradeTicks == 0

let second = run.world.addFixtureBuilding(0, TowerBuilding, 24, 20)
doAssert run.world.applyUpgradeTower(0, tower, GuardTowerUpgrade.ord.int32)
doAssert run.world.selectedTowerUpgradeProducer(0, [second, tower], GuardTowerUpgrade) == second
run.world.players[0].gold = 0
doAssert run.world.selectedTowerUpgradeProducer(0, [second, tower], GuardTowerUpgrade) == tower
doAssert run.world.applyCancel(0, tower)

# Grayed-out tower upgrade tooltips must still show on unfinished towers.
run.world.buildings[index].state = BuildingUnderConstruction
run.world.buildings[index].buildTicks = 10
run.world.buildings[index].buildTotal = 100
selectedIds = @[tower]
primaryId = tower
resetHudTooltips()
frame(build.slots[0].origin + vec2(32))
sleep(550)
frame(build.slots[0].origin + vec2(32))
doAssert commandHover.visible and commandHover.target.towerUpgrade == GuardTowerUpgrade
# Must stay visible on subsequent frames while hovering.
frame(build.slots[0].origin + vec2(32))
doAssert commandHover.visible and commandHover.target.towerUpgrade == GuardTowerUpgrade
run.world.buildings[index].state = BuildingComplete

if existsEnv("LVD_TOWER_PREVIEW"):
  resetHudTooltips()
  frame(vec2(0))
  let screenshot = newImage(window.size.x, window.size.y)
  glReadPixels(0, 0, window.size.x, window.size.y, GL_RGBA, GL_UNSIGNED_BYTE,
    screenshot.data[0].addr)
  screenshot.flipVertical()
  let
    at = (build.slots[0].origin - vec2(4)) * sk.uiScale
    size = (build.slots[1].origin + build.slots[1].size + vec2(4)) *
      sk.uiScale - at
  screenshot.subImage(at.x.int, at.y.int, size.x.int,
    size.y.int).writeFile(getEnv("LVD_TOWER_PREVIEW"))

glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
window.close()
echo "PASS Guard and Cannon Tower clicks after tooltip dwell and blocked-cost feedback"

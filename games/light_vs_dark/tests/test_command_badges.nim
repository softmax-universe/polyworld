## Native HUD integration: every catalog entry has an always-visible key badge.
import std/[importutils, os]
from std/strutils import endsWith
import windy/internal
import opengl
import ../[presets, skins], constructionfixture
include ../ui
privateAccess(Window)
privateAccess(TooltipHover)

let window = newWindow("LvD command key badges", ivec2(1280,900), visible = false)
window.makeContextCurrent()
loadExtensions()
pollEvents()
let
  atlas = newLvdArt(4096)
  badges = loadUnitSymbols()
for kind in UnitKind:
  doAssert atlas.addImage(unitSymbolKey(kind), badges[kind])
let factionList = factionOrder(DefaultSeed.int64)
for player in 0'i32 ..< int32(min(factionList.len, FactionFiles.len)):
  for kind in BuildingKind:
    if kind == GoldMineBuilding and player != LightPlayer: continue
    doAssert atlas.addImage(buildingPortraitKey(player, kind),
      readImage(buildingPortraitPath(factionList[Faction(player)], kind)))
for kind, key in TemporaryResearchIcons:
  let icon = if kind == FleshBindResearch: fleshBindIcon()
             else: readImage("../polyworld_art/icons/" & key & ".png")
  doAssert atlas.addImage(key, icon)
atlas.addOrderIcons()
let sk = newLvdUi(window, atlas)
var config = defaultConfig(2)
config.maxTicks = TickRate * 600
config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
run = newLocalMatch(config, ["", ""])
options.playerSlot = 1
var primaryId = NoEntity
var selectedIds: seq[int32]
var transport = initPlayer(live = true, durationTicks = config.maxTicks, playing = true)
var viewMode = 1'i32
var follow = false
var director = initActionCam(subjectMode = true)
let colors = @[rgbx(230,100,100,255), rgbx(100,100,230,255)]
var framebuffer, texture: GLuint
glGenFramebuffers(1, framebuffer.addr)
glGenTextures(1, texture.addr)
glBindTexture(GL_TEXTURE_2D, texture)
glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, window.size.x, window.size.y,
  0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0)
doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
proc frame(at: Vec2): Image =
  window.state.mousePos = ivec2((at.x * sk.uiScale).int32, (at.y * sk.uiScale).int32)
  glClearColor(0,0,0,1)
  glClear(GL_COLOR_BUFFER_BIT)
  sk.beginUi(window, window.size)
  drawUi(sk, window, transport, vec3(0), 45, viewMode, primaryId,
    selectedIds, follow, director, colors, commandMenuArmed = true)
  for layer in sk.drawer.layers:
    for vertex in layer:
      doAssert vertex.texture == 0, "Command icons and labels share one atlas."
  sk.endUi()
  result = newImage(window.size.x, window.size.y)
  glReadPixels(0,0,window.size.x,window.size.y,GL_RGBA,GL_UNSIGNED_BYTE,result.data[0].addr)
  result.flipVertical()

block stanceIconOpacity:
  # Compare the same point on the skull against its unobstructed slot background.
  sk.uiScale = 1
  sk.beginUi(window, window.size)
  var slot = GameUiPanel(origin: vec2(8, 8), size: vec2(64))
  sk.drawSlot(slot)
  for stance in [StanceOff, StanceMixed, StanceOn]:
    slot.origin.x += 64
    sk.drawStancePortrait(slot, "skull", "", stance)
  sk.endUi()
  var red: array[4, int]
  for i in 0 ..< red.len:
    var pixel: ColorRGBX
    glReadPixels(GLint(40 + i * 64), window.size.y - 33, 1, 1,
      GL_RGBA, GL_UNSIGNED_BYTE, pixel.addr)
    red[i] = int(pixel.r)
  let contrast = red[3] - red[0]
  doAssert contrast > 100
  doAssert abs(red[1] - red[0] - contrast * 64 div 255) <= 2
  doAssert abs(red[2] - red[0] - contrast * 153 div 255) <= 2

let workerId = run.world.units[0].id
var
  producerIds: seq[int32]
  producerKinds: set[BuildingKind]
for kind in UnitKind:
  if not kind.isTrainable: continue
  let producer = unitOf(0, kind).trainedAt
  if producer in producerKinds: continue
  var made = false
  run.world.players[0].gold = 100000
  run.world.players[0].wood = 100000
  for y in countup(3'i32, run.world.map.side - 6, 6):
    for x in countup(3'i32, run.world.map.side - 6, 6):
      if run.world.canPlace(producer, x, y):
        producerIds.add run.world.addFixtureBuilding(0, producer, x, y)
        made = true
        break
    if made: break
  doAssert made
  producerKinds.incl producer
proc selectPane(pane: int) =
  ## The production catalog shows one building type at a time.
  selectedIds = if pane == 0: @[workerId] else: @[producerIds[pane - 1]]
  primaryId = selectedIds[0]
proc paneActions(): seq[ShortcutAction] =
  ## Uses the live catalog rather than assuming every unit is trainable.
  let
    actions = run.world.contextualActions(0, selectedIds)
    construction = actions * BuildMenuActions
  for action in (if construction == {}: actions else: construction):
    result.add action
proc paneLayout(sk: Silky): BuildPanels =
  ## Includes the Worker Back or Clear Rally card when present.
  let
    contextual = run.world.contextualActions(0, selectedIds)
    extra = (contextual * BuildMenuActions != {}) or
      run.world.rallyProducer(0, primaryId).id != NoEntity
  sk.beginUi(window, window.size)
  result = sk.beginFrame(currentChrome(window).build).buildPanels(
    paneActions().len + ord(extra), reserveFooter = contextual * StanceActions != {})
  sk.endUi()
var build: BuildPanels
for target in [0.5'f, 1.0'f, 1.25'f, 2.0'f]:
  uiScaleMode = CustomUiScale
  uiScalePercent = int(target * 100 / window.uiDensity + 0.5'f)
  let scale = gameUiScale(window)
  sk.uiScale = scale
  for pane in 0 .. producerIds.len:
    selectPane(pane)
    build = sk.paneLayout()
    let actions = paneActions()
    let image = frame(vec2(300,100))
    for index, action in actions:
      let
        slot = build.slots[index]
        keyPanel = commandKeyPanel(slot, action > BuildBlacksmithShortcut)
        at = keyPanel.origin
        far = at + keyPanel.size
      doAssert keyPanel.size == vec2(18)
      doAssert image[int((at.x+1)*scale), int((at.y+1)*scale)] ==
        rgbx(18,20,25,255), "Key backing scale=" & $scale & " pane=" & $pane & " at=" & $at & " selected=" & $selectedIds & " palette=" & $run.world.contextualActions(0, selectedIds)
      # Narrow antialiased stems can have no fully opaque pixels.
      const InkThreshold = 100'u8
      var ink = 0
      for y in int((at.y+2)*scale) ..< int(far.y*scale):
        for x in int((at.x+2)*scale) ..< int(far.x*scale):
          let pixel = image[x,y]
          if pixel.r > InkThreshold and pixel.g > InkThreshold and
              pixel.b > InkThreshold: inc ink
      doAssert ink >= 3, "Missing glyph ink for " & $action & " (" &
        currentShortcuts[action] & ") at " & $at & " scale " & $scale &
        " (" & $ink & " pixels)"
    # Hover costs cannot obscure either key location, even for disabled slots.
    for index, action in actions:
      let slot = build.slots[index]
      resetHudTooltips()
      let hovered = frame(slot.origin + slot.size / 2)
      let keyPanel = commandKeyPanel(slot, action > BuildBlacksmithShortcut)
      let far = keyPanel.origin + keyPanel.size - vec2(1)
      for y in int((keyPanel.origin.y+1)*scale) ..< int(far.y*scale):
        for x in int((keyPanel.origin.x+1)*scale) ..< int(far.x*scale):
          doAssert hovered[x,y] == image[x,y], "Hover costs must not cover a key"
    resetHudTooltips()
    let output = getEnv("LVD_KEY_FIXTURE")
    if output.len > 0:
      image.writeFile(output & "-" & $scale & "-" & $pane & ".png")
  echo "PASS: native HUD badges scale ", scale
# Tooltip route follows the same edited bindings, without reloading the HUD.
uiScalePercent = int(100 / window.uiDensity + 0.5'f)
sk.uiScale = 1
selectPane(0)
build = sk.paneLayout()
let farmSlot = build.slots[paneActions().find(BuildFarmShortcut)]
let farmAt = farmSlot.origin + farmSlot.size / 2
discard frame(farmAt)
sleep(550)
discard frame(farmAt)
doAssert commandHover.visible
doAssert commandHover.card.subtitle.endsWith(" / Shortcut: F")
doAssert ("Build menu", "B") in commandHover.card.rows
resetHudTooltips()
let oldBindingImage = frame(vec2(300,100))
doAssert currentShortcuts.setShortcut(BuildFarmShortcut, "Z") == ""
let editedBindingImage = frame(vec2(300,100))
let farmKey = commandKeyPanel(farmSlot, false)
let farmKeyEnd = farmKey.origin + farmKey.size
var changedPixels = 0
for y in int(farmKey.origin.y*sk.uiScale) ..< int(farmKeyEnd.y*sk.uiScale):
  for x in int(farmKey.origin.x*sk.uiScale) ..< int(farmKeyEnd.x*sk.uiScale):
    if oldBindingImage[x,y] != editedBindingImage[x,y]: inc changedPixels
doAssert changedPixels > 10, "Edited command key changes actual badge glyph pixels"
discard frame(farmAt)
doAssert not commandHover.visible, "Editing bindings retires any retained stale card"
sleep(550)
discard frame(farmAt)
doAssert commandHover.card.subtitle.endsWith(" / Shortcut: Z")
# Every visible catalog tooltip carries its own route, including spell research.
for pane in 0 .. producerIds.len:
  selectPane(pane)
  build = sk.paneLayout()
  for index, action in paneActions():
    let slot = build.slots[index]
    resetHudTooltips()
    let at = slot.origin + slot.size / 2
    discard frame(at)
    sleep(510)
    discard frame(at)
    doAssert commandHover.visible
    doAssert commandHover.card.subtitle.endsWith(
      " / Shortcut: " & currentShortcuts[action])
glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
window.close()
echo "PASS: all build/train command badges"

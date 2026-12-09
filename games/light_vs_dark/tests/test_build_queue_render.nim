## Pending foundations use the production ghost renderer in a hidden GL target.
import std/[macros, os]
import trafficfixture
include ../graphics

macro ghostRoutine(name: static[string]): untyped =
  ## Extracts production ghost drawing while avoiding the full game scene.
  for node in parseStmt(staticRead("../graphics.nim")):
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkProcDef and child[0].repr == name:
          return child
  error("Missing production ghost routine: " & name)

proc main() =
  ## Checks model pixels for pending construction in each player perspective.
  window = newWindow("LvD queued building ghosts", ivec2(960, 640),
    visible = false)
  window.makeContextCurrent()
  loadExtensions()
  doAssert not window.visible
  var target: ScreenshotTarget
  discard target.beginScreenshotFrame(window, enabled = true)
  initTerrain(treeStyle = NoTrees, rockStyle = NoRocks,
    terrainStyle = GeneratedTerrain, settings = TerrainAssets(size: 64))
  sunShadowsEnabled = false
  let buildingArt = BuildingArt(pack: loadPropPack([
    BuildingModelRoot / "farm.glb", BuildingModelRoot / "barracks.glb"],
    unitHeight = false, textured = true, textureSize = 512, mergeNodes = true,
    materialColors = true))
  defer:
    buildingArt.pack.closePropPack()
    target.releaseScreenshotTarget()
    window.close()
    window = nil
    run = nil
  ghostRoutine("playerMode")
  ghostRoutine("drawBuildingGhost")
  ghostRoutine("drawQueuedBuildGhosts")
  run = Game(world: trafficFixture(0, "open").world)
  options.playerSlot = 1
  viewMode = 0
  let
    half = run.world.map.side div 2
    first = run.world.spawnUnit(0, PeonUnit, tile2(half - 9, half + 7))
    second = run.world.spawnUnit(0, PeonUnit, tile2(half + 9, half + 7))
    enemy = run.world.spawnUnit(1, PeonUnit, tile2(half, half + 7))
    farm = tile2(half - 6, half - 1)
    barracks = tile2(half + 4, half - 1)
    vp = perspective(45'f, 1.5'f, 0.1'f, 1000'f) *
      lookAt(vec3(0, 18, 16), vec3(0), vec3(0, 1, 0))
  pendingBuild = -1

  proc frame(backgroundRed = 0'f): Image =
    ## Captures actual ghost pixels and checks that drawing never writes orders.
    let before = run.stateHash()
    glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
    glViewport(0, 0, window.size.x, window.size.y)
    glDepthMask(GL_TRUE)
    glClearColor(backgroundRed, 0, 0, 1)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    drawQueuedBuildGhosts(vp)
    result = newImage(window.size.x, window.size.y)
    glReadPixels(0, 0, window.size.x, window.size.y, GL_RGBA,
      GL_UNSIGNED_BYTE, result.data[0].addr)
    result.flipVertical()
    doAssert run.stateHash() == before

  proc paintedPixels(image: Image, right: bool): int =
    ## Counts the textured model pixels against a black background.
    let
      firstX = if right: image.width div 2 else: 0
      lastX = if right: image.width else: image.width div 2
    for y in 0 ..< image.height:
      for x in firstX ..< lastX:
        let pixel = image[x, y]
        if max(pixel.r, max(pixel.g, pixel.b)) > 0:
          inc result

  selectedIds = @[]
  let empty = frame()
  let cost = BuildingTable[FarmBuilding]
  run.world.players[0].gold = cost.gold
  run.world.players[0].wood = cost.wood
  let buildingsBefore = run.world.buildings.len
  doAssert run.world.applyBuild(0, first, FarmBuilding.ord.int32,
    farm.x.int32, farm.y.int32)
  doAssert run.world.players[0].gold == 0 and run.world.players[0].wood == 0
  let travelling = frame()
  doAssert travelling.paintedPixels(false) > 300
  doAssert travelling.paintedPixels(true) == 0
  let onRed = frame(backgroundRed = 1)
  var translucent = 0
  for index, pixel in travelling.data:
    if max(pixel.r, max(pixel.g, pixel.b)) > 0 and onRed.data[index].r.int > pixel.r.int + 8:
      inc translucent
  doAssert translucent > 300, "The terrain must show through the textured model"

  doAssert run.world.applyCancel(0, first)
  doAssert run.world.applyBuild(0, first, FarmBuilding.ord.int32,
    farm.x.int32, farm.y.int32, append = true)
  doAssert run.world.players[0].gold == cost.gold and run.world.players[0].wood == cost.wood
  let waiting = frame()
  doAssert waiting.paintedPixels(false) > 300 and waiting.data != travelling.data
  doAssert run.world.applyCancel(0, first)
  doAssert run.world.applyBuild(0, first, FarmBuilding.ord.int32,
    farm.x.int32, farm.y.int32)

  doAssert run.world.applyMove(0, second, half + 8, half + 5)
  doAssert run.world.applyBuild(0, second, BarracksBuilding.ord.int32,
    barracks.x.int32, barracks.y.int32, append = true)
  let friendly = frame()
  doAssert friendly.paintedPixels(false) > 300
  doAssert friendly.paintedPixels(true) > 300
  doAssert run.world.buildings.len == buildingsBefore
  doAssert run.world.applyBuild(1, enemy, FarmBuilding.ord.int32,
    half - 1, half - 1, append = true)
  for selection in [@[first], @[second], @[enemy], newSeq[int32]()]:
    selectedIds = selection
    doAssert frame().data == friendly.data
  echo "Travelling and queued construction stays visible across selection changes"

  options.playerSlot = 0
  viewMode = 1
  doAssert frame().data == friendly.data
  viewMode = 2
  let opponent = frame()
  doAssert opponent.data != friendly.data and opponent.data != empty.data
  viewMode = 0
  let omniscient = frame()
  doAssert omniscient.data != friendly.data and omniscient.data != opponent.data
  doAssert run.world.applyCancel(1, enemy)
  doAssert frame().data == friendly.data
  viewMode = 2
  doAssert frame().data == empty.data
  echo "Player views hide enemy ghosts and the omniscient view shows both sides"

  options.playerSlot = 1
  viewMode = 1
  doAssert run.world.applyCancel(0, second)
  doAssert frame().data == travelling.data
  for tick in 0 ..< TickRate * 30:
    run.world.tickWorld(nil)
    if run.world.buildings.len > buildingsBefore:
      break
  doAssert run.world.buildings.len == buildingsBefore + 1
  doAssert frame().data == empty.data
  doAssert glGetError() == GL_NO_ERROR
  echo "Cancellation and starting foundations remove their construction ghosts"

main()

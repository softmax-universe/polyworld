## Light vs Dark spectator viewer.
##
## Reads the simulation and never writes it. The renderer interpolates body
## poses between ticks and samples terrain height for the vertical. None of
## that can flow back into `World`.
##
## Fog is presentation too. All three view modes read the same world; only
## what gets drawn changes.

import polyworld/gameviews
when defined(cogent) or defined(agentServer):
  import localagents
when not defined(embedViewer):
  import cogentpanels, cogentcontexts, cogentreplays, cogentchat, homes, trainingportraits
import
  std/[math, monotimes, sets, tables, times, unicode],
  chroma, fixxy, gltf, pixie, vmath, windy, silky,
  polyworld/[renderer, actioncam, antialiasing, assets, characters, chargen,
    chrome, clickmarks,
    inputs, fxmeshes, lighting, particles, particleshaders, pathing, player, pointers,
    keygrabs, profiles, gameuis, recordingsessions,
    quadterrain, rtscameras, selectionoutlines, shapes, shadows, tapes, toon,
    viewers, visions, waters, worldbars, worldtexts, menus, connections, roomclients, rooms, displays, sounds],
  appearances, assets, backpacks, buildings, content, factions, groves, skins, teamlooks,
  resourcepacks, symbols, treeorders,
  sim, maps,
  game,
  replays,
  ui,
  controls, lobbies, multiplayer, attackorders, layouts, linemoves,
  controlgroups, cameralocations, buildingprogress, mappings, pingpresentation,
  attackalerts,
  networkpresentation, shortcutsettings, unitselection, orderfeedback, ordermarkers,
  constructionpresentation, targetfeedback, rendervisibility, gaits,
  harvestpresentation, woodcuttingpresentation, battlesounds, resultsactions,
  hudpresentation, researchpresentation,
  attackpresentation, mountedcombat, mountedposes, siegestones,
  siegestonerenderer, siegesplashes, siegewarnings, buildingdamage, attackranges, traveltracks,
  placementgrid, denlizards

from polyworld/cli import WindowSizeFlag
from versions import LvdVersion, LvdWindowsBuild

when defined(embedHooks) and not defined(embedViewer):
  {.error: "-d:embedHooks requires -d:embedViewer".}

when defined(takeScreenshot):
  import std/[os, strutils]
elif defined(embedViewer):
  import std/os
when defined(embedViewer):
  import rendertrack

when not defined(emscripten):
  import polyworld/replaysaves
when not (defined(emscripten) and defined(embedViewer)):
  import replaystores

when defined(macosx) and not defined(emscripten):
  import windy/platforms/macos/macdefs

const
  DefaultCameraDistance = 17.0'f
  ControlGroupDoubleTapSeconds = 0.35
  WindowTitle = "Light vs Dark" & (if LvdWindowsBuild > 0: " " & LvdVersion else: "")
  SeekCheckpointTicks = TickRate * 10
    ## Save every ten seconds; unlimited live matches coarsen older snapshots.
  MaxUnlimitedSeekCheckpoints = 128
    ## Keep initial history and recent snapshots without unbounded world copies.
  RebakeFrameGap = 30
    ## Batches nearby harvest and construction changes into one scene update.
  SelectionDragPixels = 10.0'f32
    ## Pointer travel that turns a click into a box select.
  QuickSelectionDrag = initDuration(milliseconds = 100)
  SmallSelectionBoxPixels = 100.0'f32
  SelectionReach = 2.0'f
    ## World-tile distance for selecting beside a unit or building.
  MapPingHoldTime = initDuration(milliseconds = 180)
  MapPingWheelDragPixels = 8.0'f
  FundedBuildGhost = vec4(0.55, 0.95, 0.65, 0.42)
  WaitingBuildGhost = vec4(0.44, 0.73, 1.0, 0.42)
  InvalidBuildGhost = vec4(0.95, 0.28, 0.22, 0.42)

type
  GraphicsHooks* = object
    ## Optional tools share the full game renderer and playback lifecycle.
    configure*: proc(preferences: var Preferences)
      ## Overrides session preferences before renderer setup, without saving them.
    recording*: proc(session: var Recording)
      ## Lets the room owner bind or resume its recording before the first frame.
    ready*: proc(camera: var ActionCam)
      ## Frames the initial world and each replacement after its reset.
    reload*: proc(): bool
      ## Replaces run between frames; requires the same seed and factions.
    key*: proc(button: Button, camera: var ActionCam): bool
      ## Handles tool keys before gameplay shortcuts, after chat and menu guards.
    overlay*: proc()
    beforeFrame*: proc()
      ## Runs outside frame profiling and timing, for capture boundaries.
    frame*: proc(): bool
      ## Returns true to leave the current match after presenting its frame.
    cameraPitch*: float32
      ## Overrides the local review camera angle; zero keeps the game default.
  MatchMenuPage = enum
    HiddenMatchMenu, PauseMenu, MatchSettings, ConfirmSurrenderMenu, ConfirmQuitMenu,
    CompletingQuitMenu
  SurrenderChoice = enum
    NoSurrenderChoice, CancelSurrender, ConfirmSurrender
  MatchQuitTarget = enum
    QuitMainMenu, QuitApplication
  MatchQuit = object
    target: MatchQuitTarget
    confirmed: bool
    player: int32

  GraphicsError = object of CatchableError
  SeekCheckpoint = object
    world: World
    actionIndex: int
    hashCheck: ReplayHashCheck
  SelectionTarget = object
    found: bool
    position: Vec3
  SelectionGesture = object
    first, last: Vec2
    additive, doubleClick, quick: bool
  MapPingTarget = object
    point: Vec2
    tile: Tile2
    valid: bool
  MapPingGesture = object
    active: bool
    startedAt: MonoTime
    target: MapPingTarget

when defined(macosx) and not defined(emscripten):
  var requestMacMatchQuit: proc(): bool

  proc shouldTerminateMatchApp(self: ID, cmd: SEL, app: NSApplication): uint {.cdecl.} =
    ## Route AppKit's Quit command through the running match's confirmation.
    if requestMacMatchQuit != nil and requestMacMatchQuit():
      return 0 # NSTerminateCancel
    1 # NSTerminateNow

  proc installMatchQuitHandler() =
    discard class_addMethod(objc_getClass("WindyAppDelegate"),
      s("applicationShouldTerminate:"), cast[IMP](shouldTerminateMatchApp), "Q@:@")

var
  window*: Window
  sk*: Silky
  cameraDistance* = DefaultCameraDistance
  cameraTarget* = vec3(0, 0, 0)
  cameraEye = vec3(0, 0, 0)
  presentedProjection: Mat4
  presentedSize: IVec2
  panning = false
  minimapPanning* = false
  viewMode* =
    if options.playerSlot > 0: options.playerSlot
    else: options.viewMode
  primaryId* = NoEntity
  selectedIds*: seq[int32]
  followSelection* = false
  selectionPressPosition = vec2(0)
  selectionPressTime: MonoTime
  selectionStarted = false
  selectionAdditive = false
  selectionButton = ButtonUnknown
  selectionDoubleClick = false
  selectionGestures: seq[SelectionGesture]
  worldSelectionButtons: set[Button]
  lastSelectRelease = false
  hasPrimaryPress = false
  primaryPressPoint: Vec2
  lineGesture: LineGesture
  rightOrderStarted = false
  trainingQueueClick = false
  rightOrderAppend = false
  buildDragActive = false
  buildDragKind = FarmBuilding
  buildDragStart: (int32, int32)
  buildDragEnd: (int32, int32)
  targetFlash: TargetFeedback
  groupCameraScale = 1.0'f32
  seekCheckpoints: seq[SeekCheckpoint]
  transport*: player.Player
  placedEditCount = 0
  placedTreeView = int32.low
  placedRestoreEpoch = 0'u64
  sceneDirty = false
  edgesDirty = false
  framesSinceRebake = 0
  frameAlpha = 0.0'f32
  previousUnitPositions: Table[int32, Vec3]
  previousUnitFacings: Table[int32, float32]
  unitGaits: Table[int32, Gait]
  groundTracks: TravelTracks
  mountedBattles: MountedCombat
  buildingDamageTracker: BuildingDamage
  buildingFireIds: HashSet[int32]
  buildingFireTime: float32
  unitRunStrides: seq[array[UnitKind, float32]]
  unitPoses: seq[CharacterPose]
  unitSamples: CharacterSamples
  unitPoseSlots: seq[int]
  woodAxeModels: seq[CharacterModel]
  soldierSwordModels: seq[array[1 .. MaxResearchLevel.int, CharacterModel]]
  resourceModels: seq[array[ResourcePack, array[bool, CharacterModel]]]
  outlinePose: CharacterPose
  terrainVisionTick = int32.low
  terrainVisionMode = int32.low
  terrainVisionBuf: seq[uint8]
  terrainVisionBlurBuf: seq[uint8]
  terrainReady = false
  waterReady = false
  shortcutState: ShortcutState
  shortcutSelection: seq[int32]
  controlGroupHeldButtons: set[Button]
  lastControlGroupTap = (slot: -1, at: 0.0)
  controlGroupFocusPending: bool
  cameraBookmarks: CameraLocations
  cameraLocationHeldButtons: set[Button]
  shortcutHeldButtons, shortcutFrameButtons: set[Button]
  attackHeldButtons: set[Button]
  attackPressedButtons: set[Button]
  attackSelection: seq[int32]
  groundAttackSelection: seq[int32]
  repairSelection: seq[int32]
  castSelection: seq[int32]
  attackHoldConsumed = false
  attackLeftStarted = false
  buildCancelClick = false
  pingClickStarted = false
  mapPingGesture: MapPingGesture
  pendingMapPings: seq[tuple[target: MapPingTarget, kind: MapPingKind]]
  mapPingPointerCaptured = false

## Presentation helpers

proc captureSeekCheckpoint(checkpoints: var seq[SeekCheckpoint], game: Game) =
  ## Saves new progress and coarsens old snapshots in unlimited local matches.
  if checkpoints.len > 0 and game.world.tick div SeekCheckpointTicks <=
      checkpoints[^1].world.tick div SeekCheckpointTicks:
    return
  if game.world.maximumTicks == 0 and not game.replayMode and
      not game.networked and checkpoints.len >= MaxUnlimitedSeekCheckpoints:
    var write = 1
    let middle = checkpoints.len div 2
    for read in 1 ..< checkpoints.len:
      if read < middle and read mod 2 != 0:
        continue
      checkpoints[write] = checkpoints[read]
      inc write
    checkpoints.setLen(write)
  checkpoints.add SeekCheckpoint(
    world: cloneWorldWithoutMap(game.world),
    actionIndex: (if game.replayPlayer == nil: 0
      else: game.replayPlayer.actionIndex),
    hashCheck: game.hashCheck
  )

proc seekCheckpointIndex(checkpoints: openArray[SeekCheckpoint],
    tick: int32): int =
  ## Finds the newest retained snapshot at or before the requested tick.
  var
    first = 0
    last = checkpoints.len
  while first < last:
    let middle = first + (last - first) div 2
    if checkpoints[middle].world.tick <= tick:
      first = middle + 1
    else:
      last = middle
  max(0, first - 1)

proc cancelAttackModifier() =
  ## Clears targeting without allowing held keys to rearm on repeat.
  attackMoveArmed = false
  attackGroundArmed = false
  attackHeldButtons = {}
  attackHoldConsumed = false
  attackSelection.setLen(0)
  groundAttackSelection.setLen(0)

proc checkAttackSelection() =
  ## Keeps keyboard targeting bound to the selection that armed it.
  if shortcutState.armed and selectedIds != shortcutSelection:
    shortcutState.cancelShortcut()
  if attackMoveArmed:
    if pendingBuild >= 0:
      cancelAttackModifier()
    elif attackSelection.len == 0:
      attackSelection = selectedIds
    elif selectedIds != attackSelection:
      if run.world.matchesOrderSelection(attackSelection, selectedIds) and
          run.world.canArmAttackMove(options.playerSlot - 1, selectedIds):
        attackSelection = selectedIds
      else:
        cancelAttackModifier()
  if attackGroundArmed:
    if groundAttackSelection.len == 0:
      groundAttackSelection = selectedIds
    if selectedIds != groundAttackSelection or pendingBuild >= 0 or
        attackMoveArmed or repairArmed or castArmed >= 0 or
        not run.world.hasSelectedCatapults(options.playerSlot - 1, selectedIds):
      attackGroundArmed = false
  if not attackGroundArmed:
    groundAttackSelection.setLen(0)
  if repairArmed:
    if repairSelection.len == 0:
      repairSelection = selectedIds
    elif selectedIds != repairSelection or pendingBuild >= 0:
      repairArmed = false
  if not repairArmed:
    repairSelection.setLen(0)
  if castArmed >= 0:
    if castSelection.len == 0:
      castSelection = selectedIds
    elif selectedIds != castSelection or pendingBuild >= 0 or repairArmed or
        attackMoveArmed or attackGroundArmed:
      castArmed = -1
  if castArmed < 0:
    castSelection.setLen(0)

proc pressAttackModifier(button: Button) =
  ## Captures the selection for a fresh attack key press.
  if attackHeldButtons == {}: attackHoldConsumed = false
  attackHeldButtons.incl button
  attackSelection = selectedIds

proc consumeAttackModifier() =
  ## A tap is one-shot; an active hold can issue multiple accepted orders.
  attackHoldConsumed = true
  attackMoveArmed = attackHeldButtons != {}

proc releaseAttackModifier(button: Button) =
  ## Ends held targeting while preserving an unused tap.
  attackPressedButtons.excl button
  attackHeldButtons.excl button
  if attackHeldButtons == {} and attackHoldConsumed:
    attackMoveArmed = false

proc cancelSelectionGesture() =
  selectionStarted = false
  selectionAdditive = false
  selectionGestures.setLen(0)
  worldSelectionButtons = {}
  lastSelectRelease = false
  hasPrimaryPress = false

when defined(windows) and not defined(emscripten):
  proc GetMessagePos(): uint32 {.stdcall, dynlib: "user32.dll", importc.}

proc selectionEventPoint(window: Window, button: Button): Vec2 =
  ## Win32 Windy keeps the last motion position during button callbacks.
  when defined(windows) and not defined(emscripten):
    if button in {MouseLeft, MouseMiddle, MouseRight, MouseButton4, MouseButton5}:
      let packed = GetMessagePos()
      let screen = ivec2(cast[int16](uint16(packed and 0xffff)).int32,
        cast[int16](uint16(packed shr 16)).int32)
      return (screen - window.pos).vec2
  window.mousePos.vec2

proc captureSelectionPress(button: Button, point: Vec2, pressedAt: MonoTime,
    commandMode: bool) =
  ## Own the drag by its initial button and UI hit, sampled at the callback.
  if button == DoubleClick:
    if selectionStarted and selectionButton == MouseLeft:
      selectionDoubleClick = true
    elif lastSelectRelease and selectionGestures.len > 0:
      # X11 delivers its double-click notification after the second release.
      selectionGestures[^1].doubleClick = true
    return
  let selects =
    if customBindingsEnabled: SelectInput.matches(button)
    else: button == MouseLeft or (mouseKeyAliasesEnabled and button == MouseLeftKey)
  if not selects: return

  lastSelectRelease = false
  primaryPressPoint = point
  hasPrimaryPress = true
  if selectionStarted: return
  worldSelectionButtons.excl button
  if pendingBuild >= 0 or (button == KeyA and window.actionDown(ControlInput)):
    return
  if commandMode and (attackMoveArmed or attackGroundArmed or castArmed >= 0 or
      (button == MouseLeft and not run.historyPlayback and
        (window.buttonDown[KeyLeftAlt] or window.buttonDown[KeyRightAlt]))):
    return
  if point.x < 0 or point.y < 0 or point.x >= window.viewSize.x.float32 or
      point.y >= window.viewSize.y.float32 or mouseOverUi(window, point / gameUiScale(window)):
    return

  selectionButton = button
  selectionPressPosition = point
  selectionPressTime = pressedAt
  selectionAdditive = window.actionDown(ShiftInput)
  # Ctrl+click is the one-click form of the double-click selection.
  selectionDoubleClick = window.actionDown(ControlInput)
  selectionStarted = true
  worldSelectionButtons.incl button

proc captureSelectionRelease(button: Button, point: Vec2) =
  if button == MouseLeft: lastSelectRelease = false
  if not selectionStarted or button != selectionButton: return
  selectionGestures.add SelectionGesture(first: selectionPressPosition,
    last: point, additive: selectionAdditive,
    doubleClick: selectionDoubleClick,
    quick: getMonoTime() - selectionPressTime < QuickSelectionDrag)
  selectionStarted = false
  lastSelectRelease = button == MouseLeft

proc cancelGameplayGestures() =
  ## Menu input must not leave a half-finished battlefield gesture behind.
  shortcutState.cancelShortcut()
  cancelSelectionGesture()
  panning = false
  minimapPanning = false
  rightOrderStarted = false
  trainingQueueClick = false
  rightOrderAppend = false
  buildCancelClick = false
  buildDragActive = false
  attackLeftStarted = false
  pingClickStarted = false
  mapPingGesture.active = false
  pendingMapPings.setLen(0)
  lineGesture.cancelLine()
  cancelAttackModifier()
  repairArmed = false
  repairSelection.setLen(0)
  castArmed = -1
  castSelection.setLen(0)

proc openWorkerBuildMenu() =
  ## Opens the same selection-bound menu from either the HUD or the Build key.
  cancelGameplayGestures()
  pendingBuild = -1
  shortcutState.armed = true
  shortcutSelection = @[]
  shortcutSelection.add selectedIds

proc resetControlGroupInput() =
  ## Clears the pending focus gesture when input ownership changes.
  controlGroupHeldButtons = {}
  cameraLocationHeldButtons = {}
  lastControlGroupTap.slot = -1
  controlGroupFocusPending = false

proc selectControlGroup(slot: int, actionCam: var ActionCam): bool =
  ## Recalls a local selection without issuing orders or changing the view.
  if run == nil or options.playerSlot <= 0 or run.replayMode or
      run.historyPlayback:
    return false
  let owner = options.playerSlot - 1
  hudControlGroups.pruneControlGroups(run.world, owner)
  let members = hudControlGroups.recallControlGroup(slot, run.world, owner)
  if members.len == 0:
    return false
  cancelGameplayGestures()
  pendingBuild = -1
  selectedIds = members
  primaryId = members[0]
  followSelection = false
  controlGroupFocusPending = false
  groupCameraScale = 1
  actionCam.takeManual()
  playSound(SelectSound)
  true

proc groupFramingDistance(radius: float32): float32 =
  ## Frames a spread-out selection while keeping close groups readable.
  clamp(14.0'f32 + radius * 2.8'f32, 24.0'f32, 400.0'f32)

const MaxBuildDragSide* = 9

proc buildDragSites*(kind: BuildingKind,
    startOrigin, endOrigin: (int32, int32)): seq[(int32, int32)] =
  ## Expands a ghost-building drag into a tightly packed grid up to 9x9
  ## in serpentine order so workers walk smoothly across rows.
  let
    size = BuildingTable[kind].footprint
    w = max(size.width, 1'i32)
    d = max(size.depth, 1'i32)
    dx = endOrigin[0] - startOrigin[0]
    dy = endOrigin[1] - startOrigin[1]
    stepX = if dx >= 0: w else: -w
    stepY = if dy >= 0: d else: -d
    cols = clamp(int(abs(dx) div w) + 1, 1, MaxBuildDragSide)
    rows = clamp(int(abs(dy) div d) + 1, 1, MaxBuildDragSide)
  result = newSeqOfCap[(int32, int32)](cols * rows)
  for row in 0 ..< rows:
    let y = startOrigin[1] + int32(row) * stepY
    if (row and 1) == 0:
      for col in 0 ..< cols:
        result.add (startOrigin[0] + int32(col) * stepX, y)
    else:
      for col in countdown(cols - 1, 0):
        result.add (startOrigin[0] + int32(col) * stepX, y)

proc selectedBuildWorkers(): seq[int32] =
  ## Lists all eligible selected peons that can accept build orders.
  if options.playerSlot <= 0 or run.replayMode: return
  for id in selectedIds:
    if id.isUnitId and run.world.hasUnit(id):
      let unit = run.world.units[run.world.unitIndex(id)]
      if unit.owner == options.playerSlot - 1 and unit.kind == PeonUnit and
          unit.hp > 0 and unit.state != UnitDying and not unit.state.isInsideBuilding:
        result.add id

proc selectedBuildWorker(): int32 =
  ## Use the same first eligible selected worker for preview and submission.
  if options.playerSlot <= 0 or run.replayMode: return NoEntity
  for id in selectedIds:
    if id.isUnitId and run.world.hasUnit(id):
      let unit = run.world.units[run.world.unitIndex(id)]
      if unit.owner == options.playerSlot - 1 and unit.kind == PeonUnit and
          unit.hp > 0 and unit.state != UnitDying and not unit.state.isInsideBuilding:
        return id
  NoEntity

proc cancelBuildOnRightClick(): bool =
  ## Owns the right click that dismisses a placement preview. The Worker menu
  ## stays open, and without a preview the click is an ordinary order.
  if pendingBuild < 0:
    return false
  let menuOpen = shortcutState.armed
  cancelGameplayGestures()
  shortcutState.armed = menuOpen
  pendingBuild = -1
  buildCancelClick = true
  true

proc refreshPendingBuild(): bool =
  ## Cancel only presentation intent, never a site or the worker's orders.
  if pendingBuild >= 0 and selectedBuildWorker() == NoEntity:
    pendingBuild = -1
    attackMoveArmed = false
    cancelGameplayGestures()
    return true

proc attackMinimapArea*(layout: GameUiLayout): GameUiPanel =
  ## Use the same stacked map rectangle as the HUD, not its clock/buttons.
  layout.panel(GameUiRegion.TopRight, PanelMinimap).minimapPanels().map

proc attackMinimapTile*(layout: GameUiLayout, mouse: Vec2, side: int32,
    playableHeight = 0'i32): Tile2 =
  if side <= 0:
    return NoTile
  let
    height = if playableHeight > 0: playableHeight else: side
    area = attackMinimapArea(layout).fitMinimap(side, height)
  if not area.contains(mouse):
    return NoTile
  let relative = (mouse - area.origin) / area.size
  tile2(clamp(int32(relative.x * side.float32), 0, side - 1),
    (side - height) div 2 + clamp(int32(relative.y * height.float32), 0, height - 1))

proc mapHalf(): float32 =
  ## Returns the map's world-space radius for drawing and camera bounds.
  run.world.map.side.float32 / 2

proc mapPingTargetAt(point: Vec2): MapPingTarget =
  ## Captures the minimap tile or the battlefield pointer at press time.
  result = MapPingTarget(point: point, tile: NoTile)
  if point.x < 0 or point.y < 0 or
      point.x >= window.viewSize.x.float32 or point.y >= window.viewSize.y.float32:
    return
  let
    mouse = point / sk.uiScale
    map = run.world.map
    mini = attackMinimapTile(currentLayout(window), mouse, map.side, map.height)
  if mini != NoTile and not window.statsTabHeld:
    result.valid = true
    result.tile = mini
  elif not mouseOverUi(window, mouse):
    result.valid = true

proc resolveMapPingTile(target: MapPingTarget, viewProjection: Mat4): Tile2 =
  if target.tile != NoTile: return target.tile
  let
    ground = pickGroundPoint(target.point, window.viewSize.vec2,
      viewProjection, cameraTarget.y)
    half = mapHalf()
  if ground.x < -half or ground.x >= half or ground.z < -half or ground.z >= half:
    return NoTile
  let (x, y) = groundTile(ground, half, run.world.map.side)
  if run.world.map.inGrid(x, y): tile2(x, y) else: NoTile

proc mapPingWheelOpen(now = getMonoTime()): bool =
  mapPingGesture.active and now - mapPingGesture.startedAt >= MapPingHoldTime

proc mapPingWheelCenter(): Vec2 =
  let
    viewport = window.viewSize.vec2 / sk.uiScale
    margin = min(vec2(MapPingWheelMargin), viewport * 0.5'f)
  clamp(mapPingGesture.target.point / sk.uiScale, margin, viewport - margin)

proc mapPingWheelSelection(point: Vec2): MapPingKind =
  if length(point - mapPingGesture.target.point) < MapPingWheelDragPixels * sk.uiScale:
    return NeutralPing
  mapPingWheelChoice(point / sk.uiScale - mapPingWheelCenter())

proc addHudIcons(builder: AtlasBuilder, factions: openArray[Faction]) =
  ## Packs command icons, grayscale unit symbols, portraits, and the theme logo.
  builder.addThemeLogo(LogoPath)
  builder.addOrderIcons()
  let
    holdFire = readImage(IconDir & "bow.png")
    slash = parsePath("M 31 24 L 96 100")
  holdFire.strokePath(slash, color(0.13, 0.09, 0.10), strokeWidth = 17,
    lineCap = RoundCap)
  holdFire.strokePath(slash, color(0.91, 0.53, 0.48), strokeWidth = 9,
    lineCap = RoundCap)
  if not builder.addImage(HoldFireIcon, holdFire):
    raise newException(GraphicsError, "The UI atlas is too small for Hold Fire.")
  if not builder.addImage("lvd_flesh_bind", fleshBindIcon()):
    raise newException(GraphicsError, "The UI atlas is too small for Flesh Bind.")
  let grass = newGrassPortraitField()
  if not builder.addImage(GrassPortraitKey, grass):
    raise newException(GraphicsError, "The UI atlas is too small for the portrait background.")
  let badges = loadUnitSymbols()
  for kind in UnitKind:
    if not builder.addImage(unitSymbolKey(kind), badges[kind]):
      raise newException(
        GraphicsError,
        "The UI atlas is too small for unit symbols."
      )
  for player in 0'i32 ..< int32(min(factions.len, FactionFiles.len)):
    for kind in BuildingKind:
      if kind == GoldMineBuilding and player != LightPlayer:
        continue
      let path = buildingPortraitPath(factions[player], kind)
      let portrait = if kind == GoldMineBuilding: readImage(path)
        else: readGrassBuildingPortrait(path, grass)
      if not builder.addImage(buildingPortraitSlotKey(player, kind), portrait):
        raise newException(
          GraphicsError,
          "the UI atlas is too small for building portraits"
        )
      if kind == TowerBuilding:
        builder.addTowerUpgradePortraits(player, factions[player], grass)

proc tileCentreXZ(tile: Tile2): Vec2 =
  ## Converts a tile coordinate to the world-space centre of that tile.
  vec2(float32(tile.x) - mapHalf() + 0.5'f32,
       float32(tile.y) - mapHalf() + 0.5'f32)

proc unitWorldPoint(unit: Unit): Vec3 =
  ## Converts a tile-space body into a render position.
  let
    x = toFloat32(unit.body.pos.x) - mapHalf()
    z = toFloat32(unit.body.pos.y) - mapHalf()
  vec3(x, surfaceHeight(x, z), z)

proc unitYaw(unit: Unit): float32 =
  ## Turns body facing into the renderer's yaw convention.
  let dir = direction(unit.body.facing)
  arctan2(toFloat32(dir.x), toFloat32(dir.y))

proc renderPoint(unit: Unit): Vec3 =
  ## Interpolates one unit between the latest simulation snapshots.
  let work = run.world.constructionPresentation(unit)
  if work.active:
    let x = work.tilePoint.x - mapHalf()
    let z = work.tilePoint.y - mapHalf()
    return vec3(x, surfaceHeight(x, z) + work.floorLift, z)
  let current = unitWorldPoint(unit)
  if not interpolateVisuals:
    return current
  mix(
    previousUnitPositions.getOrDefault(unit.id, current),
    current,
    frameAlpha
  )

proc unitSelectionCentre(unit: Unit): Vec3 =
  renderPoint(unit) + vec3(0, UnitHeights[unit.kind] * 0.5'f32, 0)

proc renderMountedSample(unit: Unit): MountedSample =
  ## Keeps a captured attack coherent even when its victim dies or retargets.
  if unit.kind notin {KnightUnit, CatapultUnit} or
      unit.animation in {DeathAnimation, VictoryAnimation}:
    return
  let index = mountedBattles.findMountedAttack(unit.id)
  if index >= 0:
    let attack = mountedBattles.attacks[index]
    result = attack.mountedSample(attack.mountedAge(run.world.tick, frameAlpha))
    if result.active:
      return
  if unit.animation in {AttackAnimation, AttackAlternateAnimation}:
    # A restored replay has no captured cosmetic event; never invent a shot.
    result = MountedSample(active: true, clip: "Idle_Loop",
      time: float32(unit.animationTicks) / float32(TickRate))

proc renderFacing(unit: Unit): float32 =
  ## Holds committed aim until release, then blends back to the moving heading.
  let work = run.world.constructionPresentation(unit)
  if work.active:
    return work.yaw
  let current = unitYaw(unit)
  result = current
  if interpolateVisuals:
    let previous = previousUnitFacings.getOrDefault(unit.id, current)
    result = previous + shortestTurn(previous, current) * frameAlpha
  let attackIndex = mountedBattles.findMountedAttack(unit.id)
  if attackIndex >= 0 and unit.hp > 0 and unit.kind == KnightUnit:
    let
      attack = mountedBattles.attacks[attackIndex]
      age = attack.mountedAge(run.world.tick, frameAlpha)
    if attack.mountedSample(age).active:
      result = attack.mountedFacing(age, result, unit.animation == RunAnimation)

proc renderAnimation(unit: Unit): AnimationSlot =
  ## Stops running at match end while preserving work and combat poses.
  if run.world.over and unit.animation == RunAnimation:
    return IdleAnimation
  let work = run.world.constructionPresentation(unit)
  if work.active: work.animation else: unit.animation

proc captureUnitPoses() =
  ## Remembers mobile poses before one authoritative tick.
  previousUnitPositions.clear()
  previousUnitFacings.clear()
  for unit in run.world.units:
    # Interior bodies retain their entrance pose but may exit anywhere on
    # the perimeter. No visible previous pose exists across that teleport;
    # renderPoint/renderFacing fall back to the new pose for the exit tick.
    if unit.state.isInsideBuilding: continue
    previousUnitPositions[unit.id] = unitWorldPoint(unit)
    previousUnitFacings[unit.id] = unitYaw(unit)

proc recordUnitTracks() =
  groundTracks.expire(run.world.tick)
  for id in previousUnitPositions.keys:
    if not run.world.hasUnit(id):
      groundTracks.forget(id)
  for unit in run.world.units:
    if unit.state.isInsideBuilding:
      groundTracks.forget(unit.id)
      continue
    if unit.animation != RunAnimation or unit.id notin previousUnitPositions:
      continue
    let
      first = previousUnitPositions[unit.id]
      last = unitWorldPoint(unit)
      stride = unitRunStrides[unit.owner][unit.kind]
    groundTracks.recordTravel(unit.id, unit.kind, vec2(first.x, first.z),
      vec2(last.x, last.z), stride, run.world.tick)

proc advanceUnitGaits() =
  ## Records actual travel once per tick, shared by every render pass.
  var expired: seq[int32]
  for id in unitGaits.keys:
    if not run.world.hasUnit(id):
      expired.add id
  for id in expired:
    unitGaits.del(id)
  for unit in run.world.units:
    var distance = 0.0'f
    if renderAnimation(unit) == RunAnimation and
        not unit.state.isInsideBuilding and
        unit.id in previousUnitPositions:
      let delta = unitWorldPoint(unit) - previousUnitPositions[unit.id]
      distance = length(vec2(delta.x, delta.z))
    let stride =
      if unit.owner >= 0 and unit.owner < unitRunStrides.len:
        unitRunStrides[unit.owner][unit.kind]
      else:
        1.0'f
    unitGaits.mgetOrPut(unit.id, Gait()).advanceGait(distance, stride)

proc renderTime(ticks: int32): float32 =
  ## Converts animation ticks into seconds for the clip sampler.
  (float32(ticks) + frameAlpha) / float32(TickRate)

proc renderUnitTime(unit: Unit, model: CharacterModel, clip: int): float32 =
  ## Keeps locomotion on its ground distance and actions on their own clocks.
  let mounted = renderMountedSample(unit)
  if mounted.active:
    return mounted.time
  if renderAnimation(unit) == RunAnimation:
    let alpha = if interpolateVisuals: frameAlpha else: 1.0'f
    return unitGaits.getOrDefault(unit.id).gaitTime(
      model.clipDuration(clip), alpha)
  result = renderTime(unit.animationTicks)
  if unit.state == UnitChopping and unit.animation == AttackAnimation:
    result = unit.woodAnimationTime(result, frameAlpha, model.clipDuration(clip))
  elif unit.animation in {AttackAnimation, AttackAlternateAnimation} and
      (unit.spellReleaseTick > 0 or unit.state in {UnitAttacking, UnitMoving}):
    result = unit.kind.attackClipTime(result, model.clipDuration(clip),
      casting = unit.spellReleaseTick > 0)
  if unit.animation in {DeathAnimation, VictoryAnimation}:
    result = min(result, model.clipDuration(clip))

proc renderUnitModel(unit: Unit, ordinary: CharacterModel): CharacterModel =
  ## Shares cargo outfits and worker axes across world, shadows and outlines.
  let
    pack = carriedPack(unit.kind, unit.hp, unit.carryGold, unit.carryWood)
    axe = unit.woodAxeVisible
  if pack != NoPack and unit.owner >= 0 and unit.owner < resourceModels.len:
    let model = resourceModels[unit.owner][pack][axe]
    if model != nil:
      return model
  if axe and unit.owner >= 0 and
    unit.owner < woodAxeModels.len and woodAxeModels[unit.owner] != nil:
      return woodAxeModels[unit.owner]
  if unit.kind == SoldierUnit and run != nil and run.world != nil and
      unit.owner >= 0 and unit.owner < soldierSwordModels.len:
    let tier = clamp(run.world.researchLevel(unit.owner, TemperedEdges),
      0'i32, MaxResearchLevel)
    if tier > 0 and soldierSwordModels[unit.owner][tier] != nil:
      return soldierSwordModels[unit.owner][tier]
  ordinary

proc renderUnitClip(unit: Unit, model: CharacterModel, ordinary: int): int =
  ## Selects mounted one-shots and preserves the worker's construction clips.
  let mounted = renderMountedSample(unit)
  if mounted.active:
    return model.clipIndex(mounted.clip)
  if unit.woodAxeVisible and unit.state == UnitChopping and
      unit.animation == AttackAnimation:
    model.clipIndex(unit.woodAnimationClip(""))
  else:
    ordinary

proc hasMovingAttack(unit: Unit): bool =
  if unit.kind notin {KnightUnit, CatapultUnit} or renderAnimation(unit) != RunAnimation:
    return false
  let sample = renderMountedSample(unit)
  sample.active and sample.clip != "Idle_Loop"

proc prepareUnitCharacter(scene: CharacterScene, pose: var CharacterPose,
    unit: Unit, model: CharacterModel, clip: int, time: float32,
    movingAttack = unit.hasMovingAttack) =
  ## Retains committed attacks while autochasing or moving after a target dies.
  var runTime = 0.0'f
  if movingAttack:
    let
      runClip = model.clipIndex(unit.kind.unitClip(RunAnimation))
      alpha = if interpolateVisuals: frameAlpha else: 1.0'f
    runTime = unitGaits.getOrDefault(unit.id).gaitTime(
      model.clipDuration(runClip), alpha)
  scene.prepareMountedCharacter(pose, model, unit.kind,
    renderPoint(unit), renderFacing(unit), clip, time, movingAttack, runTime)

proc buildingCentre(structure: Building): Vec3 =
  ## Returns the world centre of a structure's footprint.
  let
    x = structure.origin.x.float32 +
      structure.footprint.width.float32 * 0.5'f - mapHalf()
    z = structure.origin.y.float32 +
      structure.footprint.depth.float32 * 0.5'f - mapHalf()
  vec3(x, surfaceHeight(x, z), z)

proc issueSelectedRepair(player, target: int32, append: bool,
    marks: var ClickMarkSystem): bool =
  if not run.world.queueFeedbackRepair(player, selectedIds, target, append):
    return false
  targetFlash.flashTarget(RepairEntityFlash, target, player)
  playSound(MoveOrderSound)
  marks.emitClickMark(buildingCentre(run.world.buildings[run.world.buildingIndex(target)]))
  true

proc movementMarkerPoint(position: FixedVec2, includeWater = false): Vec3 =
  ## Projects the actual movement destination onto the terrain for feedback.
  let
    x = toFloat32(position.x) - mapHalf()
    z = toFloat32(position.y) - mapHalf()
  vec3(x, surfaceHeight(x, z, includeWater = includeWater), z)

proc initialCameraTarget*(world: World, playerSlot, selectedId: int32): Vec3 =
  ## Frames a human's opening selection once, after terrain is available.
  ## Spectators start at the map centre and retain the action camera.
  if playerSlot > 0:
    let half = world.map.side.float32 / 2
    for unit in world.units:
      if unit.id == selectedId and unit.owner == playerSlot - 1 and
          unit.state != UnitDying and not unit.state.isInsideBuilding:
        let
          x = toFloat32(unit.body.pos.x) - half
          z = toFloat32(unit.body.pos.y) - half
        return vec3(x, surfaceHeight(x, z), z)
    for preferred in [selectedId, NoEntity]:
      for structure in world.buildings:
        if structure.owner != playerSlot - 1 or structure.state == BuildingDying:
          continue
        if (preferred != NoEntity and structure.id == preferred) or
            (preferred == NoEntity and structure.kind == TownHallBuilding):
          let
            x = structure.origin.x.float32 +
              structure.footprint.width.float32 / 2 - half
            z = structure.origin.y.float32 +
              structure.footprint.depth.float32 / 2 - half
          return vec3(x, surfaceHeight(x, z), z)
  vec3(0, surfaceHeight(0, 0), 0)

proc isSelected*(id: int32): bool =
  ## Returns whether one entity belongs to the RTS selection set.
  for candidate in selectedIds:
    if candidate == id:
      return true

proc shownUnit*(unit: Unit): bool =
  ## Returns whether fog of war currently reveals this unit.
  run.world.renderUnitVisible(viewMode, unit)

proc shownBuilding*(structure: Building): bool =
  ## Returns whether fog of war currently reveals this structure.
  run.world.renderBuildingVisible(viewMode, structure)

proc selectableBuilding(id: int32): Building =
  ## Owned blueprints can be inspected without exposing anyone else's orders.
  let index = run.world.buildingIndex(id)
  if index >= 0:
    let structure = run.world.buildings[index]
    if structure.state != BuildingDying and shownBuilding(structure): return structure
  elif options.playerSlot > 0 and not run.replayMode:
    let ghost = run.world.ghostProducer(id)
    if ghost.id != NoEntity and ghost.owner == options.playerSlot - 1: return ghost

iterator selectableProducerGhosts(): Building =
  if options.playerSlot > 0 and not run.replayMode:
    let owner = options.playerSlot - 1
    for marker in run.world.plannedBuildMarkers(owner):
      if marker.owner != owner or marker.buildId == NoEntity: continue
      let ghost = run.world.ghostProducer(marker.buildId)
      if ghost.id != NoEntity: yield ghost

proc selectedEntityOwner(world: World, id: int32): int32 =
  ## Includes owned producer blueprints for selection cancellation only.
  if id.isUnitId: return world.unitOwner(id)
  let structure = world.productionSite(id)
  if structure.id != NoEntity: structure.owner else: -1

when defined(embedViewer):
  var
    embedScrubbing*: bool = false
    embedPendingCommandSeq*: int32 = 0
    embedPresentedCommandSeq*: int32 = 0
    embedRenderTrack*: RenderTrack = nil
    embedRenderFrame*: RenderFrame
    embedRenderFrameActive*: bool = false
    embedRenderFrameSeq*: int32 = 0
    embedLastDrawnRenderFrameSeq*: int32 = -1
    renderFrameTreeWood: seq[int16]
    renderFrameChoppedApplied: int32 = 0
  when defined(embedHooks):
    var embedSeekSliceCount: int32 = 0

  proc applyRenderFrame*(frame: RenderFrame, track: RenderTrack = nil) =
    ## Installs a decoded RenderFrame for zero-simulation presentation.
    embedRenderFrame = frame
    if track != nil and track != embedRenderTrack:
      embedRenderTrack = track
      renderFrameTreeWood.setLen(0)
      placedTreeView = int32.low
    embedRenderFrameActive = true
    inc embedRenderFrameSeq

  proc clearRenderFrame*() =
    ## Returns the embed viewer to ordinary live/world presentation.
    embedRenderFrameActive = false
    embedRenderTrack = nil
    renderFrameTreeWood.setLen(0)
    renderFrameChoppedApplied = 0
    placedTreeView = int32.low
    inc embedRenderFrameSeq

when defined(embedHooks):
  include embed_api
elif defined(embedViewer):
  when defined(emscripten):
    proc emscripten_set_main_loop(
      f: proc() {.cdecl.}, fps: cint, simulateInfiniteLoop: cint
    ) {.importc, header: "<emscripten.h>".}
    proc embedMainLoopStep() {.cdecl.} =
      pollEvents()
  var
    embedForceRebake* = false
    embedPendingLoadedNotify* = false
    embedLastDrawnTick*: int32 = -1
    embedLastDrawnViewMode*: int32 = -1
    embedLastDrawnSize*: IVec2 = ivec2(-1, -1)
    embedLastDrawnCamX*: float32 = 1e9'f32
    embedLastDrawnCamZ*: float32 = 1e9'f32
    embedLastDrawnCamDist*: float32 = -1.0'f32

proc buildGameArt(factions: openArray[Faction]): AtlasBuilder =
  ## Keeps the original artwork and cached world glyphs independent of zoom.
  result = newLvdArt()
  when defined(embedViewer):
    discard factions
  else:
    addHudIcons(result, factions)
    result.addResearchIcons()
    result.addHomeAssets()

proc initializeGraphics*(visible = true) =
  ## Creates one application window without constructing a hidden match.
  if window != nil: return
  let art = buildGameArt(factionOrder(DefaultSeed.int64))
  window = newGameWindow(
    WindowTitle,
    gameWindowSize(options.windowWidth, options.windowHeight),
    options.vsync,
    msaa = msaaDisabled,
    visible = visible and not captureActive()
  )
  sk = newLvdUi(window, art, gameUiScale(window))
  window.onFocusChange = proc() =
    ## Releases confinement immediately when switching to another app.
    window.updateCursorConfinement()
    window.updateKeyboardGrab()
  window.onCloseRequest = proc() =
    ## Restores the pointer before closing the game window.
    releaseCursorConfinement()
    releaseKeyboardGrab()

proc syncRuneInput(window: Window, enabled: bool) =
  ## Changes native text capture when chat gains or releases it.
  if window.runeInputEnabled != enabled:
    window.runeInputEnabled = enabled

proc matchAlreadyEnded(network: NetworkMatch): bool =
  ## True once the match has finished and quitting no longer interrupts active play.
  matchResultsVisible() or
    (run != nil and run.world != nil and run.world.over) or
    (network != nil and (network.finished or network.client == nil or
      network.client.snapshot.phase in {rooms.Ended, Desynced, Lobby}))

proc surrenderPlayer(network: NetworkMatch): int32 =
  ## Finds the live human kingdom even while the transport is reconnecting.
  if run == nil or run.world == nil or run.replayMode or run.historyPlayback or
      run.world.over or matchResultsVisible():
    return -1
  let player = options.playerSlot - 1
  if player < 0 or player >= run.world.players.len or
      run.world.players[player].defeated:
    return -1
  if network != nil:
    if network.client == nil or not network.started or network.finished or
        network.client.snapshot.phase notin {rooms.Playing, rooms.Waiting} or
        network.humanPlayerFor(network.client.participant) != player:
      return -1
    let seat = network.playerSeats[player]
    if seat < 0 or seat >= network.client.snapshot.seats.len or
        network.client.snapshot.seats[seat].owner != network.client.participant or
        network.client.snapshot.seats[seat].kind != HumanSeat:
      return -1
  player

proc canSurrenderMatch(network: NetworkMatch): bool =
  ## Requires a live connection before submitting a network surrender.
  surrenderPlayer(network) >= 0 and (network == nil or
    (network.client.connected and network.client.welcomed and
      not network.client.catchingUp))

proc submitMatchSurrender(network: NetworkMatch): bool =
  ## Queues the confirmed order and resumes delivery through normal ticks.
  if not canSurrenderMatch(network):
    return false
  if network == nil:
    queueSurrender(options.playerSlot - 1)
    transport.playing = true
  else:
    network.game.flushPlayerCommands()
    if not network.game.applySurrender(options.playerSlot - 1):
      return false
    network.flushSubmissions()
    if network.client.snapshot.flag:
      network.client.send(RoomMessage(kind: PauseMatch,
        match: network.client.match, flag: false))
  true

proc drawMatchSurrenderButton(sk: Silky, origin: Vec2,
    network: NetworkMatch): bool =
  ## Shows the surrender entry only for an eligible human kingdom.
  canSurrenderMatch(network) and sk.lobbyButton("Surrender", origin, 464)

proc drawSurrenderConfirmation(sk: Silky, origin: Vec2,
    paused: bool): SurrenderChoice =
  ## Requires a second deliberate click before conceding the kingdom.
  sk.menuLabel("Surrender your kingdom?", origin, 464)
  sk.menuLabel("Your highest-scoring ally inherits your forces.",
    origin + vec2(0, 52), 464)
  sk.menuLabel("With no ally, they join the hostile team.",
    origin + vec2(0, 88), 464)
  if paused:
    sk.menuLabel("The paused match will resume when you surrender.",
      origin + vec2(0, 124), 464)
  if sk.lobbyButton("Cancel", origin + vec2(0, 164), 464):
    return CancelSurrender
  if sk.lobbyButton("Surrender", origin + vec2(0, 220), 464):
    return ConfirmSurrender

proc networkDisconnected(network: NetworkMatch): bool =
  ## True when a networked match cannot currently deliver commands to the relay.
  network != nil and (network.client == nil or not network.client.connected or
    not network.client.welcomed)

proc drawQuitConfirmation(sk: Silky, origin: Vec2, target: MatchQuitTarget,
    surrenders, disconnected: bool): SurrenderChoice =
  let destination = if target == QuitMainMenu: "quit to Main Menu?"
    else: "quit the game?"
  if surrenders and not disconnected:
    sk.menuLabel("Are you sure you want to surrender", origin, 464)
    sk.menuLabel("and " & destination, origin + vec2(0, 36), 464)
  else:
    sk.menuLabel("Are you sure you want to " & destination, origin, 464)
    if surrenders and disconnected:
      sk.menuLabel("Disconnected from match (cannot send surrender).",
        origin + vec2(0, 78), 464)
  if sk.lobbyButton("Cancel", origin + vec2(0, 122), 220):
    return CancelSurrender
  if sk.lobbyButton("Yes", origin + vec2(244, 122), 220):
    return ConfirmSurrender

proc confirmMatchQuit(quit: var MatchQuit, network: NetworkMatch,
    surrenderPending: bool) =
  ## Submits the same command as surrender, while recording where to go after it.
  ## If disconnected from a network match, allows immediate departure without hanging.
  let player = surrenderPlayer(network)
  if player >= 0 and not surrenderPending:
    if canSurrenderMatch(network):
      if not submitMatchSurrender(network):
        return
      quit.player = player
    else:
      quit.player = -1
  else:
    quit.player = player
  quit.confirmed = true

proc quitReady(quit: MatchQuit, network: NetworkMatch): bool =
  ## Keep applying ticks until the departure has been settled by the match,
  ## or leave immediately if the network connection is unavailable.
  quit.confirmed and (quit.player < 0 or surrenderPlayer(network) != quit.player or
    networkDisconnected(network))

proc runGraphics*(network: NetworkMatch = nil,
    connection: Connection = nil,
    hooks = GraphicsHooks(),
    hidden = defined(takeScreenshot),
    autoSaveReplay = false,
    resultsNetwork: NetworkMatch = nil,
    rematchAvailable = false, resultsPlayback = false): bool {.discardable.} =
  ## Owns match resources; the application window survives returning to the main menu.
  let
    captureHidden = hidden or captureActive()
    previousShadowSuppression = sunShadowsSuppressed
    cameraPitch =
      if hooks.cameraPitch > 0: clamp(hooks.cameraPitch, 0.5'f, 1.4'f)
      else: RtsCameraPitch
    saveAutomatically = autoSaveReplay and not captureActive() and
      not defined(backendBench)
  defer: sunShadowsSuppressed = previousShadowSuppression
  initializeGraphics(visible = not captureHidden)
  var
    captureTarget: ScreenshotTarget
    aaTarget: MultisampleTarget
  defer:
    aaTarget.releaseMultisampleTarget()
    captureTarget.releaseScreenshotTarget()
  window.onFrame = nil
  window.onButtonPress = nil
  window.onButtonRelease = nil
  window.onRune = nil
  window.onFocusChange = proc() =
    ## Keeps pointer release active while match resources load.
    window.updateCursorConfinement()
    window.updateKeyboardGrab()
  window.syncRuneInput(false)
  shortcutState.resetShortcut()
  shortcutHeldButtons = {}
  shortcutFrameButtons = {}
  attackPressedButtons = {}
  endShortcutEditing()
  matchExitAction = NoMatchExit
  hudNetwork = network
  hudResultsNetwork = if network != nil: network else: resultsNetwork
  hudCanRematch =
    when defined(embedViewer): false
    else: not run.replayMode or rematchAvailable or hudResultsNetwork != nil
  hudControlGroups.clearControlGroups()
  cameraBookmarks.clearCameraLocations()
  hudControlGroupRequest = -1
  resetControlGroupInput()
  resetHudTooltips()
  resetHumanCommunication()
  when not defined(embedViewer):
    cogentContext = lvdCogentContext
  defer:
    when not defined(embedViewer):
      cogentContext = nil
    stopSounds()
    clearTrainingQueueTargets()
    hudNetwork = nil
    hudResultsNetwork = nil
    hudCanRematch = false
    hudControlGroups.clearControlGroups()
    cameraBookmarks.clearCameraLocations()
    hudControlGroupRequest = -1
    resetControlGroupInput()
    resetHudTooltips()
    resetHumanCommunication()
    window.onFrame = nil
    window.onButtonPress = nil
    window.onButtonRelease = nil
    window.onRune = nil
    window.onFocusChange = proc() =
      ## Preserves focus-based release when returning to the main menu.
      window.updateCursorConfinement()
      window.updateKeyboardGrab()
    window.syncRuneInput(false)
  startGameProfile()
  var
    leaveMatch, quitToMenu: bool
    quit: MatchQuit
    surrenderPending = false
    battleAudio: BattleSounds
    attackAlerts: AttackAlerts
    audioWasActive = false
    matchMenu = HiddenMatchMenu
    preferences = readLvdPreferences(if captureHidden: nil else: window)
    saveError: string
  if hooks.configure != nil:
    hooks.configure(preferences)
  when not defined(emscripten):
    let defaultCloseRequest = window.onCloseRequest
    defer: window.onCloseRequest = defaultCloseRequest

  proc finishDeparture() =
    leaveMatch = true
    when not defined(emscripten):
      if quit.confirmed and quit.target == QuitApplication:
        window.onCloseRequest = defaultCloseRequest
        window.closeRequested = true

  when not defined(emscripten):
    proc confirmApplicationDeparture(): bool =
      if captureHidden or matchAlreadyEnded(network) or
          (network == nil and surrenderPlayer(network) < 0):
        return false
      if not quit.confirmed:
        quit.target = QuitApplication
        matchMenu = ConfirmQuitMenu
        cancelGameplayGestures()
      true

    window.onCloseRequest = proc() =
      if defaultCloseRequest != nil:
        defaultCloseRequest()
      if confirmApplicationDeparture():
        window.closeRequested = false

    when defined(macosx):
      installMatchQuitHandler()
      requestMacMatchQuit = confirmApplicationDeparture
      defer: requestMacMatchQuit = nil

  var session: Recording
  if not run.replayMode:
    session = beginRecording(options.playerSlot.int - 1,
      if network == nil: nil else: network.client)
    if hooks.recording != nil:
      hooks.recording(session)
    when defined(cogent) or defined(agentServer):
      if network == nil: session.markLocalAgents(run)
  defer:
    if run != nil and not run.replayMode and run.recorder != nil:
      session.finish(run.recorder.data, false, encodeReplay)

  when not defined(emscripten):
    var replaySaving: ReplaySaveState

    proc saveToLibrary() =
      ## Writes each recorded state once across manual and automatic saves.
      replaySaving.requestReplaySave()
      let data = recordingData()
      discard replaySaving.saveReplaySnapshot(data, saveStoredReplay, exists = nil)
      saveError = ""
  elif not defined(embedViewer):
    var
      savedTicks = -1
      savedActions = -1
      automaticSaveAttempted: bool

    proc saveToLibrary() =
      let
        ticks = run.recorder.data.hashes.len
        actions = run.recorder.data.actions.len
      if (ticks != savedTicks or actions != savedActions or browserReplaySaveFailed) and
          saveBrowserReplay(recordingData()):
        savedTicks = ticks
        savedActions = actions
        saveError = ""
  preferences.applyPreferences(window, configureDisplay =
    not captureHidden and WindowSizeFlag notin options.specifiedFlags)
  window.updateCursorConfinement(preferences.edgeScrolling)
  window.updateKeyboardGrab()
  let previousBindings = customBindingsEnabled
  customBindingsEnabled = true
  bindingCapture = false
  defer:
    customBindingsEnabled = previousBindings
    bindingCapture = false
  proc attackAlertPlayer(): int32 =
    ## Uses the applied human seat, never a spectator's selected view.
    if run.replayMode or run.historyPlayback:
      return -1
    if network != nil and network.client != nil:
      return int32(network.humanPlayerFor(network.client.participant))
    options.playerSlot - 1

  proc resetMatchState() =
    ## Clears world-specific state while retaining uploaded render resources.
    presentedSize = ivec2(0)
    viewMode = if options.playerSlot > 0: options.playerSlot else: options.viewMode
    stopSounds()
    battleAudio.resetBattleSounds()
    discard battleAudio.observeBattleSounds(run.world, viewMode, enabled = false)
    attackAlerts.resetAttackAlerts()
    attackAlerts.observeAttackAlerts(run.world, attackAlertPlayer(),
      enabled = false)
    primaryId = NoEntity
    cancelGameplayGestures()
    shortcutState.resetShortcut()
    shortcutHeldButtons = {}
    shortcutFrameButtons = {}
    selectedIds.setLen(0)
    buildingTabHeld = false
    hudControlGroups.clearControlGroups()
    cameraBookmarks.clearCameraLocations()
    hudControlGroupRequest = -1
    resetControlGroupInput()
    seekCheckpoints.setLen(0)
    previousUnitPositions.clear()
    previousUnitFacings.clear()
    unitGaits.clear()
    groundTracks.clear()
    mountedBattles.clearMountedCombat()
    buildingDamageTracker.resetBuildingDamage(run.world)
    buildingFireIds.clear()
    buildingFireTime = run.world.tick.float32 / TickRate.float32
    unitPoses.setLen(0)
    terrainVisionTick = int32.low
    terrainVisionMode = int32.low
    pendingBuild = -1
    followSelection = false
    groupCameraScale = 1
    cameraDistance = DefaultCameraDistance
    cameraTarget = vec3(0)
    placedEditCount = 0
    placedTreeView = int32.low
    placedRestoreEpoch = 0
    framesSinceRebake = 0
    when defined(embedViewer):
      renderFrameTreeWood.setLen(0)
      renderFrameChoppedApplied = 0
    frameAlpha = 0
    clearPlayerCommands()
    resetMatchStats()
    targetFlash = TargetFeedback()
    transport = initPlayer(live = not run.replayMode,
      durationTicks = run.maximumTicks, playing = not options.pauseOnStart,
      speed = options.speed,
      repeating = not resultsPlayback and network == nil and
        ((when defined(embedViewer): run.replayMode else: false) or
          (not run.replayMode and options.playerSlot == 0)),
      loopHoldSeconds =
        when defined(embedViewer): 0.0'f32
        else: 5.0'f32)

  var
    assetSeed = 0
    playerFactions: seq[Faction]
    unitModels: seq[array[UnitKind, CharacterModel]]
    unitClips: seq[array[UnitKind, array[AnimationSlot, int]]]
    teamColors: seq[ColorRGBX]
    unitModelCache: UnitModelCache
    splash: Splash
    scene: CharacterScene
    denLizard: CharacterModel
    denIdleClip, denWalkClip: int
    denLizardPoses: seq[CharacterPose]
    stoneRenderer: SiegeStoneRenderer
    catapultRelease = vec3(0)
    attackClickMarks = initClickMarks(orderMarkSettings(attack = true))
    particles = initParticleSystem()
    catapultSplashes: seq[CatapultSplash]
    harvesting: HarvestPresentation
    harvestBars = initWorldBarRenderer()
    currentSight: seq[uint8]
    orderTrailCache: OrderTrailCache
    clickMarks = initClickMarks(orderMarkSettings(attack = false))
    worldShapes = initShapeRenderer()
    rangeGlow = initFxRenderer()
    rangeGlowTime: float32
    displayedRanges: seq[AttackRangeCircle]
    worldBarRenderer = initWorldBarRenderer()
    playerLabels: seq[WorldText]
    mineCountLabels: seq[WorldText]
    worldAtlasSize: int
    damageTrails: DamageTrailTracker
    selectionOutline = initSelectionOutline()
    grove: Grove
    buildingArt: BuildingArt
    scenery: seq[GrovePlacement]

  proc refreshWorldLabels() =
    ## The world shader uses UVs normalized by the current atlas size.
    worldAtlasSize = sk.atlas.size
    mineCountLabels.setLen(0)
    playerLabels = layoutNames(
      sk.atlas.fonts["WorldName"],
      sk.atlas.size,
      run.config.players
    )

  when defined(embedHooks):
    profileBlock "terrain":
      seed = DefaultSeed
      clearProps()
      if not terrainReady:
        installWaters()
        initTerrain(
          NoTrees, GeneratedTerrain, NoRocks, LvdTerrainTiles,
          settings = LvdTerrainAssets
        )
        terrainReady = true
      setTileMaterial(
        RockTile.int, LvdRockSurface, LvdRockSurface, vec3(1), vec3(0.85), 4
      )
      setTileMaterial(
        StoneTile.int, LvdStoneSurface, LvdRockSurface, vec3(1), vec3(0.85), 6
      )
    scene = newCharacterScene(window)
    scene.useToonShading()
    denLizard = loadCharacterModel(LizardDenLizardPath, DenLizardHeight)
    denIdleClip = denLizard.clipIndex("Idle_Loop")
    denWalkClip = denLizard.clipIndex("Walk_Loop")
    denLizard.fitCharacterHeight(DenLizardHeight, denIdleClip)
    setEnvironmentPalette(scene.toon)
    let stone = loadSiegeStone(CatapultModelPath, SpecialUnitScale)
    stoneRenderer = initSiegeStoneRenderer(stone)
  else:
    resetMatchState()
    if network != nil and (options.pauseOnStart or options.speed != 1):
      echo "LvD multiplayer follows the live relay; --play and --speed " &
        "apply to local games and file replays."
    if network != nil and hooks.reload != nil:
      raise newException(GraphicsError, "Cannot replace a network match in place")
    assetSeed = run.mapSeed
    when not defined(embedViewer):
      let
        order = appearanceOrder(run.mapSeed,
          run.world.diplomacy.settings, run.world.players.len)
        builder = buildGameArt(order)
    playerFactions = teamlooks.playerFactions(run.mapSeed,
      run.world.diplomacy.settings, run.world.players.len)
    if options.playerSlot > 0 and not run.replayMode:
      let player = options.playerSlot - 1
      for unit in run.world.units:
        if unit.owner == player and unit.state != UnitDying:
          selectedIds.add unit.id
          primaryId = unit.id
          followSelection = false
          break
    when not defined(embedViewer):
      splash = if captureHidden: Splash() else: startSplash(sk, window)
    profileBlock "terrain":
      seed = run.mapSeed
      clearProps()
      if not terrainReady:
        installWaters()
        initTerrain(
          NoTrees, GeneratedTerrain, NoRocks, LvdTerrainTiles,
          settings = LvdTerrainAssets
        )
        terrainReady = true
      setTileMaterial(
        RockTile.int,
        LvdRockSurface,
        LvdRockSurface,
        vec3(1),
        vec3(0.85),
        4
      )
      setTileMaterial(
        StoneTile.int,
        LvdStoneSurface,
        LvdRockSurface,
        vec3(1),
        vec3(0.85),
        6
      )

    ## Players share the approved CharGen equipment and CC0 animations.
    unitModels = newSeq[array[UnitKind, CharacterModel]](run.world.players.len)
    unitClips = newSeq[array[UnitKind, array[AnimationSlot, int]]](
      run.world.players.len
    )
    teamColors = newSeq[ColorRGBX](run.world.players.len)
    unitRunStrides = newSeq[array[UnitKind, float32]](run.world.players.len)
    woodAxeModels = newSeq[CharacterModel](run.world.players.len)
    soldierSwordModels =
      newSeq[array[1 .. MaxResearchLevel.int, CharacterModel]](run.world.players.len)
    resourceModels = newSeq[array[ResourcePack, array[bool, CharacterModel]]](
      run.world.players.len
    )
    profileBlock "models":
      let
        manifest = readManifest(ChargenLibrary)
        roster = readCharacterRoster(playerFactions)
      for player in 0 ..< run.world.players.len:
        # UI and every summoned body identify their owning faction.
        teamColors[player] = FactionColors[roster.factions[player]]
        for kind in UnitKind:
          let model = unitModelCache.loadUnitModel(
            manifest, roster.players[player][kind.ord], kind
          )
          unitModels[player][kind] = model
          unitRunStrides[player][kind] = model.unitRunStride(kind)
          for slot in AnimationSlot:
            unitClips[player][kind][slot] = model.clipIndex(kind.unitClip(slot))
        woodAxeModels[player] = unitModelCache.loadUnitModel(
          manifest, roster.players[player][PeonUnit.ord], PeonUnit, woodAxe = true
        )
        for tier in 1'i32 .. MaxResearchLevel:
          soldierSwordModels[player][tier] = unitModelCache.loadUnitModel(
            manifest, roster.players[player][SoldierUnit.ord], SoldierUnit,
            swordTier = tier
          )
        for pack in WoodPack .. GoldPack:
          for axe in false .. true:
            resourceModels[player][pack][axe] = unitModelCache.loadBackpackModel(
              manifest,
              roster.players[player][PeonUnit.ord],
              pack,
              woodAxe = axe
            )
    when not defined(embedViewer):
      if not captureHidden:
        drawSplash(sk, window, splash.name)

    scene = newCharacterScene(window)
    scene.useToonShading()
    denLizard = loadCharacterModel(LizardDenLizardPath, DenLizardHeight)
    denIdleClip = denLizard.clipIndex("Idle_Loop")
    denWalkClip = denLizard.clipIndex("Walk_Loop")
    denLizard.fitCharacterHeight(DenLizardHeight, denIdleClip)
    when not defined(embedViewer):
      profileBlock "training portraits":
        builder.addTrainingPortraits(scene, unitModels)
        sk.setAtlas(lvdSources(builder).build(sk.uiScale))
    setEnvironmentPalette(scene.toon)
    let stone = loadSiegeStone(CatapultModelPath, SpecialUnitScale)
    stoneRenderer = initSiegeStoneRenderer(stone)
    catapultRelease = block:
      let
        model = unitModels[0][CatapultUnit]
        root = model.file.root
      root.resetToBase()
      applyClipAt(root.animations[model.clipIndex("Fire")], CatapultReleaseTime)
      root.updateTransforms(model.baseTransform)
      var offset: Vec3
      var found = false
      for node in root.walkNodes:
        if node.name == "Projectile":
          offset = node.mat.pos
          found = true
          break
      doAssert found, "Catapult needs its authored projectile release socket."
      root.resetToBase()
      root.updateTransforms()
      offset
    refreshWorldLabels()
    scenery = grovePlacements(
      run.world.map.treeWood, run.mapSeed, run.world.map.forestRocks, run.world.map.boulders
    )
    profileBlock "props":
      profileBlock "grove models":
        grove = generateGrove(
          run.mapSeed, {LightTree, LightRock}, withStumps = true,
          treeLod = preferences.treeLod.ord
        )
      profileBlock "building models":
        buildingArt = loadBuildingArt(grove, factions = playerFactions)

  proc treeEditCount(): int =
    ## Global and player views have independent timelines of discovered stumps.
    when defined(embedViewer):
      if embedRenderFrameActive and embedRenderTrack != nil:
        return embedRenderTrack.knownChoppedCount(viewMode - 1, embedRenderFrame.tick).int
    run.world.knownTreeEdits(viewMode - 1).len

  when defined(embedViewer):
    proc syncRenderFrameTreeWood() =
      ## Applies monotonic chopped-tree edits onto a scratch array without touching World.
      if embedRenderTrack == nil or run == nil or run.world == nil:
        return
      let base {.cursor.} = run.world.map.treeWood
      if renderFrameTreeWood.len != base.len or placedTreeView != viewMode:
        renderFrameTreeWood = base
        renderFrameChoppedApplied = 0
      let
        events {.cursor.} = embedRenderTrack.knownChoppedTrees(viewMode - 1)
        target = treeEditCount().int32
      while renderFrameChoppedApplied < target:
        let idx = int(events[renderFrameChoppedApplied].tileIdx)
        if idx >= 0 and idx < renderFrameTreeWood.len:
          renderFrameTreeWood[idx] = 0'i16
        inc renderFrameChoppedApplied
      while renderFrameChoppedApplied > target:
        dec renderFrameChoppedApplied
        let idx = int(events[renderFrameChoppedApplied].tileIdx)
        if idx >= 0 and idx < renderFrameTreeWood.len:
          renderFrameTreeWood[idx] = base[idx]

    proc renderFrameMapSide(): int32 =
      if embedRenderTrack != nil and embedRenderTrack.mapSize > 0:
        int32(embedRenderTrack.mapSize)
      else:
        run.world.map.side

    proc renderFrameBuildingCentre(b: RenderBuilding): Vec3 =
      let
        fp = BuildingTable[BuildingKind(min(int(b.kind), BuildingKind.high.ord))].footprint
        x = b.ox.float32 + fp.width.float32 * 0.5'f32 - mapHalf()
        z = b.oy.float32 + fp.depth.float32 * 0.5'f32 - mapHalf()
      vec3(x, surfaceHeight(x, z), z)

    proc renderFrameBuildingVisible(b: RenderBuilding): bool =
      if viewMode == 0 or b.kind == uint8(GoldMineBuilding):
        return true
      let seat = viewMode - 1
      if b.owner != RenderNeutralOwner and int32(b.owner) == seat:
        return true
      if seat < 0 or seat >= embedRenderFrame.sightBits.len:
        return false
      let
        side = int(renderFrameMapSide())
        fp = BuildingTable[BuildingKind(min(int(b.kind), BuildingKind.high.ord))].footprint
      for dy in 0 ..< int(fp.depth):
        for dx in 0 ..< int(fp.width):
          let
            tx = int(b.ox) + dx
            ty = int(b.oy) + dy
          if tx >= 0 and tx < side and ty >= 0 and ty < side:
            if embedRenderFrame.isTileVisible(seat, ty * side + tx):
              return true
      false

    proc renderFrameUnitVisible(u: RenderUnit): bool =
      if (u.flags and RufInsideBuilding) != 0:
        return false
      if viewMode == 0:
        return true
      let seat = viewMode - 1
      if int32(u.owner) == seat:
        return true
      let
        side = int(renderFrameMapSide())
        tx = clamp(int(floor(u.x)), 0, side - 1)
        ty = clamp(int(floor(u.z)), 0, side - 1)
      embedRenderFrame.isTileVisible(seat, ty * side + tx)

    proc renderFrameUnitModel(u: RenderUnit, ordinary: CharacterModel): CharacterModel =
      let
        pack = ResourcePack(min(int(u.carryPack), ResourcePack.high.ord))
        axe = (u.flags and RufWoodAxe) != 0
        owner = int(u.owner)
      if pack != NoPack and owner >= 0 and owner < resourceModels.len:
        let model = resourceModels[owner][pack][axe]
        if model != nil:
          return model
      if axe and owner >= 0 and owner < woodAxeModels.len and
          woodAxeModels[owner] != nil:
        return woodAxeModels[owner]
      ordinary

    proc fillRenderFrameCurrentSight(dest: var seq[uint8]) =
      let
        side = int(renderFrameMapSide())
        cells = side * side
      if dest.len != cells:
        dest.setLen(cells)
      if viewMode == 0:
        for i in 0 ..< cells:
          dest[i] = 255'u8
      else:
        let seat = viewMode - 1
        for i in 0 ..< cells:
          dest[i] = if embedRenderFrame.isTileVisible(seat, i): 255'u8 else: 0'u8

    proc drawRenderFrameSiegeStones(viewProjection: Mat4) =
      for shot in embedRenderFrame.projectiles:
        if shot.kind != uint8(SiegeStone.ord):
          continue
        let
          wx = shot.x - mapHalf()
          wz = shot.z - mapHalf()
          wy = surfaceHeight(wx, wz) + shot.y
          owner = if shot.owner == RenderNeutralOwner: -1'i32 else: int32(shot.owner)
        stoneRenderer.drawStone(
          vec3(wx, wy, wz),
          float32(shot.ageTicks) * 5.0'f32 / TickRate.float32,
          viewProjection,
          clipToSight = viewMode > 0 and owner != viewMode - 1
        )

    proc renderFrameProjectileFlights(): seq[ParticleFlight] =
      for shot in embedRenderFrame.projectiles:
        let
          pKind = ProjectileKind(min(int(shot.kind), ProjectileKind.high.ord))
          fKind =
            case pKind
            of UnitArrow, TowerArrow: ArrowWake
            of MagicShot: MagicBolt
            of FireShot, CannonShell: Fireball
            of SiegeStone: SiegeFireTrail
          wx = shot.x - mapHalf()
          wz = shot.z - mapHalf()
          wy = surfaceHeight(wx, wz) + shot.y
          pos = vec3(wx, wy, wz)
          vel = vec3(shot.vx, shot.vy, shot.vz)
          owner = if shot.owner == RenderNeutralOwner: -1'i32 else: int32(shot.owner)
        result.add ParticleFlight(
          kind: fKind,
          owner: owner,
          origin: pos - vel * 1.5'f32,
          target: pos + vel * 0.5'f32,
          elapsed: 1.5'f32 / TickRate.float32,
          duration: 2.0'f32 / TickRate.float32,
          seed: cast[uint32](shot.id)
        )

    proc drawRenderFrameWorldBars(
        viewProjection: Mat4,
        cameraRight, cameraUp: Vec3,
        dt: float32
    ) =
      damageTrails.beginFrame()
      worldBarRenderer.clear()
      for u in embedRenderFrame.units:
        if not renderFrameUnitVisible(u) or (u.flags and RufDying) != 0 or u.hp == 0:
          continue
        let
          uKind = UnitKind(min(int(u.kind), UnitKind.high.ord))
          owner = int(u.owner)
          wx = u.x - mapHalf()
          wz = u.z - mapHalf()
          anchor = vec3(wx, surfaceHeight(wx, wz) + UnitHeights[uKind] + 0.32'f32, wz)
          width = 0.82'f32 + UnitHeights[uKind] * 0.18'f32
          health = u.hp.float32
          maximum = max(u.maxHp.float32, 1.0'f32)
          delayed = damageTrails.delayedValue(u.id, health, maximum, dt)
          barColor =
            if owner >= 0 and owner < teamColors.len: teamColors[owner]
            else: rgbx(220, 220, 220, 255)
          bars = [WorldResourceBar(
            value: health,
            maximum: maximum,
            delayedValue: delayed,
            height: 0.1'f32,
            color: barColor,
            showDamageTrail: true
          ), WorldResourceBar(
            value: u.mana.float32,
            maximum: max(maxMana(uKind).float32, 1.0'f32),
            height: 0.07'f32,
            color: rgbx(90, 140, 240, 255)
          )]
        if maxMana(uKind) > 0:
          worldBarRenderer.addResourceBars(anchor, width, bars)
        else:
          worldBarRenderer.addResourceBars(anchor, width, bars.toOpenArray(0, 0))
      for b in embedRenderFrame.buildings:
        let
          bKind = BuildingKind(min(int(b.kind), BuildingKind.high.ord))
          bState = BuildingState(min(int(b.state), BuildingState.high.ord))
          owner = if b.owner == RenderNeutralOwner: -1'i32 else: int32(b.owner)
        if not renderFrameBuildingVisible(b) or bState == BuildingDying or
            b.hp == 0 or bKind == GoldMineBuilding:
          continue
        let
          centre = renderFrameBuildingCentre(b)
          fp = BuildingTable[bKind].footprint
          bSize =
            if bState == BuildingUnderConstruction:
              buildingArt.sizes[bKind] * 0.6'f32
            else:
              buildingArt.sizes[bKind]
          anchor = centre + vec3(0, bSize.y + 0.4'f32, 0)
        if b.hp < b.maxHp or b.progress > 0:
          let width = clamp(max(fp.width, fp.depth).float32 * 0.65'f, 1.8'f, 3.0'f)
          var bars: array[2, WorldResourceBar]
          var count = 0
          if b.hp < b.maxHp:
            let
              health = b.hp.float32
              maximum = max(b.maxHp.float32, 1.0'f32)
              delayed = damageTrails.delayedValue(b.id, health, maximum, dt)
            bars[count] = WorldResourceBar(
              value: health,
              maximum: maximum,
              delayedValue: delayed,
              height: 0.15'f32,
              color: healthColor(health, maximum),
              showDamageTrail: true
            )
            inc count
          if b.progress > 0:
            bars[count] = WorldResourceBar(
              value: b.progress.float32,
              maximum: 255.0'f32,
              height: 0.10'f32,
              color: ConstructionBarColor
            )
            inc count
          worldBarRenderer.addResourceBars(anchor, width, bars.toOpenArray(0, count - 1))
        if bKind == TownHallBuilding and owner >= 0 and owner < playerLabels.len:
          worldBarRenderer.addText(playerLabels[owner], anchor + cameraUp * 0.14'f32)
      damageTrails.finishFrame()
      worldBarRenderer.draw(
        viewProjection,
        cameraRight,
        cameraUp,
        sk.atlasTexture()
      )

  proc placeSceneProps() {.measure.} =
    ## Submits scenery placements (trees, stumps, rocks) while keeping buildings immediate.
    clearProps()
    when defined(embedViewer):
      if embedRenderFrameActive and embedRenderTrack != nil:
        syncRenderFrameTreeWood()
        grove.plantGrove(scenery, renderFrameTreeWood)
        return
    grove.plantGrove(scenery, run.world.renderTreeWood(viewMode))

  proc drawWorldBuildings(viewProjection: Mat4) {.measure.} =
    ## Draws visible buildings immediately via cached prop VAOs with zero VBO rebuilds.
    const BuildingCullRadius = 4.5'f32
    let frustum = extractFrustumPlanes(viewProjection)
    when defined(embedViewer):
      if embedRenderFrameActive:
        for b in embedRenderFrame.buildings:
          if not renderFrameBuildingVisible(b):
            continue
          let centre = renderFrameBuildingCentre(b)
          if not frustumIntersectsSphere(frustum, centre, BuildingCullRadius):
            continue
          let
            kind = BuildingKind(min(int(b.kind), BuildingKind.high.ord))
            state = BuildingState(min(int(b.state), BuildingState.high.ord))
            stage = ConstructionStage(min(int(b.stage), ConstructionStage.high.ord))
            upgrade = TowerUpgrade(min(int(b.upgrade), TowerUpgrade.high.ord))
            owner = if b.owner == RenderNeutralOwner: -1'i32 else: int32(b.owner)
          for part in buildingArt.buildingParts(
            kind, centre, state, stage, owner, upgrade
          ):
            part.pack.drawProp(
              part.name, part.position, part.rotation, part.scale, viewProjection
            )
        return
    for structure in run.world.buildings:
      if not shownBuilding(structure):
        continue
      let centre = buildingCentre(structure)
      if not frustumIntersectsSphere(frustum, centre, 4.5'f32):
        continue
      for part in buildingArt.buildingParts(
        structure, centre
      ):
        part.pack.drawProp(
          part.name, part.position, part.rotation, part.scale, viewProjection
        )

  proc drawWorldBuildingsSunDepth() {.measure.} =
    ## Shadow-depth twin of drawWorldBuildings; zero VBO rebuilds on construction/scrubbing.
    const BuildingCullRadius = 4.5'f32
    let frustum = extractFrustumPlanes(sunDepthPassMvp())
    when defined(embedViewer):
      if embedRenderFrameActive:
        for b in embedRenderFrame.buildings:
          if not renderFrameBuildingVisible(b):
            continue
          let centre = renderFrameBuildingCentre(b)
          if not frustumIntersectsSphere(frustum, centre, BuildingCullRadius):
            continue
          let
            kind = BuildingKind(min(int(b.kind), BuildingKind.high.ord))
            state = BuildingState(min(int(b.state), BuildingState.high.ord))
            stage = ConstructionStage(min(int(b.stage), ConstructionStage.high.ord))
            upgrade = TowerUpgrade(min(int(b.upgrade), TowerUpgrade.high.ord))
            owner = if b.owner == RenderNeutralOwner: -1'i32 else: int32(b.owner)
          for part in buildingArt.buildingParts(
            kind, centre, state, stage, owner, upgrade
          ):
            part.pack.drawPropSunDepth(
              part.name, part.position, part.rotation, part.scale
            )
        return
    for structure in run.world.buildings:
      if not shownBuilding(structure):
        continue
      let centre = buildingCentre(structure)
      if not frustumIntersectsSphere(frustum, centre, 4.5'f32):
        continue
      for part in buildingArt.buildingParts(
        structure, centre
      ):
        part.pack.drawPropSunDepth(
          part.name, part.position, part.rotation, part.scale
        )

  var
    waterBodies: seq[WaterBody]
    shoreFieldsDirty: bool

  proc prepareWaterEffects() =
    if not waterReady:
      initWaters()
      waterReady = true
    if shoreFieldsDirty:
      buildShoreFields()
      shoreFieldsDirty = false

  proc rebakeScene(initial = false) =
    ## Keeps the static terrain VBO resident after initial bake; timeline movement
    ## and tree chops only refresh changed scenery chunks via bakeProps().
    placeSceneProps()
    if initial:
      # Rendering never recomputes authoritative movement walkability.
      bakeTerrain(
        rebuildWalkability = false,
        retainEdges = showTiles
      )
      waterBodies.setLen(0)
      for i, layer in run.world.map.terrain:
        if not layer.water: continue
        var params = DefaultWaterParams
        params.color = vec3(0.13'f, 0.39, 0.46)
        params.colorStrength = 0.56
        params.waveHeight = 0.10
        params.waveScale = 0.42
        params.refraction = 0.014
        params.foamDistance = 0.45
        params.foamOpacity = 0.52
        params.foamColor = vec3(0.78'f, 0.88, 0.85)
        params.fadeDistance = 0.35
        waterBodies.add WaterBody(layer: i, params: params)
      shoreFieldsDirty = waterBodies.len > 0
      if shoreFieldsDirty and not preferences.simpleWater:
        prepareWaterEffects()
      edgesDirty = showTiles
    else:
      bakeProps()
      edgesDirty = true
    placedEditCount = treeEditCount()
    placedTreeView = viewMode
    placedRestoreEpoch = run.world.restoreEpoch
    sceneDirty = false
    when defined(embedViewer):
      embedForceRebake = false
    framesSinceRebake = 0

  when not defined(embedHooks):
    profileBlock "bake":
      rebakeScene(initial = true)

  proc liveWalkable(layer, x, z: int): bool {.nimcall.} =
    ## The optional movement grid must not expose edits in fog.
    layer == 0 and run.world.knownTileOpen(viewMode - 1, int32(x), int32(z))
  when not defined(embedHooks):
    cameraTarget = initialCameraTarget(run.world,
      if run.replayMode: 0'i32 else: options.playerSlot, primaryId)
  var
    viewingDt = 0.0'f
    viewingSeeking = false
    actionCam = initActionCam(
      subjectMode = true,
      defaultDistance = DefaultCameraDistance,
      minDistance = 40,
      maxDistance = 240,
      tight = 0.4,
      followRate = 1.0,
      zoomRate = 0.7,
      holdSeconds = 2.8,
      mapSpan = (when defined(embedHooks): 180.0'f else: mapHalf() * 2),
      closeScale = 0.5
    )

  ## Replay scaffolding

  when not defined(embedHooks):
    seekCheckpoints.captureSeekCheckpoint(run)

  proc captureCheckpoint() =
    ## Retains bounded seek history without changing the simulation tape.
    seekCheckpoints.captureSeekCheckpoint(run)

  proc restoreTo(target: int32) =
    ## Reloads the last checkpoint at or before a tick, then resimulates.
    stopSounds()
    battleAudio.resetBattleSounds()
    attackAlerts.resetAttackAlerts()
    let wanted = clamp(target, 0'i32, transport.timelineEnd)
    let trackStart = max(0'i32, wanted - TrackLifetimeTicks - 1)
    let slot = seekCheckpoints.seekCheckpointIndex(trackStart)
    restoreWorldKeepingMap(run.world, seekCheckpoints[slot].world)
    if run.recorder != nil:
      run.replayPlayer.data = run.recorder.data
    run.replayPlayer.syncCursor(uint32(run.world.tick))
    run.hashCheck = seekCheckpoints[slot].hashCheck
    run.historyPlayback = true
    previousUnitPositions.clear()
    previousUnitFacings.clear()
    unitGaits.clear()
    groundTracks.clear()
    mountedBattles.clearMountedCombat()
    sceneDirty = true
    particles.clearParticles()
    catapultSplashes.setLen(0)
    harvesting.clearHarvest()
    terrainVisionTick = -1
    terrainVisionMode = -1
    if wanted - run.world.tick < CatapultSplashTicks:
      catapultSplashes.recordCatapultSplashes(run.world)
    while run.world.tick < wanted:
      let track = run.world.tick >= trackStart
      if track: captureUnitPoses()
      advanceGame()
      if track: recordUnitTracks()
      if wanted - run.world.tick < CatapultSplashTicks:
        catapultSplashes.recordCatapultSplashes(run.world)
      if network == nil: captureCheckpoint()
    buildingDamageTracker.resetBuildingDamage(run.world)
    buildingFireIds.clear()
    buildingFireTime = run.world.tick.float32 / TickRate.float32
    discard battleAudio.observeBattleSounds(run.world, viewMode, enabled = false)
    attackAlerts.observeAttackAlerts(run.world, attackAlertPlayer(),
      enabled = false)

  ## Camera and input

  proc selectionTarget(id: int32): SelectionTarget =
    ## Keeps selection focus valid while an owned worker is inside a building.
    if id.isUnitId and run.world.hasUnit(id):
      let unit = run.world.units[run.world.unitIndex(id)]
      if run.world.selectedUnitVisible(viewMode, unit):
        return SelectionTarget(found: true, position: renderPoint(unit))
    elif id.isBuildingId:
      let structure = selectableBuilding(id)
      if structure.id != NoEntity:
        return SelectionTarget(
          found: true,
          position: buildingCentre(structure)
        )

  proc selectedCount(): int =
    ## Returns the number of valid selected entities.
    for id in selectedIds:
      if selectionTarget(id).found:
        inc result

  proc playerMode(): bool =
    ## Returns whether this client issues orders for one side.
    options.playerSlot > 0 and not run.replayMode

  if playerMode():
    actionCam.takeManual()

  proc selectEntity(id: int32, additive = false) =
    ## Selects or toggles one entity. Spectator mode follows the selection.
    defer: checkAttackSelection()
    if not selectionTarget(id).found:
      return
    playSound(SelectSound)
    if not additive:
      selectedIds.setLen(0)
    elif isSelected(id) and selectedIds.len > 1:
      for i in 0 ..< selectedIds.len:
        if selectedIds[i] == id:
          selectedIds.delete(i)
          break
      if primaryId == id or not (primaryId.isBuildingId and id.isBuildingId):
        primaryId = selectedIds[0]
      if not playerMode():
        followSelection = true
      actionCam.takeManual()
      return
    if not isSelected(id):
      selectedIds.add id
    if not (additive and primaryId.isBuildingId and id.isBuildingId):
      primaryId = id
    if not playerMode():
      followSelection = true
    actionCam.takeManual()
    if selectedIds.len > 1:
      groupCameraScale = 1.0'f32

  proc clearSelection() =
    ## Clears the selection and leaves the camera free-floating.
    defer: checkAttackSelection()
    let hadSelection =
      selectedIds.len > 0 or
      primaryId != NoEntity or
      followSelection
    selectedIds.setLen(0)
    primaryId = NoEntity
    followSelection = false
    if hadSelection:
      actionCam.takeManual()

  proc selectAllUnits() =
    ## Selects all living mobile units for group following.
    defer: checkAttackSelection()
    selectedIds.setLen(0)
    let owner =
      if options.playerSlot > 0 and not run.replayMode:
        options.playerSlot - 1
      else:
        -1'i32
    for unit in run.world.units:
      if unit.state != UnitDying and not unit.state.isInsideBuilding and shownUnit(unit):
        if owner >= 0 and unit.owner != owner:
          continue
        selectedIds.add unit.id
    if selectedIds.len > 0:
      playSound(SelectSound)
      primaryId = selectedIds[0]
      if not playerMode():
        followSelection = true
      actionCam.takeManual()
      groupCameraScale = 1.0'f32

  proc pruneSelection() =
    ## Removes entities that have died or left the selectable world.
    defer: checkAttackSelection()
    var i = selectedIds.high
    while i >= 0:
      if not selectionTarget(selectedIds[i]).found:
        selectedIds.delete(i)
      dec i
    if selectedIds.len == 0:
      primaryId = NoEntity
      followSelection = false
    elif not isSelected(primaryId):
      primaryId = selectedIds[0]

  proc selectedCenter(): Vec3 =
    ## Returns the midpoint of all valid selected entities.
    var count = 0
    for id in selectedIds:
      let target = selectionTarget(id)
      if target.found:
        result += target.position
        inc count
    if count > 0:
      result = result / count.float32

  proc selectedRadius(center: Vec3): float32 =
    ## Returns the largest planar distance from the selection midpoint.
    for id in selectedIds:
      let target = selectionTarget(id)
      if not target.found:
        continue
      let
        x = target.position.x - center.x
        z = target.position.z - center.z
      result = max(result, sqrt(x * x + z * z))

  proc screenPosition(position: Vec3, viewProjection: Mat4): Vec2 =
    ## Projects one world position into window pixel coordinates.
    let clip = viewProjection * vec4(
      position.x,
      position.y,
      position.z,
      1
    )
    if clip.w <= 0:
      return vec2(-10000)
    let normalized = vec2(clip.x / clip.w, clip.y / clip.w)
    vec2(
      (normalized.x * 0.5'f32 + 0.5'f32) * window.viewSize.x.float32,
      (0.5'f32 - normalized.y * 0.5'f32) * window.viewSize.y.float32
    )

  proc mineCountLabel(count: int32): WorldText =
    ## Caches world-space numeric badges for active gold mine worker counts.
    if count <= 0:
      return
    let idx = int(count)
    if idx >= mineCountLabels.len:
      mineCountLabels.setLen(idx + 1)
    if mineCountLabels[idx].glyphs.len == 0:
      mineCountLabels[idx] = layoutText(
        sk.atlas.fonts["WorldName"],
        sk.atlas.size,
        $count,
        height = 0.36'f32
      )
    mineCountLabels[idx]

  proc addMineWorkerCounts(viewProjection: Mat4, cameraUp: Vec3) =
    ## Shows how many of the viewer's workers are actively mining each gold deposit.
    let
      frustum = extractFrustumPlanes(viewProjection)
      owner =
        if playerMode(): options.playerSlot - 1
        elif viewMode > 0: viewMode - 1
        else: -1'i32
    for structure in run.world.buildings:
      if structure.kind != GoldMineBuilding or structure.hp <= 0 or
          structure.state == BuildingDying or not shownBuilding(structure):
        continue
      let count = run.world.mineWorkerCount(structure.id, owner)
      if count <= 0:
        continue
      let centre = buildingCentre(structure)
      if not frustumIntersectsSphere(frustum, centre, 4.5'f32):
        continue
      let anchor = buildingArt.buildingStatusAnchor(structure,
        centre, viewProjection, cameraUp) + cameraUp * 0.14'f32
      worldBarRenderer.addText(
        mineCountLabel(count),
        anchor,
        color = rgbx(255, 224, 110, 255)
      )

  proc addPlayerNames(viewProjection: Mat4, cameraUp: Vec3) =
    ## Labels each visible living town hall with its owner's name.
    for structure in run.world.buildings:
      if structure.kind != TownHallBuilding or structure.hp <= 0 or
        structure.owner < 0 or structure.owner >= run.config.players.len or
        not shownBuilding(structure):
          continue
      let anchor = buildingArt.buildingStatusAnchor(structure,
        buildingCentre(structure), viewProjection, cameraUp) + cameraUp * 0.14'f
      worldBarRenderer.addText(
        playerLabels[structure.owner],
        anchor
      )

  proc pickEntity(viewProjection: Mat4, point = window.mousePos.vec2,
      footprintId: int32 = NoEntity, selectGhosts = false): int32 =
    ## Orders give the clicked building footprint priority over overlapping units.
    if footprintId != NoEntity: return footprintId
    var bestDistance = 28.0'f32
    template consider(id: int32, centre: Vec3) =
      block:
        let distance = (screenPosition(centre, viewProjection) - point).length
        if distance < bestDistance:
          bestDistance = distance
          result = id
    for unit in run.world.units:
      if unit.state == UnitDying or unit.state.isInsideBuilding or
          not shownUnit(unit):
        continue
      consider(unit.id, unitSelectionCentre(unit))
    if result == NoEntity:
      let (origin, direction) = mouseRay(
        point, window.viewSize.vec2, viewProjection
      )
      var nearest = float32.high
      template considerPart(id: int32, part: BuildingPart) =
        block:
          let distance = part.pack.pickProp(
            part.name, origin, direction, part.position,
            part.rotation, part.scale
          )
          if distance > 0 and distance < nearest:
            nearest = distance
            result = id
      for structure in run.world.buildings:
        if structure.state == BuildingDying or not shownBuilding(structure):
          continue
        for part in buildingArt.buildingParts(
          structure, buildingCentre(structure)
        ):
          considerPart(structure.id, part)
      if selectGhosts:
        for ghost in selectableProducerGhosts():
          let part = buildingArt.completedBuildingPart(ghost.kind,
            buildingCentre(ghost), ghost.owner)
          considerPart(ghost.id, part)
      if result != NoEntity:
        return
    for structure in run.world.buildings:
      if structure.state == BuildingDying or
          not shownBuilding(structure):
        continue
      consider(structure.id, buildingCentre(structure) + vec3(0, 1.4'f32, 0))
      for y in 0'i32 ..< structure.footprint.depth:
        for x in 0'i32 ..< structure.footprint.width:
          let
            tileX = int32(structure.origin.x) + x
            tileY = int32(structure.origin.y) + y
            world = tileCentreXZ(tile2(tileX, tileY))
          consider(
            structure.id,
            vec3(world.x, surfaceHeight(world.x, world.y) + 0.6'f32, world.y)
          )

  proc pickSelectionEntity(viewProjection: Mat4, point = window.mousePos.vec2): int32 =
    ## Keeps direct hits, then finds the closest visible entity within two tiles.
    result = pickEntity(viewProjection, point, selectGhosts = true)
    if result != NoEntity:
      if run.world.hasUnit(result):
        if run.world.units[run.world.unitIndex(result)].hp > 0: return
      elif selectableBuilding(result).hp > 0: return
      result = NoEntity
    let ground = pickGroundPoint(point, window.viewSize.vec2,
      viewProjection, cameraTarget.y)
    var bestDistance = SelectionReach * SelectionReach
    template consider(id: int32, candidateX, candidateZ: float32) =
      block:
        let
          dx = candidateX - ground.x
          dz = candidateZ - ground.z
          distance = dx * dx + dz * dz
        if distance <= bestDistance and
            (result == NoEntity or distance < bestDistance or id < result):
          bestDistance = distance
          result = id
    for unit in run.world.units:
      if unit.hp <= 0 or unit.state == UnitDying or unit.state.isInsideBuilding or
          not shownUnit(unit):
        continue
      let position = renderPoint(unit)
      consider(unit.id, position.x, position.z)
    template considerFootprint(structure: Building) =
      let
        left = structure.origin.x.float32 - mapHalf()
        top = structure.origin.y.float32 - mapHalf()
        x = clamp(ground.x, left, left + structure.footprint.width.float32)
        z = clamp(ground.z, top, top + structure.footprint.depth.float32)
      consider(structure.id, x, z)
    for structure in run.world.buildings:
      if structure.hp <= 0 or structure.state == BuildingDying or
          not shownBuilding(structure):
        continue
      considerFootprint(structure)
    for ghost in selectableProducerGhosts():
      considerFootprint(ghost)

  proc structureAtTile(x, y: int32): int32 =
    ## Standing structure whose footprint contains this tile.
    result = NoEntity
    if not run.world.map.inGrid(x, y):
      return
    for structure in run.world.buildings:
      if structure.state == BuildingDying or
          not shownBuilding(structure):
        continue
      if covers(structure.origin, structure.footprint, x, y):
        return structure.id

  proc insideBox(point, origin, size: Vec2): bool =
    ## Returns whether a screen point lies inside a drag rectangle.
    point.x >= origin.x and
      point.y >= origin.y and
      point.x <= origin.x + size.x and
      point.y <= origin.y + size.y

  proc boxedUnits(viewProjection: Mat4, press, current: Vec2): seq[int32] =
    ## Returns boxed units, or boxed buildings when no selectable units are inside.
    let
      origin = vec2(min(press.x, current.x), min(press.y, current.y))
      size = vec2(abs(current.x - press.x), abs(current.y - press.y))
      ownerFilter =
        if playerMode(): options.playerSlot - 1
        elif viewMode == 0: -1'i32
        else: viewMode - 1
    for unit in run.world.units:
      if unit.state == UnitDying or unit.state.isInsideBuilding:
        continue
      if ownerFilter >= 0 and unit.owner != ownerFilter:
        continue
      if not shownUnit(unit):
        continue
      let point = screenPosition(unitSelectionCentre(unit), viewProjection)
      if insideBox(point, origin, size):
        result.add unit.id
    if result.len > 0:
      return
    for structure in run.world.buildings:
      if structure.hp <= 0 or structure.state == BuildingDying or
          (ownerFilter >= 0 and structure.owner != ownerFilter) or
          not shownBuilding(structure):
        continue
      let point = screenPosition(buildingArt.buildingSelectionCentre(structure,
        buildingCentre(structure)), viewProjection)
      if insideBox(point, origin, size): result.add structure.id
    for ghost in selectableProducerGhosts():
      if insideBox(screenPosition(buildingCentre(ghost), viewProjection), origin, size):
        result.add ghost.id

  proc selectBox(ids: seq[int32], additive: bool) =
    ## Replaces or extends the selection with boxed units.
    defer: checkAttackSelection()
    if ids.len == 0:
      if not additive:
        clearSelection()
      return
    playSound(SelectSound)
    if not additive:
      selectedIds.setLen(0)
    for id in ids:
      if not isSelected(id):
        selectedIds.add id
    if not (additive and primaryId.isBuildingId and ids[0].isBuildingId):
      primaryId = ids[0]
    if not playerMode():
      followSelection = true
    actionCam.takeManual()
    if selectedIds.len > 1:
      groupCameraScale = 1.0'f32

  proc feedLvdActions(observeTick = false) =
    ## Refreshes real subjects and observes every simulated tick.
    if not actionCam.enabled:
      return
    var subjects: seq[Subject]
    for unit in run.world.units:
      subjects.add Subject(
        id: unit.id, owner: unit.owner, position: renderPoint(unit),
        height: 0.9, radius: 1.5, visible: shownUnit(unit) and not unit.state.isInsideBuilding,
        alive: unit.hp > 0 and unit.state != UnitDying,
        hp: unit.hp, maxHp: unitOf(unit.owner, unit.kind).hp,
        complete: true, participant: unit.targetId,
        fighting: unit.state == UnitAttacking, activity: unit.cooldown,
        progress: int32(unit.state), gold: unit.carryGold + unit.carryWood,
        idleScore: (if unit.state == UnitIdle: 8.0'f else: 22.0'f),
        combatScore: 90
      )
    for building in run.world.buildings:
      subjects.add Subject(
        id: building.id, owner: building.owner,
        position: buildingCentre(building), height: 2,
        radius: float32(max(building.footprint.width,
          building.footprint.depth)) * 0.7'f, visible: shownBuilding(building),
        alive: building.hp > 0 and building.state != BuildingDying,
        hp: building.hp, maxHp: building.maxHp,
        complete: building.state == BuildingComplete,
        progress: building.queueLength,
        idleScore: (if building.state == BuildingUnderConstruction: 24.0'f
          else: 4.0'f),
        combatScore: (if building.kind == TownHallBuilding: 165.0'f
          else: 105.0'f)
      )
    if observeTick and not viewingSeeking:
      actionCam.director.observe(subjects)
    actionCam.director.refresh(subjects)

  proc updateCamera(dt: float32, focused = window.focused) =
    ## Applies fixed-north RTS pan, zoom, and selection following.
    let
      pressPoint = if hasPrimaryPress: primaryPressPoint else: window.mousePos.vec2
      pressUi = pressPoint / max(sk.uiScale, 0.001'f)
      worldSelectionPress = worldSelectionButtons != {}
    hasPrimaryPress = false
    if refreshPendingBuild(): return
    if not focused:
      shortcutState.resetShortcut()
      shortcutHeldButtons = {}
      shortcutFrameButtons = {}
      attackPressedButtons = {}
      resetControlGroupInput()
      cancelHumanCommunicationInput()
      window.syncRuneInput(false)
    if not focused or matchMenu != HiddenMatchMenu or bindingCapture or
        humanCommunicationBlocksGameplay():
      controlGroupFocusPending = false
      cancelGameplayGestures()
      return
    if mapPingGesture.active or mapPingPointerCaptured: return
    if not worldSelectionPress and window.mousePressed(MouseLeft):
      window.selectSpectatorScore(pressUi, viewMode)
    pruneSelection()
    if controlGroupFocusPending:
      controlGroupFocusPending = false
      let count = selectedCount()
      if count > 0:
        cameraTarget = selectedCenter()
        cameraDistance = if count == 1: DefaultCameraDistance
          else: groupFramingDistance(selectedRadius(cameraTarget))
    if playerMode():
      hudControlGroups.pruneControlGroups(run.world, options.playerSlot - 1)
    if buildCancelClick or
        (playerMode() and window.mousePressed(MouseRight) and
          cancelBuildOnRightClick()):
      return
    # A placement click keeps the menu until the building is accepted.
    if window.mousePressed(MouseLeft) and pendingBuild < 0 and
        not window.mouseOverBuildCommands(pressUi):
      shortcutState.cancelShortcut()
    if not worldSelectionPress and playerMode() and not run.historyPlayback and
        window.buttonPressed[MouseLeft] and
        (window.buttonDown[KeyLeftAlt] or window.buttonDown[KeyRightAlt]):
      let target = mapPingTargetAt(pressPoint)
      if target.valid:
        cancelGameplayGestures()
        pingClickStarted = true
        pendingMapPings.add (target, NeutralPing)
    if window.mousePressed(MouseLeft) and not pingClickStarted:
      attackLeftStarted = not worldSelectionPress and playerMode() and
        (attackMoveArmed or attackGroundArmed or castArmed >= 0) and pendingBuild < 0
    elif not window.mouseDown(MouseLeft) and not window.mouseReleased(MouseLeft):
      attackLeftStarted = false
    if attackLeftStarted or pingClickStarted:
      selectionStarted = false
      minimapPanning = false
    else:
      let minimapMouse = if window.mousePressed(MouseLeft): pressUi else: sk.mousePos
      updateMinimapCamera(
        window, minimapMouse, cameraTarget, minimapPanning, followSelection
      )
    if minimapPanning:
      actionCam.takeManual()
    let overUi = mouseOverUi(window, sk.mousePos)
    if window.buttonPressed[KeyA] and
        window.actionDown(ControlInput):
      cancelAttackModifier()
      selectAllUnits()
    when defined(embedHooks):
      embedUpdateLeftDragPan(overUi, actionCam)
    if window.mousePressed(MouseMiddle) and
        (not overUi or window.keyboardPanPressed()):
      panning = true
    if not window.mouseDown(MouseMiddle):
      panning = false
    let delta = window.mouseDelta.vec2
    if panning:
      followSelection = false
      actionCam.takeManual()
      let
        speed = cameraDistance * 0.0015
      cameraTarget.x -= delta.x * speed
      cameraTarget.z -= delta.y * speed
      cameraTarget.x = clamp(cameraTarget.x, -mapHalf(), mapHalf())
      let halfHeight = run.world.map.height.float32 / 2
      cameraTarget.z = clamp(cameraTarget.z, -halfHeight, halfHeight)
    if not minimapPanning and
        applyRtsPan(
          cameraTarget,
          rtsPanDir(window, preferences.edgeScrolling,
            pointerConfined = window.cursorConfined),
          dt,
          cameraDistance,
          mapHalf()
        ):
      let halfHeight = run.world.map.height.float32 / 2
      cameraTarget.z = clamp(cameraTarget.z, -halfHeight, halfHeight)
      followSelection = false
      actionCam.takeManual()
    if not overUi and window.scrollDelta.y != 0:
      actionCam.takeManual()
      let
        scrollSign = if preferences.invertScroll: -1.0'f32 else: 1.0'f32
        scrollScale = clamp(preferences.scrollStrength, 25, 300).float32 / 100.0'f32
        zoomFactor = pow(0.92'f32, window.scrollDelta.y * scrollSign * scrollScale / 3.0'f32)
      when defined(embedViewer):
        let size = window.viewSize.vec2
        if size.x > 1.0'f32 and size.y > 1.0'f32:
          let
            aspect = size.x / size.y
            projection = perspective(45.0'f32, aspect, 0.1'f32, 1000.0'f32)
            eyeBefore = rtsCameraEye(cameraTarget, cameraDistance, cameraPitch)
            vpBefore = projection * lookAt(eyeBefore, cameraTarget, vec3(0, 1, 0))
            groundBefore = pickGroundPoint(window.mousePos.vec2, size, vpBefore, cameraTarget.y)
          cameraDistance = clamp(cameraDistance * zoomFactor, 8.0'f32, 400.0'f32)
          let
            eyeAfter = rtsCameraEye(cameraTarget, cameraDistance, cameraPitch)
            vpAfter = projection * lookAt(eyeAfter, cameraTarget, vec3(0, 1, 0))
            groundAfter = pickGroundPoint(window.mousePos.vec2, size, vpAfter, cameraTarget.y)
          cameraTarget.x = clamp(cameraTarget.x + (groundBefore.x - groundAfter.x), -mapHalf(), mapHalf())
          let halfHeight = run.world.map.height.float32 / 2
          cameraTarget.z = clamp(cameraTarget.z + (groundBefore.z - groundAfter.z), -halfHeight, halfHeight)
        else:
          cameraDistance = clamp(cameraDistance * zoomFactor, 8.0'f32, 400.0'f32)
      else:
        if followSelection and selectedCount() > 1:
          groupCameraScale = clamp(
            groupCameraScale * zoomFactor,
            0.75'f32,
            3.0'f32
          )
        else:
          cameraDistance = clamp(
            cameraDistance * zoomFactor,
            8.0'f32,
            400.0'f32
          )
    if actionCam.enabled:
      return
    let count = selectedCount()
    if followSelection and count == 1:
      let focus = selectionTarget(selectedIds[0]).position
      cameraTarget = mix(
        cameraTarget,
        focus,
        damping(5.0'f32, dt)
      )
    elif followSelection and count > 1:
      let
        center = selectedCenter()
        distance = groupFramingDistance(selectedRadius(center)) * groupCameraScale
      cameraTarget = mix(
        cameraTarget,
        center,
        damping(4.0'f32, dt)
      )
      cameraDistance = mix(
        cameraDistance,
        distance,
        damping(2.0'f32, dt)
      )
    elif followSelection:
      clearSelection()

  proc updateWorldSelection(viewProjection: Mat4) =
    ## Commit complete gestures in event order. Live motion only draws the box.
    proc centreInView(centre: Vec3): bool =
      let clip = viewProjection * vec4(centre.x, centre.y, centre.z, 1)
      clip.w > 0 and abs(clip.x) <= clip.w and abs(clip.y) <= clip.w and
        abs(clip.z) <= clip.w

    proc unitInView(unit: Unit): bool =
      shownUnit(unit) and centreInView(unitSelectionCentre(unit))

    for gesture in selectionGestures:
      let
        delta = gesture.last - gesture.first
        dragged = delta.length >= SelectionDragPixels
      if repairArmed:
        repairArmed = false
        if not dragged and playerMode():
          let
            ground = pickGroundPoint(gesture.first, window.viewSize.vec2,
              viewProjection, cameraTarget.y)
            tile = groundTile(ground, mapHalf(), run.world.map.side)
            target = pickEntity(viewProjection, gesture.first, structureAtTile(tile[0], tile[1]))
          if issueSelectedRepair(options.playerSlot - 1, target,
              gesture.additive, clickMarks):
            continue
      if dragged:
        let
          ids = boxedUnits(viewProjection, gesture.first, gesture.last)
          clickFallback = gesture.quick or abs(delta.x) < SmallSelectionBoxPixels or
            abs(delta.y) < SmallSelectionBoxPixels
        if ids.len > 0 or not clickFallback:
          selectBox(ids, gesture.additive)
          continue

      let clicked = pickSelectionEntity(viewProjection, gesture.first)
      if gesture.doubleClick and not dragged:
        if run.replayMode and not transport.playing: continue
        let owner =
          if playerMode(): options.playerSlot - 1
          elif viewMode > 0: viewMode - 1
          else: -1'i32
        var ids = run.world.matchingUnitIds(clicked, owner, unitInView)
        if clicked.isBuildingId:
          let source = selectableBuilding(clicked)
          if source.id != NoEntity and (owner < 0 or source.owner == owner):
            for structure in run.world.buildings:
              if structure.kind != source.kind or structure.owner != source.owner or
                  structure.hp <= 0 or structure.state == BuildingDying or
                  not shownBuilding(structure): continue
              if centreInView(buildingArt.buildingSelectionCentre(structure,
                  buildingCentre(structure))):
                ids.add structure.id
            for ghost in selectableProducerGhosts():
              if ghost.kind == source.kind and ghost.owner == source.owner and
                  centreInView(buildingCentre(ghost)):
                ids.add ghost.id
        if ids.len > 0: selectBox(ids, gesture.additive)
      elif clicked != NoEntity:
        selectEntity(clicked, gesture.additive)
      elif not gesture.additive:
        clearSelection()
    selectionGestures.setLen(0)
    lastSelectRelease = false

  proc applyPresentedSelection(focused = window.focused) =
    ## Resolve against the scene the player saw, before any new simulation ticks.
    if selectionGestures.len == 0 or presentedSize.x <= 0 or
        presentedSize != window.viewSize:
      return
    if not focused or matchMenu != HiddenMatchMenu or bindingCapture or
        humanCommunicationBlocksGameplay():
      cancelSelectionGesture()
      return
    updateWorldSelection(presentedProjection)

  proc buildGhostOrigin(viewProjection: Mat4): (int32, int32) =
    ## Snaps the pending footprint so the cursor sits on its centre tile.
    let
      kind = BuildingKind(pendingBuild)
      size = BuildingTable[kind].footprint
      ground = pickGroundPoint(
        window.mousePos.vec2,
        window.viewSize.vec2,
        viewProjection,
        cameraTarget.y
      )
      tile = groundTile(ground, mapHalf(), run.world.map.side)
    (tile[0] - size.width div 2, tile[1] - size.depth div 2)

  proc queuePendingBuild(x, y: int32, append = false) =
    ## Sends the first selected peon to raise the pending structure.
    let id = selectedBuildWorker()
    if id != NoEntity:
      queueBuild(options.playerSlot - 1, id, pendingBuild, x, y, append)
      if not append:
        pendingBuild = -1
        shortcutState.cancelShortcut()
    else:
      discard refreshPendingBuild()

  proc clickTilePoint(x, y: int32, includeWater = false): Vec3 =
    ## Returns the render centre of one map tile.
    let xz = tileCentreXZ(tile2(x, y))
    vec3(xz.x, surfaceHeight(xz.x, xz.y, includeWater), xz.y)

  proc mapPingFlareGround(ping: MapPing): Vec3 =
    clickTilePoint(ping.x, ping.y, includeWater = true) + vec3(0, 0.04'f, 0)

  proc drawSelectedOrderMarkers(viewProjection: Mat4) =
    ## Rebuilds looping destinations from the selected units' current orders.
    let owner =
      if playerMode(): options.playerSlot - 1
      elif viewMode > 0: viewMode - 1
      else: -1'i32
    var moves, attacks: seq[Vec3]
    for marker in run.world.previewWorld().selectedOrderMarkers(selectedIds, owner):
      let point = movementMarkerPoint(marker.position, includeWater = marker.attack)
      if marker.attack: attacks.add point
      else: moves.add point
    clickMarks.drawLoopingClickMarks(viewProjection, moves)
    attackClickMarks.drawLoopingClickMarks(viewProjection, attacks)

  proc drawSelectedAttackRange(viewProjection: Mat4) =
    ## Draw the union as a softly animated ribbon standing on the terrain.
    let ranges = run.world.selectedAttackRangeCircles(selectedIds, viewMode)
    if ranges.len == 0: return
    if displayedRanges != ranges:
      displayedRanges = ranges
      let
        map = run.world.map
        low = vec2(0, map.topRow.float32)
        high = vec2(map.side.float32, (map.topRow + map.height).float32)
        half = mapHalf()
      var mesh: tuple[vertices: seq[float32], indices: seq[uint32]]
      for arc in ranges.attackRangeOutlines(low, high):
        for i, point in arc:
          let
            # Shared intersection points get the same wobble and texture phase.
            across = sin(dot(point, vec2(2.8, 1.9)))
            along = cos(dot(point, vec2(-1.7, 2.5)))
            x = point.x - half + 0.025'f32 * across
            z = point.y - half + 0.025'f32 * along
            y = surfaceHeight(x, z) + 0.055'f32
            base = mesh.vertices.len.uint32 div 12
          for level in [0'f32, 1'f32]:
            mesh.vertices.add [
              x, y + level * (0.34'f32 + 0.045'f32 * across), z,
              across * level, along * level, along * level,
              point.x * 0.26'f32, point.y * 0.26'f32 + level * 0.20'f32,
              level, 0'f32, 0'f32, 0'f32
            ]
          if i > 0:
            mesh.indices.add [base - 2, base, base - 1, base - 1, base, base + 1]
      rangeGlow.uploadFxMesh(mesh)

    var glow = defaultFxSettings()
    glow.shape = HelixShape # Use world-space texture coordinates without UV edge fade.
    glow.texture = NoiseTexture
    glow.blendMode = AdditiveBlend
    glow.gradientSource = AxisGradient
    glow.startColor = vec4(1.0, 0.84, 0.54, 0.425)
    glow.endColor = vec4(glow.startColor.xyz, 0)
    glow.scroll = vec2(0.11, -0.18)
    glow.pulseAmp = 0.045
    glow.pulseSpeed = 3.5
    rangeGlow.drawFxMesh(glow, viewProjection, mat4(), rangeGlowTime, 0.5,
      sizeScale = 1)

  proc drawUnitTracks(viewProjection: Mat4) =
    let
      half = mapHalf()
      now = run.world.tick.float32 +
        (if interpolateVisuals: frameAlpha - 1'f else: 0'f)
    worldShapes.clear()
    for mark in groundTracks.marks:
      let
        point = mark.position
        height = surfaceHeight(point.x, point.y)
        clip = viewProjection * vec4(point.x, height, point.y, 1)
      if clip.w > 0 and abs(clip.x) <= 1.12'f * clip.w and
          abs(clip.y) <= 1.12'f * clip.w and
          run.world.renderAreaVisible(viewMode, point.x + half, point.y + half, 0.7'f):
        worldShapes.addTravelMark(mark, now)
    worldShapes.draw(viewProjection)

  proc drawSelectedOrderTrails(viewProjection: Mat4) =
    ## Spacing is measured back from each destination so the prints stay put
    ## as the unit walks past them. Cull off-camera and overlapping prints.
    let owner =
      if playerMode(): options.playerSlot - 1
      elif viewMode > 0: viewMode - 1
      else: -1'i32
    const Stride = 0.65'f32
    var ink: HashSet[tuple[x, z: int, kind: OrderTrailKind]]
    worldShapes.clear()
    for trail in orderTrailCache.selectedOrderTrails(run.world.previewWorld(), selectedIds, owner):
      var color = case trail.kind
        of MoveTrail: orderFeedbackColor(false)
        of AttackTrail: orderFeedbackColor(true)
        of RallyTrail: rgbx(255, 211, 112, 210)
      color.a = 64 # About 25% opacity for planned footprints.
      var
        distance = 0.25'f32
        left = false
      for i in countdown(trail.points.high, 1):
        let
          first = trail.points[i - 1]
          last = trail.points[i]
          ending = vec2(last.x.toFloat32 - mapHalf(), last.y.toFloat32 - mapHalf())
          segment = vec2((last.x - first.x).toFloat32, (last.y - first.y).toFloat32)
          span = length(segment)
        if span <= 0.001'f: continue
        let forward = segment / span
        if trail.points.len == 2 and span < distance: distance = span * 0.5'f
        while distance < span:
          let
            side = if left: -0.105'f else: 0.105'f
            point = ending - forward * distance + vec2(-forward.y, forward.x) * side
            key = (int(round(point.x * 6)), int(round(point.y * 6)), trail.kind)
            at = vec3(point.x, surfaceHeight(point.x, point.y) + 0.10'f, point.y)
            clip = viewProjection * vec4(at, 1)
          if clip.w > 0 and abs(clip.x) < 1.08'f * clip.w and
              abs(clip.y) < 1.08'f * clip.w and key notin ink:
            ink.incl key
            worldShapes.addOrderFootprint(at, forward, left, color)
          left = not left
          distance += Stride
        distance -= span
    worldShapes.draw(viewProjection)

  proc issueSelectedMove(player, x, y: int32, append = false,
      offset = FixedVec2Zero): bool =
    ## Moves every selected owned unit, or rallies a selected building.
    if not run.world.map.inGrid(x, y) or not run.world.terrainOpen(x, y):
      return false
    for id in selectedIds:
      if id.isUnitId and run.world.unitOwner(id) == player:
        if run.world.hasUnit(id):
          let unit = run.world.units[run.world.unitIndex(id)]
          if unit.hp <= 0 or unit.state == UnitDying or
              (unit.state.isInsideBuilding and not append):
            continue
        queueMove(player, id, x, y, append = append, offset = offset)
        result = true
    if run.world.queueSelectedRally(player, selectedIds, x, y):
      result = true

  proc issueSelectedCast(player, spellValue, first, second: int32): bool =
    ## One click spends mana from the first selected caster with a valid target.
    for id in selectedIds:
      if run.world.canCast(player, id, spellValue, first, second):
        queueCast(player, id, spellValue, first, second)
        return true

  proc updatePlayerOrder(viewProjection: Mat4, focused = window.focused) =
    ## Armed clicks attack; otherwise left places and right moves.
    if pendingMapPings.len > 0:
      if focused and playerMode() and not run.historyPlayback:
        for ping in pendingMapPings:
          let tile = resolveMapPingTile(ping.target, viewProjection)
          if tile != NoTile:
            discard run.sendMapPing(options.playerSlot - 1, tile.x.int32,
              tile.y.int32, ping.kind)
      pendingMapPings.setLen(0)
    if mapPingGesture.active or mapPingPointerCaptured: return
    if trainingQueueClick:
      if not window.buttonDown[MouseRight]:
        trainingQueueClick = false
      return
    if buildCancelClick:
      buildCancelClick = false
      return
    if pingClickStarted:
      return
    if refreshPendingBuild(): return
    checkAttackSelection()
    if not playerMode():
      lineGesture.cancelLine()
      rightOrderStarted = false
      return
    let
      rightOrder = window.mouseReleased(MouseRight)
      player = options.playerSlot - 1
      inside = window.mousePos.x >= 0 and window.mousePos.y >= 0 and
        window.mousePos.x < window.viewSize.x and window.mousePos.y < window.viewSize.y
      overUi = mouseOverUi(window, sk.mousePos)
      onMinimap = attackMinimapTile(currentLayout(window), sk.mousePos,
        run.world.map.side, run.world.map.height) != NoTile and not window.statsTabHeld
      pointer = window.mousePos.vec2 / max(window.contentScale, 1.0'f)
    if hudTooltipContains(sk.mousePos):
      lineGesture.cancelLine()
      rightOrderStarted = false
      return
    if window.mousePressed(MouseRight):
      # A click keeps its queue mode even if Shift changes before release.
      rightOrderAppend = window.actionDown(ShiftInput)
      rightOrderStarted = inside and (not overUi or onMinimap)
      if rightOrderStarted and not overUi and not onMinimap and
          pendingBuild < 0 and not attackGroundArmed and castArmed < 0:
        let ground = pickGroundPoint(window.mousePos.vec2, window.viewSize.vec2,
          viewProjection, cameraTarget.y)
        lineGesture.beginLine(run.world, player, selectedIds,
          linePoint(ground.x + mapHalf(), ground.z + mapHalf()),
          linePoint(pointer.x, pointer.y), attackMoveArmed)
    let
      buildClick = pendingBuild >= 0 and worldSelectionButtons == {} and
        window.mousePressed(MouseLeft)
      leftAttack = attackLeftStarted and window.mousePressed(MouseLeft)
      attackClick = pendingBuild < 0 and attackMoveArmed and
        (rightOrder or leftAttack)
      groundAttackClick = pendingBuild < 0 and attackGroundArmed and
        (rightOrder or leftAttack)
      castClick = pendingBuild < 0 and castArmed >= 0 and
        (rightOrder or leftAttack)
      appendOrder =
        if rightOrder and not leftAttack: rightOrderAppend
        else: window.actionDown(ShiftInput)
    if leftAttack:
      lineGesture.cancelLine()
      rightOrderStarted = false
      if not inside or not focused: return
    if lineGesture.active:
      if not inside or not focused or pendingBuild >= 0:
        lineGesture.cancelLine()
        rightOrderStarted = false
      else:
        let ground = pickGroundPoint(window.mousePos.vec2, window.viewSize.vec2,
          viewProjection, cameraTarget.y)
        # A drawn preview is a promise: release commits its exact snapshot,
        # rather than reallocating slots after the simulation advanced.
        if not rightOrder or not lineGesture.dragging:
          lineGesture.updateLine(run.world, selectedIds,
            linePoint(ground.x + mapHalf(), ground.z + mapHalf()),
            linePoint(pointer.x, pointer.y))
        if lineGesture.dragging: repairArmed = false
        if not lineGesture.active:
          rightOrderStarted = false
        elif rightOrder:
          let wasAttack = lineGesture.attackMove
          let targets = lineGesture.targets
          let outcome = lineGesture.releaseLine(run.world, selectedIds,
            inside = inside and not overUi,
            append = appendOrder)
          if outcome != LineClick:
            rightOrderStarted = false
            if outcome == LineCommitted:
              for target in targets:
                let point = movementMarkerPoint(target.destinationPosition())
                if wasAttack:
                  attackClickMarks.emitClickMark(point)
                else:
                  clickMarks.emitClickMark(point)
              playSound(if wasAttack: AttackOrderSound else: MoveOrderSound)
              if wasAttack: consumeAttackModifier()
            return
        elif not window.mouseDown(MouseRight):
          lineGesture.cancelLine()
          rightOrderStarted = false
    if buildDragActive:
      if pendingBuild < 0 or BuildingKind(pendingBuild) != buildDragKind or
          not focused or not inside:
        buildDragActive = false
      else:
        buildDragEnd = buildGhostOrigin(viewProjection)
        if window.mouseReleased(MouseLeft) or not window.mouseDown(MouseLeft):
          let
            commit = window.mouseReleased(MouseLeft) and inside and
              not overUi and not onMinimap
            sites = buildDragSites(buildDragKind, buildDragStart, buildDragEnd)
            workers = selectedBuildWorkers()
          buildDragActive = false
          if commit and workers.len > 0:
            let preview = run.world.previewWorld()
            var remaining = newSeq[int](workers.len)
            for i, id in workers:
              let idx = preview.unitIndex(id)
              remaining[i] = max(0, MaxUnitOrders - preview.units[idx].orderQueue.len)
            var
              queued = 0
              cursor = 0
            for site in sites:
              let currentPreview = run.world.previewWorld()
              var chosen = -1
              for attempt in 0 ..< workers.len:
                let i = (cursor + attempt) mod workers.len
                if remaining[i] > 0 and currentPreview.canOrderBuild(player, workers[i],
                    pendingBuild, site[0], site[1], append = true):
                  chosen = i
                  break
              if chosen >= 0:
                queueBuild(player, workers[chosen], pendingBuild,
                  site[0], site[1], append = true)
                dec remaining[chosen]
                cursor = (chosen + 1) mod workers.len
                inc queued
                clickMarks.emitClickMark(clickTilePoint(site[0], site[1]))
            if queued == 0:
              playSound(ErrorSound)
          elif commit:
            discard refreshPendingBuild()
          return
    if not rightOrder and not attackClick and not groundAttackClick and
        not castClick and not buildClick:
      return
    if rightOrder:
      if not rightOrderStarted or not inside: return
      rightOrderStarted = false
    if pendingBuild >= 0:
      if not buildClick: return
      # Placement owns this press and its release, including invalid sites.
      # HUD chooses a blueprint after this pass; only a fresh world press places it.
      selectionStarted = false
      minimapPanning = false
      if not inside or overUi or onMinimap: return
      let
        viewWorld = run.world.previewWorld()
        origin = buildGhostOrigin(viewProjection)
        append = window.actionDown(ShiftInput)
        worker = selectedBuildWorker()
        valid = viewWorld.canOrderBuild(player, worker, pendingBuild,
          origin[0], origin[1], append)
      if append:
        if valid:
          buildDragActive = true
          buildDragKind = BuildingKind(pendingBuild)
          buildDragStart = origin
          buildDragEnd = origin
        else:
          playSound(ErrorSound)
      elif valid:
        queuePendingBuild(origin[0], origin[1], false)
        clickMarks.emitClickMark(clickTilePoint(origin[0], origin[1]))
      else:
        if viewWorld.canPlanBuildAt(player, worker, pendingBuild,
            origin[0], origin[1]):
          let stats = BuildingTable[BuildingKind(pendingBuild)]
          let reason = run.world.purchaseResourceReason(player, stats.gold, stats.wood)
          if reason.len > 0: run.world.setPurchaseFeedback(player, reason)
        playSound(ErrorSound)
      return
    # Minimap orders must precede generic HUD rejection. Tab owns its overlay.
    let mini = attackMinimapTile(currentLayout(window), sk.mousePos,
      run.world.map.side, run.world.map.height)
    if mini != NoTile and not window.statsTabHeld:
      if groundAttackClick:
        selectionStarted = false
        minimapPanning = false
        if run.world.queueArmedAttackGround(player, selectedIds,
            mini.x.int32, mini.y.int32, append = appendOrder):
          playSound(AttackOrderSound)
          attackClickMarks.emitClickMark(clickTilePoint(mini.x.int32, mini.y.int32, includeWater = true))
        else:
          playSound(ErrorSound)
        return
      repairArmed = false
      if castArmed >= 0:
        if SpellKind(castArmed) in {DarkVisionSpell, PoisonCloudSpell} and
            issueSelectedCast(player, castArmed, mini.x.int32, mini.y.int32):
          castArmed = -1
          playSound(AttackOrderSound)
          clickMarks.emitClickMark(clickTilePoint(mini.x.int32, mini.y.int32))
        else:
          playSound(ErrorSound)
        return
      if attackClick:
        selectionStarted = false
        minimapPanning = false
        if run.world.queueArmedAttackMove(player, selectedIds,
            mini.x.int32, mini.y.int32, append = appendOrder):
          consumeAttackModifier()
          playSound(AttackOrderSound)
          attackClickMarks.emitClickMark(clickTilePoint(mini.x.int32, mini.y.int32))
      elif pendingBuild < 0 and issueSelectedMove(player, mini.x.int32,
          mini.y.int32, append = appendOrder):
        playSound(MoveOrderSound)
        clickMarks.emitClickMark(clickTilePoint(mini.x.int32, mini.y.int32))
      return
    if mouseOverUi(window, sk.mousePos):
      return
    if groundAttackClick:
      selectionStarted = false
      let
        (origin, dir) = mouseRay(window.mousePos.vec2, window.viewSize.vec2, viewProjection)
        pick = pickSurfacePoint(origin, dir)
        ground = if pick.hit: pick.position else:
          pickGroundPoint(window.mousePos.vec2, window.viewSize.vec2, viewProjection, cameraTarget.y)
        destination = groundDestination(
          linePoint(ground.x + mapHalf(), ground.z + mapHalf()), run.world.map.side)
      if run.world.queueArmedAttackGround(player, selectedIds,
          destination.tile.x.int32, destination.tile.y.int32,
          append = appendOrder, offset = destination.offset):
        playSound(AttackOrderSound)
        attackClickMarks.emitClickMark(
          movementMarkerPoint(destination.destinationPosition(), includeWater = true))
      else:
        playSound(ErrorSound)
      return
    if castClick:
      selectionStarted = false
      let spell = SpellKind(castArmed)
      var first, second: int32
      var position: Vec3
      if spell == FleshBindSpell:
        first = pickEntity(viewProjection)
        if run.world.hasUnit(first):
          position = renderPoint(run.world.units[run.world.unitIndex(first)])
      else:
        let
          ground = pickGroundPoint(window.mousePos.vec2, window.viewSize.vec2,
            viewProjection, cameraTarget.y)
          tile = groundTile(ground, mapHalf(), run.world.map.side)
        first = tile[0]
        second = tile[1]
        position = clickTilePoint(first, second)
      if issueSelectedCast(player, castArmed, first, second):
        castArmed = -1
        playSound(AttackOrderSound)
        clickMarks.emitClickMark(position)
      else:
        playSound(ErrorSound)
      return
    if attackClick:
      selectionStarted = false
      let picked = pickEntity(viewProjection)
      if picked != NoEntity:
        var ordered = run.world.queueFeedbackAttack(player, selectedIds, picked,
            append = appendOrder)
        if run.world.hasSelectedRallyProducer(player, selectedIds):
          if run.world.hasUnit(picked):
            let index = run.world.unitIndex(picked)
            let targetUnit = run.world.units[index]
            if targetUnit.hp > 0 and run.world.atWar(player, targetUnit.owner) and
                run.world.unitVisible(player, index):
              if run.world.queueSelectedRally(player, selectedIds,
                  targetUnit.tile.x.int32, targetUnit.tile.y.int32,
                  attackMove = true):
                ordered = true
          elif run.world.hasBuilding(picked):
            let structure = run.world.buildings[run.world.buildingIndex(picked)]
            if structure.hp > 0 and run.world.atWar(player, structure.owner) and
                run.world.buildingVisible(player, structure):
              if run.world.queueSelectedRally(player, selectedIds,
                  structure.origin.x.int32, structure.origin.y.int32,
                  attackMove = true):
                ordered = true
        if ordered:
          targetFlash.flashTarget(AttackEntityFlash, picked, player)
          consumeAttackModifier()
          if run.world.hasUnit(picked):
            playSound(AttackOrderSound)
            attackClickMarks.emitClickMark(renderPoint(run.world.units[run.world.unitIndex(picked)]))
          elif run.world.hasBuilding(picked):
            playSound(AttackOrderSound)
            attackClickMarks.emitClickMark(buildingCentre(run.world.buildings[run.world.buildingIndex(picked)]))
        # Friendly/neutral/invalid entity clicks never become ground orders.
        return
      let ground = pickGroundPoint(window.mousePos.vec2, window.viewSize.vec2,
        viewProjection, cameraTarget.y)
      let destination = groundDestination(
        linePoint(ground.x + mapHalf(), ground.z + mapHalf()), run.world.map.side)
      if run.world.queueArmedAttackMove(player, selectedIds,
          destination.tile.x.int32, destination.tile.y.int32,
          append = appendOrder, offset = destination.offset):
        consumeAttackModifier()
        playSound(AttackOrderSound)
        attackClickMarks.emitClickMark(
          movementMarkerPoint(destination.destinationPosition()))
      return
    let
      ground = pickGroundPoint(
        window.mousePos.vec2,
        window.viewSize.vec2,
        viewProjection,
        cameraTarget.y
      )
      tile = groundTile(ground, mapHalf(), run.world.map.side)
      tree = grove.pickHarvestTree(
        scenery, run.world.renderTreeWood(player + 1), window.mousePos.vec2, window.viewSize.vec2,
        viewProjection, cameraTarget.y
      )
      target = pickEntity(viewProjection, footprintId = structureAtTile(tile[0], tile[1]))
    if repairArmed:
      repairArmed = false
      if issueSelectedRepair(player, target, appendOrder, clickMarks): return
    if target != NoEntity:
      if run.world.hasBuilding(target):
        let structure = run.world.buildings[run.world.buildingIndex(target)]
        if structure.owner == player and structure.state == BuildingUnderConstruction:
          for id in run.world.eligibleLineUnits(player, selectedIds):
            let unit = run.world.units[run.world.unitIndex(id)]
            if unit.kind == PeonUnit:
              queueBuild(player, id, structure.kind.ord.int32,
                structure.origin.x.int32, structure.origin.y.int32,
                append = appendOrder)
              playSound(MoveOrderSound)
              clickMarks.emitClickMark(buildingCentre(structure))
              return
          return
        if structure.owner == player and run.world.queueFeedbackDeposit(
            player, selectedIds, target, append = appendOrder):
          targetFlash.flashTarget(HarvestEntityFlash, target, player)
          playSound(MoveOrderSound)
          clickMarks.emitClickMark(buildingCentre(structure))
          attackMoveArmed = false
          return
        if issueSelectedRepair(player, target, appendOrder, clickMarks):
          attackMoveArmed = false
          return
        if structure.kind == GoldMineBuilding:
          if run.world.queueFeedbackHarvest(player, selectedIds, target, tree = false,
              append = appendOrder):
            targetFlash.flashTarget(HarvestEntityFlash, target, player)
            playSound(MoveOrderSound)
            clickMarks.emitClickMark(buildingCentre(structure))
          attackMoveArmed = false
          return
        if structure.owner != player:
          if run.world.queueFeedbackAttack(player, selectedIds, target,
              append = appendOrder):
            targetFlash.flashTarget(AttackEntityFlash, target, player)
            playSound(AttackOrderSound)
            attackClickMarks.emitClickMark(buildingCentre(structure))
          attackMoveArmed = false
          return
      elif run.world.hasUnit(target) and
          run.world.unitOwner(target) != player:
        if run.world.queueFeedbackAttack(player, selectedIds, target,
            append = appendOrder):
          targetFlash.flashTarget(AttackEntityFlash, target, player)
          playSound(AttackOrderSound)
          attackClickMarks.emitClickMark(renderPoint(run.world.units[run.world.unitIndex(target)]))
        attackMoveArmed = false
        return
    if tree >= 0:
      if run.world.queueFeedbackHarvest(player, selectedIds, tree, tree = true,
          append = appendOrder):
        targetFlash.flashTarget(HarvestTreeFlash, tree, player)
        playSound(MoveOrderSound)
        clickMarks.emitClickMark(clickTilePoint(
          tree mod run.world.map.side, tree div run.world.map.side
        ))
      attackMoveArmed = false
      return
    let destination = groundDestination(
      linePoint(ground.x + mapHalf(), ground.z + mapHalf()), run.world.map.side)
    if issueSelectedMove(player, tile[0], tile[1], append = appendOrder,
        offset = destination.offset):
      playSound(MoveOrderSound)
      clickMarks.emitClickMark(movementMarkerPoint(destination.destinationPosition()))
    attackMoveArmed = false

  proc cameraView(): Mat4 =
    ## Returns the shared fixed-north RTS view matrix.
    cameraEye = rtsCameraEye(cameraTarget, cameraDistance, cameraPitch)
    lookAt(cameraEye, cameraTarget, vec3(0, 1, 0))

  proc drawBuildingOutline(
      structure: Building,
      viewProjection: Mat4
  ) =
    ## Draws one structure's props into the current selection mask.
    for part in buildingArt.buildingParts(
      structure, buildingCentre(structure)
    ):
      part.pack.drawProp(
        part.name,
        part.position,
        part.rotation,
        part.scale,
        viewProjection
      )

  proc drawUnitOutline(unitIndex: int32) =
    ## Reuses the world pose when the current view rendered this unit.
    let slot = unitPoseSlots[unitIndex]
    if slot >= 0:
      scene.drawCharacter(unitPoses[slot])
      return
    # Target flashes can follow a different player's view.
    let
      unit = run.world.units[unitIndex]
      model = renderUnitModel(unit, unitModels[unit.owner][unit.kind])
      clip = renderUnitClip(
        unit, model, unitClips[unit.owner][unit.kind][renderAnimation(unit)]
      )
      animTime = renderUnitTime(unit, model, clip)
    scene.prepareUnitCharacter(outlinePose, unit, model, clip, animTime)
    scene.drawCharacter(outlinePose)

  proc drawSelectedOutline(
      view,
      projection,
      viewProjection: Mat4
  ) =
    ## Draws selected units and buildings into one yellow silhouette.
    var
      anyUnit = false
      anyBuilding = false
    for id in selectedIds:
      if id.isUnitId and run.world.hasUnit(id):
        let unitIndex = run.world.unitIndex(id)
        if unitPoseSlots[unitIndex] >= 0 and
          run.world.units[unitIndex].state != UnitDying:
          anyUnit = true
      elif id.isBuildingId:
        if selectableBuilding(id).id != NoEntity:
          anyBuilding = true
    if not anyUnit and not anyBuilding:
      return
    selectionOutline.beginMask(window.viewSize)
    if anyUnit:
      beginCharacters(scene, window, view, projection, cameraEye)
      for id in selectedIds:
        if not id.isUnitId or not run.world.hasUnit(id):
          continue
        let
          unitIndex = run.world.unitIndex(id)
          slot = unitPoseSlots[unitIndex]
        if slot < 0 or
          run.world.units[unitIndex].state == UnitDying:
          continue
        scene.drawCharacter(unitPoses[slot])
      finishCharacters(scene)
    if anyBuilding:
      for id in selectedIds:
        if not id.isBuildingId:
          continue
        let structure = selectableBuilding(id)
        if structure.id == NoEntity:
          continue
        if run.world.hasBuilding(id):
          drawBuildingOutline(structure, viewProjection)
        else:
          let part = buildingArt.completedBuildingPart(structure.kind,
            buildingCentre(structure), structure.owner)
          part.pack.drawProp(part.name, part.position,
            part.rotation, part.scale, viewProjection)
    selectionOutline.drawOutline()

  proc drawTargetOutline(view, projection, viewProjection: Mat4) =
    ## Separate mask/composite keeps the ordinary selected silhouette intact.
    if not targetFlash.targetFlashVisible(run.world): return
    selectionOutline.beginMask(window.viewSize)
    let target = targetFlash.target
    if targetFlash.kind == HarvestTreeFlash:
      for placement in scenery:
        if placement.kind == LightTree and placement.tile == target:
          grove.trees.drawProp(modelName(placement.kind, placement.variant),
            placement.position, -placement.rotation, placement.scale, viewProjection)
          break
    elif run.world.hasBuilding(target):
      drawBuildingOutline(run.world.buildings[run.world.buildingIndex(target)], viewProjection)
    elif run.world.hasUnit(target):
      beginCharacters(scene, window, view, projection, cameraEye)
      drawUnitOutline(run.world.unitIndex(target))
      finishCharacters(scene)
    selectionOutline.drawOutline(targetFlash.targetFlashColor())

  proc drawBuildingGhost(kind: BuildingKind, owner: int32, origin: Tile2,
      viewProjection: Mat4, tint: Vec4) =
    ## Shares the complete translucent model between placement and queued plans.
    let
      size = BuildingTable[kind].footprint
      x = origin.x.float32 + size.width.float32 * 0.5'f - mapHalf()
      z = origin.y.float32 + size.depth.float32 * 0.5'f - mapHalf()
      centre = vec3(x, surfaceHeight(x, z), z)
      part = buildingArt.completedBuildingPart(kind, centre, owner)
    part.pack.drawProp(part.name, part.position, part.rotation, part.scale,
      viewProjection, tint)

  proc drawPlacementGrid(viewProjection: Mat4, kind: BuildingKind,
      origin: Tile2, valid: bool) =
    ## Draws the cursor grid and highlights known blockers through scenery.
    const Margin = 5'i32
    let
      player = options.playerSlot - 1
      size = BuildingTable[kind].footprint
      cells = run.world.placementCells(player, origin, size,
        selectedBuildWorker(), Margin, kind)
    worldShapes.clear()
    for cell in cells:
      let
        x = cell.tile.x.float32 - mapHalf()
        z = cell.tile.y.float32 - mapHalf()
        distance = max(max(origin.x.int32 - cell.tile.x.int32,
          cell.tile.x.int32 - origin.x.int32 - size.width + 1),
          max(origin.y.int32 - cell.tile.y.int32,
            cell.tile.y.int32 - origin.y.int32 - size.depth + 1))
        fade = max(0.0'f,
          1.0'f - max(0'i32, distance).float32 / (Margin + 1).float32)
        unseen = cell.kind == UnseenPlacementCell
        blocked = cell.kind in {TreePlacementCell, SolidPlacementCell,
          OccupiedPlacementCell} or cell.mineClearance
        terrainKnown = not unseen or run.world.explored(player,
          cell.tile.x.int32, cell.tile.y.int32)
      template corner(px, pz: float32): Vec3 =
        vec3(px, (if terrainKnown: surfaceHeight(px, pz, includeWater = true)
          else: cameraTarget.y) + 0.08'f, pz)
      let corners = [corner(x, z), corner(x + 1, z), corner(x + 1, z + 1),
        corner(x, z + 1)]
      var
        edge = rgbx(205, 224, 225, uint8(75'f * fade))
        fill = rgbx(0, 0, 0, 0)
        width = 0.009'f
      if blocked:
        let strength =
          if cell.inFootprint or cell.mineClearance: 1.0'f
          else: 0.45'f + 0.55'f * fade
        edge = rgbx(255, 60, 63, uint8(195'f * strength))
        fill = rgbx(230, 35, 42, uint8(90'f * strength))
        width = 0.014'f
      elif cell.inFootprint:
        if valid and not unseen:
          edge = rgbx(151, 255, 190, 185)
          fill = rgbx(106, 239, 160, 38)
        else:
          edge = rgbx(224, 232, 235, 145)
        width = 0.018'f
      if fill.a > 0:
        worldShapes.addQuad(corners[0], corners[1], corners[2], corners[3], fill)
      for i in 0 ..< corners.len:
        worldShapes.addLine(corners[i], corners[(i + 1) mod corners.len],
          edge, width)
    worldShapes.draw(viewProjection, depthTest = false)

  proc drawQueuedBuildGhosts(viewProjection: Mat4) =
    ## Draws planned sites before their foundations appear.
    let owner =
      if playerMode(): options.playerSlot - 1
      elif viewMode > 0: viewMode - 1
      else: -1'i32
    for marker in run.world.previewWorld().plannedBuildMarkers(owner):
      drawBuildingGhost(marker.kind, marker.owner, marker.origin, viewProjection,
        if marker.paid: FundedBuildGhost else: WaitingBuildGhost)

  proc drawBuildGhost(viewProjection: Mat4) =
    ## Follows the pointer with a transparent building (or dragged ghost block) while placing.
    if refreshPendingBuild(): return
    if not playerMode() or pendingBuild < 0:
      return
    let
      viewWorld = run.world.previewWorld()
      player = options.playerSlot - 1
      kind = BuildingKind(pendingBuild)
    if buildDragActive and kind == buildDragKind:
      let
        sites = buildDragSites(kind, buildDragStart, buildDragEnd)
        workers = selectedBuildWorkers()
        worker = if workers.len > 0: workers[0] else: NoEntity
      var capacity = 0
      for id in workers:
        let idx = viewWorld.unitIndex(id)
        capacity += max(0, MaxUnitOrders - viewWorld.units[idx].orderQueue.len)
      var accepted = 0
      for site in sites:
        let valid = accepted < capacity and
          viewWorld.canOrderBuild(player, worker, pendingBuild,
            site[0], site[1], append = true)
        if valid:
          inc accepted
        let tint = if valid: WaitingBuildGhost else: InvalidBuildGhost
        drawPlacementGrid(viewProjection, kind, tile2(site[0], site[1]), valid)
        drawBuildingGhost(kind, player, tile2(site[0], site[1]),
          viewProjection, tint)
      return
    let
      origin = buildGhostOrigin(viewProjection)
      append = window.actionDown(ShiftInput)
    let
      valid = viewWorld.canOrderBuild(player,
        selectedBuildWorker(), pendingBuild, origin[0], origin[1], append)
      tint =
        if not valid: InvalidBuildGhost
        elif append: WaitingBuildGhost
        else: FundedBuildGhost
    drawPlacementGrid(viewProjection, kind, tile2(origin[0], origin[1]), valid)
    drawBuildingGhost(kind, player, tile2(origin[0], origin[1]),
      viewProjection, tint)

  proc updateTerrainVision() {.measure.} =
    ## Uploads the selected team's softened visible and explored terrain using
    ## persistent buffers (zero per-frame allocations).
    let activeTick =
      when defined(embedViewer):
        if embedRenderFrameActive: embedRenderFrame.tick else: run.world.tick
      else:
        run.world.tick
    if terrainVisionMode == viewMode and
      (viewMode == 0 or terrainVisionTick == activeTick):
        return
    terrainVisionTick = activeTick
    terrainVisionMode = viewMode
    let side =
      when defined(embedViewer):
        if embedRenderFrameActive: renderFrameMapSide()
        else: run.world.map.side
      else:
        run.world.map.side
    let cells = int(side) * int(side)
    if terrainVisionBuf.len != cells:
      terrainVisionBuf.setLen(cells)
    if viewMode == 0:
      for i in 0 ..< cells:
        terrainVisionBuf[i] = 255'u8
      uploadTerrainVisibility(terrainVisionBuf, int(side))
    else:
      let player = viewMode - 1
      when defined(embedViewer):
        if embedRenderFrameActive:
          for index in 0 ..< cells:
            terrainVisionBuf[index] =
              if embedRenderFrame.isTileVisible(player, index): 255'u8
              elif embedRenderTrack.isTileExplored(player, index, embedRenderFrame.tick): 48'u8
              else: 0'u8
          blurVisibilityInto(terrainVisionBlurBuf, terrainVisionBuf, side, side)
          uploadTerrainVisibility(terrainVisionBlurBuf, int(side))
          return
      for y in 0 ..< side:
        for x in 0 ..< side:
          let index = run.world.map.tileIndex(x, y)
          terrainVisionBuf[index] =
            if run.world.visible(player, x, y): 255'u8
            elif run.world.explored(player, x, y): 48'u8
            else: 0'u8
      blurVisibilityInto(terrainVisionBlurBuf, terrainVisionBuf, side, side)
      uploadTerrainVisibility(terrainVisionBlurBuf, int(side))

  proc harvestAnchor(site: HarvestSite): Vec3 =
    if site.kind == MineSparks:
      let index = run.world.buildingIndex(site.id)
      return buildingCentre(run.world.buildings[index]) +
        vec3(0, 0.30'f32, buildingArt.sizes[GoldMineBuilding].y / 1.4'f32)
    let x = site.tilePoint.x - mapHalf()
    let z = site.tilePoint.y - mapHalf()
    vec3(x, surfaceHeight(x, z) + 1.1'f32, z)

  proc drawWorldBars(
      viewProjection: Mat4,
      cameraRight,
      cameraUp: Vec3,
      dt: float32
  ) =
    ## Shows unit and building status as bars, plus Town Hall owner names.
    let frustum = extractFrustumPlanes(viewProjection)
    damageTrails.beginFrame()
    worldBarRenderer.clear()
    for unit in run.world.units:
      if not shownUnit(unit) or unit.state == UnitDying or unit.hp <= 0:
        continue
      let anchor = renderPoint(unit) +
        vec3(0, UnitHeights[unit.kind] + 0.32'f32, 0)
      if not frustumIntersectsSphere(frustum, anchor, 1.5'f32):
        continue
      let
        maximum = max(unitOf(unit.owner, unit.kind).hp, 1'i32).float32
        health = unit.hp.float32
        delayed = damageTrails.delayedValue(
          unit.id,
          health,
          maximum,
          dt
        )
        width = 0.82'f32 + UnitHeights[unit.kind] * 0.18'f32
        bars = [WorldResourceBar(
          value: health,
          maximum: maximum,
          delayedValue: delayed,
          height: 0.1'f32,
          color: teamColors[unit.owner],
          showDamageTrail: true
        ), WorldResourceBar(
          value: unit.mana.float32,
          maximum: maxMana(unit.kind).float32,
          height: 0.07'f32,
          color: rgbx(90, 140, 240, 255)
        )]
      if maxMana(unit.kind) > 0:
        worldBarRenderer.addResourceBars(anchor, width, bars)
      else:
        worldBarRenderer.addResourceBars(anchor, width, bars.toOpenArray(0, 0))
    for structure in run.world.buildings:
      if not shownBuilding(structure) or structure.state == BuildingDying or
          structure.hp <= 0 or structure.kind == GoldMineBuilding:
        continue
      let centre = buildingCentre(structure)
      if not frustumIntersectsSphere(frustum, centre, 4.5'f32):
        continue
      let
        showHealth = structure.hp < structure.maxHp or isSelected(structure.id)
        job = structure.buildingProgress()
      if not showHealth and job.work == NoBuildingWork:
        continue
      let
        anchor = buildingArt.buildingStatusAnchor(structure,
          centre, viewProjection, cameraUp)
        width = clamp(max(structure.footprint.width,
          structure.footprint.depth).float32 * 0.65'f, 1.8'f, 3.0'f)
      var bars: array[2, WorldResourceBar]
      var count = 0
      if showHealth:
        let
          maximum = max(structure.maxHp, 1'i32).float32
          health = structure.hp.float32
          delayed = damageTrails.delayedValue(structure.id, health, maximum, dt)
        bars[count] = WorldResourceBar(
          value: health,
          maximum: maximum,
          delayedValue: delayed,
          height: 0.15'f,
          color: healthColor(health, maximum),
          showDamageTrail: true
        )
        inc count
      if job.work != NoBuildingWork:
        # Training and research are thicker so production reads at a glance.
        bars[count] = WorldResourceBar(
          value: job.done.float32,
          maximum: job.total.float32,
          height: if job.work in {TrainingWork, ResearchWork}: 0.12'f
            else: 0.08'f,
          color: structure.progressBarColor(job.work)
        )
        inc count
      worldBarRenderer.addResourceBars(anchor, width, bars.toOpenArray(0, count - 1))
    damageTrails.finishFrame()
    addPlayerNames(viewProjection, cameraUp)
    addMineWorkerCounts(viewProjection, cameraUp)
    worldBarRenderer.draw(
      viewProjection,
      cameraRight,
      cameraUp,
      sk.atlasTexture()
    )

  proc addAirborneStoneWarnings()

  proc drawSpellEffects(viewProjection: Mat4, cameraRight, cameraUp: Vec3,
      pings: openArray[MapPing]) =
    ## Batches world effects, including signals addressed to this viewer.
    let frustum = extractFrustumPlanes(viewProjection)
    worldShapes.clear()
    addAirborneStoneWarnings()
    worldShapes.addCatapultSplashShapes(
      catapultSplashes, run.world, viewMode, frameAlpha)
    for effect in run.world.spellEffects:
      if effect.kind != PoisonCloudSpell or
          effect.expiresTick <= run.world.tick:
        continue
      let
        ox = effect.origin.x.float32 + 0.5'f32 - mapHalf()
        oz = effect.origin.y.float32 + 0.5'f32 - mapHalf()
      if not frustumIntersectsSphere(frustum,
          vec3(ox, surfaceHeight(ox, oz), oz), PoisonCloudRadius.float32 + 2.0'f32):
        continue
      for dy in -PoisonCloudRadius .. PoisonCloudRadius:
        for dx in -PoisonCloudRadius .. PoisonCloudRadius:
          let
            tileX = effect.origin.x.int32 + dx
            tileY = effect.origin.y.int32 + dy
          if not run.world.map.inGrid(tileX, tileY) or
              (viewMode > 0 and not run.world.visible(viewMode - 1, tileX, tileY)):
            continue
          let
            x = tileX.float32 + 0.5'f32 - mapHalf()
            z = tileY.float32 + 0.5'f32 - mapHalf()
            pulse = sin(run.world.tick.float32 / 8'f32 + dx.float32 + dy.float32)
          worldShapes.addCircle(vec3(x, surfaceHeight(x, z) + 0.12'f32, z),
            0.65'f32 + pulse * 0.08'f32, rgbx(85, 176, 42, 105))
          worldShapes.addCircle(vec3(x, surfaceHeight(x, z) + 0.45'f32, z),
            0.43'f32 - pulse * 0.07'f32, rgbx(139, 209, 55, 65))
    for unit in run.world.units:
      if unit.healEffectTicks <= 0 or not shownUnit(unit) or
          unit.state == UnitDying:
        continue
      let position = renderPoint(unit)
      if not frustumIntersectsSphere(frustum, position, 1.5'f32):
        continue
      let
        remaining = min(1'f32, unit.healEffectTicks.float32 /
          FleshBindEffectTicks.float32)
        progress = 1'f32 - remaining
        glow = rgbx(111, 237, 154, uint8(190'f32 * remaining))
        crossCenter = position + vec3(0, 0.45'f32 + progress * 0.5'f32, 0)
      worldShapes.addCircle(position + vec3(0, 0.08'f32, 0),
        0.35'f32 + progress * 0.3'f32,
        rgbx(111, 237, 154, uint8(100'f32 * remaining)))
      worldShapes.addLine(crossCenter - cameraRight * 0.14'f32,
        crossCenter + cameraRight * 0.14'f32, glow, 0.06'f32)
      worldShapes.addLine(crossCenter - cameraUp * 0.14'f32,
        crossCenter + cameraUp * 0.14'f32, glow, 0.06'f32)
    let markerOwner =
      if playerMode(): options.playerSlot - 1
      elif viewMode > 0: viewMode - 1
      else: -1'i32
    for (corpse, inRange) in run.world.raiseDeadMarkers(
        viewMode, markerOwner, selectedIds):
      const Sides = 12
      let
        centre = renderPoint(corpse) + cameraRight * 0.24'f32 +
          vec3(0, 0.34'f32, 0)
        core = rgbx(182, 255, 219, (if inRange: 224'u8 else: 112'u8))
        edge = rgbx(182, 255, 219, 0)
      var previous = centre + cameraRight * 0.18'f32
      for side in 1 .. Sides:
        let
          angle = (2 * PI / Sides.float32) * side.float32
          point = centre + (cameraRight * cos(angle) + cameraUp * sin(angle)) *
            0.18'f32
        worldShapes.addTriangle([centre, previous, point], [core, edge, edge])
        previous = point
    if matchMenu == HiddenMatchMenu:
      for ping in pings:
        let age = (float32(run.world.tick - ping.tick) + frameAlpha) / TickRate.float32
        worldShapes.addMapPingFlare(mapPingFlareGround(ping), cameraRight, age)
    worldShapes.draw(viewProjection)

  proc particleTargetPosition(id: int32, requireVisible = false): tuple[
      found: bool,
      position: Vec3
  ] =
    ## Retain the flight even when an endpoint is hidden; draw-time sight clips
    ## enemy fragments. Melee bursts still require visible participants.
    if id.isUnitId:
      let index = run.world.unitIndex(id)
      if index >= 0 and not run.world.units[index].state.isInsideBuilding and
          (not requireVisible or shownUnit(run.world.units[index])):
        let unit = run.world.units[index]
        return (
          true,
          renderPoint(unit) +
            vec3(0, UnitHeights[unit.kind] * 0.55'f32, 0)
        )
    elif id.isBuildingId:
      let index = run.world.buildingIndex(id)
      if index >= 0 and
          (not requireVisible or shownBuilding(run.world.buildings[index])):
        return (
          true,
          buildingCentre(run.world.buildings[index]) + vec3(0, 0.8'f32, 0)
        )

  proc syncMountedCombatAtTick() =
    for attack in mountedBattles.attacks.mitems:
      let
        index = run.world.unitIndex(attack.unitId)
        unit = if index < 0: nil else: run.world.units[index]
      attack.syncMountedAttack(unit, run.world.tick)
      if unit != nil and attack.takeMountedImpact(attack.mountedAge(run.world.tick)) and
          shownUnit(unit):
        let target = particleTargetPosition(unit.mountedAttackTarget, true)
        if target.found:
          particles.emitParticleBurst(CombatSparks, target.position, owner = attack.owner)

  proc updateBuildingFires() =
    ## Keeps recent damage visible while intact low-health buildings go quiet.
    buildingFireTime = buildingFireClock(
      buildingFireTime, run.world.tick, frameAlpha)
    particles.setBuildingFireTime(buildingFireTime)
    var retained: HashSet[int32]
    for structure in run.world.buildings:
      let remaining = buildingDamageTracker.buildingFireRemaining(
        structure.id, buildingFireTime)
      if remaining <= 0 or not shownBuilding(structure):
        continue
      let origin = buildingArt.buildingModelOrigin(structure, buildingCentre(structure))
      particles.refreshBuildingFire(structure.id, origin,
        buildingArt.buildingSize(structure), remaining,
        owner = structure.owner)
      retained.incl structure.id
    for id in buildingFireIds:
      if id in retained:
        continue
      let index = run.world.buildingIndex(id)
      let gone = index < 0 or run.world.buildings[index].hp <= 0 or
        run.world.buildings[index].state == BuildingDying
      particles.stopBuildingFire(id, immediate = gone)
      if particles.hasBuildingFire(id):
        retained.incl id
    buildingFireIds = retained

  proc projectileDestination(shot: Projectile): Vec3 =
    if shot.kind == SiegeStone:
      return catapultImpactPoint(shot, mapHalf())
    result = movementMarkerPoint(shot.destination)
    let target = particleTargetPosition(shot.targetId)
    if target.found:
      result.y = target.position.y
    else:
      result.y += 0.5'f

  proc shotYaw(shot: Projectile): float32 =
    let dir = direction(shot.facing)
    arctan2(toFloat32(dir.x), toFloat32(dir.y))

  proc projectileOrigin(shot: Projectile): Vec3 =
    result = movementMarkerPoint(shot.origin)
    if shot.kind == SiegeStone:
      return result + rotateY(shotYaw(shot)) * catapultRelease
    if shot.sourceId.isUnitId:
      let index = run.world.unitIndex(shot.sourceId)
      if index >= 0:
        result.y += UnitHeights[run.world.units[index].kind] * 0.62'f
      else:
        result.y += 0.8'f
    else:
      let index = run.world.buildingIndex(shot.sourceId)
      if index >= 0:
        let height = if shot.kind == CannonShell: 0.926'f else: 0.7'f
        result.y += buildingArt.buildingSize(run.world.buildings[index]).y * height
      else:
        result.y += 1.5'f

  proc siegeStoneFlight(shot: Projectile): tuple[elapsed: float32, position: Vec3] =
    result.elapsed = float32(run.world.tick - shot.launchTick) + frameAlpha
    let phase = clamp(result.elapsed / float32(shot.impactTick - shot.launchTick), 0'f, 1'f)
    result.position = siegeFlightPosition(projectileOrigin(shot), projectileDestination(shot), phase)

  proc addAirborneStoneWarnings() =
    for shot in run.world.projectiles:
      if shot.kind == SiegeStone and shot.impactTick > shot.launchTick:
        let
          flight = siegeStoneFlight(shot)
          tilePosition = vec2(flight.position.x, flight.position.z) + vec2(mapHalf())
        worldShapes.addCatapultWarning(run.world, viewMode, shot, tilePosition, frameAlpha)

  proc drawSiegeStones(viewProjection: Mat4) =
    let frustum = extractFrustumPlanes(viewProjection)
    for shot in run.world.projectiles:
      if shot.kind != SiegeStone or shot.impactTick <= shot.launchTick:
        continue
      let flight = siegeStoneFlight(shot)
      if not frustumIntersectsSphere(frustum, flight.position, 2.0'f32):
        continue
      stoneRenderer.drawStone(flight.position, flight.elapsed * 5 / TickRate.float32,
        viewProjection, clipToSight = viewMode > 0 and shot.owner != viewMode - 1)

  proc observeCatapultAttacks() =
    ## Reconstructs the fire pose from an in-flight or winding-up replay shot.
    for shot in run.world.projectiles:
      if shot.kind != SiegeStone:
        continue
      let index = run.world.unitIndex(shot.sourceId)
      if index < 0 or run.world.units[index].hp <= 0:
        continue
      let model = unitModels[shot.owner][CatapultUnit]
      mountedBattles.recordMountedAttack(shot.sourceId, shot.owner, shot.startTick,
        CatapultUnit, projectileDestination(shot), shotYaw(shot),
        model.clipDuration(model.clipIndex("Fire")),
        model.clipDuration(model.clipIndex("Reload")))

  proc archerArrowEffect(level: int32): ParticleEffectKind =
    if level >= 2: ArrowWakeTier2
    elif level == 1: ArrowWakeTier1
    else: ArrowWake

  proc projectileFlights(): seq[ParticleFlight] =
    for shot in run.world.projectiles:
      if shot.impactTick == 0:
        continue
      let kind =
        case shot.kind
        of UnitArrow:
          archerArrowEffect(run.world.researchLevel(shot.owner, KeenflightArrows))
        of TowerArrow: ArrowWake
        of MagicShot: MagicBolt
        of FireShot, CannonShell: Fireball
        of SiegeStone: SiegeFireTrail
      result.add ParticleFlight(kind: kind, owner: shot.owner,
        origin: projectileOrigin(shot), target: projectileDestination(shot),
        elapsed: (float32(run.world.tick - shot.launchTick) + frameAlpha) /
          TickRate.float32,
        duration: (shot.impactTick - shot.launchTick).float32 / TickRate.float32,
        seed: cast[uint32](shot.sourceId xor shot.startTick))

  proc emitTickParticles(plannedReleases: Table[int32, int32]) =
    ## Ranged impact effects come from resolved shots. Melee still hits on strike.
    for shot in run.world.projectileImpacts:
      let kind =
        case shot.kind
        of UnitArrow, TowerArrow: CombatSparks
        of MagicShot: MagicBurst
        of FireShot, CannonShell: FireBurst
        of SiegeStone: CatapultImpact
      particles.emitParticleBurst(kind, projectileDestination(shot), owner = shot.owner)
    for unit in run.world.units:
      if unit.kind == KnightUnit:
        if unit.mountedAttackTick == run.world.tick:
          let target = particleTargetPosition(unit.mountedAttackTarget)
          if target.found:
            let model = unitModels[unit.owner][unit.kind]
            mountedBattles.recordMountedAttack(unit.id, unit.owner, run.world.tick,
              unit.kind, target.position, unitYaw(unit),
              model.clipDuration(unitClips[unit.owner][unit.kind][AttackAnimation]), 0)
        continue
      if unit.kind notin {PeonUnit, SoldierUnit, SkeletonUnit, SpiderUnit}:
        continue
      if not unit.releasedAttack(run.world.tick, plannedReleases.getOrDefault(unit.id)):
        continue
      if shownUnit(unit):
        let target = particleTargetPosition(unit.targetId, true)
        if target.found:
          particles.emitParticleBurst(CombatSparks, target.position, owner = unit.owner)

  ## Frame

  var
    lastFrameTime = epochTime()
    lastMeasuredFrame: MonoTime
    frameTimeMs: float32
    plannedReleases: Table[int32, int32]
  const Step = 1.0'f32 / float32(TickRate)

  proc advanceRenderedMatch(packet = RoomMessage()) =
    ## Advances one tick and converts its combat transitions into particles.
    plannedReleases.clear()
    for unit in run.world.units:
      if unit.attackReleaseTick > 0:
        plannedReleases[unit.id] = unit.attackReleaseTick
    let previousTick = run.world.tick
    captureUnitPoses()
    if network == nil:
      when defined(embedViewer):
        advanceGame(recordMetrics = false)
      else:
        advanceGame()
    else:
      network.applyPacket(packet)
      observeHumanCommunication(network, packet)
    attackAlerts.observeAttackAlerts(run.world, attackAlertPlayer(),
      enabled = transport.targetTick < 0 and transport.restoreTick < 0)
    buildingDamageTracker.observeBuildingDamage(run.world)
    syncMountedCombatAtTick()
    advanceUnitGaits()
    feedLvdActions(observeTick = true)
    if run.world.tick > previousTick:
      recordUnitTracks()
      observeCatapultAttacks()
      catapultSplashes.recordCatapultSplashes(run.world)
      emitTickParticles(plannedReleases)
    when not defined(embedViewer):
      let audible = not captureHidden and window.focused and transport.playing and
        transport.speed == 1 and transport.targetTick < 0 and
        transport.restoreTick < 0 and matchMenu == HiddenMatchMenu
      for event in battleAudio.observeBattleSounds(run.world, viewMode,
          options.playerSlot - 1, audible):
        if event.global:
          playSound(event.cue)
        else:
          playWorldSound(event.cue, event.position, cameraTarget)
    when not defined(embedHooks):
      if network == nil: captureCheckpoint()

  when defined(takeScreenshot):
    applyScreenshotCamera(cameraDistance)
    if existsEnv("CAM_X"):
      cameraTarget.x = getEnv("CAM_X").parseFloat.float32 - mapHalf()
    if existsEnv("CAM_Z"):
      cameraTarget.z = getEnv("CAM_Z").parseFloat.float32 - mapHalf()
    if existsEnv("VIEW_MODE"):
      viewMode = int32(getEnv("VIEW_MODE").parseInt)
    if existsEnv("SHOW_TILES"):
      showTiles = getEnv("SHOW_TILES").parseBool
    if existsEnv("SIM_SECONDS"):
      let wanted = int32(getEnv("SIM_SECONDS").parseFloat * TickRate.float64)
      while run.world.tick < wanted and
          ((not run.replayMode and run.maximumTicks == 0) or
            run.world.tick < run.maximumTicks) and
          not run.world.over:
        advanceGame()
      sceneDirty = true
    if primaryId == NoEntity:
      for structure in run.world.buildings:
        if structure.owner == LightPlayer and
            structure.kind == TownHallBuilding and
            structure.state != BuildingDying:
          primaryId = structure.id
          break
      selectedIds.setLen(0)
      if primaryId != NoEntity:
        selectedIds.add primaryId
      for unit in run.world.units:
        if selectedIds.len >= 10:
          break
        if unit.owner == LightPlayer and
            unit.state != UnitDying and not unit.state.isInsideBuilding:
          selectedIds.add unit.id
  var screenshotFrame = 0

  var
    viewingClock: ViewingClock
    cameraSeekSerial = -1
    networkPresentation: NetworkPresentation

  proc reloadMatch() =
    ## Reuses models and textures while replacing the map and playback history.
    if run.mapSeed != assetSeed or playerFactions !=
        teamlooks.playerFactions(run.mapSeed,
          run.world.diplomacy.settings, run.world.players.len):
      raise newException(GraphicsError,
        "A renderer reload requires the same map seed and player factions")
    let playback = transport
    resetMatchState()
    transport.playing = playback.playing
    transport.setPlaybackSpeed(playback.speed)
    transport.repeating = playback.repeating
    seekCheckpoints.captureSeekCheckpoint(run)
    resetHudTooltips()
    resetHumanCommunication()
    matchMenu = HiddenMatchMenu
    quit = MatchQuit()
    surrenderPending = false
    currentSight.setLen(0)
    displayedRanges.setLen(0)
    particles.clearParticles()
    catapultSplashes.setLen(0)
    harvesting.clearHarvest()
    clickMarks.advanceClickMarks(ClickMarkDuration)
    attackClickMarks.advanceClickMarks(ClickMarkDuration)
    damageTrails = DamageTrailTracker()
    refreshWorldLabels()
    scenery = grovePlacements(
      run.world.map.treeWood, run.mapSeed, run.world.map.forestRocks, run.world.map.boulders
    )
    rebakeScene(initial = true)
    actionCam.resetDirector()
    actionCam.mapSpan = mapHalf() * 2
    cameraSeekSerial = -1
    viewingClock = ViewingClock()
    viewingDt = 0
    viewingSeeking = false
    if hooks.ready != nil:
      hooks.ready(actionCam)
    lastFrameTime = epochTime()

  when defined(embedHooks):
    include embed_runtime
    emitEmbedRuntimeReady()
  elif not defined(embedViewer):
    if not captureHidden:
      holdSplash(sk, window, splash)
  if hooks.ready != nil:
    hooks.ready(actionCam)
  when not defined(embedViewer):
    proc serveCogentReplay() =
      ## Applies what the player's cogent asked of the replay on screen, then
      ## reports what is showing, so the cogent is told when each change is
      ## done. A live match reports itself and takes nothing.
      var applied: seq[tuple[kind, tag, problem: string]]
      if run.replayMode:
        for command in takeReplayCommands():
          case command.kind
          of ControlReplay:
            if command.playing.isSome:
              if command.playing.get: transport.play()
              else: transport.pause()
            if command.speed.isSome:
              transport.setPlaybackSpeed(int32(command.speed.get))
            if command.loop.isSome:
              transport.repeating = command.loop.get
            if command.seekTick.isSome or command.stepTicks != 0:
              let wanted =
                if command.seekTick.isSome: command.seekTick.get
                else: int(transport.tick) + command.stepTicks
              # A seek keeps playing or stays paused, as playback was.
              transport.seekTo(
                int32(clamp(wanted, 0, int(transport.timelineEnd))),
                play = false
              )
            applied.add ("replay_control_applied", command.tag, "")
          of MoveCamera:
            var problem = ""
            if command.automatic.isSome and command.automatic.get:
              if not actionCam.enabled:
                actionCam.toggle(followSelection)
            else:
              # A camera the cogent placed stays where it was put.
              actionCam.takeManual()
              followSelection = false
            if command.unit.isSome:
              let index = run.world.unitIndex(int32(command.unit.get))
              if index >= 0:
                cameraTarget = renderPoint(run.world.units[index])
              else:
                problem = "No unit " & $command.unit.get & " is alive now."
            if command.x.isSome:
              cameraTarget.x = clamp(float32(command.x.get) - mapHalf(),
                -mapHalf(), mapHalf())
              cameraTarget.z = clamp(float32(command.y.get) - mapHalf(),
                -mapHalf(), mapHalf())
            if command.zoom.isSome:
              cameraDistance = clamp(float32(command.zoom.get), MinZoom, MaxZoom)
            if command.view.isSome:
              viewMode = int32(command.view.get)
            applied.add ("replay_camera_moved", command.tag, problem)
          of CloseReplay:
            leaveMatch = true
      let
        moving = transport.targetTick >= 0 or transport.restoreTick >= 0
        # A looping replay seeks to its start by itself when it ends.
        restarting = moving and transport.automaticSeek
      reportPlayback(Playback(
        replay: run.replayMode,
        live: not run.replayMode,
        name: replayName(options.replayPath),
        tick: int(transport.tick),
        endTick: int(transport.timelineEnd),
        tickRate: TickRate,
        playing: transport.playing,
        seeking: moving and not restarting,
        ended: restarting or (transport.timelineEnd > 0 and
          transport.tick >= transport.timelineEnd),
        loop: transport.repeating,
        speed: int(transport.speed),
        cameraX: cameraTarget.x + mapHalf(),
        cameraY: cameraTarget.z + mapHalf(),
        zoom: cameraDistance,
        automatic: actionCam.enabled,
        view: int(viewMode),
        players: run.config.players.len,
        mapSize: int(mapHalf() * 2)
      ))
      for change in applied:
        postReplayChange(change.kind, change.tag, change.problem)
      if run.replayMode and replayRequested():
        # The cogent asked for another replay: the menu loop opens it.
        leaveMatch = true

  var benchmarkFinished = false
  window.onFrame = proc() =
    defer:
      worldSelectionButtons = {}
      mapPingPointerCaptured = false
    when defined(embedHooks):
      embedDrainCommands()
      if run == nil:
        discard beginScreenshotFrame(captureTarget, window, captureHidden)
        setRenderViewport(window.size)
        clearFrame(color(0.063, 0.075, 0.102, 1.0), depth = false)
        window.presentFrame(0)
        return
    applyPresentedSelection()
    when defined(emscripten) and not defined(embedViewer):
      pumpBrowserReplaySave()
    when not defined(embedViewer):
      when defined(cogent) or defined(agentServer):
        pumpLocalPlayers(run, network == nil and transport.playing)
      pumpCogent(run, int(options.playerSlot) - 1, network)
    # AppKit can invoke the frame callback while restoring the window frame.
    if window.desktopFullscreenChanging:
      return
    when not defined(embedViewer):
      window.updateCogentPanel()
    if hooks.beforeFrame != nil:
      hooks.beforeFrame()
    when defined(frameBench): beginBenchFrame(window)
    beginBenchmarkFrame("lvd", window.size)
    profileBlock "frame":
      discard beginScreenshotFrame(captureTarget, window, captureHidden)
      updateSounds()
      window.updateCursorConfinement(preferences.edgeScrolling)
      window.updateKeyboardGrab()
      if hooks.reload != nil and hooks.reload():
        reloadMatch()
      if worldAtlasSize != sk.atlas.size:
        refreshWorldLabels()
      let dt = frameDelta(lastFrameTime, Step)
      let frameTime = getMonoTime()
      if lastMeasuredFrame != MonoTime():
        let elapsedMs = (frameTime - lastMeasuredFrame).inNanoseconds.float32 * 0.000001'f
        if frameTimeMs == 0:
          frameTimeMs = elapsedMs
        else:
          frameTimeMs += (elapsedMs - frameTimeMs) * min(elapsedMs * 0.003'f, 1.0'f)
      lastMeasuredFrame = frameTime
      rangeGlowTime += dt
      let audioActive = not captureHidden and window.focused and transport.playing and
        transport.speed == 1 and transport.targetTick < 0 and
        transport.restoreTick < 0 and matchMenu == HiddenMatchMenu
      if audioWasActive and not audioActive and not run.world.over:
        stopSounds()
      audioWasActive = audioActive
      viewingDt = viewingClock.viewingDelta(window)
      viewingSeeking = transport.targetTick >= 0 or transport.restoreTick >= 0
      if not transport.playing or viewingSeeking:
        viewingDt = 0
      if cameraSeekSerial != transport.seekSerial:
        actionCam.resetDirector(transport.automaticSeek)
        cameraSeekSerial = transport.seekSerial
      sk.uiScale = gameUiScale(window)
      sk.mousePos = window.mousePos.vec2 / sk.uiScale
      let gameplayBindings = inputBindings
      inputBindings = maskShortcutBindings(gameplayBindings,
        shortcutHeldButtons + shortcutFrameButtons)
      profileBlock "camera":
        updateCamera(dt)
      inputBindings = gameplayBindings
      let recorded =
        if run.recorder != nil: int32(run.recorder.data.hashes.len)
        else: int32(run.replayPlayer.data.hashes.len)
      transport.sync(run.world.tick, recorded, run.world.over)
      # After the sync, so the cogent's seeks are held to the real length
      # and it is told where playback truly is.
      when not defined(embedViewer):
        serveCogentReplay()
      if network != nil:
        connection.stats.tickRate = network.relayTickRate
        connection.pump()
        if quitToMenu and networkDisconnected(network):
          finishDeparture()
          return
        if network.reopenedLobby() or network.client.events.len > 0:
          if not quit.confirmed or network.client.snapshot.room.len == 0:
            finishDeparture()
            return
          if not quitToMenu:
            network.client.requestLeaveRoom()
            quitToMenu = true
        transport.playing = not quitToMenu and not network.finished and
          network.client.snapshot.phase == rooms.Playing
        transport.setSpeed(0)
        run.historyPlayback = false
        networkPresentation.startFrame(dt)
        if not quitToMenu:
          try:
            network.flushSubmissions()
            var packet: RoomMessage
            let started = epochTime()
            while not network.finished and
                connection.takeTick(packet, network.relayTickRate):
              advanceRenderedMatch(packet)
              inc connection.stats.playedTicks
              networkPresentation.appliedTick()
              if epochTime() - started > 0.012: break
          except RoomsError as error:
            network.abort(error.msg)
        connection.pump()
        if not quitToMenu:
          network.resumeControllers()
        let assignedSlot = int32(network.humanPlayerFor(network.client.participant) + 1)
        if options.playerSlot != assignedSlot:
          options.playerSlot = assignedSlot
          surrenderPending = false
          viewMode = assignedSlot
          selectedIds.setLen(0)
          primaryId = NoEntity
          cancelGameplayGestures()
        transport.sync(run.world.tick, run.world.tick, run.world.over)
      else:
        if connection != nil:
          connection.pump()
          if resultsNetwork != nil and (resultsNetwork.reopenedLobby() or
              connection.client.events.len > 0):
            leaveMatch = true
            return
        when defined(embedHooks):
          if not embedRenderFrameActive:
            let restoreTick = transport.takeRestore()
            if restoreTick >= 0:
              embedStartSeek(restoreTick, transport.playing)
            elif transport.targetTick >= 0:
              let tgt = transport.targetTick
              transport.targetTick = -1
              embedStartSeek(tgt, transport.playing)
            if embedSeekActive:
              embedStepSeekSlice()
              inc embedSeekSliceCount
              if embedSeekActive and (not embedScrubbing) and (embedSeekSliceCount mod 2 != 0):
                embedNotifyAfterPresent()
                return
            else:
              embedSeekSliceCount = 0
              feedLvdActions(observeTick = true)
              let frameStart = epochTime()
              run.historyPlayback = true
              if transport.playing:
                if run.world.tick >= recorded or run.world.over:
                  transport.playing = false
                  transport.accumulator = 0.0'f32
                else:
                  let maxAcc = max(Step * 2.0'f32, 0.10'f32 * embedSpeed)
                  transport.accumulator = min(transport.accumulator + dt * embedSpeed, maxAcc)
                  var ticksPlanned = int(transport.accumulator / Step)
                  let remaining = max(0, int(recorded - run.world.tick))
                  if ticksPlanned > remaining:
                    ticksPlanned = remaining
                  profileBlock "simulate":
                    var stepped = 0
                    while stepped < ticksPlanned and
                        run.world.tick < recorded and
                        not run.world.over:
                      if stepped > 0 and (epochTime() - frameStart) >= EmbedSimBudgetSeconds:
                        # Shed excess backlog so high speeds stay responsive at 60 FPS.
                        transport.accumulator = min(transport.accumulator, Step)
                        break
                      transport.accumulator = max(0.0'f32, transport.accumulator - Step)
                      run.historyPlayback = true
                      let ticksLeft = ticksPlanned - stepped
                      if ticksPlanned > 2 and ticksLeft > 2:
                        advanceGame(recordMetrics = false)
                        buildingDamageTracker.observeBuildingDamage(run.world)
                      else:
                        advanceRenderedMatch()
                      if run.hashCheck.mismatches == 0 and run.world.tick > embedMaxVerifiedTick:
                        embedMaxVerifiedTick = run.world.tick
                      when declared(embedOnSimTick):
                        embedOnSimTick()
                      captureEmbedCheckpoint()
                      inc stepped
                      transport.sync(run.world.tick, recorded, run.world.over)
                  if run.world.tick >= recorded or run.world.over:
                    transport.playing = false
                    transport.accumulator = 0.0'f32
              else:
                transport.accumulator = 0.0'f32
            ensureEmbedUnitModelsForWorld()
        else:
          let skipSimForRenderFrame =
            when defined(embedViewer): embedRenderFrameActive else: false
          if not skipSimForRenderFrame:
            let restoreTick = transport.takeRestore()
            if restoreTick >= 0:
              restoreTo(restoreTick)
              transport.sync(run.world.tick, recorded, run.world.over)
            feedLvdActions(observeTick = true)
            transport.startFrame(
              (if run.replayMode: dt else: dt * LiveMatchSpeed), TickRate)
            let frameStart = epochTime()
            run.historyPlayback = transport.inHistory
            profileBlock "simulate":
              while transport.shouldTick(frameStart):
                if atLiveTickCap(run.world.tick, run.maximumTicks, transport.live):
                  break
                run.historyPlayback = transport.inHistory
                advanceRenderedMatch()
                let recordedNow =
                  if run.recorder != nil: int32(run.recorder.data.hashes.len)
                  else: int32(run.replayPlayer.data.hashes.len)
                transport.sync(run.world.tick, recordedNow, run.world.over)
      let completed = not run.replayMode and (run.world.over or
        (run.maximumTicks > 0 and run.world.tick >= run.maximumTicks))
      if not run.replayMode and run.recorder != nil:
        session.updateRecording(run.recorder.data, completed, encodeReplay)
      when not defined(emscripten):
        if replaySaving.beginAutomaticReplaySave(saveAutomatically, completed):
          try:
            saveToLibrary()
          except CatchableError as error:
            saveError = "Cannot save replay: " & error.msg
      elif not defined(embedViewer):
        if saveAutomatically and not run.replayMode and run.recorder != nil and
            not automaticSaveAttempted and not browserReplaySavePending() and
            matchResultsVisible():
          automaticSaveAttempted = true
          try:
            saveToLibrary()
          except CatchableError as error:
            saveError = error.msg
      if not quitToMenu and quit.quitReady(network):
        if network == nil or networkDisconnected(network):
          if network != nil and network.client != nil:
            network.client.requestLeaveRoom()
          quitToMenu = network != nil
          finishDeparture()
          return
        network.client.requestLeaveRoom()
        quitToMenu = true
      let
        useRenderFrame =
          when defined(embedViewer): embedRenderFrameActive else: false
        activeTick =
          when defined(embedViewer):
            if embedRenderFrameActive: embedRenderFrame.tick else: run.world.tick
          else:
            run.world.tick
        activeOver =
          when defined(embedViewer):
            if embedRenderFrameActive: embedRenderFrame.over else: run.world.over
          else:
            run.world.over
        activeEditCount = treeEditCount()
        treeViewChanged = placedTreeView != viewMode or
          placedRestoreEpoch != run.world.restoreEpoch
      if not useRenderFrame:
        feedLvdActions()
      actionCam.direct(
        cameraTarget, cameraDistance, viewingDt,
        activeOver or transport.tick >= transport.timelineEnd,
        transport.repeating,
        window.viewSize.x.float32 / max(window.viewSize.y.float32, 1),
        RtsFollowLift
      )
      when defined(embedViewer):
        let seekInProgress =
          when defined(embedHooks): embedSeekActive else: false
        let embedNeedsDraw =
          embedPendingLoadedNotify or
          transport.playing or
          seekInProgress or
          embedScrubbing or
          embedChrome or
          sceneDirty or
          embedForceRebake or
          treeViewChanged or
          activeEditCount != placedEditCount or
          embedRenderFrameSeq != embedLastDrawnRenderFrameSeq or
          activeTick != embedLastDrawnTick or
          viewMode != embedLastDrawnViewMode or
          window.viewSize != embedLastDrawnSize or
          abs(cameraTarget.x - embedLastDrawnCamX) > 1e-4'f32 or
          abs(cameraTarget.z - embedLastDrawnCamZ) > 1e-4'f32 or
          abs(cameraDistance - embedLastDrawnCamDist) > 1e-4'f32
        if not embedNeedsDraw:
          if not seekInProgress:
            embedPresentedCommandSeq = embedPendingCommandSeq
          when defined(embedHooks):
            embedNotifyAfterPresent()
          return
      let active = not useRenderFrame and simulationActive(transport)
      if useRenderFrame:
        when defined(embedViewer):
          fillRenderFrameCurrentSight(currentSight)
          stoneRenderer.updateSight(currentSight, int(renderFrameMapSide()),
            vec2(-mapHalf()))
        frameAlpha = 0.0'f32
      else:
        harvesting.updateHarvest(run.world, dt, viewer = viewMode - 1, paused = not active)
        currentSight = run.world.renderVisibilityValues(viewMode, CurrentSightMask)
        stoneRenderer.updateSight(currentSight, run.world.map.side.int,
          vec2(-mapHalf()))
        pruneSelection()
        frameAlpha =
          if network != nil:
            networkPresentation.frameAlpha(
              connection.playback, connection.stats, networkTime(),
              network.relayTickRate)
          elif active:
            clamp(transport.accumulator / Step, 0.0'f32, 1.0'f32)
          else:
            0.0'f32
        observeCatapultAttacks()
        mountedBattles.expireMountedAttacks(run.world.tick)
        updateBuildingFires()
        targetFlash.advanceTargetFeedback(dt)
        if active:
          particles.advanceParticles(dt)
          clickMarks.advanceClickMarks(dt)
          attackClickMarks.advanceClickMarks(dt)
      inc framesSinceRebake
      if treeViewChanged or activeEditCount != placedEditCount:
        sceneDirty = true
      let canRebakeScenery =
        when defined(embedViewer):
          (not embedScrubbing and (embedForceRebake or activeEditCount != placedEditCount or sceneDirty)) or
            (embedScrubbing and framesSinceRebake >= 12)
        else:
          showTiles or framesSinceRebake >= RebakeFrameGap
      # Viewers with equal discovered counts can still know different trees.
      # Never let one player's props flash for a frame in another player's POV.
      if sceneDirty and (treeViewChanged or canRebakeScenery):
        profileBlock "rebake":
          rebakeScene()
      if showTiles and edgesDirty:
        updateTerrainEdges(liveWalkable)
        edgesDirty = false
      let
        aspect = window.viewSize.x.float32 / max(window.viewSize.y.float32, 1)
        view = cameraView()
        projection = perspective(45.0'f32, aspect, 0.1'f32, 1000.0'f32)
        viewProjection = projection * view
        cameraForward = normalize(cameraTarget - cameraEye)
        barCameraRight = normalize(cross(cameraForward, vec3(0, 1, 0)))
        barCameraUp = normalize(cross(barCameraRight, cameraForward))
      inputBindings = maskShortcutBindings(gameplayBindings,
        shortcutHeldButtons + shortcutFrameButtons)
      if matchMenu == HiddenMatchMenu and window.focused and not bindingCapture and
          not humanCommunicationBlocksGameplay():
        # A new or resized window may not have presented a matching viewport yet.
        updateWorldSelection(viewProjection)
        updatePlayerOrder(viewProjection)
      else:
        cancelGameplayGestures()
      inputBindings = gameplayBindings
      shortcutFrameButtons = {}
      let
        pingViewer =
          if playerMode(): options.playerSlot - 1
          elif viewMode > 0: viewMode - 1
          else: -1'i32
        visiblePings = run.activeMapPings(pingViewer)
        visibleAttackAlerts = attackAlerts.activeAttackAlerts(run.world,
          attackAlertPlayer())
      profileBlock "drawWorld":
        const UnitCullRadius = 2.5'f32
        sunShadowsSuppressed = preferences.disableShadows
        let
          cameraFrustum = extractFrustumPlanes(viewProjection)
          shadowsActive = sunShadowsActive()
        # Match GotA's short palette fades and fixed light direction.
        scene.toon.setArenaHour(
          clockHour(float32(activeTick) + frameAlpha, TickRate))
        setEnvironmentPalette(scene.toon)

        profileBlock "prepare unit poses":
          unitSamples.clear()
          var count = 0
          if useRenderFrame:
            when defined(embedViewer):
              unitPoseSlots.setLen(0)
              for u in embedRenderFrame.units:
                if not renderFrameUnitVisible(u):
                  continue
                let
                  wx = u.x - mapHalf()
                  wz = u.z - mapHalf()
                  pos = vec3(wx, surfaceHeight(wx, wz), wz)
                if not shadowsActive and
                    not frustumIntersectsSphere(cameraFrustum, pos, UnitCullRadius):
                  continue
                let
                  owner = int(u.owner)
                  uKind = UnitKind(min(int(u.kind), UnitKind.high.ord))
                if owner < 0 or owner >= unitModels.len or unitModels[owner][uKind] == nil:
                  continue
                let
                  slotOrd = min(int(u.animSlot), AnimationSlot.high.ord)
                  animSlot =
                    if embedRenderFrame.over and AnimationSlot(slotOrd) == RunAnimation:
                      IdleAnimation
                    else:
                      AnimationSlot(slotOrd)
                  model = renderFrameUnitModel(u, unitModels[owner][uKind])
                  clip =
                    if animSlot == AttackAnimation and (u.flags and RufWoodAxe) != 0 and
                        (u.flags and RufChopping) != 0:
                      model.clipIndex("Sword_Attack")
                    else:
                      unitClips[owner][uKind][animSlot]
                  rawTime = float32(u.animPhase) / float32(TickRate)
                  animTime =
                    if animSlot in {DeathAnimation, VictoryAnimation}:
                      min(rawTime, model.clipDuration(clip))
                    elif animSlot in {AttackAnimation, AttackAlternateAnimation} and
                        uKind != PeonUnit:
                      uKind.attackClipTime(rawTime, model.clipDuration(clip))
                    else:
                      rawTime
                if count == unitPoses.len:
                  unitPoses.add CharacterPose()
                scene.prepareCharacter(unitPoses, count, unitSamples, model,
                  pos, u.facing, clip, animTime)
                inc count
              unitPoses.setLen(count)
          else:
            unitPoseSlots.setLen(run.world.units.len)
            for unitIndex, unit in run.world.units:
              if not shownUnit(unit):
                unitPoseSlots[unitIndex] = -1
                continue
              if not shadowsActive and
                  not frustumIntersectsSphere(cameraFrustum, renderPoint(unit), UnitCullRadius):
                unitPoseSlots[unitIndex] = -1
                continue
              let
                model = renderUnitModel(unit, unitModels[unit.owner][unit.kind])
                clip = renderUnitClip(
                  unit, model, unitClips[unit.owner][unit.kind][renderAnimation(unit)]
                )
              let animTime = renderUnitTime(unit, model, clip)
              if count == unitPoses.len:
                unitPoses.add CharacterPose()
              if unit.hasMovingAttack:
                # The lower body has a second, independent gait clock.
                scene.prepareUnitCharacter(
                  unitPoses[count], unit, model, clip, animTime, movingAttack = true)
              else:
                scene.prepareCharacter(unitPoses, count, unitSamples, model,
                  renderPoint(unit), renderFacing(unit), clip, animTime)
              unitPoseSlots[unitIndex] = count
              inc count
            unitPoses.setLen(count)

        profileBlock "prepare den lizards":
          if useRenderFrame:
            denLizardPoses.setLen(0)
          else:
            let seconds = (run.world.tick.float32 + frameAlpha) / TickRate.float32
            var denCount = 0
            for structure in run.world.buildings:
              if not structure.denLizardVisible(shownBuilding(structure)):
                continue
              let
                sample = denLizardSample(structure.id, seconds)
                part = buildingArt.completedBuildingPart(structure.kind,
                  buildingCentre(structure), structure.owner)
                origin = part.position -
                  buildingArt.completedOffsets[structure.kind] * part.scale
                position = origin + rotateY(part.rotation) *
                  (sample.offset * part.scale) + vec3(0, DenLizardFloor, 0)
                tileX = int32(floor(position.x + mapHalf()))
                tileY = int32(floor(position.z + mapHalf()))
              if not run.world.renderTileVisible(viewMode, tileX, tileY):
                continue
              if not shadowsActive and
                  not frustumIntersectsSphere(cameraFrustum, position, UnitCullRadius):
                continue
              if denCount == denLizardPoses.len:
                denLizardPoses.add CharacterPose()
              scene.prepareCharacter(denLizardPoses[denCount], denLizard, position,
                part.rotation + sample.facing,
                (if sample.walking: denWalkClip else: denIdleClip),
                sample.animationTime)
              inc denCount
            denLizardPoses.setLen(denCount)

        proc drawWorldUnits() {.measure.} =
          ## Draws the prepared poses for both shadow maps and the main view.
          let cullFrustum =
            if scene.sunDepthPass: extractFrustumPlanes(sunDepthPassMvp())
            else: cameraFrustum
          for pose in unitPoses.mitems:
            if frustumIntersectsSphere(cullFrustum, pose.position, UnitCullRadius):
              scene.drawCharacter(pose)
          for pose in denLizardPoses.mitems:
            if frustumIntersectsSphere(cullFrustum, pose.position, UnitCullRadius):
              scene.drawCharacter(pose)

        if sunShadowsActive():
          profileBlock "shadow depth":
            sunDepthPasses(window.viewSize):
              drawTerrainSunDepth()
              drawWorldBuildingsSunDepth()
              scene.sunDepthPass = true
              drawWorldUnits()
              scene.sunDepthPass = false
        let requestedAaSamples = preferences.antiAliasing.aaSampleCount
        aaTarget.bindMultisampleTarget(window.size, requestedAaSamples,
          captureTarget.framebuffer)
        setRenderViewport(window.viewSize)
        setMultisampling(aaTarget.sampleCount > 0)
        clearFrame(color(0.05, 0.06, 0.09, 1.0))
        scene.toon.drawBackground()
        updateTerrainVision()
        drawTerrain(viewProjection, showTiles)
        drawWorldBuildings(viewProjection)
        if not useRenderFrame:
          drawUnitTracks(viewProjection)
        beginCharacters(scene, window, view, projection, cameraEye)
        drawWorldUnits()
        finishCharacters(scene)
        if useRenderFrame:
          when defined(embedViewer):
            drawRenderFrameSiegeStones(viewProjection)
        else:
          drawSiegeStones(viewProjection)
        if waterBodies.len > 0:
          if preferences.simpleWater:
            for body in waterBodies:
              drawSimpleWaterBody(body, viewProjection, terrainFog = true)
          else:
            prepareWaterEffects()
            captureScene(window.size)
            for body in waterBodies:
              drawWaterBody(body, viewProjection, cameraEye, window.size,
                scene.toon.lightDirection, scene.toon.highlightColor,
                ivec4(0, 0, window.viewSize.x, window.viewSize.y), reflected = false,
                terrainFog = true)
            setRenderViewport(window.viewSize)
        if useRenderFrame:
          when defined(embedViewer):
            particles.drawParticles(
              viewProjection,
              barCameraRight,
              barCameraUp,
              cameraForward,
              (if viewMode == 0: @[] else: currentSight),
              int(renderFrameMapSide()), vec2(-mapHalf()),
              viewer = viewMode - 1, clipToSight = true,
              flights = renderFrameProjectileFlights()
            )
            drawRenderFrameWorldBars(
              viewProjection,
              barCameraRight,
              barCameraUp,
              dt
            )
        else:
          drawSelectedOutline(view, projection, viewProjection)
          drawTargetOutline(view, projection, viewProjection)
          drawQueuedBuildGhosts(viewProjection)
          drawBuildGhost(viewProjection)
          drawSpellEffects(viewProjection, barCameraRight, barCameraUp, visiblePings)
          particles.drawParticles(
            viewProjection,
            barCameraRight,
            barCameraUp,
            cameraForward,
            (if viewMode == 0: @[] else: currentSight),
            run.world.map.side.int, vec2(-mapHalf()),
            viewer = viewMode - 1, clipToSight = true,
            flights = projectileFlights()
          )
          harvestBars.clear()
          harvestBars.addHarvestBillboards(harvesting, run.world, viewMode - 1, harvestAnchor)
          harvestBars.draw(viewProjection, barCameraRight, barCameraUp)
          clickMarks.drawClickMarks(viewProjection)
          attackClickMarks.drawClickMarks(viewProjection)
          drawSelectedAttackRange(viewProjection)
          drawSelectedOrderTrails(viewProjection)
          drawSelectedOrderMarkers(viewProjection)
          if lineGesture.active and lineGesture.dragging:
            worldShapes.clear()
            let color = orderFeedbackColor(lineGesture.attackMove)
            var strokePoints: seq[Vec3]
            for point in lineGesture.stroke:
              let
                x = point.x.float32 - mapHalf()
                z = point.y.float32 - mapHalf()
              strokePoints.add vec3(x, surfaceHeight(x, z) + 0.10'f, z)
            worldShapes.addPolyline(strokePoints, color, 0.035'f)
            for target in lineGesture.targets:
              let point = target.destinationPoint()
              let x = point.x.float32 - mapHalf()
              let z = point.y.float32 - mapHalf()
              worldShapes.addCircle(vec3(x, surfaceHeight(x,z) + 0.14'f32, z),
                0.30'f32, color)
            worldShapes.draw(viewProjection)
          if showPaths:
            worldShapes.clear()
            for unit in run.world.units:
              if unit.id == 0 or unit.state == UnitDying or not shownUnit(unit):
                continue
              if unit.pathIndex >= int32(unit.path.len):
                continue
              let color = teamColors[unit.owner]
              var points: seq[Vec3]
              let now = renderPoint(unit)
              points.add vec3(now.x, now.y + 0.2'f32, now.z)
              for i in int(unit.pathIndex) ..< unit.path.len:
                points.add movementMarkerPoint(unit.routeWaypoint(i)) + vec3(0, 0.2'f, 0)
              if points.len >= 2:
                worldShapes.addPolyline(points, color)
            worldShapes.draw(viewProjection)
          drawWorldBars(
            viewProjection,
            barCameraRight,
            barCameraUp,
            dt
          )
        aaTarget.resolveMultisampleTarget(captureTarget.framebuffer)
      block embedUiPass:
       when defined(embedViewer):
         if not embedChrome:
           break embedUiPass
       profileBlock "ui":
        prepareUi(sk)
        var menuOrigin: Vec2
        if matchMenu == HiddenMatchMenu:
          sk.beginPixelUi(window)
          for ping in visiblePings:
            if ping.kind == NeutralPing: continue
            let
              age = (float32(run.world.tick - ping.tick) + frameAlpha) / TickRate.float32
              top = mapPingFlareTop(mapPingFlareGround(ping), barCameraRight, age)
              point = screenPosition(top, viewProjection)
            if point.x >= 0 and point.y >= 0 and
                point.x < window.viewSize.x.float32 and point.y < window.viewSize.y.float32:
              sk.drawMapPingBadge(point / sk.uiScale, ping.kind, age)
          if RepairOrderIcon in sk.atlas.entries:
            let
              frustum = extractFrustumPlanes(viewProjection)
              viewWorld = run.world.previewWorld()
            for unit in viewWorld.units:
              if unit.kind != PeonUnit or not shownUnit(unit) or
                  unit.state == UnitDying or unit.hp <= 0:
                continue
              let activeRepair = unit.state in {UnitToRepair, UnitRepairing}
              var queuedRepair = false
              if not activeRepair and (viewMode == 0 or
                  unit.owner == viewMode - 1 or
                  (options.playerSlot > 0 and unit.owner == options.playerSlot - 1)):
                for order in unit.orderQueue:
                  if order.kind == ActionRepair:
                    queuedRepair = true
                    break
              if not activeRepair and not queuedRepair:
                continue
              let anchor = renderPoint(unit) +
                vec3(0, UnitHeights[PeonUnit] + 0.65'f32, 0)
              if not frustumIntersectsSphere(frustum, anchor, 1.5'f32):
                continue
              let point = screenPosition(anchor, viewProjection)
              if point.x >= 0 and point.y >= 0 and
                  point.x < window.viewSize.x.float32 and
                  point.y < window.viewSize.y.float32:
                const BadgeSize = 22.0'f32
                let
                  origin = point / sk.uiScale - vec2(BadgeSize * 0.5'f32, BadgeSize)
                  rim =
                    if unit.state == UnitRepairing: rgbx(255, 224, 130, 255)
                    elif activeRepair: rgbx(232, 196, 110, 235)
                    else: rgbx(119, 189, 240, 220)
                sk.drawRect(origin - vec2(1), vec2(BadgeSize + 2), rim)
                sk.drawRect(origin, vec2(BadgeSize), rgbx(18, 21, 28, 225))
                sk.drawSprite(RepairOrderIcon, origin + vec2(3),
                  vec2(BadgeSize - 6), rim)
        else:
          let dialogHeight = case matchMenu
            of ConfirmQuitMenu: 220.0'f
            of ConfirmSurrenderMenu: 316.0'f
            of CompletingQuitMenu: 160.0'f
            else: 0.0'f
          menuOrigin = sk.beginLvdMatchMenu(window, matchMenu == MatchSettings,
            panelHeight = dialogHeight)
        let beforeHud = transport
        if matchMenu == HiddenMatchMenu:
          block:
            let
              bindings = inputBindings
              pointer = sk.mousePos
            defer:
              inputBindings = bindings
              sk.mousePos = pointer
            if worldSelectionButtons != {}:
              inputBindings = maskShortcutBindings(bindings, worldSelectionButtons)
            if mapPingGesture.active or mapPingPointerCaptured:
              sk.mousePos = vec2(-10000)
            drawUi(
              sk,
              window,
              transport,
              cameraTarget,
              cameraDistance,
              viewMode,
              primaryId,
              selectedIds,
              followSelection,
              actionCam,
              teamColors,
              if connection != nil: connection.stats else: nil,
              commandMenuArmed = shortcutState.armed,
              pings = visiblePings,
              alerts = visibleAttackAlerts,
              cameraPitch = cameraPitch
            )
          case hudBuildMenuRequest
          of OpenBuildMenu: openWorkerBuildMenu()
          of CloseBuildMenu:
            cancelGameplayGestures()
            pendingBuild = -1
          of KeepBuildMenu: discard
          if hudControlGroupRequest >= 0:
            lastControlGroupTap.slot = -1
            discard selectControlGroup(hudControlGroupRequest, actionCam)
            hudControlGroupRequest = -1
          checkAttackSelection()
          let commandHint =
            if pendingBuild >= 0: "Click to pay now / Shift-click or Shift-drag to queue unpaid"
            elif shortcutState.armed: "Build: choose a building / Esc cancels"
            elif attackGroundArmed: "Attack ground: click to aim / Friendly fire / Shift queues / Esc cancels"
            elif attackMoveArmed: "Attack: click or right-drag / Shift queues / Esc cancels"
            elif repairArmed: "Repair a damaged building you own / Esc cancels"
            else: ""
          sk.drawHudNotices(window, commandHint)
          drawSelectionBox(
            sk,
            window,
            selectionPressPosition,
            selectionStarted
          )
        if network != nil: transport = beforeHud
        if matchMenu != HiddenMatchMenu:
          resetHudTooltips()
          let origin = menuOrigin
          try:
            if quitToMenu:
              sk.menuLabel("Leaving match...", origin, 464)
            elif quit.confirmed:
              sk.menuLabel("Waiting for surrender to take effect...", origin, 464)
            elif matchMenu == MatchSettings:
              let
                shadowsWereDisabled = preferences.disableShadows
                waterWasSimple = preferences.simpleWater
                previousAa = preferences.antiAliasing
                previousTreeLod = preferences.treeLod
              if sk.lvdSettingsPanel(window, preferences, "Polyworld LvD", origin,
                  frameTimeMs = frameTimeMs, activeAaSamples = aaTarget.sampleCount):
                matchMenu = PauseMenu
              if preferences.treeLod != previousTreeLod:
                clearSceneProps()
                closePropPack(grove.trees)
                grove.trees = generateGrove(
                  run.mapSeed, {LightTree}, withStumps = true,
                  treeLod = preferences.treeLod.ord
                ).trees
                placeSceneProps()
                bakeProps()
                framesSinceRebake = 0
                sceneDirty = false
              if preferences.disableShadows != shadowsWereDisabled or
                  preferences.simpleWater != waterWasSimple or
                  preferences.antiAliasing != previousAa or
                  preferences.treeLod != previousTreeLod:
                frameTimeMs = 0
                lastMeasuredFrame = MonoTime()
            elif matchMenu == ConfirmQuitMenu:
              let surrendering = surrenderPlayer(network) >= 0
              let disconnected = surrendering and not surrenderPending and
                not canSurrenderMatch(network)
              case sk.drawQuitConfirmation(origin, quit.target, surrendering, disconnected)
              of CancelSurrender: matchMenu = PauseMenu
              of ConfirmSurrender:
                quit.confirmMatchQuit(network, surrenderPending)
                if quit.confirmed:
                  matchMenu = CompletingQuitMenu
              of NoSurrenderChoice: discard
            elif matchMenu == ConfirmSurrenderMenu:
              if not canSurrenderMatch(network) or surrenderPending:
                matchMenu = PauseMenu
              else:
                let paused = if network == nil: not transport.playing
                  else: network.client.snapshot.flag
                case sk.drawSurrenderConfirmation(origin, paused)
                of CancelSurrender:
                  matchMenu = PauseMenu
                of ConfirmSurrender:
                  if submitMatchSurrender(network):
                    surrenderPending = true
                    matchMenu = HiddenMatchMenu
                of NoSurrenderChoice:
                  discard
            else:
              let
                paused = if network == nil: not transport.playing
                  else: network.client.snapshot.flag
                activeMatch = network == nil or
                  network.client.snapshot.phase in {rooms.Playing, Waiting}
                surrenderAvailable = not surrenderPending and
                  canSurrenderMatch(network)
                surrenderY =
                  when defined(emscripten) and defined(embedViewer): 220.0'f
                  else: 276.0'f
                exitY = surrenderY + (if surrenderAvailable: 56.0'f else: 0.0'f)
                helpY = surrenderY + 112
              var controller = network == nil
              if network != nil:
                for seat in network.client.snapshot.seats:
                  if seat.owner == network.client.participant: controller = true
              sk.menuLabel(if matchResultsVisible(): "Match ended"
                elif paused: "Match paused" else: "Match running", origin, 464)
              if sk.lobbyButton(if matchResultsVisible(): "View results" else: "Return to game",
                origin + vec2(0, 52), 464):
                resetResultsDismissed()
                matchMenu = HiddenMatchMenu
              if sk.lobbyButton(if paused: "Resume match" else: "Pause match",
                origin + vec2(0, 108), 464,
                enabled = controller and activeMatch and not matchResultsVisible()):
                if network == nil: transport.togglePlay()
                else:
                  network.client.send(RoomMessage(kind: PauseMatch,
                    match: network.client.match, flag: not paused))
              if sk.lobbyButton("Settings", origin + vec2(0, 164), 464):
                matchMenu = MatchSettings
              when defined(emscripten) and not defined(embedViewer):
                let saveLabel = if browserReplaySaveFailed: "Download unsaved replay"
                  elif browserReplaySavePending(): "Saving replay..."
                  else: "Save replay"
                if sk.lobbyButton(saveLabel, origin + vec2(0, 220), 464,
                    enabled = browserReplaySaveFailed or (run.recorder != nil and
                      not run.replayMode and not browserReplaySavePending())):
                  if browserReplaySaveFailed:
                    discard downloadUnsavedBrowserReplay()
                  else:
                    saveToLibrary()
              elif not defined(emscripten):
                if sk.lobbyButton("Save replay", origin + vec2(0, 220), 464,
                    enabled = run.recorder != nil and not run.replayMode):
                  saveToLibrary()
              if surrenderAvailable and
                  sk.drawMatchSurrenderButton(origin + vec2(0, surrenderY), network):
                matchMenu = ConfirmSurrenderMenu
              if hudResultsNetwork == nil or
                  hudResultsNetwork.client.snapshot.phase in {rooms.Ended, Desynced, Lobby}:
                let label = if hudResultsNetwork != nil: "Return to lobby"
                  elif surrenderPlayer(network) >= 0: "Quit to Main Menu"
                  else: "Return to menu"
                if sk.lobbyButton(label,
                  origin + vec2(0, exitY), 464):
                  if hudResultsNetwork == nil and surrenderPlayer(network) >= 0:
                    quit.target = QuitMainMenu
                    matchMenu = ConfirmQuitMenu
                  else:
                    leaveMatch = returnToMatchLobby(hudResultsNetwork)
                    if leaveMatch and hudResultsNetwork != nil:
                      matchExitAction = ReturnToLobby
              if network != nil and sk.lobbyButton("Quit to Main Menu",
                origin + vec2(0, if activeMatch: exitY else: exitY + 56), 464):
                quit.target = QuitMainMenu
                if matchAlreadyEnded(network):
                  quit.confirmMatchQuit(network, surrenderPending)
                  if quit.confirmed:
                    matchMenu = CompletingQuitMenu
                else:
                  matchMenu = ConfirmQuitMenu
              sk.menuLabel(if network == nil: "Use Pause match to stop the game."
                else: "Unused slots join next match; existing kingdoms can change controllers.",
                origin + vec2(0, helpY), 464)
              sk.menuLabel("Drag: select group / Shift: add / Ctrl+A: all units",
                origin + vec2(0, helpY + 36), 464)
              sk.menuLabel("Right drag: formation / A: attack / Shift: queue",
                origin + vec2(0, helpY + 72), 464)
          except CatchableError as error:
            saveError = error.msg
          when not defined(emscripten):
            if matchMenu == PauseMenu:
              if saveError.len > 0:
                sk.menuLabel(saveError, origin + vec2(0, 500), 464, MenuAccent)
              elif replaySaving.savedPath.len > 0:
                sk.menuLabel("Replay saved to your library.",
                  origin + vec2(0, 500), 464, MenuAccent)
            elif saveError.len > 0:
              sk.menuLabel(saveError, origin + vec2(0, 340), 464)
          elif not defined(embedViewer):
            let message = if saveError.len > 0: saveError
              elif savedTicks >= 0 or browserReplaySaveFailed: browserReplaySaveStatus
              else: ""
            if matchMenu == PauseMenu and message.len > 0:
              sk.menuLabel(sk.fittedLabel(message, 464, "LobbyBody"),
                origin + vec2(0, 500), 464, MenuAccent)
        if matchMenu == HiddenMatchMenu and hooks.overlay != nil:
          hooks.overlay()
        when not defined(embedViewer):
          sk.drawCogentPanel(window)
        if matchMenu == HiddenMatchMenu and mapPingWheelOpen():
          sk.drawMapPingWheel(mapPingWheelCenter(), mapPingWheelSelection(window.mousePos.vec2))
        sk.finishUi()
        if matchMenu == HiddenMatchMenu:
          drawStatsOverlay(sk, window, teamColors)
          if matchExitAction != NoMatchExit:
            if matchExitAction == ReplayAgain:
              matchExitAction = NoMatchExit
              resetResultsDismissed()
              transport.seekTo(0, play = true)
            elif matchExitAction == ReturnToMenu:
              matchExitAction = NoMatchExit
              leaveMatch = true
            elif matchExitAction == WatchReplay:
              leaveMatch = true
            else:
              leaveMatch = returnToMatchLobby(hudResultsNetwork)
              if not leaveMatch: matchExitAction = NoMatchExit
          when not defined(emscripten):
            if saveAutomatically and matchResultsVisible() and saveError.len > 0:
              sk.beginPixelUi(window)
              sk.menuLabel(saveError, vec2(24, 24), 1000, MenuAccent)
              sk.finishUi()
          elif not defined(embedViewer):
            if not run.replayMode and matchResultsVisible() and saveError.len > 0:
              sk.beginPixelUi(window)
              sk.menuLabel(saveError, vec2(24, 24), 1000, MenuAccent)
              sk.finishUi()
        # A HUD action can close chat. Settings manages its own text fields.
        if matchMenu == HiddenMatchMenu:
          window.syncRuneInput(
            (humanCommunicationTyping() or
              (when defined(embedViewer): false else: cogentPanelTyping())) and
            window.focused
          )
        if humanCommunicationBlocksGameplay(): cancelGameplayGestures()
      finishHumanCommunicationFrame()
      if not window.buttonDown[MouseLeft]:
        pingClickStarted = false
      if hooks.frame != nil and hooks.frame():
        leaveMatch = true
      if endBenchmarkFrame(run.world.tick.int):
        benchmarkFinished = true
        when not defined(emscripten):
          window.closeRequested = true
        return
      when not defined(emscripten):
        if captureFrame(window, screenshotFrame, 3, "light_vs_dark.png"):
          window.closeRequested = true
          leaveMatch = true
      profileBlock "present":
        window.presentFrame(
          when defined(embedViewer): 0
          else: (if captureActive(): 0 else: framePaceHz)
        )
        presentedProjection = viewProjection
        presentedSize = window.viewSize
        when defined(embedViewer):
          embedLastDrawnTick = activeTick
          embedLastDrawnViewMode = viewMode
          embedLastDrawnSize = window.viewSize
          embedLastDrawnCamX = cameraTarget.x
          embedLastDrawnCamZ = cameraTarget.z
          embedLastDrawnCamDist = cameraDistance
          embedLastDrawnRenderFrameSeq = embedRenderFrameSeq
          if not seekInProgress:
            embedPresentedCommandSeq = embedPendingCommandSeq
          when defined(embedHooks):
            embedNotifyAfterPresent()
        reportDirectorFrame(
          actionCam, transport, cameraDistance, int32(run.hashCheck.mismatches)
        )
        reportReplayFrame(run.world.tick, int32(run.hashCheck.mismatches))
    if noteProfileFrame():
      when not defined(emscripten):
        window.closeRequested = true

  window.onButtonPress = proc(button: Button) =
    when defined(embedHooks):
      if run == nil: return
      if button == KeyHome:
        embedResetCameraNow()
        return
      if button in {KeyEqual, NumpadAdd}:
        actionCam.takeManual()
        cameraDistance = clamp(cameraDistance * 0.85'f32, 8.0'f32, 400.0'f32)
        return
      if button in {KeyMinus, NumpadSubtract}:
        actionCam.takeManual()
        cameraDistance = clamp(cameraDistance / 0.85'f32, 8.0'f32, 400.0'f32)
        return
      if button == KeyA and not window.actionDown(ControlInput):
        actionCam.toggle(followSelection)
        return
      if button == KeyV:
        viewMode = (viewMode + 1) mod int32(run.world.players.len + 1)
        terrainVisionTick = int32.low
        terrainVisionMode = int32.low
        sceneDirty = true
        embedForceRebake = true
        return
      if PauseInput.matches(button):
        if embedSeekActive:
          embedSeekActive = false
          embedSeekTarget = -1
          embedSeekResumePlaying = false
          transport.pause()
        elif transport.playing:
          transport.pause()
        else:
          let totalTicks = int32(run.replayPlayer.data.hashes.len)
          if run.world.tick >= totalTicks or run.world.over:
            embedStartSeek(0, resumePlaying = true)
          else:
            transport.playing = true
        return
      if not embedChrome and MenuInput.matches(button):
        return
    let pressedAt = getMonoTime()
    let eventPoint = window.selectionEventPoint(button)
    if button != DoubleClick:
      applyPresentedSelection()
    window.captureCursorConfinement(button)
    if mapPingGesture.active:
      if button == KeyEscape or MenuInput.matches(button):
        mapPingGesture.active = false
      if button in {MouseLeft, MouseRight, MouseMiddle}:
        mapPingPointerCaptured = true
      return
    checkAttackSelection()
    if button == MouseRight and matchMenu == HiddenMatchMenu and
        not bindingCapture and window.cancelTrainingAt(
          eventPoint / max(sk.uiScale, 0.001'f)):
      cancelGameplayGestures()
      trainingQueueClick = true
      return
    if button == MouseRight and matchMenu == HiddenMatchMenu and playerMode() and
        not bindingCapture and not humanCommunicationBlocksGameplay() and
        (not customBindingsEnabled or OrderInput.matches(button)) and
        cancelBuildOnRightClick():
      return
    if button == MouseLeft and pendingBuild < 0 and
        not window.mouseOverBuildCommands(
          eventPoint / max(sk.uiScale, 0.001'f)):
      shortcutState.cancelShortcut()
    if bindingCapture: return
    if matchMenu == HiddenMatchMenu and humanCommunicationKey(button):
      lastControlGroupTap.slot = -1
      controlGroupFocusPending = false
      shortcutState.resetShortcut()
      cancelGameplayGestures()
      pendingBuild = -1
      attackMoveArmed = false
      window.syncRuneInput(humanCommunicationTyping())
      return
    if matchMenu == HiddenMatchMenu and humanCommunicationBlocksGameplay():
      cancelGameplayGestures()
      return
    if button == KeyBacktick and matchMenu == HiddenMatchMenu and playerMode() and
        not run.historyPlayback and not window.scaleModifier and
        not window.actionDown(ControlInput) and
        not window.buttonDown[KeyLeftAlt] and not window.buttonDown[KeyRightAlt]:
      if button notin shortcutHeldButtons:
        shortcutHeldButtons.incl button
        shortcutFrameButtons.incl button
        var target = mapPingTargetAt(eventPoint)
        if target.valid and target.tile == NoTile and presentedSize.x > 0 and
            presentedSize == window.viewSize:
          target.tile = resolveMapPingTile(target, presentedProjection)
          target.valid = target.tile != NoTile
        if target.valid:
          mapPingGesture = MapPingGesture(active: true, startedAt: pressedAt,
            target: target)
      return
    if matchMenu == HiddenMatchMenu and hooks.key != nil:
      if hooks.key(button, actionCam):
        return
    if button == KeyTab and buildingTabHeld:
      return
    let locationSlot = cameraLocationSlot(button)
    if locationSlot >= 0 and matchMenu == HiddenMatchMenu and
        not button.lvdInputBound and not window.scaleModifier and
        not window.buttonDown[KeyLeftControl] and
        not window.buttonDown[KeyRightControl] and
        not window.buttonDown[KeyLeftAlt] and not window.buttonDown[KeyRightAlt]:
      if button in cameraLocationHeldButtons:
        return
      cameraLocationHeldButtons.incl button
      if window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]:
        cameraBookmarks.saveCameraLocation(locationSlot, cameraTarget,
          cameraDistance)
        if playerMode():
          run.world.setPurchaseFeedback(options.playerSlot - 1,
            "Camera location " & cameraLocationLabel(locationSlot) & " saved")
        playSound(SelectSound)
      elif cameraBookmarks.recallCameraLocation(locationSlot, cameraTarget,
          cameraDistance):
        followSelection = false
        controlGroupFocusPending = false
        actionCam.takeManual()
      return
    let
      key = shortcutKey(button)
      groupSlot = controlGroupSlot(key)
      commandInput = matchMenu == HiddenMatchMenu and playerMode()
      commandGroup = run.world.buildingCommandGroup(
        if commandInput and not run.historyPlayback and
            (key != '\0' or button == KeyTab): options.playerSlot - 1
        else: -1'i32, selectedIds, primaryId)
      commandIds = commandGroup.ids
      actions =
        if key != '\0' and commandInput:
          run.world.contextualActions(options.playerSlot - 1, commandIds) +
            {IdlePeonShortcut, TownHallCycleShortcut}
        else:
          ShortcutActions({})
    if button == KeyTab and commandGroup.next != NoEntity and
        not matchResultsVisible() and not window.scaleModifier and
        not window.actionDown(ControlInput) and
        not window.buttonDown[KeyLeftAlt] and not window.buttonDown[KeyRightAlt]:
      primaryId = commandGroup.next
      buildingTabHeld = true
      resetHudTooltips()
      playSound(SelectSound)
      return
    if groupSlot >= 0 and commandInput and not run.historyPlayback and
        not matchResultsVisible():
      let
        control = window.buttonDown[KeyLeftControl] or window.buttonDown[KeyRightControl]
        alt = window.buttonDown[KeyLeftAlt] or window.buttonDown[KeyRightAlt]
        shift = window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]
        saveGroup = not shift and (control or (window.scaleModifier and alt))
        addGroup = shift and not control and not alt and
          not window.scaleModifier
        plain = not window.scaleModifier and not alt and not shift
        buildNumber = shortcutState.armed and
          currentShortcuts.buildMenuAction(key, actions) >= 0
      if saveGroup or (not buildNumber and
          (addGroup or (plain and hudControlGroups[groupSlot].len > 0))):
        if button in controlGroupHeldButtons:
          return
        controlGroupHeldButtons.incl button
        shortcutHeldButtons.incl button
        shortcutFrameButtons.incl button
        if saveGroup:
          lastControlGroupTap.slot = -1
          controlGroupFocusPending = false
          shortcutState.cancelShortcut()
          hudControlGroups.saveControlGroup(groupSlot, run.world,
            options.playerSlot - 1, selectedIds, primaryId)
          playSound(SelectSound)
        elif addGroup:
          lastControlGroupTap.slot = -1
          controlGroupFocusPending = false
          shortcutState.cancelShortcut()
          if hudControlGroups.addToControlGroup(groupSlot, run.world,
              options.playerSlot - 1, selectedIds):
            playSound(SelectSound)
        else:
          if selectControlGroup(groupSlot, actionCam):
            let now = networkTime()
            if lastControlGroupTap.slot == groupSlot and
                now - lastControlGroupTap.at <= ControlGroupDoubleTapSeconds:
              lastControlGroupTap.slot = -1
              controlGroupFocusPending = true
            else:
              lastControlGroupTap = (slot: groupSlot, at: now)
        return
    lastControlGroupTap.slot = -1
    if key != '\0':
      if button == KeyX and matchMenu != HiddenMatchMenu and
          window.runeInputEnabled:
        return
      let
        wasArmed = shortcutState.armed
        modified = window.scaleModifier or window.actionDown(ControlInput) or
          window.buttonDown[KeyLeftAlt] or window.buttonDown[KeyRightAlt]
        targeting = pendingBuild >= 0 or attackMoveArmed or attackGroundArmed or
          repairArmed or castArmed >= 0 or lineGesture.active or rightOrderStarted or
          selectionStarted
        shiftQueue = window.actionDown(ShiftInput)
        shiftQueuesWork = shiftQueue and button == KeyX and
          currentShortcuts.queuedProductionUsesKey(actions, "X")
        cancelOnly = button == KeyX and not wasArmed and
          (not commandInput or modified or targeting or
            (shiftQueue and not shiftQueuesWork))
      if wasArmed and pendingBuild >= 0 and commandInput and not modified and
          currentShortcuts.buildMenuAction(key, actions) < 0:
        # Escape, Cancel or a stray key leaves placement for the open menu.
        shortcutState.consumeShortcut(key)
        shortcutHeldButtons.incl button
        shortcutFrameButtons.incl button
        pendingBuild = -1
        return
      let
        matched = shortcutState.pressShortcut(currentShortcuts, key,
          epochTime(), gameplay = commandInput or cancelOnly,
          modified = modified and not cancelOnly,
          actions = if cancelOnly: {CancelSiteShortcut}
            else: actions + {CancelSiteShortcut})
      if matched.consumed:
        shortcutHeldButtons.incl button
        shortcutFrameButtons.incl button
        if not wasArmed and shortcutState.armed:
          openWorkerBuildMenu()
        if matched.action in [IdlePeonShortcut.ord, TownHallCycleShortcut.ord]:
          let
            owner = options.playerSlot - 1
            hall = matched.action == TownHallCycleShortcut.ord
            id = if hall: run.world.nextTownHall(owner, primaryId)
              else: run.world.nextIdlePeon(owner, primaryId)
          if id != NoEntity:
            cancelGameplayGestures()
            pendingBuild = -1
            selectedIds = @[id]
            primaryId = id
            followSelection = false
            actionCam.takeManual()
            cameraTarget =
              if hall: buildingCentre(run.world.buildings[run.world.buildingIndex(id)])
              else: renderPoint(run.world.units[run.world.unitIndex(id)])
            playSound(SelectSound)
          return
        if matched.action == CancelSiteShortcut.ord:
          if matchMenu != HiddenMatchMenu:
            if matchMenu != CompletingQuitMenu:
              matchMenu = if matchMenu in {MatchSettings, ConfirmSurrenderMenu, ConfirmQuitMenu}:
                  PauseMenu
                else: HiddenMatchMenu
            cancelGameplayGestures()
            return
          cancelGameplayGestures()
          pendingBuild = -1
          if not targeting and playerMode():
            let player = options.playerSlot - 1
            var cancelled = false
            for id in (if cancelOnly: selectedIds else: commandIds):
              if run.world.selectedEntityOwner(id) == player:
                queueCancel(player, id)
                cancelled = true
            if cancelled: playSound(CancelSound)
          return
        if matched.action >= 0 and performAudibleShortcut(run.world,
            options.playerSlot - 1, commandIds, ShortcutAction(matched.action),
            deferred = shiftQueue):
          selectionStarted = false
          minimapPanning = false
          lineGesture.cancelLine()
          rightOrderStarted = false
        return
    # Combat owns its configured attack key whenever units are selected.
    if matchMenu == HiddenMatchMenu and playerMode() and
        AttackMoveInput.matches(button) and not window.scaleModifier and
        not window.actionDown(ControlInput) and
        not window.buttonDown[KeyLeftAlt] and not window.buttonDown[KeyRightAlt]:
      if button in attackPressedButtons: return
      attackPressedButtons.incl button
      if run.world.armSelectedAttackMove(options.playerSlot - 1, selectedIds):
        pressAttackModifier(button)
        shortcutState.cancelShortcut()
        selectionStarted = false
        minimapPanning = false
        return
    when not defined(embedViewer):
      if window.scaleKey(button, preferences, sk.uiScale, "Polyworld LvD"): return
    if MenuInput.matches(button):
      if lineGesture.active:
        lineGesture.cancelLine()
        rightOrderStarted = false
        attackMoveArmed = false
        repairArmed = false
        return
      rightOrderStarted = false
      if matchMenu == HiddenMatchMenu and
          (pendingBuild >= 0 or attackMoveArmed or attackGroundArmed or
            repairArmed or castArmed >= 0):
        if repairArmed: cancelSelectionGesture()
        pendingBuild = -1
        attackMoveArmed = false
        attackGroundArmed = false
        repairArmed = false
        castArmed = -1
        return
      if matchMenu != CompletingQuitMenu:
        matchMenu = if matchMenu == HiddenMatchMenu: PauseMenu
          elif matchMenu in {MatchSettings, ConfirmSurrenderMenu, ConfirmQuitMenu}:
            PauseMenu
          else: HiddenMatchMenu
      if matchMenu != HiddenMatchMenu:
        resetHudTooltips()
        cancelGameplayGestures()
      return
    if FullscreenInput.matches(button):
      window.setFullscreen(not window.isFullscreen)
      return
    # F1 through F8 are camera locations, so the tile overlay moved off F6.
    if button == KeyF9 and matchMenu == HiddenMatchMenu and
        window.actionDown(ShiftInput) and not window.scaleModifier and
        not window.actionDown(ControlInput) and
        not window.buttonDown[KeyLeftAlt] and not window.buttonDown[KeyRightAlt]:
      showTiles = not showTiles
      if showTiles:
        rebakeScene(initial = true)
      return
    if handleChromeKey(button): return
    if matchMenu != HiddenMatchMenu: return
    captureSelectionPress(button, eventPoint, pressedAt, playerMode())
    if button == DoubleClick:
      applyPresentedSelection()
    if window.scaleModifier or window.actionDown(ControlInput) or
        window.buttonDown[KeyLeftAlt] or window.buttonDown[KeyRightAlt]:
      return
    if AttackMoveInput.matches(button) and not window.actionDown(ControlInput) and
        not window.scaleModifier:
      return
    if PauseInput.matches(button):
      if network == nil: transport.togglePlay()
    elif CameraInput.matches(button): actionCam.toggle(followSelection)
    elif ShadingInput.matches(button): scene.toggleShading()
    elif StopInput.matches(button):
      if button in shortcutHeldButtons: return
      shortcutHeldButtons.incl button
      shortcutFrameButtons.incl button
      cancelGameplayGestures()
      if playerMode():
        let player = options.playerSlot - 1
        for id in selectedIds:
          if run.world.selectedEntityOwner(id) == player:
            queueCancel(player, id)
            playSound(CancelSound)
        pendingBuild = -1
        attackMoveArmed = false
    elif button == KeyV and spectatorScoresVisible():
      viewMode = (viewMode + 1) mod int32(run.world.players.len + 1)

  window.onButtonRelease = proc(button: Button) =
    when defined(embedHooks):
      if run == nil: return
    let eventPoint = window.selectionEventPoint(button)
    if button == KeyBacktick and mapPingGesture.active:
      if matchMenu == HiddenMatchMenu and not bindingCapture and playerMode() and
          not run.historyPlayback and not humanCommunicationBlocksGameplay():
        let wheelOpen = mapPingWheelOpen()
        let kind = if wheelOpen: mapPingWheelSelection(eventPoint) else: NeutralPing
        if not wheelOpen or kind != NeutralPing:
          pendingMapPings.add (mapPingGesture.target, kind)
      mapPingGesture.active = false
    captureSelectionRelease(button, eventPoint)
    when defined(linux) and not defined(emscripten):
      # Windy sends X11's double-click event just after the left-button release.
      if button != MouseLeft: applyPresentedSelection()
    else:
      applyPresentedSelection()
    if button == KeyTab: buildingTabHeld = false
    releaseAttackModifier(button)
    humanCommunicationRelease(button)
    shortcutState.releaseShortcut(shortcutKey(button))
    shortcutHeldButtons.excl button
    controlGroupHeldButtons.excl button
    cameraLocationHeldButtons.excl button

  window.onRune = proc(rune: Rune) =
    if matchMenu == HiddenMatchMenu:
      discard humanCommunicationRune(rune)

  window.onFocusChange = proc() =
    window.updateCursorConfinement()
    window.updateKeyboardGrab()
    shortcutState.cancelShortcut()
    if not window.focused:
      stopSounds()
      resetHudTooltips()
      cancelHumanCommunicationInput()
      shortcutState.resetShortcut()
      shortcutHeldButtons = {}
      shortcutFrameButtons = {}
      attackPressedButtons = {}
      resetControlGroupInput()
      buildingTabHeld = false
      cancelGameplayGestures()
      window.syncRuneInput(false)

  when defined(embedViewer) and defined(emscripten):
    emscripten_set_main_loop(embedMainLoopStep, 0, 1)
  else:
    while not window.closeRequested and not leaveMatch and not benchmarkFinished:
      pollEvents()
      when not defined(emscripten):
        if not captureHidden:
          window.updateWindowSettings()
      waitForDisplay()
  window.onFrame = nil
  window.onButtonPress = nil
  clearPlayerCommands()
  window.onButtonRelease = nil
  shortcutState.resetShortcut()
  endShortcutEditing()
  var recordingFailure: string
  when not defined(emscripten):
    var libraryFailure: string
  if run != nil and not run.replayMode:
    try:
      saveRecording()
    except CatchableError as error:
      recordingFailure = "Cannot save replay: " & error.msg
    when not defined(emscripten):
      if replaySaving.shouldSaveReplayOnExit(saveAutomatically):
        try:
          saveToLibrary()
        except CatchableError as error:
          libraryFailure = "Cannot save replay: " & error.msg
  clickMarks.closeClickMarks()
  attackClickMarks.closeClickMarks()
  worldShapes.closeShapeRenderer()
  rangeGlow.closeFxRenderer()
  worldBarRenderer.closeWorldBarRenderer()
  selectionOutline.closeSelectionOutline()
  particles.closeParticles()
  stoneRenderer.close()
  harvestBars.closeWorldBarRenderer()
  finishGameProfile()
  when not defined(emscripten):
    if libraryFailure.len > 0:
      raise newException(ReplaySaveError, libraryFailure)
  if recordingFailure.len > 0:
    when defined(emscripten):
      raise newException(MenusError, recordingFailure)
    else:
      raise newException(ReplayExportError, recordingFailure)
  result = quitToMenu

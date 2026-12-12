## Capture a concrete line matchup using the same deployment as the balance simulator.
## nim c -d:release --out:tmp/lvd_line_capture tools/lvd/capture_matchup_lines.nim
## tmp/lvd_line_capture trace MATCHUP-u0 SEED TRACE_DIRECTORY
## tmp/lvd_line_capture FRAMES.rgba MATCHUP-u0 SEED
## Raw output is 1280x720 RGBA at 24 fps.
import std/[math, os, strutils, tables]
import chroma, opengl, pixie, vmath, windy
import polyworld/[characters, chargen, pathing, shadows, quadterrain, toon]
import polyworld/assets as sharedAssets

import ../../games/light_vs_dark/[appearances, assets]
import ../../games/light_vs_dark/tests/trafficfixture
import balance_rules, matchup_lines

const
  Width = 1280
  Height = 720
  Aspect = Width.float32 / Height.float32

proc runBattle(world: World, folder: string, onTick: proc() {.closure.} = nil): array[2, int] =
  let orders = matchupLineOrders()
  let trace = open(folder / "formation.csv", fmWrite)
  defer: trace.close()
  trace.writeLine("tick,id,team,kind,x,y,hp,state,target,attackMove,tileX,tileY,animation,animationTicks,targetsInRange,fallingBack,standGround")
  let actions = open(folder / "actions.csv", fmWrite)
  defer: actions.close()
  actions.writeLine("tick,owner,action,source,target,x,y")
  let hits = open(folder / "hits.csv", fmWrite)
  defer: hits.close()
  hits.writeLine("tick,owner,kind,id,hpLost")
  var health = initTable[int32, int32]()
  for unit in world.units:
    health[unit.id] = unit.hp
  var remaining: array[2, int]
  for unit in world.units: inc remaining[unit.owner]
  while world.tick < TickRate * 180 and remaining[0] > 0 and remaining[1] > 0:
    world.tickWorld(orders)
    remaining = [0, 0]
    for shot in world.projectiles:
      if shot.kind == UnitArrow and shot.launchTick == world.tick and shot.impactTick > world.tick:
        actions.writeLine($world.tick & "," & $shot.owner & ",arrow," & $shot.sourceId & "," &
          $shot.targetId & "," & $toFloat32(shot.origin.x) & "," & $toFloat32(shot.origin.y))
    for unit in world.units:
      if unit.kind in {SoldierUnit, KnightUnit} and unit.animationTicks == 0 and
          unit.animation in {AttackAnimation, AttackAlternateAnimation}:
        actions.writeLine($world.tick & "," & $unit.owner & ",swing," & $unit.id & "," &
          $unit.targetId & "," & $toFloat32(unit.body.pos.x) & "," & $toFloat32(unit.body.pos.y))
      let previousHp = health.getOrDefault(unit.id, unit.hp)
      if unit.hp < previousHp:
        hits.writeLine($world.tick & "," & $unit.owner & "," & $unit.kind & "," &
          $unit.id & "," & $(previousHp - unit.hp))
      health[unit.id] = unit.hp
      if unit.hp <= 0: continue
      inc remaining[unit.owner]
      var targetsInRange = 0
      for foe in world.units:
        if foe.owner != unit.owner and foe.hp > 0 and world.unitVisible(unit.owner, foe) and
            unit.targetInAttackRange(foe, unitOf(unit.owner, unit.kind).rangeTiles):
          inc targetsInRange
      trace.writeLine($world.tick & "," & $unit.id & "," & $unit.owner & "," & $unit.kind & "," &
        $toFloat32(unit.body.pos.x) & "," & $toFloat32(unit.body.pos.y) & "," &
        $unit.hp & "," & $unit.state & "," & $unit.targetId & "," & $unit.attackMove & "," &
        $unit.tile.x & "," & $unit.tile.y & "," & $unit.animation & "," & $unit.animationTicks & "," & $targetsInRange & "," & $unit.attackMoveFallingBack & "," & $unit.standGround)
    if onTick != nil: onTick()
  result = remaining

proc arenaPoint(point: FixedVec2, height = 0'f): Vec3 =
  vec3(toFloat32(point.x) - 40'f, height, toFloat32(point.y) - 40'f)

proc onScreen(viewProjection: Mat4, point: Vec3): Vec2 =
  let clip = viewProjection * vec4(point.x, point.y, point.z, 1)
  vec2((clip.x / clip.w + 1'f) * Width.float32 / 2,
    (1'f - clip.y / clip.w) * Height.float32 / 2)

proc writeText(image: Image, font: Font, value: string, x, y, width, size: float32,
    tint: Color, align = LeftAlign) =
  font.size = size
  font.paint.color = tint
  image.fillText(font.typeset(value, vec2(width, 80), hAlign = align), translate(vec2(x, y)))

proc armyName(world: World, owner: int32): string =
  var counts: array[UnitKind, int]
  for unit in world.units:
    if unit.owner == owner: inc counts[unit.kind]
  var labels: seq[string]
  for (kind, name) in [(ArcherUnit, "ARCHERS"), (SoldierUnit, "SOLDIERS"),
      (KnightUnit, "RIDERS"), (ClericUnit, "HEALERS")]:
    if counts[kind] > 0: labels.add $counts[kind] & " " & name
  labels.join(" + ")

proc capture(path, label: string, seed: int32) =
  let world = prepareLineMatch(label, seed)
  let names = [world.armyName(0), world.armyName(1)]
  let upgrade = label.split('-')[^1].toUpperAscii
  let ground = world.map.terrain[0]
  let mapOffset = pathing.HalfGrid - world.map.side.float32 / 2
  let terrainTransform = translate(vec3(mapOffset - ground.originX.float32, 0, mapOffset - ground.originZ.float32))
  let window = newWindow("Tier 1 battle capture", ivec2(Width, Height),
    visible = false, vsync = false)
  defer: window.close()
  window.makeContextCurrent()
  loadExtensions()
  var framebuffer, colorBuffer, depthBuffer: GLuint
  glGenFramebuffers(1, framebuffer.addr)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glGenRenderbuffers(1, colorBuffer.addr)
  glBindRenderbuffer(GL_RENDERBUFFER, colorBuffer)
  glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, Width, Height)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, colorBuffer)
  glGenRenderbuffers(1, depthBuffer.addr)
  glBindRenderbuffer(GL_RENDERBUFFER, depthBuffer)
  glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, Width, Height)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, depthBuffer)
  doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
  glBindFramebuffer(GL_FRAMEBUFFER, 0)
  defer:
    glDeleteRenderbuffers(1, colorBuffer.addr)
    glDeleteRenderbuffers(1, depthBuffer.addr)
    glDeleteFramebuffers(1, framebuffer.addr)

  initTerrain(NoTrees, GeneratedTerrain, NoRocks, settings = TerrainAssets(size: 64))
  installImmutableLayers(world.map.terrain)
  bakeTerrain(rebuildWalkability = false)
  let
    scene = newCharacterScene(window)
    library = readManifest(ChargenLibrary)
    roster = readCharacterRoster()
    frame = newImage(Width, Height)
    regular = readFont("../polyworld_art/fonts/Rubik-Regular.ttf")
    bold = readFont("../polyworld_art/fonts/Rubik-Bold.ttf")
    navy = parseHtmlColor("#0b1119")
    white = parseHtmlColor("#eff3f9")
    gold = parseHtmlColor("#e5bf78")
    muted = parseHtmlColor("#a4b3c8")
    team = [parseHtmlColor("#8ad8fa"), parseHtmlColor("#dfadef")]
  scene.useToonShading()
  scene.setToonHour(12)
  let palette = paletteAtHour(12)
  setEnvironmentPalette(palette.highlight, palette.shadow, -sunDirection)
  var models = initTable[(int32, UnitKind), CharacterModel]()
  var totals: array[2, int]
  for unit in world.units:
    inc totals[unit.owner]
    let key = (unit.owner, unit.kind)
    if key notin models:
      models[key] = loadUnitModel(library, roster.players[unit.owner][unit.kind.ord], unit.kind)
  var poses = newSeq[CharacterPose](world.units.len)
  var focus = vec3(0.75'f, 0, 0)
  var halfHeight = 8.6'f
  var frames = 0
  var finalFall = vec3(0)
  var hasFinalFall = false
  let raw = open(path, fmWrite)
  defer: raw.close()

  proc drawFrame(extraFrames = 1, resultLabel = "", deathAge = 0'f) =
    var
      low = vec3(1e6'f)
      high = vec3(-1e6'f)
      count: array[2, int]
      poseCount = 0
    for unit in world.units:
      let point = arenaPoint(unit.body.pos)
      if unit.hp > 0:
        low = min(low, point)
        high = max(high, point)
        inc count[unit.owner]
      elif unit.animationTicks > 2 * TickRate:
        continue
      let
        model = models[(unit.owner, unit.kind)]
        heading = direction(unit.body.facing)
        yaw = arctan2(toFloat32(heading.x), toFloat32(heading.y))
        clip = model.clipIndex(unit.kind.unitClip(unit.animation))
        age = unit.animationTicks.float32 / TickRate.float32 + (if unit.hp <= 0: deathAge else: 0'f)
        sample = if unit.animation == DeathAnimation: min(age, model.clipDuration(clip)) else: age
      scene.prepareCharacter(poses[poseCount], model, point, yaw, clip, sample)
      inc poseCount
    if deathAge > 0 and hasFinalFall:
      focus += (finalFall - focus) * 0.18'f
      halfHeight += (4.6'f - halfHeight) * 0.18'f
    elif count[0] + count[1] > 0:
      let center = (low + high) / 2
      let required = max(6.4'f, max((high.x - low.x + 6'f) / (2 * Aspect),
        (high.z - low.z + 8'f) / 2))
      focus += (center - focus) * 0.065'f
      halfHeight += (required - halfHeight) * 0.055'f
    let halfViewWidth = halfHeight * Aspect
    let halfMapWidth = world.map.side.float32 / 2
    if halfViewWidth < halfMapWidth:
      focus.x = clamp(focus.x, halfViewWidth - halfMapWidth, halfMapWidth - halfViewWidth)
    let
      eye = focus + vec3(0, 30, 19)
      view = lookAt(eye, focus, vec3(0, 1, 0))
      projection = ortho(-halfHeight * Aspect, halfHeight * Aspect, -halfHeight, halfHeight, 0.05'f, 160'f)
      viewProjection = projection * view
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
    glViewport(0, 0, Width, Height)
    glClearColor(0.06, 0.09, 0.12, 1)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    drawTerrain(viewProjection * terrainTransform)
    scene.beginCharacters(window, view, projection, eye)
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
    for index in 0 ..< poseCount:
      scene.drawCharacter(poses[index])
    scene.finishCharacters()
    glReadPixels(0, 0, Width, Height, GL_RGBA, GL_UNSIGNED_BYTE, frame.data[0].addr)
    frame.flipVertical()
    let ctx = newContext(frame)
    for shot in world.projectiles:
      if shot.kind != UnitArrow or shot.impactTick <= shot.launchTick: continue
      let
        phase = clamp((world.tick - shot.launchTick).float32 /
          (shot.impactTick - shot.launchTick).float32, 0'f, 1'f)
        origin = arenaPoint(shot.origin, 0.8'f)
        destination = arenaPoint(shot.destination, 0.65'f)
        front = onScreen(viewProjection, origin + (destination - origin) * phase)
        tail = onScreen(viewProjection, origin + (destination - origin) * max(0'f, phase - 0.10'f))
      ctx.strokeStyle = gold
      ctx.lineWidth = 2'f
      ctx.beginPath()
      ctx.moveTo(tail)
      ctx.lineTo(front)
      ctx.stroke()
    for unit in world.units:
      if unit.hp <= 0: continue
      let
        at = onScreen(viewProjection, arenaPoint(unit.body.pos, 1.48'f))
        fraction = unit.hp.float32 / unitOf(unit.owner, unit.kind).hp.float32
      ctx.fillStyle = navy
      ctx.fillRect(at.x - 15, at.y - 2, 30, 5)
      ctx.fillStyle = team[unit.owner]
      ctx.fillRect(at.x - 14, at.y - 1, 28 * fraction, 3)
    ctx.fillStyle = navy
    ctx.fillRect(0, 0, Width.float32, 68)
    ctx.fillRect(0, Height.float32 - 48, Width.float32, 48)
    frame.writeText(bold, "LIGHT vs DARK", 32, 17, 280, 24, gold)
    frame.writeText(bold, names[0] & "  vs  " & names[1], 260, 17, 770, 23, white, CenterAlign)
    let second = world.tick div TickRate
    let clock = $(second div 60) & ":" & align($(second mod 60), 2, '0')
    frame.writeText(bold, clock, 1050, 14, 194, 31, white, RightAlign)
    frame.writeText(bold, $count[0] & " / " & $totals[0] & " ALIVE", 32, 685, 360, 21, team[0])
    frame.writeText(bold, $count[1] & " / " & $totals[1] & " ALIVE", 924, 685, 320, 21, team[1], RightAlign)
    if resultLabel.len == 0:
      frame.writeText(regular, upgrade, 360, 687, 560, 17, muted, CenterAlign)
    else:
      frame.writeText(bold, resultLabel, 360, 682, 560, 24, gold, CenterAlign)
    for _ in 0 ..< extraFrames:
      let bytes = frame.data.len * sizeof(ColorRGBX)
      doAssert raw.writeBuffer(frame.data[0].addr, bytes) == bytes
      inc frames
    if frames mod 96 == 0: pollEvents()

  for _ in 0 ..< 3: drawFrame(0)
  drawFrame(8)
  let remaining = runBattle(world, path.parentDir, proc() =
    drawFrame()
  )
  let outcome = if remaining[1] == 0: "BLUE WINS"
    elif remaining[0] == 0: "PURPLE WINS"
    else: "TIME LIMIT"
  if remaining[0] == 0 or remaining[1] == 0:
    var youngest = int32.high
    for unit in world.units:
      if unit.hp <= 0 and unit.animation == DeathAnimation and unit.animationTicks < youngest:
        youngest = unit.animationTicks
        finalFall = arenaPoint(unit.body.pos)
        hasFinalFall = true
  # Let the defeated units finish their fall without advancing combat.
  for tick in 1 .. 2 * TickRate:
    drawFrame(1, outcome, tick.float32 / TickRate.float32)
  echo "Captured ", frames, " frames. Result ", outcome, ", ", remaining,
    " at simulation tick ", world.tick

when isMainModule:
  if paramCount() == 4 and paramStr(1) == "trace":
    let world = prepareLineMatch(paramStr(2), parseInt(paramStr(3)).int32)
    let remaining = runBattle(world, paramStr(4))
    echo "Trace only: ", remaining, " at simulation tick ", world.tick
  elif paramCount() == 3:
    capture(paramStr(1), paramStr(2), parseInt(paramStr(3)).int32)
  else:
    quit("Usage: capture_matchup_lines FRAMES MATCHUP SEED [or trace MATCHUP SEED DIRECTORY]")

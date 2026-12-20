## Film the first trial per battle or the selected opening per build goal.
## nim c -r -o:tmp/clips tools/lvd/battle_clips.nim BATTLES.csv OUTPUT [LABEL ...]
import std/[json, math, os, osproc, streams, strutils, tables]
import chroma, gltf, opengl, pixie, vmath, windy
import polyworld/[characters, chargen, pathing, shadows, quadterrain, toon]
import polyworld/assets as sharedAssets
import ../../games/light_vs_dark/[appearances, assets, buildings, groves]
import ../../games/light_vs_dark/tests/trafficfixture
import arena_bounds, balance_rules, build_order_sim, render_armies

const
  W = 960
  H = 540
  Aspect = W.float32 / H.float32
  Fps = 24
  Team = [rgbx(84, 210, 255, 255), rgbx(238, 144, 255, 255)]
  Ink = rgbx(15, 19, 32, 255)

type
  Marker = tuple[point: Vec3, side: int, hp, full: int32]
  Camera = object
    center: Vec3
    extent: float32

proc xyz(p: FixedVec2, height = 0'f): Vec3 =
  vec3(p.x.toFloat32 - 40, height, p.y.toFloat32 - 40)

proc screen(matrix: Mat4, point: Vec3): Vec2 =
  let clip = matrix * vec4(point.x, point.y, point.z, 1)
  vec2((clip.x / clip.w + 1) * W.float32 / 2, (1 - clip.y / clip.w) * H.float32 / 2)

proc paintBoundary(im: Image, vp: Mat4) =
  ## Project tile edges, not tile centers, so the line follows the visible field.
  const
    left = (ArenaMinX - ArenaCenter).float32
    right = (ArenaMaxX + 1 - ArenaCenter).float32
    top = (ArenaMinY - ArenaCenter).float32
    bottom = (ArenaMaxY + 1 - ArenaCenter).float32
  let ctx = newContext(im)
  ctx.beginPath()
  for i, point in [vec3(left, 0, top), vec3(right, 0, top),
      vec3(right, 0, bottom), vec3(left, 0, bottom)]:
    let p = screen(vp, point)
    if i == 0: ctx.moveTo(p.x, p.y)
    else: ctx.lineTo(p.x, p.y)
  ctx.closePath()
  ctx.strokeStyle = color(0.11, 0.09, 0.05, 0.75)
  ctx.lineWidth = 5
  ctx.stroke()
  ctx.strokeStyle = color(1, 0.85, 0.54, 0.94)
  ctx.lineWidth = 2
  ctx.stroke()
  ctx.rect(-1, -1, W + 2, H + 2)
  ctx.fillStyle = color(0.035, 0.05, 0.09, 0.72)
  ctx.fill(EvenOdd)

proc paintBars(im: Image, vp: Mat4, marks: seq[Marker], extent: float32) =
  let width = clamp(int(124 / extent), 9, 24)
  for mark in marks:
    let
      p = screen(vp, mark.point)
      x = p.x.int - width div 2
      y = p.y.int
      health = clamp(width * mark.hp.int div mark.full.int, 1, width)
    if x < 1 or y < 1 or x + width >= W or y + 4 >= H: continue
    for dy in -1 .. 3:
      for dx in -1 .. width:
        im[x + dx, y + dy] =
          if dy in 0 .. 2 and dx >= 0 and dx < health: Team[mark.side] else: Ink

proc paintShots(im: Image, vp: Mat4, world: World) =
  let ctx = newContext(im)
  for p in world.projectiles:
    if p.impactTick <= p.launchTick or world.tick < p.launchTick: continue
    let
      t = clamp((world.tick - p.launchTick).float32 /
        (p.impactTick - p.launchTick).float32, 0'f, 1'f)
      heavy = p.kind in {SiegeStone, CannonShell}
      launch = xyz(p.origin, if p.kind in {TowerArrow, CannonShell}: 2.7'f else: 0.9'f)
      target = xyz(p.destination, 0.5'f)
    proc point(a: float32): Vec2 =
      let arc = (if heavy: 3.2'f else: 0.45'f) * 4 * a * (1 - a)
      screen(vp, launch + (target - launch) * a + vec3(0, arc, 0))
    let tip = point(t)
    let base = point(max(0'f, t - 0.09'f))
    ctx.beginPath()
    ctx.moveTo(base)
    ctx.lineTo(tip)
    ctx.lineWidth = if heavy: 4'f else: 1.8'f
    ctx.strokeStyle = rgbx(255, 230, 151, 255)
    ctx.stroke()
    if heavy:
      ctx.fillStyle = Ink
      ctx.fillRect(tip.x - 3, tip.y - 3, 7, 7)

proc capture(source, output: string, chosen: seq[string], openings: bool) =
  let report = if openings: parseFile(source) else: nil
  let seed = if openings: report["scenario"]["seed"].getInt else: 0
  createDir(output)
  let window = newWindow("LvD battle capture", ivec2(W, H), visible = false, vsync = false)
  defer: window.close()
  window.makeContextCurrent()
  loadExtensions()
  var target = createTarget(W, H)
  defer: target.close()
  if openings: initSunShadows()
  else: initSunShadows(lightRadius = 60, lightDistance = 120)
  initTerrain(NoTrees, GeneratedTerrain, NoRocks, settings = TerrainAssets(size: 64))
  let
    grove = if openings: generateGrove(seed, {LightTree, LightRock}, withStumps = true) else: Grove()
    scene = newCharacterScene(window)
    library = readManifest(ChargenLibrary)
    roster = readCharacterRoster()
    art = loadBuildingArt(grove, factions = roster.factions)
    frame = newImage(W, H)
    palette = paletteAtHour(12)
  if not openings:
    let arena = openTrafficMap()
    arena.terrain[0].originX = pathing.HalfGrid.int - arena.side.int div 2
    arena.terrain[0].originZ = arena.terrain[0].originX
    installImmutableLayers(arena.terrain)
    bakeTerrain(rebuildWalkability = false)
  scene.useToonShading()
  scene.setToonHour(12)
  setEnvironmentPalette(palette.highlight, palette.shadow, -sunDirection)
  var
    models: Table[(int32, UnitKind, int32), CharacterModel]
    poses: seq[CharacterPose]
    samples: CharacterSamples
    scenery: seq[GrovePlacement]

  proc record(label: string, ticks: int, row = "", goal: JsonNode = nil) =
    if label.len == 0 or not label.allCharsInSet({'a'..'z', '0'..'9', '-'}):
      raise newException(ValueError, "Invalid battle label " & label)
    let
      path = output / label
      maxFrames = (if openings: 22 else: 14) * Fps
      stride = max(1, (ticks + maxFrames - 1) div maxFrames)
      encoder = startProcess("ffmpeg", args = ["-v", "error", "-nostdin", "-y",
        "-f", "rawvideo", "-pix_fmt", "rgba", "-s", $W & "x" & $H, "-r", $Fps,
        "-i", "pipe:0", "-an", "-c:v", "libx264", "-threads", "5", "-preset", "veryfast",
        "-crf", "22", "-g", $Fps, "-pix_fmt", "yuv420p", "-movflags", "+faststart",
        path & ".part.mp4"], options = {poUsePath, poStdErrToStdOut})
    defer: encoder.close()
    let pipe = encoder.inputStream
    var
      camera: Camera
      history = newJArray()
      frames = 0
      preview = false
      lastTick = -1
    proc draw(world: World) =
      if world.tick mod stride != 0 and world.tick != ticks: return
      lastTick = world.tick
      var
        low = vec3(1e5'f)
        high = vec3(-1e5'f)
        live, hp: array[2, int]
        marks: seq[Marker]
        parts: seq[BuildingPart]
        poseCount = 0
      proc includeTarget(at: Vec3, side: int32, health, full: int32, height: float32) =
        low = min(low, at)
        high = max(high, at + vec3(0, height, 0))
        if health > 0:
          marks.add (at + vec3(0, height, 0), side.int, health, full)
          inc live[side]
          hp[side] += health
      let half = world.map.side.float32 * 0.5'f
      if openings and world.tick == 0:
        let hall = world.map.hallOrigin[LightPlayer]
        let x = hall.x.float32 + 1.5'f - half
        let z = hall.y.float32 + 1.5'f - half
        # Include the mine to the east and the wood line south of the Hall.
        camera = Camera(center: vec3(x + 4, groundHeight(x, z) + 0.85'f, z + 1.4'f), extent: 12.4'f)
        if scenery.len == 0:
          bakeTerrain(rebuildWalkability = false)
          for prop in grovePlacements(world.map.treeWood, seed, world.map.forestRocks, world.map.boulders):
            if abs(prop.position.x - camera.center.x) < 28 and abs(prop.position.z - z) < 22:
              scenery.add prop
      for prop in scenery:
        parts.add BuildingPart(pack: (if prop.kind == LightTree: grove.trees else: grove.rocks),
          name: prop.sceneryModel(world.treeWood), position: prop.position,
          rotation: prop.rotation, scale: prop.scale)
      for b in world.buildings:
        if openings:
          if b.owner != LightPlayer and b.kind != GoldMineBuilding: continue
          let x = b.origin.x.float32 + b.footprint.width.float32 / 2 - half
          let z = b.origin.y.float32 + b.footprint.depth.float32 / 2 - half
          let pos = vec3(x, groundHeight(x, z) + groundOffset(x, z), z)
          if abs(x - camera.center.x) < 26: parts.add art.buildingParts(b, pos)
          continue
        if b.kind != TowerBuilding or b.hp <= 0: continue
        let at = vec3(b.origin.x.float32 + b.footprint.width.float32 / 2 - 40, 0,
          b.origin.y.float32 + b.footprint.depth.float32 / 2 - 40)
        includeTarget(at, b.owner, b.hp, b.maxHp, 3.8'f)
        parts.add art.buildingParts(TowerBuilding, at, owner = b.owner, towerUpgrade = b.towerUpgrade)
      samples.clear()
      if poses.len < world.units.len: poses.setLen(world.units.len)
      for u in world.units:
        if openings and (u.owner != LightPlayer or u.state == UnitInMine): continue
        if u.hp <= 0 and u.animationTicks > TickRate: continue
        let
          kind = u.kind
          at = if openings:
            let x = u.body.pos.x.toFloat32 - half
            let z = u.body.pos.y.toFloat32 - half
            vec3(x, groundHeight(x, z) + groundOffset(x, z), z)
          else: xyz(u.body.pos)
          sword = if kind == SoldierUnit: world.players[u.owner].researchLevels[
              TemperedEdges] else: 0'i32
          key = (u.owner, kind, sword)
        if key notin models:
          models[key] = loadUnitModel(library, roster.players[u.owner][kind.ord], kind, sword)
        let
          model = models[key]
          heading = direction(u.body.facing)
          yaw = arctan2(heading.x.toFloat32, heading.y.toFloat32)
          clip = model.clipIndex(kind.unitClip(u.animation))
          age = u.animationTicks.float32 / TickRate.float32
          sample = if u.animation == DeathAnimation: min(age, model.clipDuration(clip)) else: age
          height = UnitHeights[kind] + 0.32'f
        if not openings:
          if not (u.holdFire and kind in {MageUnit, ClericUnit}):
            includeTarget(at, u.owner, u.hp, unitOf(u.owner, kind).hp, height)
          elif world.tick <= SpellWindupTicks:
            low = min(low, at)
            high = max(high, at + vec3(0, height, 0))
        scene.prepareCharacter(poses, poseCount, samples, model, at, yaw, clip, sample)
        inc poseCount
      if not openings:
        let
          center = (low + high) / 2
          size = high - low
          fit = max(4.2'f, max((size.x + 5) / (2 * Aspect), (size.z * 0.79'f + size.y * 0.62'f + 4) / 2))
        if camera.extent == 0:
          camera = Camera(center: center, extent: fit)
        else:
          camera.center += (center - camera.center) * 0.115'f
          camera.extent += (fit - camera.extent) * (if fit < camera.extent: 0.085'f else: 0.28'f)
      let
        h = camera.extent
        eye = camera.center + vec3(5, 36, 29)
        view = lookAt(eye, camera.center, vec3(0, 1, 0))
        proj = ortho(-h*Aspect, h*Aspect, -h, h, 0.05'f, 160'f)
        vp = proj * view
      sunDepthPasses(window.size):
        scene.sunDepthPass = true
        for i in 0 ..< poseCount: scene.drawCharacter(poses[i])
        for p in parts: p.pack.drawPropSunDepth(p.name, p.position, p.rotation, p.scale)
      scene.sunDepthPass = false
      glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
      glViewport(0, 0, W, H)
      glClearColor(0.06, 0.09, 0.12, 1)
      glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
      drawTerrain(vp)
      scene.beginCharacters(window, view, proj, eye)
      glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
      glViewport(0, 0, W, H)
      for i in 0 ..< poseCount: scene.drawCharacter(poses[i])
      for p in parts: p.pack.drawProp(p.name, p.position, p.rotation, p.scale, vp)
      scene.finishCharacters()
      glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, frame.data[0].addr)
      frame.flipVertical()
      if not openings: frame.paintBoundary(vp)
      frame.paintShots(vp, world)
      frame.paintBars(vp, marks, h)
      if not preview and world.tick >= (if openings: ticks else: ticks * 2 div 5):
        frame.writeFile(path & ".png")
        preview = true
      if openings:
        let player = world.players[LightPlayer]
        history.add %*[world.tick, player.gold, player.wood, player.foodUsed, player.foodCap]
      else:
        history.add %*[world.tick, live[0], live[1], hp[0], hp[1]]
      pipe.writeData(frame.data[0].addr, W*H*4)
      inc frames
      if frames mod 36 == 0: pollEvents()
    var actual: string
    if openings:
      let replay = measureBuildOrders(%*{"scenario": report["scenario"], "goals": [goal]}, draw)
      let run = replay["goals"][0]["runs"][0]
      doAssert run["completed"].getBool and run["finalStateHash"] == goal["run"]["finalStateHash"]
      doAssert run["events"] == goal["run"]["events"]
    else:
      actual = observeBattle(label, 1, 0, draw)
    pipe.close()
    let errors = encoder.outputStream.readAll()
    if encoder.waitForExit() != 0: raise newException(IOError, errors)
    doAssert actual == row and lastTick == ticks and preview, "Trial mismatch: " & label
    if not openings:
      let fields = row.split(',')
      for i in 0 .. 3:
        doAssert history[^1][i+1].getInt == parseInt(fields[16+i]), "Final tally mismatch: " & label
    moveFile(path & ".part.mp4", path & ".mp4")
    let video = %*{"fps": Fps, "stride": stride, "frames": history}
    if openings: video["state"] = goal["run"]["finalStateHash"]
    else:
      video["row"] = %row
      video["arenaWidth"] = %ArenaWidth
      video["arenaHeight"] = %ArenaHeight
    writeFile(path & ".json", $video)
    echo label, " ", frames, " frames at ", stride, "x"
    flushFile(stdout)

  var recorded: seq[string]
  if openings:
    for goal in report["goals"]:
      let label = "build-" & goal["id"].getStr
      if chosen.len > 0 and label notin chosen: continue
      record(label, goal["run"]["ticks"].getInt, goal = goal)
      recorded.add label
  else:
    for row in lines(source):
      let fields = row.split(',')
      if fields.len < 20: raise newException(ValueError, "Expected a balance rules CSV")
      if fields[12] != "1" or fields[13] != "0": continue
      if chosen.len > 0 and fields[1] notin chosen: continue
      record(fields[1], round(parseFloat(fields[15]) * TickRate.float).int, row)
      recorded.add fields[1]
  for label in chosen:
    if label notin recorded:
      raise newException(ValueError, "Missing seed 1 trial for " & label)
  if recorded.len == 0: raise newException(ValueError, "No battles to record")

when isMainModule:
  var args: seq[string]
  for arg in commandLineParams():
    if not arg.startsWith("--"): args.add arg
  if args.len < 2: quit("Expected battle CSV, clip directory and optional labels", 1)
  capture(args[0], args[1], args[2 .. ^1], "--openings" in commandLineParams())

## Offscreen screenshots of complete armies through the actual LvD renderers.
## Run from the repository root; requires the ordinary polyworld_art checkout.
## nim c -r tools/lvd/render_armies.nim docs/lvd-balance/upgrade-armies \
##   --upgrade-matchups docs/lvd-balance/upgrade-matchups.json
## nim c -r tools/lvd/render_armies.nim docs/lvd-balance/build-armies \
##   --build-goals docs/lvd-balance/build-orders.json
import std/[json, math, os, strutils, tables]
import chroma, gltf, opengl, pixie, vmath, windy
import polyworld/[characters, chargen, groves, shadows, quadterrain, toon]
import polyworld/assets as sharedAssets
import ../../games/light_vs_dark/[appearances, assets, buildings, content, sim]
import upgrade_poster_rows

const Width = 800
const Height = 300

type Target* = object
  framebuffer*, color, depth: GLuint

proc createTarget*(width = Width, height = Height): Target =
  glGenFramebuffers(1, result.framebuffer.addr)
  glBindFramebuffer(GL_FRAMEBUFFER, result.framebuffer)
  glGenRenderbuffers(1, result.color.addr)
  glBindRenderbuffer(GL_RENDERBUFFER, result.color)
  glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, width.GLsizei, height.GLsizei)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, result.color)
  glGenRenderbuffers(1, result.depth.addr)
  glBindRenderbuffer(GL_RENDERBUFFER, result.depth)
  glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, width.GLsizei, height.GLsizei)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, result.depth)
  doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
  glBindFramebuffer(GL_FRAMEBUFFER, 0)

proc close*(target: var Target) =
  glDeleteRenderbuffers(1, target.depth.addr)
  glDeleteRenderbuffers(1, target.color.addr)
  glDeleteFramebuffers(1, target.framebuffer.addr)

proc upgradeResearch(name: string): ResearchKind =
  for kind in ResearchKind:
    if researchName(kind) == name: return kind
  raise newException(ValueError, "Unknown research " & name)

proc upgradeCases(source, output: string): JsonNode =
  result = newJArray()
  for row in upgradePosterRows(source):
    let
      id = row["id"].getStr
      kind = upgradeResearch(row["upgrade"].getStr)
      tier = row["tier"].getInt.int32
      count = row["count"].getInt(row.getOrDefault("examinedThrough").getInt)
      opponentCount = row["opponentCount"].getInt(count + row.getOrDefault("extraUnits").getInt)
      unit = row["unit"]
    if tier notin 1 .. researchMaxLevel(kind):
      raise newException(ValueError, "Invalid research tier for " & id)
    let icon = readImage(researchIconPath(kind, tier)).resize(128, 128)
    icon.writeFile(output / (id & "-icon.png"))
    if count < 1 or opponentCount < 1:
      raise newException(ValueError, "Invalid army count for " & id)
    result.add %*{"id": id, "a": {"kind": unit, "count": count},
      "b": {"kind": unit, "count": opponentCount}}

proc buildCases(source: string): JsonNode =
  result = newJArray()
  for goal in parseFile(source)["goals"]:
    let id = goal["id"].getStr
    let targets = goal["targets"]
    if targets.hasKey($TowerBuilding): continue
    let guards = targets.getOrDefault($GuardTowerUpgrade).getInt
    let cannons = targets.getOrDefault($CannonTowerUpgrade).getInt
    let army = if guards > 0:
      %*{"kind": "GuardTowers", "count": guards}
    elif cannons > 0:
      %*{"kind": "CannonTowers", "count": cannons}
    else:
      let units = newJObject()
      for kind in [ArcherUnit, SoldierUnit, ClericUnit, KnightUnit, CatapultUnit, SpiderUnit, SummonUnit]:
        let count = targets.getOrDefault($kind).getInt
        if count > 0: units[$kind] = %count
      if units.len == 0:
        raise newException(ValueError, "No renderable build targets for " & id)
      %*{"kind": "BuildLineup", "units": units}
    result.add %*{"id": id, "a": army}

proc main() =
  let output = if paramCount() > 0: paramStr(1) else: "tmp/lvd-balance-poster/armies"
  let mode = if paramCount() > 1: paramStr(2) else: ""
  let buildMode = mode == "--build-goals"
  let counters = mode == "--counter-chart"
  createDir(output)
  var cases = newJArray()
  if counters:
    for kind in UnitKind:
      let side = if kind in {MageUnit, ClericUnit, SummonUnit, SkeletonUnit, SpiderUnit}: "b" else: "a"
      let spec = %*{"id": UnitNames[kind]}
      spec[side] = %*{"kind": "BuildLineup", "units": {($kind): 1}}
      cases.add spec
    for kind in ["GuardTowers", "CannonTowers"]:
      cases.add %*{"id": kind, "a": {"kind": kind, "count": 1}}
  elif mode == "--upgrade-matchups":
    let source = if paramCount() > 2: paramStr(3) else: "docs/lvd-balance/upgrade-matchups.json"
    cases = upgradeCases(source, output)
  elif buildMode:
    let source = if paramCount() > 2: paramStr(3) else: "docs/lvd-balance/build-orders.json"
    cases = buildCases(source)
  else:
    if mode != "--skeleton-card":
      for spec in parseFile("tools/lvd/balance_rules.json")["cases"]:
        if mode != "--skeleton-packages" or spec["a"].getOrDefault("summon").getStr == $RaiseDeadSpell:
          cases.add spec
    if mode != "--skeleton-packages":
      cases.add %*{"id": "skeleton-card", "a": {"kind": "Skeletons", "count": 3}}
  if cases.len == 0: return
  let window = newWindow("LvD balance army screenshots", ivec2(Width, Height),
    visible = false, vsync = false, msaa = msaa4x)
  defer: window.close()
  window.makeContextCurrent()
  loadExtensions()
  var target = createTarget()
  defer: target.close()
  initSunShadows(lightRadius = 60, lightDistance = 120)
  initTerrain(NoTrees, GeneratedTerrain, NoRocks,
    settings = TerrainAssets(size: 32))
  let
    scene = newCharacterScene(window)
    library = readManifest(ChargenLibrary)
    roster = readCharacterRoster()
    art = loadBuildingArt(Grove(), factions = roster.factions)
  scene.useToonShading()
  scene.setToonHour(12)
  let palette = paletteAtHour(12)
  setEnvironmentPalette(palette.highlight, palette.shadow, -sunDirection)
  var models: array[2, array[UnitKind, CharacterModel]]
  var cache: Table[string, Image]
  for spec in cases:
    for (side, player) in [("a", 0), ("b", 1)]:
      let army = spec.getOrDefault(side)
      if army.isNil: continue
      let summon = army.getOrDefault("summon").getStr
      let corpses = army.getOrDefault("corpses").getInt
      let count = army.getOrDefault("count").getInt
      let units = army.getOrDefault("units")
      let key = $player & ":" & army["kind"].getStr & ":" & $count &
        ":" & $army.getOrDefault("healers").getInt & ":" &
        $army.getOrDefault("soldiers").getInt & ":" & summon & ":" & $corpses &
        (if not units.isNil: ":" & $units else: "")
      let suffix = if counters or buildMode: "" else: "-" & side
      let path = output / (spec["id"].getStr & suffix & ".png")
      if key in cache:
        cache[key].writeFile(path)
        continue
      var poses: seq[CharacterPose]
      var parts: seq[BuildingPart]
      var low = vec3(1e6'f)
      var high = vec3(-1e6'f)
      var z = 0'f
      let rowAxis = normalize(vec3(9, 0, -4))
      let depthAxis = normalize(vec3(4, 0, 9))
      proc troops(kind: UnitKind, count, owner: int) =
        if count <= 0: return
        if models[owner][kind] == nil:
          models[owner][kind] = loadUnitModel(library, roster.players[owner][kind.ord], kind)
        let model = models[owner][kind]
        let spacing = if kind in {KnightUnit, CatapultUnit}: 3.0'f
          elif buildMode: 1.65'f
          else: 1.35'f
        let cols = if buildMode: count else: max(1, min(count, int(ceil(sqrt(count.float * 2.7)))))
        for i in 0 ..< count:
          let lateral = (i mod cols).float32 * spacing - (cols - 1).float32 * spacing / 2
          let depth = z + (i div cols).float32 * spacing
          let position = if buildMode: rowAxis * lateral + depthAxis * depth
            else: vec3(lateral, 0, depth)
          var pose: CharacterPose
          let facing = if kind in {KnightUnit, CatapultUnit}: 1.25'f
            elif counters: 0.88'f
            else: 0.35'f
          scene.prepareCharacter(pose, model, position, facing,
            model.clipIndex(kind.unitClip(IdleAnimation)), 0.35'f + (i mod 7).float32 * 0.11'f)
          low = min(low, pose.toon.bounds.min)
          high = max(high, pose.toon.bounds.max)
          poses.add pose
        z += (if buildMode: 4.1'f else: ((count + cols - 1) div cols).float32 * spacing + 1.0'f)
      case army["kind"].getStr
      of "GuardTowers", "CannonTowers":
        let upgrade = if army["kind"].getStr == "GuardTowers": GuardTowerUpgrade else: CannonTowerUpgrade
        let cols = max(1, int(ceil(sqrt(count.float * 2))))
        for i in 0 ..< count:
          parts.add art.buildingParts(TowerBuilding,
            vec3((i mod cols).float32 * 4 - (cols - 1).float32 * 2, 0, (i div cols).float32 * 4),
            owner = player.int32, towerUpgrade = upgrade)
        for part in parts:
          let size = part.pack.propSize(part.name) * part.scale
          let halfWidth = (abs(cos(part.rotation)) * size.x + abs(sin(part.rotation)) * size.z) / 2
          let halfDepth = (abs(sin(part.rotation)) * size.x + abs(cos(part.rotation)) * size.z) / 2
          low = min(low, part.position - vec3(halfWidth, 0, halfDepth))
          high = max(high, part.position + vec3(halfWidth, size.y, halfDepth))
      of "BuildLineup":
        for kind, amount in units:
          troops(parseEnum[UnitKind](kind), amount.getInt, player)
      else:
        troops(SoldierUnit, army.getOrDefault("soldiers").getInt, player)
        let kind = case army["kind"].getStr
          of "Soldiers": SoldierUnit
          of "Archers": ArcherUnit
          of "Riders": KnightUnit
          of "Catapults": CatapultUnit
          of "Necrolytes": ClericUnit
          of "Skeletons": SkeletonUnit
          of "Spiders": SpiderUnit
          of "Mages": MageUnit
          else: raise newException(ValueError, "Unknown army")
        case summon
        of $SpidersSpell: troops(SpiderUnit, count * 4, player)
        of $DaemonSpell: troops(SummonUnit, count, player)
        of "", $RaiseDeadSpell: discard
        else: raise newException(ValueError, "Unknown summon: " & summon)
        troops(kind, count, player)
        if summon == $RaiseDeadSpell:
          troops(SkeletonUnit, corpses, player)
        troops(ClericUnit, army.getOrDefault("healers").getInt, player)
      let center = (low + high) / 2
      let elevation = if counters and spec["id"].getStr != "Spider": 3.5'f else: 6'f
      let eye = center + normalize(vec3(4, elevation, 9)) * 90
      let view = lookAt(eye, center, vec3(0, 1, 0))
      var extent = 0.1'f
      let aspect = Width.float32 / Height.float32
      for x in [low.x, high.x]:
        for y in [low.y, high.y]:
          for z in [low.z, high.z]:
            let p = view * vec4(x, y, z, 1)
            extent = max(extent, max(abs(p.x) / aspect, abs(p.y)))
      extent *= 1.13'f
      let projection = ortho(-extent * aspect, extent * aspect, -extent, extent, 0.05'f, 200'f)
      for frame in 0 ..< 3:
        sunDepthPasses(window.size):
          scene.sunDepthPass = true
          for pose in poses.mitems: scene.drawCharacter(pose)
          for part in parts: part.pack.drawPropSunDepth(part.name, part.position, part.rotation, part.scale)
        scene.sunDepthPass = false
        scene.beginCharacters(window, view, projection, eye)
        glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
        glViewport(0, 0, Width, Height)
        if counters:
          glClearColor(0, 0, 0, 0)
        elif buildMode:
          glClearColor(20.0'f / 255, 30.0'f / 255, 43.0'f / 255, 1)
        else:
          glClearColor(0.055, 0.08, 0.11, 1)
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        for pose in poses.mitems: scene.drawCharacter(pose)
        for part in parts: part.pack.drawProp(part.name, part.position, part.rotation, part.scale, projection * view)
        scene.finishCharacters()
        if frame == 2:
          let image = newImage(Width, Height)
          glReadPixels(0, 0, Width, Height, GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
          image.flipVertical()
          if counters:
            let bounds = image.opaqueBounds()
            doAssert bounds.w > 0 and bounds.h > 0, path
            image.subImage(bounds).writeFile(path)
          else:
            image.writeFile(path)
            cache[key] = image
        window.swapBuffers()
        pollEvents()
      echo path
when isMainModule:
  main()

## Builds full-body production and summoning portraits from match models.
import std/tables
import chroma, pixie, silky, vmath
import polyworld/[characters, renderer, shadows, toon]
from polyworld/backends/passes/common import clear
import appearances, content, symbols

const
  RenderSize = 256
  PortraitSize = 128

proc trainingPortraitKey(player: int32, kind: UnitKind): string =
  ## Identifies the exact roster slot, including its outfit and faction.
  "lvd_train_" & $player & "_" & $kind.ord

proc trainingPortrait*(sk: Silky, player: int32, kind: UnitKind): string =
  ## Shared lookup for production buttons, tooltips, and the building queue.
  result = trainingPortraitKey(player, kind)
  if result notin sk.atlas.entries:
    result = unitSymbolKey(kind)

proc summonPortrait*(sk: Silky, player: int32, spell: SpellKind): string =
  ## Summoning cards share the production portrait of their actual unit.
  let kind = case spell
    of RaiseDeadSpell: SkeletonUnit
    of SpidersSpell: SpiderUnit
    of DaemonSpell: SummonUnit
    else: return ""
  result = trainingPortraitKey(player, kind)
  if result notin sk.atlas.entries:
    result = ""

proc trainingPortraitCamera*(pose: CharacterPose, elevation = 1.1'f32):
    tuple[view, projection: Mat4, eye: Vec3] =
  ## Fits all posed geometry, including long weapons, before rasterization.
  let bounds = pose.toon.bounds
  if not pose.toon.boundsValid or bounds.max.y <= bounds.min.y:
    raise newException(ValueError, "The training portrait has no posed bounds.")
  let
    center = (bounds.min + bounds.max) * 0.5'f
    distance = max(6'f, (bounds.max - bounds.min).length * 2)
  result.eye = center + normalize(vec3(2, elevation, 4)) * distance
  result.view = lookAt(result.eye, center, vec3(0, 1, 0))
  var extent = 0.05'f
  for x in [bounds.min.x, bounds.max.x]:
    for y in [bounds.min.y, bounds.max.y]:
      for z in [bounds.min.z, bounds.max.z]:
        let point = result.view * vec4(x, y, z, 1)
        extent = max(extent, max(abs(point.x), abs(point.y)))
  extent *= 1.08'f
  result.projection = ortho(-extent, extent, -extent, extent,
    0.02'f, distance * 3)

proc centerModel(image: Image): Image =
  ## Fits the rendered silhouette and its equipment inside the icon.
  var
    left = image.width
    top = image.height
    right, bottom: int
  for y in 0 ..< image.height:
    for x in 0 ..< image.width:
      if image[x, y].a <= 8: continue
      left = min(left, x)
      top = min(top, y)
      right = max(right, x + 1)
      bottom = max(bottom, y + 1)
  if right <= left or bottom <= top:
    raise newException(ValueError, "The training portrait rendered no unit.")
  let
    crop = image.subImage(left, top, right - left, bottom - top)
    fit = (PortraitSize - 12).float32 / max(crop.width, crop.height).float32
    portrait = crop.resize(max(1, int(crop.width.float32 * fit)),
      max(1, int(crop.height.float32 * fit)))
  result = newImage(PortraitSize, PortraitSize)
  result.draw(portrait, translate(vec2(
    ((PortraitSize - portrait.width) div 2).float32,
    ((PortraitSize - portrait.height) div 2).float32)))

proc addTrainingPortraits*(builder: AtlasBuilder, scene: CharacterScene,
    models: openArray[array[UnitKind, CharacterModel]]) =
  ## Renders each distinct model once and packs it into the match's HUD atlas.
  var target = newFrameTarget(RenderSize, RenderSize)
  let
    worldShadows = sunShadowsEnabled
    worldLight = scene.toon.lightDirection
    worldView = scene.toon.view
    worldProjection = scene.toon.proj
    worldEye = scene.toon.cameraPosition
  pushFrameTarget(target)
  defer:
    sunShadowsEnabled = worldShadows
    scene.toon.lightDirection = worldLight
    scene.toon.view = worldView
    scene.toon.proj = worldProjection
    scene.toon.cameraPosition = worldEye
    popFrameTarget()
    target.destroyFrameTarget()
  sunShadowsEnabled = false
  scene.toon.lightDirection = normalize(vec3(0.3, -0.7, -1))

  var cached: Table[pointer, string]
  for player, roster in models:
    for kind in UnitKind:
      let
        model = roster[kind]
        key = trainingPortraitKey(player.int32, kind)
        identity = cast[pointer](model)
      if identity in cached:
        builder.atlas.entries[key] = builder.atlas.entries[cached[identity]]
        continue
      var pose: CharacterPose
      scene.prepareCharacter(pose, model, vec3(0), 1.25'f,
        model.clipIndex(kind.unitClip(IdleAnimation)), 0)
      let camera = pose.trainingPortraitCamera(
        elevation = (if kind == SpiderUnit: 3.8'f32 else: 1.1'f32))
      scene.toon.view = camera.view
      scene.toon.proj = camera.projection
      scene.toon.cameraPosition = camera.eye
      clear(color(0, 0, 0, 0))
      scene.drawCharacter(pose)
      let image = renderer.readFrameImage(RenderSize, RenderSize)
      if not builder.addImage(key, image.centerModel()):
        raise newException(ValueError, "The UI atlas is too small for training portraits.")
      cached[identity] = key

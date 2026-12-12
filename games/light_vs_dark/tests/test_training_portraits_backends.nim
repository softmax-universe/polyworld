## Bakes synthetic match models on the selected backend in a hidden window.
import
  std/tables,
  chroma, gltf, pixie, silky, vmath, windy,
  polyworld/[characters, renderer, shadows, toon],
  ../[content, trainingportraits]

when not (defined(useMetal4) or defined(useDirectX) or defined(useVulkan)):
  import opengl

proc model(tint: Color): CharacterModel =
  ## Keeps the fixture independent of character asset files and animation rigs.
  let
    image = newImage(1, 1)
    root = Node(visible: true, baseVisible: true,
      rot: quat(), baseRot: quat(), scale: vec3(1), baseScale: vec3(1),
      animations: @[AnimationClip(name: "Idle_Loop", duration: 1)])
  image[0, 0] = rgbx(255, 255, 255, 255)
  root.mesh = Mesh(primitives: @[gltf.Primitive(mode: TrianglesMode,
    points: @[vec3(-0.5, 0, 0), vec3(0.5, 0, 0), vec3(0, 1.2, 0)],
    normals: @[vec3(0, 0, 1), vec3(0, 0, 1), vec3(0, 0, 1)],
    material: Material(baseColor: image, baseColorFactor: tint,
      baseColorTransform: TextureTransform(scale: vec2(1)),
      doubleSided: true, unlit: true))])
  loadCharacterModel(GltfFile(root: root), 1.2'f)

proc portraitKey(player: int, kind: UnitKind): string =
  "lvd_train_" & $player & "_" & $kind.ord

proc main() =
  let window = newWindow("Training portrait backends", ivec2(80, 64),
    visible = false)
  initRenderer(window)
  var target = newFrameTarget(80, 64)
  pushFrameTarget(target)
  defer:
    popFrameTarget()
    destroyFrameTarget(target)
    shutdownRenderer()
    window.close()
  clearFrame(color(0.1, 0.2, 0.3, 1))
  let
    previousPixels = renderer.readFrameImage(80, 64)
    scene = CharacterScene(shading: ToonCharacters, toon: newToonContext())
    savedView = translate(vec3(4, 5, 6))
    savedProjection = scale(vec3(2, 3, 4))
    savedEye = vec3(9, 8, 7)
    savedLight = normalize(vec3(-1, -2, -3))
    builder = newAtlasBuilder(512, 1)
    red = model(color(1, 0, 0, 1))
    green = model(color(0, 1, 0, 1))
  scene.toon.view = savedView
  scene.toon.proj = savedProjection
  scene.toon.cameraPosition = savedEye
  scene.toon.lightDirection = savedLight
  sunShadowsEnabled = true
  var rosters: array[2, array[UnitKind, CharacterModel]]
  for kind in UnitKind:
    rosters[0][kind] = red
    rosters[1][kind] = green

  when not (defined(useMetal4) or defined(useDirectX) or defined(useVulkan)):
    # A prior UI clip must neither clip the portraits nor leak a new clip.
    glEnable(GL_SCISSOR_TEST)
    glScissor(0, 0, 1, 1)
  builder.addTrainingPortraits(scene, rosters)
  doAssert scene.toon.view == savedView
  doAssert scene.toon.proj == savedProjection
  doAssert scene.toon.cameraPosition == savedEye
  doAssert scene.toon.lightDirection == savedLight
  doAssert sunShadowsEnabled
  when not (defined(useMetal4) or defined(useDirectX) or defined(useVulkan)):
    var scissor: array[4, GLint]
    glGetIntegerv(GL_SCISSOR_BOX, scissor[0].addr)
    doAssert glIsEnabled(GL_SCISSOR_TEST) == GL_TRUE
    doAssert scissor == [0.GLint, 0, 1, 1]
    glDisable(GL_SCISSOR_TEST)
  let restored = renderer.readFrameImage(80, 64)
  doAssert restored.data == previousPixels.data

  for player in 0 .. 1:
    let entry = builder.atlas.entries[portraitKey(player, PeonUnit)]
    doAssert entry.width == 128 and entry.height == 128
    for kind in UnitKind:
      doAssert builder.atlas.entries[portraitKey(player, kind)] == entry
    let portrait = builder.atlasImage.subImage(entry.x, entry.y,
      entry.width, entry.height)
    var colored = 0
    for pixel in portrait.data:
      if pixel.a > 200:
        inc colored
        if player == 0:
          doAssert pixel.r > 200 and pixel.g < 20
        else:
          doAssert pixel.g > 200 and pixel.r < 20
    doAssert colored > 1000
    doAssert portrait[0, 0].a == 0
    doAssert portrait[127, 127].a == 0
  doAssert builder.atlas.entries[portraitKey(0, PeonUnit)] !=
    builder.atlas.entries[portraitKey(1, PeonUnit)]
  echo "Training portrait pixels, shared-model cache, and caller state passed."

main()

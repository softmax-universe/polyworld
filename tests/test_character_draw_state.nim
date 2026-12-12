## Shared overlays retain their raster state across the OpenGL character setup.

import
  gltf, pixie, vmath, windy,
  polyworld/[characters, shapes, toon],
  polyworld/backends/opengl/passapi

let window = newWindow("Character draw-state handoff", ivec2(128),
  visible = false, vsync = false)
window.makeContextCurrent()
loadExtensions()
initNative(window)
let
  target = newRenderTarget(128, 128)
  characterRenderer = newRenderer(window)
  scene = CharacterScene(renderer: characterRenderer,
    context: newPbrContext(characterRenderer), toon: newToonContext(),
    shading: ToonCharacters)
var overlay = initShapeRenderer()
setTarget(target)
clear(color(0, 0, 0, 1))
beginGameFrameDraws()
# The first shared draw establishes the state cached for an ordinary overlay.
overlay.addQuad(vec3(2, 2, 0), vec3(2, 3, 0), vec3(3, 3, 0),
  vec3(3, 2, 0), rgbx(255, 0, 0, 254))
overlay.draw(mat4(), depthTest = false)
scene.beginCharacters(window, mat4(), mat4(), vec3(0, 0, 2))
# Ground-grid quads can face away from the camera; they must remain two-sided.
overlay.clear()
overlay.addQuad(vec3(-0.75, -0.75, 0), vec3(-0.75, 0.75, 0),
  vec3(0.75, 0.75, 0), vec3(0.75, -0.75, 0), rgbx(255, 0, 0, 254))
overlay.draw(mat4(), depthTest = false)
let image = captureTargetImage(target)
doAssert image[64, 64].r > 250,
  "Character setup must not cull shared placement-grid fills."
endGameFrameDraws()
overlay.closeShapeRenderer()
target.destroy()
window.close()
echo "Shared overlay pixels survive the OpenGL character setup handoff"

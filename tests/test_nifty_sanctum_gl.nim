## Check exposure, pooling and moving impacts on the actual Sanctum meshes.
## Run separately from the windowless VM tests on a machine with OpenGL.
import std/[os, tempfiles]
import opengl, vmath, windy
import polyworld/[niftypack, niftyvm, renderer, viewers, characters, toon, niftymaterials]
import polyworld/backends/opengl/niftymeshes

proc main() =
  createDir("tmp")
  let dir = createTempDir("sanctum_rain_", "", "tmp")
  defer: removeDir(dir)
  copyDir("examples/nifty_sanctum/game", dir)
  # Check actual spell lighting with weather paused at time zero, then
  # isolate water from flickering fire and falling streaks as time advances.
  let shader = dir / "materials.nifty"
  writeFile(shader, readFile(shader) &
    "\n    if time > 0.0: color = vec4(wetShine, ripple.z, outside, 1.0)\n")
  let vm = initNiftyVm(dir)
  defer: vm.close()
  let size = ivec2(640,400)
  let window = newGameWindow("Sanctum weather", size, vsync=false, visible=false)
  defer: window.close()
  var target = newFrameTarget(size.x,size.y)
  var gpu: MaterialRenderer
  defer:
    gpu.close()
    target.destroyFrameTarget()
  gpu.linkMaterials(vm.bundle.shaders)

  # Isolate the actual skinned fragments from scenery, particles and
  # animation. Change just the local spell light in the material.
  proc checkCharacters() =
    let scene = newCharacterScene(window)
    scene.useToonShading()
    vm.step(FrameInput(pressed: {KeyEnter}))
    vm.step(FrameInput(pressed: {KeyH}))
    let cam = cameraMatrices(vm.scene.camera,size)
    scene.toon.view = cam.view
    scene.toon.proj = cam.projection
    scene.toon.cameraPosition = cam.eye
    let lib = vm.bundle.shaders.materials
    # Visit the other two outfits at the same camera and light positions.
    var commands: seq[DrawCommand]
    proc collect() =
      for item in vm.scene.commands:
        if item.kind == DrawCharacterCmd: commands.add item
    collect()
    for key in [Key3,Key4]:
      vm.step(FrameInput(pressed: {KeyEscape}))
      vm.step(FrameInput(pressed: {key}))
      vm.step(FrameInput(pressed: {KeyEnter}))
      collect()
    var checked: set[0..3]
    for item in commands:
      if item.charAssetId in checked: continue
      let cmd = item
      let id = cmd.charAssetId
      doAssert cmd.charMaterial != 0 and id in 0..3
      let m = lib.instance(cmd.charMaterial)
      let model = loadCharacterModel(vm.assets[id].file,vm.assets[id].scale)
      model.fitCharacterHeight(vm.assets[id].scale,0)
      proc draw(power: float32, cold: bool): seq[array[4,uint8]] =
        for i, field in lib.definitions[m.definition].fields:
          if field.name == "orb":
            m.values[i].numbers = [cmd.charX+0.45'f, cmd.charY+1.6'f, cmd.charZ+0.7'f, power]
          elif field.name == "sorcery":
            m.values[i].numbers = if cold: [0.058'f,0.542'f,1'f,0'f] else: [1'f,0.207'f,0.027'f,0'f]
        var program = gpu.characterProgram(cmd.charMaterial)
        scene.toon.swapSurfaceProgram(program)
        defer: scene.toon.swapSurfaceProgram(program)
        bindFrameTarget(target.framebuffer)
        glViewport(0,0,size.x,size.y)
        glClearColor(0,0,0,0)
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        scene.drawCharacter(model,cmd.matrixWorld,0,0)
        result.setLen(size.x*size.y)
        glReadPixels(0,0,size.x,size.y,GL_RGBA,GL_UNSIGNED_BYTE,result[0].addr)
        doAssert glGetError() == GL_NO_ERROR
      let dark = draw(0,false)
      let warm = draw(2,false)
      let frost = draw(2,true)
      var orange, blue: int
      for i, pixel in dark:
        if pixel[3] < 128: continue
        if warm[i][0].int > max(pixel[0],frost[i][0]).int+15: inc orange
        if frost[i][2].int > max(pixel[2],warm[i][2]).int+15: inc blue
      doAssert orange > 75 and blue > 75, $id & " lit pixels " & $orange & " / " & $blue
      checked.incl id
    doAssert checked == {0..3}
  checkCharacters()

  # One-based material handles from the creation order in fittings.nifty.
  const
    floor = 1
    trim = 3
    covered = 18
    stairs = 19
  proc capture(key: Button, material: int, dt = 315): seq[array[4,uint8]] =
    vm.step(FrameInput(dtMilli: dt, pressed: {key}))
    let cam = cameraMatrices(vm.scene.camera, size)
    bindFrameTarget(target.framebuffer)
    glViewport(0,0,size.x,size.y)
    glClearColor(0,0,0,0)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    for cmd in vm.scene.commands:
      if cmd.kind != DrawBufferGeometryCmd or cmd.meshMaterial != material: continue
      if material == trim:
        # Isolate the entrance fan and the round steps of the crypt dais.
        let p = cmd.matrixWorld[3].xyz
        if key == Key1 and dist(p,vec3(1.65,0,-3.32)) > 0.01: continue
        if key == Key5 and (dist(p.xz,vec2(-19.9,6.2)) > 0.3 or p.y notin -1.45 .. -0.83): continue
      gpu.drawMaterial(cmd,cam.view,cam.projection)
    result.setLen(size.x * size.y)
    glReadPixels(0,0,size.x,size.y,GL_RGBA,GL_UNSIGNED_BYTE,result[0].addr)
    doAssert glGetError() == GL_NO_ERROR

  # Draw just the stone treads. The particle renderer is absent, so only
  # the material itself can brighten the steps under the two impacts.
  vm.graph.pickGround = proc(): GroundHit = (true,1350,-2600)
  vm.step(FrameInput(pressed: {KeySpace}))
  let baseline = capture(Key1,trim,0)
  for (button, hot, cool) in [(MouseRight,0,2), (KeyQ,2,0)]:
    vm.step(FrameInput(dtMilli: 40, pressed: {button}))
    for i in 0..<15: vm.step(FrameInput(dtMilli: 40))
    let lit = capture(Key1,trim,0)
    var changed = 0
    for i, pixel in lit:
      if pixel[3] == 0: continue
      let rise = pixel[hot].int - baseline[i][hot].int
      let other = pixel[cool].int - baseline[i][cool].int
      if rise > 35 and rise > other+12: inc changed
    doAssert changed > 150, $button & " lit pixels " & $changed
    for i in 0..<16: vm.step(FrameInput(dtMilli: 40))
    doAssert capture(Key1,trim,0) == baseline
  vm.graph.pickGround = nil
  vm.step(FrameInput(pressed: {KeySpace}))
  for (key, material, inside) in [(Key1,floor,false), (Key1,trim,false),
      (Key7,stairs,false), (Key4,covered,true), (Key5,covered,true), (Key5,trim,true)]:
    let first = capture(key,material)
    let second = capture(key,material)
    var samples, exposed, pooled, moving: int
    for i, pixel in second:
      if pixel[3] == 0: continue
      inc samples
      if pixel[2] > 20: inc exposed
      if pixel[0] > 40: inc pooled
      if abs(pixel[1].int-first[i][1].int) > 4: inc moving
    doAssert samples > 300, $key
    if inside:
      doAssert exposed + pooled + moving == 0, $key
    else:
      doAssert exposed > samples*9 div 10, $key
      doAssert pooled > samples div 10 and moving > samples div 300, $key

main()
echo "Sanctum spell lighting, outdoor puddles, rain impacts and indoor shelter passed"

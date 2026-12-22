## Film Suncroft offscreen at any size, with the game's own scene and shaders.
##   record still OUT.png X Y Z YAW PITCH [WIDTH HEIGHT]   (metres, degrees)
##   record film OUT_DIR [WIDTH HEIGHT]                    (numbered PNG frames)
import std/[os, strutils, strformat, math]
import opengl, vmath, windy, pixie
import polyworld/[niftyvm, niftypack, niftygraph, niftymaterials, renderer, viewers]
import polyworld/backends/opengl/[niftymeshes, passapi]

type Shot = object
  at: Vec3
  yaw, pitch: float32

const
  Fps = 30
  # Seconds per leg, then where the camera is at the start of it.
  Route: seq[tuple[time: float32, shot: Shot]] = @[
    (3.2'f32, Shot(at: vec3(5.6, 10.3, 23), yaw: -17, pitch: 4)),
    (2.6'f32, Shot(at: vec3(1.6, 10.6, 15.4), yaw: -20, pitch: 2)),
    (2.4'f32, Shot(at: vec3(-0.3, 10.6, 11.4), yaw: -28, pitch: 1)),
    (2.0'f32, Shot(at: vec3(-4.0, 10.65, 6.4), yaw: -18, pitch: 4)),
    (2.2'f32, Shot(at: vec3(-5.7, 10.8, 2.7), yaw: -12, pitch: 5)),
    (3.0'f32, Shot(at: vec3(-5.6, 10.95, 0.7), yaw: -55, pitch: 3)),
    (0'f32, Shot(at: vec3(-6.8, 10.95, 0.2), yaw: -68, pitch: 1)),
    (4.0'f32, Shot(at: vec3(-9.6, 10.9, 1.0), yaw: -42, pitch: -2)),
    (0'f32, Shot(at: vec3(-10.0, 10.9, 0.5), yaw: -24, pitch: 2)),
    (3.6'f32, Shot(at: vec3(-3.9, 10.3, 18.8), yaw: -6, pitch: -3)),
    (0'f32, Shot(at: vec3(-2.6, 10.5, 18.6), yaw: -16, pitch: 3)),
    (3.4'f32, Shot(at: vec3(14.0, 11.3, -0.2), yaw: -42, pitch: -16)),
    (3.0'f32, Shot(at: vec3(11.9, 11.0, -0.8), yaw: -14, pitch: -22)),
    (0'f32, Shot(at: vec3(9.2, 11.3, -0.9), yaw: 4, pitch: -13))]

proc spline(a, b, c, d, t: float32): float32 =
  (b * 2 + (c - a) * t + (a * 2 - b * 5 + c * 4 - d) * t * t + (b * 3 - a - c * 3 + d) * t * t * t) * 0.5

proc film(t: float32): tuple[shot: Shot, done: bool] =
  ## A leg of zero seconds is a cut to the next entry.
  var left = t
  for i in 0 ..< Route.len - 1:
    let leg = Route[i].time
    if left < leg:
      let a = if i > 0 and Route[i - 1].time > 0: i - 1 else: i
      let d = if Route[i + 1].time > 0: i + 2 else: i + 1
      let u = left / leg
      let p = [Route[a].shot, Route[i].shot, Route[i + 1].shot, Route[min(d, Route.len - 1)].shot]
      for k in 0 .. 2: result.shot.at[k] = spline(p[0].at[k], p[1].at[k], p[2].at[k], p[3].at[k], u)
      result.shot.yaw = spline(p[0].yaw, p[1].yaw, p[2].yaw, p[3].yaw, u)
      result.shot.pitch = spline(p[0].pitch, p[1].pitch, p[2].pitch, p[3].pitch, u)
      return
    left -= leg
  result.done = true

proc main() =
  let args = commandLineParams()
  let still = args[0] == "still"
  let sizeAt = if still: 7 else: 2
  let size = if args.len > sizeAt: ivec2(args[sizeAt].parseInt.int32, args[sizeAt + 1].parseInt.int32) else: ivec2(1920, 1080)
  let window = newGameWindow("Suncroft recorder", ivec2(320, 200), vsync = false, visible = false)
  defer: window.close()
  let vm = initNiftyVm("examples/nifty_suncroft/game")
  defer: vm.close()
  var gpu: MaterialRenderer
  defer: gpu.close()
  gpu.linkMaterials(vm.bundle.shaders)
  let target = newRenderTarget(size.x, size.y)
  var clock = 0'i64
  let evening = getEnv("SUNCROFT_DUSK") == "1"
  proc draw(shot: Shot, dt: int64): Image =
    clock += dt
    vm.step(FrameInput(dtMilli: dt, timeMilli: clock))
    var cam = vm.scene.camera
    let (yaw, pitch) = (shot.yaw.toRadians, shot.pitch.toRadians)
    (cam.eyeX, cam.eyeY, cam.eyeZ) = (shot.at.x, shot.at.y, shot.at.z)
    cam.targetX = cam.eyeX + sin(yaw) * cos(pitch)
    cam.targetY = cam.eyeY + sin(pitch)
    cam.targetZ = cam.eyeZ - cos(yaw) * cos(pitch)
    let m = cameraMatrices(cam, size)
    pushTarget(target)
    gpu.beginPost(size)
    glClearColor(0, 0, 0, 1)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    for cmd in vm.scene.commands: gpu.drawMaterial(cmd, m.view, m.projection)
    gpu.finishPost(vm.scene.postMaterial, m.view, m.projection)
    result = newImage(size.x, size.y)
    glReadPixels(0, 0, size.x, size.y, GL_RGBA, GL_UNSIGNED_BYTE, result.data[0].addr)
    popTarget()
    result.flipVertical()
  if still:
    proc f(i: int): float32 = args[i].parseFloat.float32
    let shot = Shot(at: vec3(f(2), f(3), f(4)), yaw: f(5), pitch: f(6))
    for i in 0 ..< 60:
      vm.step(FrameInput(dtMilli: 50, timeMilli: i * 50, pressed: if evening and i == 1: {KeyT} else: {}))
    clock = 3000
    draw(shot, 16).writeFile(args[1])
  else:
    createDir(args[1])
    var i = 0
    while true:
      let (shot, done) = film(i.float32 / Fps)
      if done: break
      draw(shot, if i mod 3 == 0: 34 else: 33).writeFile(args[1] / &"{i:05}.png")
      inc i
    echo i, " frames, ", i.float / Fps, " seconds"

main()

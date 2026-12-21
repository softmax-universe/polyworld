## Bake top surfaces for contact shading and moving sun shadows. Build
## straight from the model module so this also works without relief.png.
import std/[math, os, tempfiles]
import pixie, vmath
import polyworld/[niftyvm, niftymaterials, niftypack]

const
  Game = "examples/nifty_slipstream/game"
  Width = 512
  Height = 1024
  Scale = 100'f32

proc rasterize(img: Image, model: BufferGeometry, heavy: bool) =
  proc sample(index: int): Vec3 =
    let p = model.vertices[model.indices[index]].position
    vec3(p.x * Scale + (Width-1)*0.5, p.z * Scale + (Height-1)*0.5, p.y)
  for i in countup(0, model.indices.len-3, 3):
    let
      a = sample(i)
      b = sample(i+1)
      c = sample(i+2)
      u = b - a
      v = c - a
      det = u.x*v.y - v.x*u.y
    if abs(det) < 1e-6: continue
    let
      lo = min(a, min(b, c))
      hi = max(a, max(b, c))
    doAssert lo.x >= 0 and lo.y >= 0 and hi.x < Width and hi.y < Height
    for y in ceil(lo.y).int .. floor(hi.y).int:
      for x in ceil(lo.x).int .. floor(hi.x).int:
        let
          dx = x.float32-a.x
          dy = y.float32-a.y
          s = (dx*v.y - dy*v.x) / det
          t = (dy*u.x - dx*u.y) / det
        if s < -1e-5 or t < -1e-5 or s+t > 1.00001: continue
        let h = round((a.z + u.z*s + v.z*t + 1) * 120).uint8
        template pixel: untyped = img.data[y*Width+x]
        if heavy: pixel.g = max(pixel.g, h)
        else: pixel.r = max(pixel.r, h)

proc main() =
  createDir("tmp")
  let dir = createTempDir("slipstream_", "", "tmp")
  defer: removeDir(dir)
  copyFile(Game / "shipyard.nifty", dir / "shipyard.nifty")
  copyFile(Game / "game.json", dir / "game.json")
  writeFile(dir / "materials.nifty", """
shader unlit:
  proc vertex(position: Vec3) =
    gl_Position = vec4(position, 1.0)
  proc fragment(color: var Vec4) =
    color = vec4(1.0)
""")
  writeFile(dir / "main.nifty", """
import polyworld_scene
import polyworld_materials
import shipyard
var scene: Scene
thread main() =
  if setupFrame:
    let mat = newUnlitMaterial()
    if not scene.root.isValid():
      scene = newScene()
      scene.root.add(newMesh(hull(false), mat))
      scene.root.add(newMesh(hull(true), mat))
      discard requestSetupPass()
    else:
      scene.root.add(newMesh(reinforcement(false), mat))
      scene.root.add(newMesh(reinforcement(true), mat))
""")
  let vm = initNiftyVm(dir)
  defer: vm.close()
  let
    img = newImage(Width, Height)
    models = vm.bundle.shaders.materials.geometries
  doAssert models.len == 4
  for i, name in ["relief.png", "reinforcements.png"]:
    img.fill(rgba(0, 0, 0, 255))
    for channel in 0..1:
      let model = models[i*2+channel]
      img.rasterize(model, channel == 1)
      echo model.indices.len div 3, " triangles"
    img.writeFile(Game / name)

main()

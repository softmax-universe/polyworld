## Kōenji's batched model format and ground-level controller.
## Adapted from norio/tokyo-platform (MIT, see examples/nifty_tokyo/LICENSE).
import std/[json, jsonutils, math, options, tables]
import vmath, niftypack

type
  StationMode* = enum Sunset, Summer, Night
  Obstacle* = object
    x*, z*, w*, d*, height*: float32
  StationMesh* = object
    vertices*, elements*, instances*, vbo*, ibo*, offsets*: int
    color*, emission*: array[3, float32]
    map*, normal*: int
    lightMap*, ormMap*: Option[int]
    strength*, roughness*, metal*, opacity*, alpha*, bias*, ao*: float32
    finish*: string
    emissionMap*, paintGlow*, packedRoughness*, blend*, twoSided*, organic*, sway*: bool
  StationTexture* = object
    page*, w*, h*, levels*: int
    format*: string
    repeat*, flip*: bool
  StationModel* = object
    version*: int
    scenes*: seq[seq[StationMesh]]
    textures*: seq[StationTexture]
    obstacles*: seq[Obstacle]
    surfaces*: Table[string, int]
  FirstPerson* = object
    position*, velocity*: Vec2
    yaw*, pitch*, aim, tilt, step, crouch, breathHeight: float32
  Station* = ref object
    prefix*: string
    model*: StationModel
    fps*: FirstPerson
    mode*: StationMode
    seconds*: float32
    footsteps*: array[6, Vec3]
    nextFoot: int

const
  PageSize = 16 * 1024 * 1024
  Radius = 0.248'f32
  Limit = vec2(3.433, 53.34)

proc require*(valid: bool, what: string) =
  if not valid: raise newException(NiftyPackError, "Invalid station " & what)

proc textureBytes*(t: StationTexture): int =
  require(t.w in 1..8192 and t.h in 1..8192 and t.levels in 1..14, "texture size")
  case t.format
  of "r": result = t.w*t.h
  of "rgba", "srgb": result = t.w*t.h*4
  of "bc5", "bc6", "bc7":
    for level in 0..<t.levels:
      let w = max(1, t.w shr level)
      let h = max(1, t.h shr level)
      result += 16*((w+3) div 4)*((h+3) div 4)
  else: require(false, "texture format")

proc loadStation*(bundle: PackBundle, path: string): Station =
  let (pack, file) = parsePackRef(path)
  require(file == "station.json", "model name")
  let prefix = if pack.len > 0: pack & ":" else: ""
  let json = parseJson(bundle.readAssetBytes(path, MaxManifestBytes))
  let model = json.jsonTo(StationModel, Joptions(allowMissingKeys: true))
  require(model.version == 1 and model.scenes.len == 3 and
    model.obstacles.len <= 512 and model.textures.len in 1..256, "manifest")
  var total = 0
  for t in model.textures:
    let size = t.textureBytes()
    require(size <= 96*1024*1024 and t.page in 0..<MaxPackFiles, "texture")
    total += size
  for name in ["sunrise", "summer", "scuffs", "asphalt_02", "erosion", "bank",
               "waves", "concrete_moss", "rusty_metal_04", "forest_floor"]:
    require(model.surfaces.getOrDefault(name, -1) in 0..<model.textures.len, "surface " & name)
  var indices = 0
  for scene in model.scenes:
    require(scene.len in 1..512, "mesh count")
    for m in scene:
      require(m.vertices in 1..2_500_000 and m.elements in 3..8_000_000 and
        m.elements mod 3 == 0 and m.instances in 1..4096 and
        m.map in -1..<model.textures.len and m.normal in -1..<model.textures.len and
        (m.lightMap.isNone or m.lightMap.get in 0..<model.textures.len) and
        (m.ormMap.isNone or m.ormMap.get in 0..<model.textures.len) and
        m.vbo in 0..<MaxPackFiles and m.ibo in 0..<MaxPackFiles and
        m.offsets in 0..<MaxPackFiles, "mesh")
      indices += m.elements*m.instances
      total += m.vertices*48 + m.elements*4 + m.instances*12
  require(total <= 768*1024*1024 and indices <= 30_000_000, "resource budget")
  for b in model.obstacles:
    require(abs(b.x) < 500 and abs(b.z) < 500 and b.w > 0 and b.w < 50 and
            b.d > 0 and b.d < 100, "obstacle")
  Station(prefix: prefix, model: model)

proc readPages*(bundle: PackBundle, station: Station, first, size: int): string =
  ## Require exact lengths before passing any buffers to OpenGL.
  result = newStringOfCap(size)
  var page = first
  while result.len < size:
    let count = min(size - result.len, PageSize)
    let chunk = bundle.readAssetBytes(station.prefix & "data" & $page & ".bin", count)
    require(chunk.len == count, "buffer size")
    result.add chunk
    inc page

proc constrain(s: Station) =
  var p = s.fps.position
  for pass in 0..2:
    p.x = clamp(p.x, -Limit.x, Limit.x)
    p.y = clamp(p.y, -Limit.y, Limit.y)
    for b in s.model.obstacles:
      let local = p - vec2(b.x, b.z)
      let diff = local - vec2(clamp(local.x, -b.w, b.w), clamp(local.y, -b.d, b.d))
      let d2 = dot(diff, diff)
      if d2 >= Radius*Radius: continue
      if d2 > 0:
        p += diff * (Radius/sqrt(d2)-1)
      elif b.w-abs(local.x) < b.d-abs(local.y):
        p.x = b.x + copySign(b.w+Radius, local.x)
      else:
        p.y = b.z + copySign(b.d+Radius, local.y)
  s.fps.position = p

proc spawn*(s: Station, x, z, yaw, pitch: float32) =
  s.fps = FirstPerson(position: vec2(x, z), yaw: yaw, aim: yaw,
    tilt: clamp(pitch, -1.45'f32, 1.45'f32), pitch: clamp(pitch, -1.45'f32, 1.45'f32))
  s.constrain()
  for foot in s.footsteps.mitems: foot.z = -10

proc advance*(s: Station, dt: float32, axes, mouse: Vec2, fast, low: bool) =
  template f: untyped = s.fps
  f.aim -= mouse.x * 0.00192'f32
  f.tilt = clamp(f.tilt - mouse.y*0.00192'f32, -1.45'f32, 1.45'f32)
  f.yaw += (f.aim-f.yaw)*(1-exp(-26*dt))
  f.pitch += (f.tilt-f.pitch)*(1-exp(-25*dt))
  f.crouch += (low.int.float32-f.crouch)*(1-exp(-10*dt))
  let breath = 0.0039'f32 * sin(s.seconds * 1.74'f32)
  f.breathHeight += (breath - f.breathHeight) * (1 - exp(-39*dt))
  let
    speed = (if fast: 3.12'f32 else: 1.69'f32)*(1-f.crouch*0.58'f32)
    c = cos(f.yaw)
    a = sin(f.yaw)
    target = vec2(axes.x*c-axes.y*a, -axes.y*c-axes.x*a)*(speed/max(1'f32, length(axes)))
    rate = if dot(target, target) > 0: 10'f32 else: 14'f32
  f.velocity += (target-f.velocity)*(1-exp(-rate*dt))
  let distance = length(f.velocity)*dt
  let previous = f.position
  let steps = max(1, ceil(distance/(Radius*0.45'f32)).int)
  for i in 0..<steps:
    f.position += f.velocity * (dt/steps.float32)
    s.constrain()
  let phase = f.step
  f.step += length(f.position - previous) * (PI.float32/0.77'f32)
  if s.mode == Summer and int(phase/PI.float32) != int(f.step/PI.float32):
    # Write the footprint in world coordinates. The bank map in the water
    # pass determines which parts of the expanding wave are visible.
    let side = if (s.nextFoot and 1) == 0: 0.11'f32 else: -0.11'f32
    s.footsteps[s.nextFoot] = vec3(f.position.x + side*c - 0.17'f32*a,
      f.position.y - side*a - 0.17'f32*c, s.seconds)
    s.nextFoot = (s.nextFoot+1) mod s.footsteps.len

proc stationFov*(aspect: float32): float32 =
  if aspect >= 1: clamp(68-(aspect-1)*9, 52'f32, 67'f32)
  else: clamp(68+(1-aspect)*28, 67'f32, 84'f32)

proc lens*(s: Station): tuple[eye, target, up: Vec3] =
  ## Match the source camera's YXZ rotation, including its subtle idle sway.
  let
    f = s.fps
    yaw = f.yaw + 0.0014'f32 * sin(s.seconds * 1.22'f32)
    pitch = f.pitch + 0.0039'f32 * 0.41'f32 * sin(s.seconds * 1.74'f32)
    roll = 0.0018'f32 * cos(s.seconds * 0.84'f32)
    sway = 0.002'f32 * sin(s.seconds * 1.4'f32)
    h = 1.563'f32 - 0.603'f32*f.crouch + f.breathHeight +
        min(1'f32, length(f.velocity))*0.021'f32*sin(2*f.step)
    right = vec3(cos(yaw), 0, -sin(yaw))
    forward = vec3(-sin(yaw)*cos(pitch), sin(pitch), -cos(yaw)*cos(pitch))
  result.eye = vec3(f.position.x + cos(f.yaw)*sway, h, f.position.y - sin(f.yaw)*sway)
  result.target = result.eye + forward
  result.up = cross(right, forward)*cos(roll) - right*sin(roll)

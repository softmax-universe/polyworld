## Camera and sea state for a Nifty ocean. Metres, radians and seconds.
import std/math
import vmath

type
  Ocean* = ref object
    skies*: array[2, string]
    eye*: Vec3
    yaw*, pitch*, fov*, speed*: float32
    time*: float64
    dt*, chop*, palette*: float32
    golden*: bool
    # Wind speed, heading (degrees), amplitude and directional spread.
    wind*: Vec4
    # Threshold, scale, decay time, diffusion rate.
    foam*: Vec4
    # Brightness, relief and submerged bubble opacity.
    bubbles*: Vec3
    detail*, scatter*: float32
    # Azimuth and elevation in degrees, intensity.
    sun*: Vec3

proc aim*(o: Ocean, eye, target: Vec3, fov: float32) =
  let v = target-eye
  o.eye = eye
  o.yaw = arctan2(-v.x, -v.z)
  o.pitch = arctan2(v.y, max(length(vec2(v.x,v.z)), 0.00001'f32))
  o.fov = clamp(fov, 10'f32, 110'f32)

proc newOcean*(day, golden: string): Ocean =
  result = Ocean(skies: [day, golden], speed: 25, chop: 2.2, palette: 1,
    wind: vec4(10.5,45,0.48,0.78), foam: vec4(0.32,2.5,3.9,1.32),
    bubbles: vec3(0.88,0.18,0.45), detail: 0.1, scatter: 1, sun: vec3(122.6,51.5,1.45))
  result.aim(vec3(0,16,68), vec3(0,2,-20), 55)

proc forward*(o: Ocean): Vec3 =
  vec3(-sin(o.yaw)*cos(o.pitch), sin(o.pitch), -cos(o.yaw)*cos(o.pitch))

proc fly*(o: Ocean, dt, timeScale: float32, movement: Vec3, mouse: Vec2,
          wheel: float32, boost: bool) =
  o.dt = dt*timeScale
  o.time += o.dt.float64
  let limit = PI.float32/2 - 0.01'f32
  o.yaw -= mouse.x*0.0022'f32
  o.pitch = clamp(o.pitch-mouse.y*0.0022'f32, -limit, limit)
  if wheel != 0:
    o.speed = clamp(o.speed*pow(1.15'f32,clamp(wheel,-10'f32,10'f32)),0.5'f32,800'f32)
  var v = vec3(cos(o.yaw),0,-sin(o.yaw))*movement.x + o.forward*movement.z
  if length(v)>0: v = normalize(v)
  v.y += movement.y
  if length(v)>0:
    o.eye += normalize(v)*o.speed*dt*(if boost: 4'f32 else: 1'f32)

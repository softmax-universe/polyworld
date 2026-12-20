## Poseidon's seeded Gaussian field and tileable Worley / fractional noise.
## Use binary64 for the source's arithmetic between typed-array stores.
import std/math
import vmath

proc random(seed: var uint32): float64 =
  seed += 0x6d2b79f5'u32
  var t = (seed xor (seed shr 15)) * (1'u32 or seed)
  t = (t + (t xor (t shr 7)) * (61'u32 or t)) xor t
  (t xor (t shr 14)).float64 / 4294967296.0

proc gaussian*(): seq[Vec2] =
  result = newSeq[Vec2](256*256)
  var seed = 0x5eed0cea'u32
  for p in result.mitems:
    let
      r = sqrt(-2*ln(max(random(seed),1e-7)))
      a = 2*PI*random(seed)
    p = vec2((r*cos(a)).float32,(r*sin(a)).float32)

const
  Size = 512
  Mean = 0.4089
  Sigma = 0.1328

proc cells(count: int, initial: uint32): seq[float32] =
  var seed = initial
  var sites = newSeq[Vec3](count*count)
  for site in sites.mitems:
    let
      x = random(seed)
      y = random(seed)
      radius = sqrt(-2*ln(max(random(seed),1e-9)))
      g = radius*cos(2*PI*random(seed))
    site = vec3(x.float32,y.float32,exp(g*0.45).float32)
  result = newSeq[float32](Size*Size)
  var sum, squares: float64
  for y in 0..<Size:
    let fy = y*count / Size
    for x in 0..<Size:
      let fx = x*count / Size
      var best = 1e9
      for j in fy.int-2..fy.int+2:
        for i in fx.int-2..fx.int+2:
          let
            p = sites[((j+count) mod count)*count + ((i+count) mod count)]
            dx = i.float + p.x.float - fx
            dy = j.float + p.y.float - fy
          best = min(best,sqrt(dx*dx+dy*dy)/p.z.float)
      let value = best.float32
      result[y*Size+x] = value
      sum += value.float
      squares += value.float*value.float
  let avg = sum/result.len.float
  let gain = Sigma/sqrt(squares/result.len.float-avg*avg)
  for v in result.mitems: v = ((v.float-avg)*gain+Mean).float32

proc detailPixels*(): seq[uint8] =
  var seed = 1234567.0
  proc rng(): float64 =
    # Match the JS number multiply and subsequent 31-bit mask.
    seed = (seed*1103515245.0+12345.0) mod 2147483648.0
    seed/2147483647.0
  var noise = newSeq[float32](Size*Size)
  for n in noise.mitems: n = rng().float32
  let coarse = cells(5,0x9e3779b9'u32)
  let fine = cells(11,0x85ebca6b'u32)
  proc raw(u,v: int): float =
    var f = 4
    var amplitude = 0.5
    for octave in 0..<5:
      let
        x = u*f/Size
        y = v*f/Size
        i = x.int
        j = y.int
        a = x-i.float
        b = y-j.float
        s = a*a*(3-2*a)
        t = b*b*(3-2*b)
      template sample(x,y: int): float = noise[((y) mod f)*Size+((x) mod f)].float
      result += amplitude*(sample(i,j)*(1-s)*(1-t)+sample(i+1,j)*s*(1-t)+
        sample(i,j+1)*(1-s)*t+sample(i+1,j+1)*s*t)
      f *= 2
      amplitude *= 0.68
  var sum, squares: float
  for y in countup(0,Size-1,4):
    for x in countup(0,Size-1,4):
      let h = raw(x,y)
      sum += h
      squares += h*h
  const n = float(Size*Size div 16)
  let avg = sum/n
  let gain = Sigma/sqrt(squares/n-avg*avg)
  proc byteValue(x: float): uint8 = clamp(floor(x*255+rng()).int,0,255).uint8
  result = newSeq[uint8](Size*Size*4)
  for y in 0..<Size:
    for x in 0..<Size:
      let i = y*Size+x
      result[4*i] = byteValue(coarse[i].float)
      result[4*i+1] = byteValue(fine[i].float)
      result[4*i+2] = byteValue((raw(x,y)-avg)*gain+Mean)
      result[4*i+3] = byteValue((raw(2*x,2*y)-avg)*gain+Mean)

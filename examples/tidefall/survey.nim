## Bake the relief, soil survey and shaded map for Tidefall. Both the ground
## vertex shader and the simulation consult the same 25 mm height samples.
import std/[math, os]
import pixie, vmath

const
  root = currentSourcePath.parentDir / "game"
  size = 128
  samples = size * 4
  pixels = size * 8

func hash(x,z: int): float =
  var n = uint32(x + 8192)*1597334677'u32 + uint32(z + 8192)*3812015801'u32
  n = (n xor (n shr 16))*2246822519'u32
  n = (n xor (n shr 13))*3266489917'u32
  float(n xor (n shr 16)) / 4294967295.0

func ease(a,b,t: float): float =
  let u = clamp((t-a)/(b-a),0.0,1.0)
  u*u*(3-2*u)

func noise(x,z: float): float =
  let
    i = floor(x).int
    j = floor(z).int
    u = ease(0,1,x-i.float)
    v = ease(0,1,z-j.float)
  mix(mix(hash(i,j), hash(i+1,j), u), mix(hash(i,j+1), hash(i+1,j+1),u), v)

func fbm(x,z: float): float =
  noise(x,z)*0.52 + noise(x*2.1+53,z*2.1)*0.26 +
    noise(x*4.2,z*4.2)*0.14 + noise(x*9.1+73,z*9.1)*0.08

func relief(x,z: float): float =
  let
    d = hypot(x,z)
    coast = fbm(x/18+4.8,z/18+2.4)
    ridge = abs(fbm(x/9+5.6,z/9+31)-0.49)
    rock = fbm(x*0.7,z*0.7)
    base = (coast-0.49)*12 + 0.26 - ease(48,63,d)*3.8
    mountain = pow(max(0.0,1-ridge*5.0), 2.2) * ease(0.53,0.7,coast)
    continent = base*0.7 + mountain*(0.7+rock*2.2) + (rock-0.5)*0.47
    # A low saddle with a tidal inlet to the west and a pair of ridges
    # behind the landing site. Keep the very first building lots gentle.
    u = x*0.8-z*0.6
    v = z*0.8+x*0.6
    shelf = 0.34+(fbm(x/3,z/3)-0.48)*0.52 + 0.09*rock
    inlet = ease(-3.1,-6.3,u+sin(v*0.86)*0.9+v*0.16+(rock-0.5)*2.2)
    bay = ease(5.3,8.1,u-v*0.64+sin(v*1.4)+(rock-0.5)*2.3)
    peak = exp(-pow((u+1.1+cos(v*2.2)*0.47)/3.4,2)-pow((v+6.9)/2.0,2)) +
           exp(-pow((u-7.4)/2.15,2)-pow((v-3.5)/3.8,2))
    starter = shelf-(inlet+bay)*1.32 + peak*(1.2+rock*1.8-ridge*1.7)
  mix(starter,continent,ease(8.4,14,d))

func biome(x,z: float): float =
  fbm(x*0.34+7,z*0.34+8.28)*0.76+fbm(x*1.41,z*1.41)*0.24

let field = newImage(samples+1,samples+1)
for j in 0..samples:
  for i in 0..samples:
    let
      x = i/4-64
      z = j/4-64
      y = relief(x,z)
      soil = biome(x,z)
      n = hash(i+261,j)
    var flora, deposit: int
    if y > 0.09:
      if soil > 0.58 and n > 0.23: flora = 1
      elif soil < 0.435 and n > 0.5: flora = 2
      elif n > 0.89 or (y > 0.88 and n > 0.63): flora = 3
      if soil < 0.46: deposit = 1
      if (hash(i,j+234) > 0.958 or (x == 3 and z == 0) or (x == -2 and z == -3)) and
          hypot(x,z) > 2.4:
        deposit = 2
        flora = 4
    field[i,j] = rgbx(clamp(round(y*40).int+64,0,255).uint8, flora.uint8, deposit.uint8,255)
field.writeFile(root / "survey.png")

proc height(i,j: int): float =
  (field[clamp(i,0,samples),clamp(j,0,samples)].r.int-64)/40

proc ground(x,z: float): float =
  let
    i = floor(x).int
    j = floor(z).int
  mix(mix(height(i,j),height(i+1,j),x-i.float),
    mix(height(i,j+1),height(i+1,j+1),x-i.float), z-j.float)

func tint(rgb: int): Vec3 =
  vec3(float32(rgb shr 16),float32(rgb shr 8 and 255),float32(rgb and 255))

func shade(a,b: int, f: float): Vec3 =
  mix(tint(a), tint(b), clamp(f,0.0,1.0).float32)

let surface = newImage(pixels,pixels)
for j in 0..<pixels:
  for i in 0..<pixels:
    let
      x = (i.float+0.5)/8-64
      z = (j.float+0.5)/8-64
      a = (x+64)*4
      b = (z+64)*4
      h = ground(a,b)
      dx = ground(a+1,b)-ground(a-1,b)
      dz = ground(a,b+1)-ground(a,b-1)
      slope = hypot(dx,dz)*2
      normal = normalize(vec3(-dx.float32*2,1,-dz.float32*2))
      lit = dot(normal,normalize(vec3(-0.78,0.86,0.24)))
      grain = hash(i,j)-0.5
      q = fbm(x*1.3+32,z*1.3)-0.5
      soil = biome(x,z)+grain*0.052
      broad = fbm(x*0.21+91,z*0.21+17)
      damp = broad*0.62+(0.62-soil)*0.55-h*0.10+q*0.22
    # Oxblood clay lies over umber, with moss in wet hollows and bare
    # basalt wherever the ground is steep or high.
    var rgb = shade(0x4a3327,0x6b4a35,q*1.6+0.5+grain*0.3)
    rgb = mix(rgb,shade(0x532926,0x77392f,q*1.8+0.5+grain*0.5),
              (ease(0.46,0.62,soil+q*0.22)*0.9).float32)
    rgb = mix(rgb,shade(0x72502f,0x8c6a42,q+0.5),(ease(0.56,0.68,broad+q*0.2)*0.55).float32)
    rgb = mix(rgb,shade(0x26321f,0x4a5230,q*1.7+0.5+grain*0.5),
              (ease(0.31,0.41,damp)*(1-ease(0.5,1.1,h))*0.94).float32)
    # Old lava flows break through as dark, branching outcrops.
    let flow = abs(fbm(x*0.33+41,z*0.33+63)-0.5)+q*0.05
    rgb = mix(rgb,shade(0x25211f,0x473c36,q*2+0.5+grain*0.6),
              (ease(0.030,0.008,flow)*0.85).float32)
    rgb = mix(rgb,shade(0x3a302e,0x7d6654,q*2+0.5+grain*0.36),
              max(ease(0.24,0.72,slope+q*0.5),ease(0.95,2.0,h)).float32)
    rgb = mix(rgb,tint(0xb5a48e),ease(2.2,2.95,h+q*1.1-slope*0.51).float32)
    rgb = mix(rgb,tint(0x8f7459),ease(0.15,0.02,h+q*0.12).float32)
    var occlusion = 0.0
    for k in [1,2,3,5,8,13,20]:
      let top = ground(a-k.float,b+0.31*k.float)
      occlusion = max(occlusion, ease(0.0,0.28,top-h-k.float*0.24))
    rgb *= float32((0.74+0.36*lit.float+q*0.4+grain*0.13)*(1-0.5*occlusion))
    if h < 0:
      rgb = shade(0x0a1c40,0x175a7c,ease(-1.45,-0.10,h+q*0.5))
      rgb = mix(rgb,tint(0x7fb9bd),ease(-0.20,0,h+q*0.13).float32)
      rgb *= (1+q*0.31+grain*0.046).float32
    template ch(c: float32): uint8 = uint8(clamp(round(c),0,255))
    surface[i,j] = rgbx(ch(rgb.x),ch(rgb.y),ch(rgb.z),255)
surface.writeFile(root / "surface.png")
surface.minifyBy2(3).writeFile(root / "chart.png")

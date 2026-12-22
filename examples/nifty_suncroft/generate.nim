## Build Suncroft: the hill, house, feast table, farms and city.
## Writes world.glb, the sun shadow map, two ground maps and the walking map.
import std/[math, random, algorithm]
import pixie, pixie/fileformats/png, vmath
import meshkit

include world/[land, food, house, garden, machines]

const
  Side = 1024
  WalkSpan = 176'f32

type Pixels = seq[array[4, uint8]]

proc savePng(name: string, side: int, data: Pixels) =
  writeFile(Game & "/" & name & ".png", encodePng(side, side, 4, data[0].addr, side * side * 4))

proc spot(x, y: int, span: float32): Vec2 =
  vec2((x.float32 + 0.5) / Side.float32 - 0.5, (y.float32 + 0.5) / Side.float32 - 0.5) * span

proc byte255(v: float32): uint8 = clamp(v * 255, 0, 255).uint8

proc nearGround() =
  ## Red is path, green is bare soil and blue is wheat, over 256 m.
  var near = newSeq[array[4, uint8]](Side * Side)
  for y in 0 ..< Side:
    for x in 0 ..< Side:
      let p = spot(x, y, 256)
      let rough = (fbm(p.x * 1.3, p.y * 1.3) - 0.5) * 1.1
      var bare = 0'f32
      if p.x in -18'f32 .. -5.4'f32 and p.y in 5.8'f32 .. 15.6'f32: bare = 0.35
      bare = max(bare, ease(3.2, 1.5, length(p - Oak) + rough))
      if inOrchard(p):
        let row = (p.y + 11) / 6.4
        bare = max(bare, 0.75 * ease(1.6, 0.4, abs((row - round(row)) * 6.4) + rough))
      if inHouse(p, 0.6 + rough * 0.4): bare = 0.8
      let grain = if inWheat(p + vec2(rough, rough)): 1'f32 else: 0
      near[y * Side + x] = [byte255(ease(1.35, 0.55, pathGap(p) + rough)), byte255(bare), byte255(grain), 255'u8]
  savePng("nearground", Side, near)

proc farFields() =
  ## Field colour over 2.8 km. Alpha drops where there is water.
  let tints = [vec3(238, 204, 74), vec3(150, 196, 62), vec3(104, 170, 66), vec3(222, 214, 92), vec3(74, 146, 82), vec3(184, 210, 84), vec3(120, 182, 88), vec3(240, 214, 104)]
  var far = newSeq[array[4, uint8]](Side * Side)
  for y in 0 ..< Side:
    for x in 0 ..< Side:
      let p = spot(x, y, 2800)
      let f = field(p)
      let r = length(p)
      let home = ease(74, 52, r)
      var c = mix(tints[f.id mod tints.len], vec3(128, 188, 74), home)
      c = mix(c, vec3(70, 128, 64), ease(4, 1.4, f.edge) * (1 - home) * 0.8)
      c = c * (0.88'f32 + 0.24 * fbm(p.x / 30, p.y / 30))
      c = mix(c, vec3(236, 214, 170), ease(3.6, 1.6, pathGap(p)) * ease(100, 130, r))
      let town = ease(150, 40, abs(-p.y - 760) - 200 + 60 * noise(p.x / 60, p.y / 60)) * ease(560, 440, abs(p.x - 40))
      let lots = noise(p.x / 14, p.y / 14)
      c = mix(c, if lots > 0.62: vec3(226, 220, 204) elif lots > 0.44: vec3(126, 176, 92) else: vec3(88, 148, 86), town * 0.85)
      c = mix(c, vec3(96, 142, 112), ease(1000, 1250, r))
      let canal = if noise(p.x / 90 + 4, p.y / 26) > 0.86: town else: 0
      let water = max(ease(6.5, 4.2, stream.gap(p)), canal)
      far[y * Side + x] = [byte255(c.x / 255), byte255(c.y / 255), byte255(c.z / 255), byte255(1 - water)]
  savePng("fields", Side, far)

proc walking() =
  ## Heights in red and green, obstacles in blue.
  var walk = newSeq[array[4, uint8]](Side * Side)
  for y in 0 ..< Side:
    for x in 0 ..< Side:
      let p = spot(x, y, WalkSpan)
      var h = land(p.x, p.y)
      if inHouse(p, 0.1): h = Floor
      elif p.y in Z1 .. Z1 + 1.1 and (abs(p.x + 5.7) < 1.1 or abs(p.x + 11.2) < 0.85): h = max(h, Top + 0.17)
      let v = ((h + 64) * 256).int
      walk[y * Side + x] = [(v shr 8).uint8, (v and 255).uint8, 0'u8, 255'u8]
  const Cell = WalkSpan / Side.float32
  for s in solids:
    let c = (s.center / WalkSpan + vec2(0.5)) * Side.float32
    let n = ((length(s.half) + 0.5) / Cell).int + 1
    for y in max(0, c.y.int - n) .. min(Side - 1, c.y.int + n):
      for x in max(0, c.x.int - n) .. min(Side - 1, c.x.int + n):
        let d = (vec2(x.float32 + 0.5, y.float32 + 0.5) - c) * Cell
        let q = vec2(d.x * cos(s.yaw) - d.y * sin(s.yaw), d.x * sin(s.yaw) + d.y * cos(s.yaw))
        if abs(q.x) < s.half.x + 0.22 and abs(q.y) < s.half.y + 0.22: walk[y * Side + x][2] = 255
  savePng("walk", Side, walk)

proc shadows() =
  ## Close shadows in red and green, the wider farm in blue and alpha.
  let near = castShadow(sun, vec3(-1.5, Top + 2, 2), 27, 60, 2048)
  let far = castShadow(sun, vec3(0), 230, 300, 2048)
  var data = newSeq[array[4, uint8]](2048 * 2048)
  for i in 0 ..< data.len:
    let (a, b) = (near.packed(i, 4), far.packed(i, 4))
    data[i] = [a[0], a[1], b[0], b[1]]
  savePng("shadows", 2048, data)

when isMainModule:
  terrain()
  house(); sunroom(); kitchen(); parlour()
  tree(); feast(); garden()
  farms(); woods(); lawn(); skyline()
  machines()
  nearGround(); farFields(); walking()
  newTracer().bakeAmbient()
  shadows()
  writeWorld(Game & "/world.glb")

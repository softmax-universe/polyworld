## Turn the source paintings into game textures.
## Tiles wrap on all four sides. Sprite sheets get crisp alpha, and their
## colours spread into the clear pixels so filtering never picks up a fringe.
import std/[os, strutils]
import pixie, pixie/fileformats/png, vmath

const Output = "examples/nifty_suncroft/game"

proc save(image: Image, name: string) =
  image.writeFile(Output / name & ".png")
  echo name, ".png ", image.width, "x", image.height

proc lerp(a, b: ColorRGBX, t: float32): ColorRGBX =
  template f(x, y: uint8): uint8 = (x.float32 * (1 - t) + y.float32 * t).round.uint8
  rgbx(f(a.r, b.r), f(a.g, b.g), f(a.b, b.b), 255)

proc tile(source, name: string, size: int, blend = 0.0, trim = 0.0) =
  ## Fade a strip past the far edge over the near edge, on each axis in turn.
  let full = readImage(source)
  let cut = (full.width.float * trim).int
  let art = full.subImage(cut, cut, full.width - 2 * cut, full.height - 2 * cut)
  let band = (size.float * blend).int
  let wide = art.resize(size + band, size + band)
  var rows = newImage(size, size + band)
  for y in 0 ..< size + band:
    for x in 0 ..< size:
      var c = wide[x, y]
      if x < band: c = lerp(wide[x + size, y], c, x / band)
      rows[x, y] = c
  var tile = newImage(size, size)
  for y in 0 ..< size:
    for x in 0 ..< size:
      var c = rows[x, y]
      if y < band: c = lerp(rows[x, y + size], c, y / band)
      tile[x, y] = c
  tile.save(name)

proc sorted(art: Image, columns, rows: int): Image =
  ## Paintings lean over their grid lines. Trace each connected shape, give it
  ## to the cell holding its centre, then fit every sprite inside its own cell.
  let (w, h) = (art.width, art.height)
  var owner = newSeq[int](w * h)
  var bounds = newSeq[array[4, int]](columns * rows)
  for b in bounds.mitems: b = [w, h, 0, 0]
  for start in 0 ..< w * h:
    if owner[start] != 0 or art.data[start].a <= 110: continue
    var shape = @[start]
    var box = [w, h, 0, 0]
    owner[start] = -1
    var next = 0
    while next < shape.len:
      let (x, y) = (shape[next] mod w, shape[next] div w)
      inc next
      box = [min(box[0], x), min(box[1], y), max(box[2], x + 1), max(box[3], y + 1)]
      for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
        let (u, v) = (x + dx, y + dy)
        if u notin 0 ..< w or v notin 0 ..< h: continue
        let k = v * w + u
        if owner[k] == 0 and art.data[k].a > 110:
          owner[k] = -1
          shape.add k
    if shape.len < 40: continue
    let cell = (box[1] + box[3]) * rows div (2 * h) * columns + (box[0] + box[2]) * columns div (2 * w)
    for k in shape: owner[k] = cell + 1
    let b = addr bounds[cell]
    b[] = [min(b[0], box[0]), min(b[1], box[1]), max(b[2], box[2]), max(b[3], box[3])]
  result = newImage(w, h)
  let room = vec2(w / columns - 16, h / rows - 16)
  for cell, b in bounds:
    let size = ivec2((b[2] - b[0]).int32, (b[3] - b[1]).int32)
    var sprite = newImage(size.x, size.y)
    for y in 0 ..< size.y:
      for x in 0 ..< size.x:
        if owner[(b[1] + y) * w + b[0] + x] == cell + 1: sprite[x, y] = art[b[0] + x, b[1] + y]
    let fit = min(1'f32, min(room.x / size.x.float32, room.y / size.y.float32))
    let corner = vec2((cell mod columns).float32 * w.float32 / columns.float32, (cell div columns).float32 * h.float32 / rows.float32) +
      (room - size.vec2 * fit) / 2 + vec2(8)
    result.draw(sprite, translate(corner) * scale(vec2(fit)))

proc sheet(source, name: string, width, height, columns, rows: int) =
  let art = readImage(source).resize(width, height).sorted(columns, rows)
  let count = width * height
  var color = newSeq[Vec3](count)
  var solid = newSeq[bool](count)
  var alpha = newSeq[uint8](count)
  for i, p in art.data:
    let c = p.rgba
    # The generator leaves a faint glow around each sprite. Cut it away.
    alpha[i] = clamp((c.a.float32 - 110) * 2.3, 0, 255).uint8
    solid[i] = c.a > 170
    color[i] = vec3(c.r.float32, c.g.float32, c.b.float32)
  for pass in 0 ..< 12:
    var next = solid
    for y in 0 ..< height:
      for x in 0 ..< width:
        let i = y * width + x
        if solid[i]: continue
        var sum: Vec3
        var n = 0
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
          let (u, v) = (x + dx, y + dy)
          if u in 0 ..< width and v in 0 ..< height and solid[v * width + u]:
            sum += color[v * width + u]
            inc n
        if n > 0:
          color[i] = sum / n.float32
          next[i] = true
    solid = next
  # Store straight alpha by hand. Image keeps premultiplied pixels.
  var bytes = newSeq[ColorRGBA](count)
  for i, c in color:
    bytes[i] = if solid[i]: rgba(c.x.uint8, c.y.uint8, c.z.uint8, alpha[i])
      else: rgba(90, 120, 40, 0)
  writeFile(Output / name & ".png", encodePng(width, height, 4, bytes[0].addr, count * 4))
  echo name, ".png ", width, "x", height

proc sky(source: string) =
  ## Blend the ends together and extend the top into plain blue.
  let art = readImage(source).resize(1200 + 148, 760)
  var sky = newImage(1200, 760)
  for y in 0 ..< 760:
    for x in 0 ..< 1200:
      var c = art[x, y]
      if x < 148: c = lerp(art[x + 1200, y], c, smoothstep(0'f32, 1, x / 148))
      sky[x, y] = c
  sky.save("sky")

when isMainModule:
  let paint = if paramCount() > 0: paramStr(1) else: "tmp/paint"
  createDir(Output)
  tile(paint / "google/grass.png", "grass", 1024, 0.12)
  tile(paint / "google/path.png", "path", 512, 0.16, 0.05)
  tile(paint / "google/soil.png", "soil", 512, 0.12)
  tile(paint / "google/stone.png", "stone", 1024)
  tile(paint / "google/bark.png", "bark", 1024, 0.14, 0.12)
  tile(paint / "google/wheat.png", "wheat", 1024, 0.05)
  for name in ["brick", "floor", "roof", "wood"]: tile(paint / "astra3" / name & ".png", name, 1024)
  for name in ["plaster", "solar"]: tile(paint / "astra3" / name & ".png", name, 512)
  tile(paint / "astra4/planks.png", "planks", 1024)
  tile(paint / "astra4/runner.png", "runner", 512)
  tile(paint / "astra4/swatches.png", "swatches", 1024)
  tile(paint / "astra3/rug.png", "rug", 512)
  sheet(paint / "astra1/hanging.png", "hanging", 1536, 1024, 6, 2)
  sheet(paint / "astra1/indoor.png", "indoor", 1536, 1024, 5, 2)
  sheet(paint / "astra2/foliage.png", "foliage", 1200, 1200, 3, 3)
  sheet(paint / "astra2/ground_plants.png", "meadow", 1536, 1024, 5, 2)
  sheet(paint / "astra2/crops.png", "crops", 1536, 1024, 5, 2)
  sheet(paint / "astra2/city_a.png", "city", 1536, 1024, 4, 2)
  sheet(paint / "astra4/greens.png", "greens", 1536, 1024, 5, 2)
  sky(paint / "google/sky.png")

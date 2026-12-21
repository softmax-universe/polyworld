## Build the small menu atlas from the game's logo, Tiny5 and pixel primitives.
## Run on its own when adjusting the wood, lettering or dusk lighting.
import std/[math, os, random], pixie

func ink(hex: int): ColorRGBX =
  rgbx(uint8(hex shr 16), uint8((hex shr 8) and 255), uint8(hex and 255), 255)

proc plank(img: Image, ox: int, selected: bool) =
  # Stepped corners, a bevel, two square brass pins and fine horizontal grain.
  let colors =
    if selected: [0x341b14, 0x653416, 0xfff09b, 0xe49b34, 0xffcf65, 0xffda76, 0xc4792d, 0xf6b948]
    else: [0x251510, 0x4b2115, 0xefaf5b, 0xb46a32, 0x864022, 0x944d26, 0x582915, 0x79351e]
  var rng = initRand(53)
  proc bevel(x, y, w, h, cut, shade: int) =
    for row in 0..<h:
      let trim = max(0, cut - min(row, h-1-row))
      for col in trim..<w-trim:
        img[ox + x + col, y + row] = ink(colors[shade])
  bevel(0, 1, 144, 31, 5, 0)
  bevel(1, 2, 142, 28, 4, 1)
  bevel(1, 1, 142, 27, 4, 3)
  bevel(2, 2, 140, 25, 4, 2)
  bevel(3, 4, 138, 23, 3, 6)
  bevel(4, 5, 136, 21, 3, 4)
  for i in 0..<62:
    let
      x = rng.rand(6..128)
      y = rng.rand(6..24)
      shade = if i mod 2 == 0: 5 else: 7
    for j in 0..min(136-x, rng.rand(3..23)):
      img[ox+x+j, y + int(j > 8 and i mod 4 == 1)] = ink(colors[shade])
  for side in [0, 1]:
    for i in 0..3:
      let x = if side == 0: 7-i else: 136+i
      img[ox+x, 3+i] = ink(colors[2])
      img[ox+x, 25-i] = ink(colors[3])
    let x = if side == 0: 9 else: 134
    for i in -1..1:
      for j in -1..1:
        img[ox+x+i, 16+j] = ink(colors[1])
    img[ox+x, 15] = ink(0xffe786)
    img[ox+x, 16] = ink(0xc78739)

proc post(img: Image) =
  var rng = initRand(19)
  for x in 0..<16:
    let c = [0x321d13, 0x9b5726, 0xc98646, 0x935525, 0x904b1a, 0x723719,
      0x79431f, 0x914e24, 0x763921, 0x58331b, 0x7a3b19, 0x723719, 0x683118,
      0x532817, 0x441b17, 0x321d13][x]
    for y in 32..<64:
      img[144+x, y] = ink(c)
  # A little bank of grass and daisies at the foot of the post.
  for x in 4..139:
    let depth = 3 - (abs(72-x) * 3 div 67)
    for y in 0..depth:
      img[x,60+y] = ink(if y == depth: 0x202411 else: 0x404e16)
  for i in 0..<3:
    for x in 4..139:
      let span = max(0, 68 - abs(72-x))
      let h = 3 + span div 8 + rng.rand(0..6) - i*3
      let base = 60 + rng.rand(0..1)
      for y in 0..<h:
        let dx = (y div 4) * (if x < 72: -1 else: 1)
        let palette = [0x212c17, 0x3f5617, 0x758f24, 0xb7be3a]
        img[x+dx, base-y] = ink(palette[i + int(y == h-1)])
  for (x,y) in [(28,52), (43,54), (102,51), (112,54), (58,48), (126,55)]:
    for (dx,dy) in [(-1,0), (1,0), (0,-1), (0,1)]:
      img[x+dx, y+dy] = ink(0xfff3ba)
    img[x,y] = ink(0xffac29)
  for (x,y) in [(79,49), (88,53), (51,53)]:
    for a in -1..1:
      for b in 0..4: img[x+a,y+b] = ink(0xffdf9d)
    for b in 0..4:
      for a in -(5-b)..5-b:
        img[x+a,y-b] = ink(if b == 0: 0x84301a elif b == 4: 0xff8941 else: 0xc44124)
    for a in [-2,1]: img[x+a, y-2] = ink(0xffeda6)

proc lettering(img, font: Image) =
  for i in 0..<95:
    let gx = (i mod 16)*24 + 1
    for style in 0..1:
      let gy = 65 + (i div 16)*16 + style*96
      let shadow = if style == 0: 0x47210f else: 0xffec9c
      let face = if style == 0: 0xffefbb else: 0x542815
      for layer in 0..1:
        for y in 0..<6:
          for x in 0..<10:
            if font[i*10+x,y].a == 0: continue
            for a in 0..1:
              for b in 0..1:
                img[gx+2*x+a,gy+2*y+b+1-layer] = ink(if layer == 0: shadow else: face)

proc lighting(img: Image) =
  # A transparent pine-green vignette keeps the live village visible.
  for y in 0..<320:
    for x in 0..<512:
      let r = ((x.float-256)/230)^2 + ((y.float-154)/140)^2
      let a = clamp(0.49 + 0.23*r, 0.0, 0.88)
      img[x,y+256] = rgba(11, 29, 30, uint8(255*a)).rgbx
  for y in -12..12:
    for x in -12..12:
      let d = sqrt(float(x*x + y*y)) / 12.0
      img[180+x, 48+y] = rgba(255, 192, 41, uint8(105*max(0.0, 1-d)^3)).rgbx
  for i in -2..2:
    img[204+i, 48] = ink(0xffd763)
    img[204,48+i] = ink(0xffd763)
  img[204,48] = ink(0xfffcbd)

proc exportMenuArt*(art: string) =
  let img = newImage(548, 576)
  img.plank(0, false)
  img.plank(144, true)
  img.post()
  img.lettering(readImage(art / "tiny5.png"))
  img.lighting()
  # Keep the full crest at integer scale except in very short windows.
  let small = readImage(art / "logo.png").resize(164, 172)
  img.draw(small, translate(vec2(384, 0)))
  img.writeFile(art / "menu.png")

when isMainModule:
  exportMenuArt("examples/nifty_heartleaf/game/art")

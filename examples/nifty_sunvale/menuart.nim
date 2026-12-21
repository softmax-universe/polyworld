## Pixel art for Sunvale's pause menu. Keep the glyphs, icons and shading in
## this offline bake so drawing the overlay costs one nearest texel lookup.
import std/math

const
  MenuWidth* = 144
  MenuHeight* = 728
  Ink = 0x0b1c35
  Snow = 0xfff8df
  Gold = 0xffca4a
  Mint = 0x81f3cf

type Sheet = seq[array[4, uint8]]

proc box(s: var Sheet, x, y, w, h, rgb: int, alpha = 255) =
  let pixel = [uint8(rgb shr 16), uint8((rgb shr 8) and 255), uint8(rgb and 255), uint8(alpha)]
  for j in y..<y+h:
    for i in x..<x+w:
      s[j * MenuWidth + i] = pixel

proc panel(s: var Sheet, x, y, w, h, rgb: int, alpha = 255) =
  s.box(x+2, y, w-4, h, rgb, alpha)
  s.box(x+1, y+1, w-2, h-2, rgb, alpha)
  s.box(x, y+2, w, h-4, rgb, alpha)

# Five columns, bit zero at the top. Widen the strokes on the big buttons.
const Font = [
  [126, 9, 9, 9,126], [127,73,73,73,54], [62,65,65,65,34], # ABC
  [127,65,65,65,62], [127,73,73,73,65], [127, 9, 9, 9, 1],
  [62,65,73,73,122], [127, 8, 8, 8,127], [65,65,127,65,65],
  [32,64,64,64,63], [127,8,20,34,65], [127,64,64,64,64],
  [127,2,12,2,127], [127,4,8,16,127], [62,65,65,65,62],
  [127,9,9,9,6], [62,65,81,33,94], [127,9,25,41,70],
  [38,73,73,73,50], [1,1,127,1,1], [63,64,64,64,63],
  [31,32,64,32,31], [63,64,56,64,63], [99,20,8,20,99],
  [3,4,120,4,3], [97,81,73,69,67], [64,48,8,6,1]] # Y Z /

proc label(s: var Sheet, x, y: int, text: string, color: int, step = 6, bold = false) =
  for i, ch in text:
    if ch == ' ': continue
    let index = if ch == '/': 26 else: ord(ch) - ord('A')
    for u, col in Font[index]:
      for v in 0..6:
        if (col and (1 shl v)) != 0:
          s.box(x+i*step+u, y+v, 1+bold.int, 1, color)

proc star(s: var Sheet, x, y: int) =
  s.box(x-2, y, 5, 1, Gold)
  s.box(x, y-3, 1, 7, Gold)
  s.box(x-1, y-1, 3, 3, Snow)

proc crest(s: var Sheet) =
  # A terraced sunrise between two ranges, framed by little firs.
  for y in 0..25:
    let r = int(sqrt(float(13*13 - (y-13)*(y-13))))
    s.box(72-r, y+1, 2*r+1, 1, [0xfff5a4, Gold, 0xff9631, 0xf46638][min(y div 6,3)])
  for (x,y) in [(40,7), (87,10), (103,15)]:
    s.box(x,y,17,2,0xb8f8ff)
    s.box(x+4,y-2,9,3,Snow)
    s.box(x+7,y-3,4,2,Snow)
  for (cx,top) in [(60,13), (93,14), (45,10), (80,6)]:
    for y in top..28:
      let r = (y-top) * 6 div 5
      let split = cx - r div 3
      let snow = y < top+4
      s.box(cx-r-2,y,r*2+5,1,Ink)
      s.box(cx-r,y,split-cx+r+1,1,if snow: Snow else: 0x56d8d2)
      s.box(split+1,y,cx+r-split,1,if snow: 0xb4ebfc else: 0x247a9d)
  for (cx,top) in [(17,18), (25,10), (35,15), (51,20), (94,18), (108,8), (118,14), (126,18)]:
    for y in top..29:
      let r = (y-top) div 4 + (y-top) mod 5 div 2
      s.box(cx-r-2,y,2*r+5,1,Ink)
      s.box(cx-r,y,r+1,1,0x46cf83)
      s.box(cx+1,y,r,1,0x176063)
  s.star(12,12)
  s.star(132,11)
  s.star(55,4)

  # Draw the extrusion behind the entire word before adding the lit faces.
  for layer in 0..2:
    for i, ch in "SUNVALE":
      for u, col in Font[ord(ch) - ord('A')]:
        for v in 0..6:
          if (col and (1 shl v)) == 0: continue
          let x = 10 + i*18 + u*3
          let y = 22 + v*3
          case layer
          of 0: s.box(x-2,y-2,8,10,Ink)
          of 1: s.box(x,y+1,4,5,0xb65428)
          else:
            s.box(x,y,4,3,[0xfff8ca,0xfff5b0,0xffed8d,0xffdd66,Gold,0xffb13a,0xff9b2d][v])
            if v == 0 or (col and (1 shl (v-1))) == 0:
              s.box(x,y,4,1,Snow)
  for x in [16,98]:
    s.box(x,55,30,1,0xaed7de)
  for x in [42,101]:
    s.box(x-2,54,5,3,Gold)
    s.box(x-1,53,3,5,Gold)
    s.box(x,55,1,1,Snow)
  s.label(49,53,"PAUSED",Ink,8,true)
  s.label(49,52,"PAUSED",Snow,8,true)

# The order here also indexes the normal and focused strips in the shader.
const
  Titles = ["RESUME", "FREE FLIGHT", "WALK", "SUNSET", "DAYLIGHT", "CONTROLS", "QUIT GAME", "QUIT NOW"]
  Icons = [
    ["..##.......","..#w##.....","..#www##...","..#wmmm##..","..#wmmmmm##",
     "..#wmmmmmm#","..#mmmmgg##","..#mmgg##..","..#ggg##...","..#g##.....","..##......."],
    ["......####.","....##www#.","...#wwwm#..","..#wwwmmm#.",".#wwmm###..",
     ".#wmmmg#...",".#mmg##....",".#mg#......","..##.......",".#.........","#.........."],
    [".######....",".#yyyy#....",".#rrrr#....",".#orr##....",".#orr##....",
     ".#orrr###..",".#orrrooy#.",".#ooooooo#.",".#########.",".#ww#wwww#.",".####.####."],
    [".....#.....","..#..y..#..","...#...#...","....###....","...#yyy#...",
     "#y.#ooo#.y#","..#######..",".#rrrrrrr#.","...........","...#ooo#...","....###...."],
    [".....#.....",".#...y...#.","..y.###.y..","...#yyy#...","..#ywyyy#..",
     "#y#yyyyy#y#","..#yyyoo#..","...#ooo#...","..y.###.y..",".#...y...#.",".....#....."],
    ["...........","..###.###..",".#www#www#.","#wwwwwwwww#","#w#wwwwwrw#",
     "#w###wwmww#","#wm#mmmmmw#","#mmm###mmm#","#mm#...#mm#",".##.....##.","..........."],
    [".######....",".#wwww#....",".#wr###.#..",".#wr#...##.",".#wr####rr#",
     ".#wr#rrrrr#",".#wr####rr#",".#wr#...##.",".#wr###.#..",".#wwww#....",".######...."],
    ["....###....","....#r#....","...#rrr#...","...#rwr#...","..#rrwrr#..",
     "..#rrwrr#..",".#rrrwrrr#.",".#rrrrrrr#.","#rrrrwrrrr#","#rrrrrrrrr#","###########"]]

proc button(s: var Sheet, kind: int, focus: bool) =
  let
    y = 64 + (kind*2 + focus.int)*24
    edge = if focus: 0xec7629 else: 0x0f2a42
    front = if focus: Gold else: 0x163451
    shine = if focus: Snow else: 0x547d91
    text = Titles[kind]
  s.panel(4,y+1,136,22,Ink)
  s.panel(5,y+2,134,20,edge)
  s.panel(5,y+2,134,18,front)
  s.panel(5,y+2,134,9,if focus: 0xffdb61 else: 0x1d405e)
  s.box(7,y+2,130,1,shine)
  s.box(6,y+3,1,15,shine)
  s.box(27,y+5,1,12,edge)
  if focus:
    for i in 0..4:
      s.box(131-i,y+7+i,2,9-2*i,Ink)
      s.box(131-i,y+9+i,2,max(0,5-2*i),front)
  for j, row in Icons[kind]:
    for i, ch in row:
      if ch != '.':
        let color = case ch
          of 'y': Gold
          of 'o': 0xff8a36
          of 'g': 0x22b38a
          of 'm': Mint
          of 'r': 0xff6644
          of 'w': Snow
          else: Ink
        s.box(11+i,y+6+j,1,1,color)
  s.label(35,y+9,text,if focus: 0xffed8d else: Ink,8,true)
  s.label(35,y+8,text,if focus: Ink else: Snow,8,true)

proc help(s: var Sheet, pad: bool) =
  let
    y = 448 + pad.int * 120
    title = if pad: "GAMEPAD" else: "KEYBOARD"
  s.panel(4,y+1,136,118,Ink)
  s.panel(5,y+2,134,115,0x15324d)
  s.panel(5,y+2,134,17,0x265174)
  s.label(73-title.len*4,y+7,title,Gold,8,true)
  for i in 0..3:
    s.box(14+i,y+10-i,2,2,Mint)
    s.box(14+i,y+10+i,2,2,Mint)
    s.box(128-i,y+10-i,2,2,Mint)
    s.box(128-i,y+10+i,2,2,Mint)
  for i, row in [("MOVE","WASD","LEFT STICK"),("LOOK","RIGHT DRAG","RIGHT STICK"),
      ("SPRINT","SHIFT","RT / A"),("JUMP","SPACE","B"),("ZOOM","WHEEL","D PAD"),
      ("FLY","F","Y"),("UP / DOWN","E / Q","RB / LB"),("LIGHT","T","X")]:
    let key = if pad: row[2] else: row[1]
    if i mod 2 == 0: s.box(6,y+20+i*12,132,12,0x1b3c59)
    s.label(11,y+23+i*12,row[0],Snow)
    s.label(134-key.len*6,y+23+i*12,key,Mint)

proc hints(s: var Sheet, pad: bool) =
  let y = 688 + pad.int*20
  for i, word in ["SELECT","BACK"]:
    let
      key = if pad: ["A","B"][i] else: ["ENTER","ESC"][i]
      x = if pad: [23,83][i] else: [5,86][i]
      w = key.len*6 + 6
    s.panel(x,y+4,w,13,Ink)
    s.panel(x+1,y+5,w-2,10,if pad: [Mint,0xff936c][i] else: Snow)
    s.label(x+4,y+6,key,Ink)
    s.label(x+w+4,y+7,word,Ink,6)
    s.label(x+w+4,y+6,word,Snow,6)

proc menuArt*(): Sheet =
  result.setLen(MenuWidth*MenuHeight)
  result.crest()
  for pad in [false,true]:
    for i in 0..<Titles.len: result.button(i,pad)
    result.help(pad)
    result.hints(pad)

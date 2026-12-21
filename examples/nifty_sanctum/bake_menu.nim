## Regenerate the engraved title, labels and elemental seals. Font files
## are local build inputs. Only the raster artwork ships with the game.
import std/os
import pixie, vmath

const scaleFactor = 2
let
  atlas = newImage(400 * scaleFactor, 384 * scaleFactor)
  fonts = getEnv("WINDIR", "C:/Windows") / "Fonts"
  serif = readFont(fonts / "pala.ttf")
  bold = readFont(fonts / "palab.ttf")
  white = color(1, 1, 1, 1)
  zoom = scale(vec2(scaleFactor.float32))
atlas.fill(color(0, 0, 0, 1))

# Space capitals by ink bounds so the end letters can rise above the cap
# line without changing the width of the lockup.
proc lettering(font: Font, s: string, x, y, w, h, gap: float32, swash = false) =
  font.size = 110
  font.paint.color = white
  var width = 0'f32
  for ch in s:
    if ch == ' ': width += 34
    else: width += font.typeset($ch).computeBounds().w
  var left = x - w/2
  let factor = (w - gap * float32(s.high)) / width
  for i, ch in s:
    if ch == ' ':
      left += 34 * factor
    else:
      let
        glyph = font.typeset($ch)
        box = glyph.computeBounds()
        tall = if swash and i in [0, s.high]: h * 1.23 else: h
        tr = translate(vec2(left, y - tall/2)) *
          scale(vec2(factor, tall/box.h)) * translate(vec2(-box.x, -box.y))
      atlas.fillText(glyph, zoom * tr)
      left += box.w * factor
    left += gap

proc stamp(x, y: float32, path: string, flip = false) =
  let mirror = if flip: -1'f32 else: 1'f32
  atlas.fillPath(parsePath(path), white, zoom * translate(vec2(x,y)) *
    scale(vec2(mirror,1)))

# A finial over the arch flanked by two feathered wings.
for side in [false,true]:
  stamp(200, 3, """M0 0 L2 11 L6 16 L0 27 L0 23 L3.5 16 L0 13 Z
    M4 9 Q10 17 31 8 Q26 14 12 16 L35 13 Q27 18 10 18 Q43 22 111 18
    Q74 23 28 21 Q17 21 6 24 Q16 20 7 18 Z
    M15 23 Q35 24 55 22 Q23 28 15 23 Z M112 18 l5 -2 4 1 -4 2 Z""",side)
  stamp(200, 122, """M0 -5 L5 0 L0 6 L0 3 L2 0 L0 -2 Z
    M6 0 L26 -2 L135 0 L24 0 L11 2 Z M14 4 L44 2 L25 4 Z""",side)
lettering(bold,"CINDERWAKE",200,46,222,14,7.4)
lettering(serif,"SANCTUM",200,88,368,45,3.5,true)
lettering(bold,"CHOOSE YOUR MAGE",100,145,176,11.5,1.55)
lettering(bold,"ENTER SANCTUM",300,145,171,15,2)
lettering(bold,"RESUME",100,175,103,15,3)
lettering(bold,"QUIT GAME",300,175,94,11.5,2)
lettering(bold,"LEAVE SANCTUM?",100,205,166,13,2)
lettering(bold,"CANCEL",300,205,75,11.5,2)
for i, name in ["EMBER","BRIAR","ZEPHYR","MARINA"]:
  let
    x = (200 * (i mod 2)).float32
    y = (245 + 50 * (i div 2)).float32
  lettering(serif,name,x+120,y,[93'f32,83,105,105][i],17.5,2.4)
stamp(25,245,"""M0 -18 C1 -8 -18 -2 -7 12 L-2 15 Q-9 8 -1 0
  Q-2 4 3 7 Q6 11 1 16 Q16 11 10 -6 Q10 1 7 2 Q8 -10 0 -18Z""")
stamp(225,245,"""M-12 7 Q-17 -11 -3 -6 Q-12 -5 -12 7 Z
  M-10 9 Q-10 -9 12 -15 Q8 -10 10 -5 Q-1 -4 -5 5 L9 -4 Q6 10 -8 11 L-13 16 L-14 14
  Q-5 4 3 -6 Q-4 -2 -10 9Z M-3 14 Q12 12 13 -4 Q16 12 -3 14Z""")
stamp(25,295,"""M-16 -2 C-4 -2 -3 -16 8 -14 C18 -13 15 -3 8 -6
  Q14 -11 7 -11 C1 -11 2 -1 -16 -2Z M-16 2 Q-4 1 3 -5 Q5 -1 16 -4
  Q9 3 -16 2Z M-13 5 Q1 3 11 4 Q5 5 -1 12 Q0 6 -13 5Z M-3 14 Q4 16 10 8 Q3 12 -3 14Z""")
stamp(225,295,"""M0 -17 C3 -8 13 -3 12 5 C11 19 -11 19 -12 6 Q-13 0 -4 -9
  Q-13 9 -4 8 C0 7 -3 2 2 -1 Q6 -5 0 -17Z M5 2 Q5 9 -4 12 Q10 12 9 2Z""")
# Footer rows for the keyboard, Paddy and the exit confirmation.
for i in 0..1:
  let y = 328'f32 + i.float32 * 16
  if i == 0:
    stamp(49,y,"M-5 2 L0 -4 L5 2 L0 0Z M9 -2 L14 4 L19 -2 L14 0Z")
  else:
    stamp(57,y,"M-2 -6 H2 V-2 H6 V2 H2 V6 H-2 V2 H-6 V-2 H-2Z")
  lettering(serif,"SELECT",105,y,52,10,0.9)
  lettering(bold,["ENTER","A"][i],177,y,[50'f32,10][i],10,0.9)
  lettering(serif,"CONFIRM",248,y,71,10,0.9)
  lettering(bold,["Q","X"][i],312,y,11,10,0.9)
  lettering(serif,"QUIT",347,y,36,10,0.8)
lettering(serif,"ESC    CANCEL         ENTER    QUIT",200,360,212,10,0.8)
lettering(serif,"B    CANCEL         A    QUIT",200,376,186,10,0.8)
atlas.writeFile("examples/nifty_sanctum/game/lettering.png")

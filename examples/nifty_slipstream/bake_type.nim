## Regenerate the fixed labels used in the cockpit and title shaders.
## Run from the repository root. Each row has a transparent margin.
import pixie, vmath

const Labels = [
  "", "RESUME", "NEW GAME", "DIFFICULTY", "PRACTICE RANGE",
  "FLIGHT TUTORIAL", "QUIT", "Easy", "Standard", "Hard",
  "F L I G H T    D E C K", "F L I G H T    P A U S E D", "S H I P    L O S T",
  "Arrow keys    Navigate         Enter    Select", "D-pad    Navigate         A    Select",
  "Resume your flight.",
  "Survive the patrol. Each kill repairs one hull segment.",
  "Change enemy fire rate, speed and accuracy.",
  "Track moving cruisers without taking fire.",
  "Learn to thrust, drift and shoot at stationary targets.",
  "Exit Slipstream.",
  "H U L L", "P R A C T I C E    R A N G E",
  "01    Accelerate with the left stick or Up arrow.",
  "02    Release thrust and let the scout drift.",
  "03    Aim with the right stick or mouse. Fire with RT or left click.",
  "Flight complete. Press Start or Esc for the menu.",
  "TRY AGAIN", "Start    Menu", "Esc    Menu",
  "S C O U T     /     0 1", "New games use the selected difficulty."
]

let
  atlas = newImage(1024,2048)
  face = readTypeface("experiments/voice/assets/IBMPlexSans-Regular.ttf")
  white = color(1,1,1,1)

# The custom wordmark is cut from a 40 x 48 grid and raked forwards.
proc glyph(x: int, points: openArray[(int,int)]) =
  let path = newPath()
  for i,p in points:
    let
      u = float32(2*(x+p[0])) + 0.43*float32(48-p[1])
      v = float32(8+p[1])
    if i == 0: path.moveTo(u,v)
    else: path.lineTo(u,v)
  path.closePath()
  atlas.fillPath(path,white)

for x in [1,157]:
  glyph(x,[(40,0),(40,9),(10,9),(10,19),(34,19),(40,25),(40,41),(33,48),(0,48),(0,39),(30,39),(30,28),(6,28),(0,22),(0,7),(7,0)])
glyph(48,[(0,0),(10,0),(10,39),(39,39),(39,48),(0,48)])
glyph(93,[(0,0),(10,0),(10,48),(0,48)])
for x in [110,251]:
  glyph(x,[(0,0),(33,0),(40,7),(40,24),(33,31),(10,31),(10,48),(0,48),(0,22),(30,22),(30,9),(0,9)])
  glyph(x,[(0,0),(10,0),(10,26),(0,26)])
glyph(204,[(0,0),(41,0),(41,9),(25,9),(25,48),(15,48),(15,9),(0,9)])
glyph(251,[(17,27),(29,27),(42,48),(30,48)])
glyph(306,[(0,0),(39,0),(39,9),(10,9),(10,19),(34,19),(34,28),(10,28),(10,39),(39,39),(39,48),(0,48)])
glyph(350,[(0,48),(16,0),(32,0),(48,48),(37,48),(24,8),(11,48)])
glyph(350,[(11,30),(37,30),(37,39),(11,39)])
glyph(404,[(0,48),(0,0),(13,0),(25,23),(37,0),(50,0),(50,48),(40,48),(40,15),(29,36),(21,36),(10,15),(10,48)])

for i,label in Labels:
  if i == 0: continue
  let
    button = i in 1..6 or i == 27
    small = i in 10..14 or i in [21,22,28,29,30]
    font = newFont(face)
  font.size = if button: 38 elif small: 28 elif i in 7..9: 35 else: 32
  font.paint.color = white
  let layout = font.typeset(label, vec2(1024,64), LeftAlign, MiddleAlign)
  for k in 0..(if button: 2 else: 1):
    atlas.fillText(layout,translate(vec2(float32(k+2),float32(i*64))))
# Pack three independent coverage masks per texel. Texture pixels count
# towards the same Nifty setup budget as the procedural ship meshes.
let
  labels = atlas.minifyBy2()
  packed = newImage(512,352)
packed.fill(rgba(0,0,0,255))
for i,p in labels.data:
  let j = i div packed.data.len
  template pixel: untyped = packed.data[i mod packed.data.len]
  case j
  of 0: pixel.r = p.a
  of 1: pixel.g = p.a
  else: pixel.b = p.a
packed.writeFile("examples/nifty_slipstream/game/type.png")

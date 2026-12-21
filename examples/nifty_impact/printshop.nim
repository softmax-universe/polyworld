## Kit patterns and broadcast lettering are baked once at pack time.
import std/[os, random], pixie, vmath

const
  White = "FFFDEF"
  Ink = "101632"
  Volt = "DFFF40"
  Blue = "1751E6"
  Red = "EF244A"
  Names = ["SORA", "NIA", "REI", "MAKO", "VIO", "RIN", "YUNA", "IKA", "JO", "KAI"]
  Numbers = [7, 3, 11, 4, 1, 10, 8, 9, 6, 1]

let face = readTypeface("experiments/voice/assets/IBMPlexSans-Regular.ttf")

proc blockInk(img: Image, x,y,w,h: int, hex: string, slant = 0) =
  let p = newPath()
  p.moveTo((x+slant).float32, y.float32)
  p.lineTo((x+w+slant).float32, y.float32)
  p.lineTo((x+w).float32, (y+h).float32)
  p.lineTo(x.float32, (y+h).float32)
  p.closePath()
  img.fillPath(p, parseHex(hex))

proc label(img: Image, s: string, x, y, size: int, hex = White, weight = 2,
           widthScale = 1'f) =
  let font = newFont(face)
  font.size = size.float32
  font.paint.color = parseHex(hex)
  let layout = font.typeset(s, vec2(1500,240), CenterAlign, MiddleAlign)
  var shear = mat3()
  shear[0,0] = widthScale
  shear[1,0] = -0.145*widthScale
  for k in 0..weight:
    img.fillText(layout, translate(vec2(float32(x+k-weight div 2),y.float32)) * shear * translate(vec2(-750,-120)))

proc kit*(index: int, skin: string): Image =
  let
    home = index < 5
    primary = if home: "184CEC" else: "FA2345"
    dark = if home: "0D237A" else: "961333"
    accent = if home: "4DEFFF" else: "FFB81D"
    bottom = if home: "FAFCFF" else: "211C39"
    trim = if home: White else: "FFDD54"
  result = newImage(1024,512)
  result.fill(parseHex(primary))
  # Continuous cuffs. Paint the two atlas edges in the same order, so
  # changing from the front to the back number cannot interrupt a stripe.
  for side in [-1,1]:
    template band(offset, width: int, dye: string) =
      let x = if side == 1: 256+offset else: 256-offset-width
      result.blockInk(x, 0, width, 420, dye)
    band(147, 109, dark)
    band(199, 6, accent)
    band(210, 11, trim)
    band(221, 18, primary)
  result.blockInk(0, 389, 512, 31, dark)
  result.blockInk(0, 395, 512, 5, accent)
  result.blockInk(0, 420, 512, 90, trim)
  # Chest patches live above the number, safely inside the front chart.
  result.blockInk(184, 118, 24, 25, White, 3)
  result.blockInk(188, 122, 16, 17, accent, 3)
  result.blockInk(305, 125, 10, 13, White, 7)
  result.blockInk(319, 125, 6, 13, accent, 7)
  # Condense two-digit numbers to keep both digits off the underarm join.
  let scale = case Numbers[index]
    of 11: 0.54'f
    of 10: 0.61'f
    else: 0.84'f
  result.label($Numbers[index], 256, 247, 154, dark, 13, scale)
  result.label($Numbers[index], 256, 245, 154, White, 9, scale)
  result.blockInk(512, 0, 262, 420, bottom)
  result.blockInk(682, 0, 92, 420, primary)
  result.blockInk(672, 0, 10, 420, accent)
  result.blockInk(512, 377, 262, 43, bottom)
  result.blockInk(512, 383, 262, 9, primary)
  # Contrast soles and three diagonal flashes down each boot.
  result.blockInk(512, 426, 260, 86, Ink)
  result.blockInk(512, 483, 260, 16, trim)
  result.blockInk(512, 497, 260, 12, accent)
  result.blockInk(512, 446, 51, 38, White, 20)
  for j in 0..2:
    result.blockInk(589+j*19, 451, 10, 32, accent, 19)
  result.blockInk(776, 0, 248, 512, skin)
  result.blockInk(776, 99, 248, 413, dark)
  result.blockInk(776, 112, 248, 350, primary)
  result.blockInk(776, 129, 248, 18, White)
  result.blockInk(776, 156, 248, 7, accent)

proc fillCircle(img: Image, disk: Circle, ink: Color) =
  let p = newPath()
  p.circle(disk)
  img.fillPath(p, ink)

proc matchDay(a: Image) =
  # Three independent monochrome pages fit into the unused upper right
  # of the lettering sheet. Keep the crowd resolution and texture budget.
  let title = newImage(480,640)
  let keys = newImage(480,640)
  let tips = newImage(480,640)
  title.label("IMPACT",240,54,138,White,14,0.91)
  title.label("LEAGUE",240,158,130,White,13,0.92)
  for i, name in ["PLAY","TUTORIAL","QUIT","EXIT GAME?"]:
    title.label(name,151,249+i*72,50,White,4,0.96)
  for i, name in ["ROOKIE","STANDARD","PRO"]:
    title.label(name,396,237+i*48,28,White,2,0.92)
  title.label("W / S   Select       A / D   Difficulty       Enter   Confirm",240,518,19,White,1,0.92)
  title.label("D-pad   Select       Left / right   Difficulty       A   Confirm",240,558,19,White,1,0.9)
  title.label("FIVE-A-SIDE    /    ARCADE SOCCER",240,607,24,White,2)
  const drills = [
    ("MOVE", "WASD   /   Left stick", "Dribble a few steps in any direction."),
    ("AIM", "Ctrl + arrows   /   RS", "Stand still and point the yellow arrow."),
    ("SPRINT", "Shift   /   LT", "Hold while moving to sprint."),
    ("PASS", "J   /   RB", "Pass to Rei. You take over when you kick."),
    ("SHOOT", "K   /   RT or B", "Shoot at the goal on the right."),
    ("JUMP", "Space   /   A", "Jump to dodge a tackle."),
    ("VOLLEY", "Space, K   /   A, RT", "Jump, then shoot before you land."),
    ("SWITCH", "J   /   RB", "Switch defenders while Red has the ball."),
    ("PUNCH", "K   /   RT or B", "Get close and land a jab without the ball."),
    ("PUSH", "L   /   X", "Shove the red player away."),
    ("PULL", "I   /   LB", "Hook the red player and pull her in."),
    ("STEAL", "I   /   LB", "Pull the ball carrier to take possession."),
    ("BURST", "U   /   Y", "Without the ball, unleash a shockwave."),
    ("COMET", "U   /   Y", "With the ball, fire your ultimate shot."),
    ("FREE PLAY", "All drills complete", "Mix your moves. Energy refills instantly.")]
  for i, line in drills:
    let y = 20+i*42
    keys.label(line[0],105,y,32,White,3)
    keys.label(line[1],345,y,25,White,1,0.95)
    tips.label(line[2],240,y,23,White,1,0.95)
  for i in 0..<title.data.len:
    a[1056+i mod 480,i div 480] = rgbx(title.data[i].a,keys.data[i].a,tips.data[i].a,255)
  for i, text in ["TUTORIAL","UP NEXT","ENTER   /   NEXT   >", "R3   /   NEXT   >",
                  "ENTER   /   MENU", "R3   /   MENU", "BACKSPACE   Back", "VIEW   Back",
                  "TAB   Reset      ESC   Pause","Reset      START   Pause", "LB    MAIN MENU", "ESC    MAIN MENU"]:
    a.label(text,1368,1112+i*52,26,White,2,0.91)
  # Stick click and View navigate between lessons in the tutorial.
  a.label("Next drill",101,677,29,White,1)
  a.label("Go back",101,737,29,White,1)

proc controllerGuide(a: Image) =
  # A 1200 x 640 pause panel. The finish shader fills the hold indicators.
  const top = 1088
  a.blockInk(0,top,1200,640,Ink)
  a.blockInk(0,top,1200,8,Volt)
  a.blockInk(0,top+8,1160,90,Blue,40)
  a.blockInk(0,top+8,48,90,Blue)
  for i in 0..2:
    a.blockInk(1148+i*14,top+8,6,90,Volt,18)
  a.label("PAUSED",161,top+49,60,White,5)
  a.blockInk(817,top+27,299,52,Volt,13)
  a.label("START  /  B     RESUME",973,top+51,25,Ink)
  a.label("LB    MAIN MENU",656,top+51,25,White)
  const columns = [
    [("LS / D-PAD","Move"), ("RS","Aim"), ("LT / L3","Sprint"), ("A","Jump"), ("R3","Camera")],
    [("RB","Pass / switch"), ("RT / B","Shoot / jab"), ("X","Push"), ("LB","Pull"), ("Y","Comet / Burst")],
    [("VIEW","Toggle HUD"), ("D-LEFT","Azure squad"), ("D-RIGHT","Flare squad"), ("D-UP","Ink lines"), ("D-DOWN","Raw / shaded")]]
  for i, title in ["MOVEMENT", "BALL & CONTACT", "PAUSE OPTIONS"]:
    let x = 24 + i*388
    a.blockInk(x,top+119,374,46,"263361",8)
    a.blockInk(x,top+119,6,46,Volt,8)
    a.label(title,x+190,top+140,25,Volt)
    for j, item in columns[i]:
      let y = top+204+j*64
      let color = case item[0]
        of "A": "64F3AC"
        of "X": "66C9FF"
        of "Y": "FFDA57"
        else: "D0DBFF"
      a.blockInk(x+9,y-22,124,44,color,9)
      a.label(item[0],x+75,y-2,if item[0].len > 8: 20 else: 24,Ink)
      a.label(item[1],x+250,y-3,29,White,1)
  a.blockInk(0,top+512,1200,128,"1D264E")
  a.label("REAR GRIPS",133,top+551,24,Volt)
  a.label("L4  Jump      L5  Pull      R4  Push      R5  Ultimate",345,top+594,27,White,1)
  a.label("HOLD Y   RESTART",796,top+555,24,"FFDA57")
  a.label("HOLD X   EXIT",1062,top+555,24,"66C9FF")
  for x in [685,951]:
    a.blockInk(x,top+590,222,10,"48557F")
  a.blockInk(1040,800,470,55,Ink,14)
  a.label("B   BACK       START   RESUME",1280,825,26,White)

proc prints*(dir: string) =
  let a = newImage(1536,1728)
  a.matchDay()
  a.controllerGuide()
  for i in 0..9:
    a.label($i, i*64+32, 32, 50, White, 4)
    a.label($Numbers[i] & "   " & Names[i], 124, 116+i*54, 33, White, 2)
  # The finish shader addresses rectangles of the atlas in pixels.
  a.blockInk(306,84,674,92,Ink,30)
  a.blockInk(314,82,650,86,"222449",28)
  a.blockInk(315,82,212,80,Blue,28)
  a.blockInk(755,82,210,80,Red,28)
  for i in 0..2:
    a.blockInk(306+i*9,82,5,80,Volt,28)
    a.blockInk(959+i*9,82,5,80,Volt,28)
  a.label("AZURE",431,121,42,White,4)
  a.label("FLARE",866,121,42,White,4)
  a.label("/",655,122,45,"636693")
  a.blockInk(545,159,195,55,Ink,18)
  a.blockInk(554,162,176,47,Volt,16)
  a.label(":",650,182,37,Ink,3)
  a.blockInk(271,235,316,88,Ink,29)
  a.blockInk(271,235,9,89,Volt,29)
  a.blockInk(281,235,6,89,Blue,29)
  a.blockInk(503,247,79,43,Volt,14)
  a.label("ULT",550,267,27,Ink)
  a.blockInk(306,297,249,13,"343C62",4)
  a.blockInk(648,257,192,34,Ink,9)
  a.label("COMET READY",750,273,24,Volt,2)
  a.blockInk(855,257,192,34,Ink,9)
  a.label("BURST READY",957,273,24,Volt,2)
  for i, s in ["GOAL!", "AZURE WINS", "FLARE WINS", "DRAW", "PAUSED"]:
    let y = i*128+399
    a.blockInk(318,y-43,602,94,Ink,38)
    a.blockInk(345,y-51,567,89,if i == 2: Red else: Blue,39)
    a.blockInk(326,y+34,586,6,Volt,6)
    a.label(s,650,y-12,73,White,6)
  a.blockInk(10,963,1490,55,Ink,19)
  a.label("WASD   MOVE      SHIFT   RUN      J   PASS / SWITCH      K   SHOT / JAB      L   PUSH      I   PULL      SPACE   JUMP      U   ULTIMATE",760,988,25,White,1)
  a.blockInk(10,1027,1490,55,Ink,19)
  a.label("LS  MOVE    RS  AIM    LT  RUN    RB  PASS    RT / B  SHOOT    A  JUMP    X  PUSH    LB  PULL    Y  ULT",635,1052,26,White,1)
  a.blockInk(1240,1031,250,47,Volt,13)
  a.label("START   CONTROLS",1370,1052,24,Ink)
  a.label("ENTER   REMATCH",1220,688,31,White,2)
  a.label("START   REMATCH",1220,752,31,White,2)
  a.writeFile(dir / "type.png")
  let signs = newImage(2048,128)
  signs.fill(parseHex("171946"))
  signs.blockInk(650,0,626,128,Volt,54)
  for i in 0..2:
    signs.blockInk(i*25,0,14,128,"30D7F2",60)
    signs.blockInk(1960-i*25,0,14,128,Red,60)
  signs.label("IMPACT",369,61,94,White,8)
  signs.label("///   NIFTY",980,61,83,Ink,7)
  signs.label("POLYWORLD",1628,63,81,White,5)
  signs.writeFile(dir / "signs.png")
  var rng = initRand(42)
  let stands = newImage(2048,768)
  stands.fill(parseHex("25274E"))
  for row in 0..13:
    let y = row*54
    stands.blockInk(0,y,2048,6,"686895")
    for seat in 0..45:
      let x = seat*45 + rng.rand(8)
      if seat mod 23 in 10..11:
        stands.blockInk(x,y+26,43,3,"9290B3")
        continue
      let dy = rng.rand(14)
      let shirt = rng.sample(["6662A0","9174AD","384890","394A84","ADC1E2",
        "6CABEE","FFA58F","E16777","EEE6FF","424575","ED615F"])
      let hair = rng.sample(["212049","413659","643A4E","A76D64","F8BD76"])
      let skin = rng.sample(["FFCCAD","F8A886","C57972","AA6A71"])
      stands.fillCircle(circle(vec2(float32(x+20),float32(y+dy+49)),21),parseHex(shirt))
      stands.fillCircle(circle(vec2(float32(x+20),float32(y+dy+17)),15),parseHex(hair))
      stands.fillCircle(circle(vec2(float32(x+20),float32(y+dy+22)),10),parseHex(skin))
      if rng.rand(4) == 1:
        stands.blockInk(x+4,y+dy+37,36,9,White,4)
      if rng.rand(8) == 1:
        stands.blockInk(x+3,y+dy+3,7,39,skin, -11)
        stands.blockInk(x+31,y+dy+3,7,39,skin, 11)
    if row == 4 or row == 9:
      stands.blockInk(0,y+36,2048,15,"161836")
      stands.blockInk(0,y+36,2048,3,"C1CFF7")
  # Leave room for the full-resolution controls under the scene texture budget.
  stands.resize(1792,672).writeFile(dir / "fans.png")

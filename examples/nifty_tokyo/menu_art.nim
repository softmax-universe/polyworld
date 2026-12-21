## Optional authoring tool. The game ships the resulting transparent sprites,
## so no system fonts or font parser are needed on the player's machine.
import std/[math, os]
import pixie

const
  Output = "examples/nifty_tokyo/game/menu"
  Scale = 2'f32
  S = scale(vec2(Scale))
let
  fonts = getEnv("PIXIE_PATH", "../pixie") / "tests/fonts"
  sans = readFont(fonts / "Inter-Regular.ttf")
  bold = readFont(fonts / "Inter-Bold.ttf")
  kana = readFont(fonts / "NotoSansJP-Regular.ttf")
  serif = readFont(getEnv("WINDIR", "C:/Windows") / "Fonts/georgia.ttf")
  paper = parseHtmlColor("#fff6e4")
  amber = parseHtmlColor("#ffad61")
  ink = parseHtmlColor("#19252a")
  muted = parseHtmlColor("#e4ded1")

proc canvas(w, h: int): Image =
  newImage(w * Scale.int, h * Scale.int)

proc save(img: Image, name: string) =
  img.writeFile(Output / name & ".png")

proc label(img: Image, font: Font, size: float32, text: string,
           x, baseline: float32, color: Color, tracking = 0'f32, center = false) =
  font.size = size * Scale
  font.paint = color
  let run = font.typeset(text)
  let width = run.layoutBounds.x + (run.positions.len - 1).float32 * tracking * Scale
  let left = x * Scale - (if center: width / 2 else: 0'f32)
  for i, pos in run.positions.mpairs:
    pos.x += tracking * Scale * i.float32
    pos.y = baseline * Scale
  img.fillText(run, translate(vec2(left, 0)))

proc stroke(img: Image, path: Path, color: Color, width: float32) =
  img.strokePath(path, color, S, width, lineCap = RoundCap, lineJoin = RoundJoin)

proc line(img: Image, x, y, x2, y2: float32, color: Color, width = 1.5'f32) =
  let p = newPath()
  p.moveTo(x, y)
  p.lineTo(x2, y2)
  img.stroke(p, color, width)

proc box(x, y, w, h, r: float32): Path =
  result = newPath()
  result.roundedRect(x, y, w, h, r, r, r, r)

proc disc(x, y, r: float32): Path =
  result = newPath()
  result.circle(x, y, r)

proc backdrop() =
  let img = newImage(512, 4)
  for x in 0..<img.width:
    let t = clamp((x.float32 / 511 - 0.29'f32) / 0.71'f32, 0, 1)
    let alpha = 240 - round(240 * t*t*(3-2*t)).int
    for y in 0..<img.height:
      img[x, y] = rgba(12, 22, 29, alpha.uint8).rgbx
  img.save("shade")

proc masthead() =
  let img = canvas(488, 232)
  img.stroke(box(3, 3, 51, 51, 9), amber, 3.5)
  img.label(bold, 16, "JC", 28.5, 24, paper, 1, true)
  img.label(bold, 23, "07", 28.5, 46, paper, 0, true)
  img.label(kana, 25, "高円寺駅", 74, 25, paper, 7)
  img.label(bold, 13, "CHŪŌ LINE   /   TOKYO", 76, 51, amber, 2.6)
  img.label(serif, 71, "Kōenji Station", 0, 143, paper, -1.5)
  img.label(bold, 14, "CHOOSE YOUR TOKYO", 2, 222, amber, 2.6)
  img.line(222, 217, 455, 217, color(1, 0.75, 0.5, 0.6), 1.2)
  img.stroke(disc(459, 217, 3.5), amber, 1.6)
  img.save("station")

proc symbol(img: Image, index: int, c: Color) =
  const x = 43'f32
  case index
  of 0:
    let sun = newPath()
    sun.arc(x, 44, 10, PI.float32, 2*PI.float32)
    img.stroke(sun, c, 2.2)
    for i in 1..5:
      let a = i.float32 * PI.float32 / 6
      img.line(x+14*cos(a), 44-14*sin(a), x+18*cos(a), 44-18*sin(a), c, 2)
    img.line(25, 44, 61, 44, c, 2.2)
    img.line(32, 50, 54, 50, c, 2)
    img.line(38, 56, 48, 56, c, 2)
  of 1:
    img.stroke(disc(49, 31, 6), c, 2.1)
    for y in [42'f32, 49, 56]:
      let wave = newPath()
      wave.moveTo(25, y)
      for i in 0..2:
        let u = 25 + i.float32 * 12
        wave.bezierCurveTo(u+4, y-4.5, u+8, y+4.5, u+12, y)
      img.stroke(wave, c, 2)
  else:
    img.stroke(disc(x, 41, 13), c, 2)
    let edge = newPath()
    edge.arc(x, 41, 17, 1.65, 3.63)
    img.stroke(edge, c, 1.5)
    let star = newPath()
    star.moveTo(54, 20)
    for pt in [vec2(56, 27), vec2(63, 29), vec2(56, 31), vec2(54, 38),
               vec2(52, 31), vec2(45, 29), vec2(52, 27)]:
      star.lineTo(pt)
    star.closePath()
    img.fillPath(star, c, S)
    img.fillPath(disc(29, 26, 1.6), c, S)

proc ticket(index: int, selected: bool) =
  let
    img = canvas(464, 82)
    fg = if selected: ink else: paper
    accent = if selected: parseHtmlColor("#af4d19") else: amber
    fine = if selected: parseHtmlColor("#55554e") else: muted
    name = ["Sunset", "Summer", "Eclipse"][index]
  if selected:
    let shape = box(0, 0, 464, 82, 6)
    shape.circle(392, 0, 5)
    shape.circle(392, 82, 5)
    img.fillPath(shape, paper, S, EvenOdd)
    for i in 0..10:
      let y = 10 + i.float32 * 6
      img.line(392, y, 392, y+2, color(0.25, 0.25, 0.2, 0.5), 1.2)
    img.line(416, 41, 440, 41, ink, 2.4)
    img.line(431, 32, 440, 41, ink, 2.4)
    img.line(431, 50, 440, 41, ink, 2.4)
  img.symbol(index, accent)
  img.label(bold, 27, name, 87, 50, fg, -0.5)
  img.label(kana, 16, ["夕暮れ", "水の夏", "日食"][index], 222, 48, fine, 1.5)
  img.label(sans, 17, ["2026", "2126", "2026"][index], 323, 47, fine, 1.4)
  img.save(name & (if selected: "Ticket" else: ""))

proc key(img: Image, x, width: float32, text: string) =
  img.stroke(box(x, 4, width, 26, 4), color(1, 0.95, 0.84, 0.7), 1.25)
  img.label(bold, 13, text, x + width/2, 22, paper, 0.4, true)

proc controls(resume: bool) =
  let img = canvas(464, 36)
  for i in 0..1:
    let x = 15 + i.float32*33
    let d = if i == 0: 1'f32 else: -1'f32
    img.key(x-13, 26, "")
    img.line(x, 17+d*6, x, 17-d*6, paper)
    img.line(x-5, 17-d, x, 17-d*6, paper)
    img.line(x+5, 17-d, x, 17-d*6, paper)
  img.label(sans, 16, "Select", 72, 23, paper)
  img.key(148, 65, "ENTER")
  img.label(sans, 16, "Walk", 224, 23, paper)
  if resume:
    img.key(290, 42, "ESC")
    img.label(sans, 16, "Resume", 343, 23, paper)
    img.save("resume")
  else:
    img.save("controls")

proc padButton(img: Image, x, y: float32, text: string) =
  img.stroke(disc(x, y, 13), amber, 1.6)
  img.label(bold, 15, text, x, y+5, paper, center = true)

proc padControls(resume: bool) =
  let img = canvas(464, 86)
  img.key(2, 58, "D-PAD")
  img.label(sans, 16, "Select", 72, 23, paper)
  img.padButton(165, 17, "A")
  img.label(sans, 16, "Walk", 190, 23, paper)
  if resume:
    img.padButton(306, 17, "B")
    img.label(sans, 16, "Resume", 332, 23, paper)
  else:
    img.key(291, 30, "")
    for y in [12'f32, 17, 22]:
      img.line(299, y, 313, y, paper, 1.8)
    img.label(sans, 16, "Menu", 332, 23, paper)
  for i in 0..1:
    let x = [2'f32, 149][i]
    img.stroke(box(x, 53, 34, 26, 5), muted, 1.25)
    img.label(bold, 13, ["LT", "RT"][i], x+17, 71, paper, center = true)
    img.label(sans, 16, ["Crouch", "Run"][i], x+46, 72, paper)
  img.padButton(306, 66, "X")
  img.label(sans, 16, "Switch Tokyo", 332, 72, paper)
  img.save(if resume: "padResume" else: "padControls")

proc footer() =
  let padExit = canvas(148, 36)
  padExit.padButton(16, 17, "Y")
  padExit.label(sans, 16, "Hold to quit", 41, 23, paper)
  padExit.save("padQuit")
  let exit = canvas(88, 36)
  exit.key(2, 26, "Q")
  exit.label(sans, 16, "Quit", 39, 23, paper)
  exit.save("quit")
  let img = canvas(488, 56)
  img.label(sans, 17, "Original by", 2, 20, muted)
  img.label(bold, 17, "norio", 96, 20, paper)
  img.label(sans, 15, "github.com/norio/tokyo-platform", 2, 46, muted, 0.25)
  img.save("credit")

createDir(Output)
backdrop()
masthead()
for index in 0..2:
  ticket(index, false)
  ticket(index, true)
controls(false)
controls(true)
padControls(false)
padControls(true)
footer()

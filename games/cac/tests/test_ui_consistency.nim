## Compare the actual queued artwork, not just nominal control rectangles.
import std/importutils
import bumpy, pixie, silky, silky/drawers/ogl, vmath
import polyworld/[chrome, viewers]
import ../ui/[amethyst, frontendassets, navigation, transitions]

privateAccess(Silky)

let art = newHudArt(4096)
art.addFrontendAssets()
let sources = newHudSources(art)
sources.addFrontendSources()
let sk = Silky(
  atlas: sources.build(1.25'f).atlas,
  drawer: Drawer(),
  inFrame: true,
  uiScale: 1.25'f
)
sk.pushClipRect(rect(0, 0, 2400, 1500))

for (labelFont, scale) in [
  ("AmethystHelper", 0.74'f), ("AmethystAction", 0.693'f),
  ("AmethystTitle", 0.217'f), ("AmethystTitle", 1.1'f)
]:
  sk.drawer.layers[0].setLen(0)
  sk.drawAmethystLabel(
    "A",
    rect(600.3'f, 500.9'f, 120, 80),
    font = labelFont,
    textScale = scale
  )
  let vertices = sk.drawer.layers[0]
  doAssert vertices.len == 12
  for i in [0, 6]:
    for j in i + 1 .. i + 5:
      let
        screen = (vertices[j].pos - vertices[i].pos) * sk.uiScale
        source = vertices[j].uv - vertices[i].uv
      doAssert (screen - source).length < 0.001

proc button(kind: AmethystButtonKind, state: Interaction): seq[DrawerVertex] =
  sk.drawer.layers[0].setLen(0)
  sk.paintAmethystButton(rect(300, 300, 460, 92), "Continue", state, kind)
  for vertex in sk.drawer.layers[0]: result.add vertex

for kind in AmethystButtonKind:
  let
    normal = button(kind, None)
    hovered = button(kind, Hovered)
    disabled = button(kind, Disabled)
  doAssert hovered.len > normal.len, "Hover adds only a halo"
  let offset = hovered.len - normal.len
  for i, vertex in normal:
    doAssert hovered[i + offset] == vertex,
      "Hover changed regular artwork, label, size or position: " & $kind
    doAssert disabled[i].pos == vertex.pos and disabled[i].uv == vertex.uv,
      "Disabled must use the complete regular frame, including its bottom rim"
    doAssert disabled[i].color.a <= vertex.color.a
  doAssert disabled.len == normal.len

for zoom in [0, 100, 200, 400]:
  uiScaleMode = if zoom == 0: AutoUiScale else: CustomUiScale
  uiScalePercent = max(25, zoom)
  for density in [1'f32, 2]:
    for points in [vec2(800, 600), vec2(600, 1000), vec2(1280, 720),
        vec2(1920, 1080)]:
      let
        pixels = points * density
        expected = navigationLayout(pixels, 1, density)
      for scale in [0.35'f32, 0.8, 1.2, 2, 3]:
        let actual = navigationLayout(pixels, scale, density)
        doAssert actual.back.x + actual.back.w < actual.footerAction(580).x
        doAssert (actual.back.xy * scale - expected.back.xy).length < 0.001
        doAssert (actual.back.wh * scale - expected.back.wh).length < 0.001
        doAssert (actual.gear.xy * scale - expected.gear.xy).length < 0.001
        doAssert (actual.gear.wh * scale - expected.gear.wh).length < 0.001

doAssert uiFade(-1) == 0 and uiFade(0) == 0
doAssert abs(uiFade(UiFadeSeconds * 0.5) - 0.5) < 0.00001
doAssert uiFade(UiFadeSeconds) == 1 and uiFade(10) == 1
echo "Hover artwork identity, complete dimmed disabled frames, pixel-matched navigation and shared fade timing passed."

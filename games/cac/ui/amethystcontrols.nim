## Scalable Amethyst controls share an octagonal cut and a faceted rim.
import
  std/strutils,
  pixie, silky, vmath,
  amethystart, amethystmaterial

const
  Bevel = staticRead("settings/bevel.svg")
  Copper = Bevel.replace("#dccbfa", "#ffedca").replace("#9b8cca", "#e59e83").
    replace("#71649b", "#93403d").replace("#9487c1", "#df896b").
    replace("#7e76ae", "#ba6058").replace("#9583ba", "#d58375").
    replace("#8172b2", "#b45851").replace("#554875", "#66353b").
    replace("#e7d6ff", "#ffe2ab").replace("#56457f", "#8a2f20").
    replace("#40325a", "#5a2f2c")
  Glow = staticRead("settings/glow.svg")
  Outline = """<svg viewBox="0 0 64 64"><path fill="none" stroke="#aa9ad5"
    stroke-width="2" d="M11 1 H53 L63 11 V53 L53 63 H11 L1 53 V11 Z"/></svg>"""
  Face = """<svg viewBox="0 0 64 64"><path d="M15 0 H49 L64 15 V49
    L49 64 H15 L0 49 V15 Z" fill="$1" fill-opacity="$2"/></svg>"""
  Sizes = [24, 36, 64, 84]

proc isControl*(skin: AmethystSkin): bool =
  ## Keep the painted title and special match panels on their own materials.
  skin.id notin [
    "title", "button-turn-gold", AmethystTurnSeal.id, AmethystHintPanel.id,
    AmethystPlayerPanel.id, AmethystResultPanel.id
  ]

proc controlName(id, layer: string, side: int): string =
  ## Preserve the default lookup key and name the additional corner sizes.
  result = "amethyst/" & layer & "/" & id
  if side != Sizes[^1]:
    result.add "-" & $side

proc addAmethystControls*(sources: AtlasSources) =
  ## Prepare native corners for checkboxes, settings, deck menus and buttons.
  for skin in AmethystSkins:
    if not skin.isControl:
      continue
    let
      id = skin.id
      focus = id == "button-primary-focus"
      row = id.startsWith("menu-row-")
      destructive = id == "button-destructive-normal"
      rim =
        if focus or row: Outline
        elif destructive: Copper
        else: Bevel
      color = if destructive: "#50231f" else: "#302846"
      face = Face % [color, $amethystFaceAlpha(id)]
    for side in Sizes:
      let size = vec2(side.float32)
      sources.addSvg(controlName(id, "frame", side), rim, size)
      if not focus:
        sources.addSvg(controlName(id, "face", side), face, size)
      if id.startsWith("button-") and not focus:
        sources.addSvg(controlName(id, "glow", side), Glow, size * 1.5'f)

proc drawControlLayer*(
    sk: Silky, skin: AmethystSkin, layer: string, body: Rect,
    tint: ColorRGBX, scale: float32
) =
  ## Let Silky snap each nine-patch to its final framebuffer coordinates.
  let
    side =
      if scale < 0.45'f: Sizes[0]
      elif scale < 0.85'f: Sizes[1]
      elif scale < 1.25'f: Sizes[2]
      else: Sizes[3]
    margin = if layer == "glow": side div 4 else: 0
    extra =
      if skin.id == "button-primary-focus": 4.0'f * scale
      else: margin.float32
    cap = (side * 5 + 15) div 16 + margin
  sk.draw9Patch(
    controlName(skin.id, layer, side),
    cap,
    body.xy - vec2(extra),
    body.wh + vec2(2 * extra),
    tint
  )

## Native glyph sizes for recurring CaC labels and buttons.

import
  std/os,
  pixie, silky,
  polyworld/assets

const
  HelperGlyphs = AsciiGlyphs & @["·"]
  Variants = block:
    # Keep a bounded set of fixed sizes for menus, settings and card hints.
    var sizes: seq[tuple[base, name: string, scale: float32]]
    for (base, percentages) in [
      ("AmethystAction", @[48, 50, 60, 72, 78, 80, 82, 86]),
      ("AmethystTitle", @[60, 78, 85, 115]),
      ("AmethystHelper", @[60, 74, 78, 85])
    ]:
      for percent in percentages:
        sizes.add (base, base & $percent, percent.float32 / 100)
    # The match panel occupies 85% of the original player card.
    for (base, suffix, scale) in [
      ("AmethystAction", "Player", 0.8'f),
      ("AmethystHelper", "Class", 0.9'f),
      ("AmethystTitle", "Life", 0.56'f),
      ("AmethystAction", "Energy", 0.78'f)
    ]:
      sizes.add (base, base & suffix, scale * 0.85'f)
    sizes

type AmethystFont* = tuple[name: string, scale: float32]

proc amethystFont*(name: string, scale: float32): AmethystFont =
  ## Use native glyphs for fixed sizes and retain variable fitting elsewhere.
  if scale != 1:
    for variant in Variants:
      if scale == variant.scale and name == variant.base:
        return (variant.name, 1.0'f)
  (name, scale)

proc addAmethystFonts*(sources: AtlasSources, root: string) =
  ## Share the two outlines across all sizes and subsequent zoom changes.
  proc addSizes(
      face: Typeface, name: string, size: float32, chars = AsciiGlyphs
  ) =
    ## Register the reference size and its matching label variants.
    sources.addFont(face, name, size, chars)
    for variant in Variants:
      if variant.base == name:
        sources.addFont(face, variant.name, size * variant.scale, chars)

  try:
    let
      display = readTypeface(root / "fonts/Gelasio-Bold.ttf")
      body = readTypeface(DefaultFontPath)
    addSizes(display, "AmethystAction", 44)
    addSizes(display, "AmethystTitle", 60)
    addSizes(body, "AmethystInput", 36)
    addSizes(body, "AmethystHelper", 26, HelperGlyphs)
  except PixieError as error:
    raise newException(
      SilkyAtlasError,
      "Could not load the Amethyst fonts. " & error.msg,
      error
    )

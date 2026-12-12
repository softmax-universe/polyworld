## Native glyph sizes for recurring CaC labels and buttons.

import
  std/[algorithm, os],
  pixie, silky,
  polyworld/assets

const
  HelperGlyphs = AsciiGlyphs & @["·"]
  ActionSize = 44.0'f
  TitleSize = 60.0'f
  HelperSize = 26.0'f
  InputSize = 36.0'f
  DisplayFonts = block:
    # Titles and buttons share one face, including their smaller fitted sizes.
    var sizes = @[
      ("AmethystAction", ActionSize), ("AmethystTitle", TitleSize),
      ("AmethystTitleLife", TitleSize * 0.56'f * 0.85'f),
      ("AmethystActionPlayer", ActionSize * 0.8'f * 0.85'f),
      ("AmethystActionEnergy", ActionSize * 0.78'f * 0.85'f)
    ]
    for (base, size, percentages) in [
      ("AmethystAction", ActionSize,
        @[36, 45, 48, 50, 55, 60, 72, 78, 80, 86, 96, 160]),
      ("AmethystTitle", TitleSize,
        @[8, 12, 16, 20, 24, 30, 60, 78, 80, 85, 90, 110, 115, 160])
    ]:
      for percent in percentages:
        sizes.add (base & $percent, size * percent.float32 / 100)
    sizes.sort(proc(a, b: (string, float32)): int = cmp(a[1], b[1]))
    sizes
  BodyFonts = block:
    var sizes = @[
      ("AmethystInput", InputSize), ("AmethystHelper", HelperSize),
      ("AmethystHelperClass", HelperSize * 0.9'f * 0.85'f)
    ]
    for percent in [15, 20, 25, 30, 36, 42, 48, 55, 60, 68, 74, 78, 85, 90, 105]:
      sizes.add ("AmethystHelper" & $percent, HelperSize * percent.float32 / 100)
    sizes.sort(proc(a, b: (string, float32)): int = cmp(a[1], b[1]))
    sizes

proc fittedFont(fonts: openArray[(string, float32)], limit: float32): string =
  ## Keep the smallest available size as a lower bound for tiny labels.
  for i in countdown(fonts.high, 1):
    if fonts[i][1] <= limit + 0.001'f:
      return fonts[i][0]
  fonts[0][0]

proc amethystFont*(name: string, scale: float32): string =
  ## Choose the largest native size that fits the requested space.
  if scale == 1:
    return name
  case name
  of "AmethystAction": fittedFont(DisplayFonts, ActionSize * scale)
  of "AmethystTitle": fittedFont(DisplayFonts, TitleSize * scale)
  of "AmethystHelper": fittedFont(BodyFonts, HelperSize * scale)
  of "AmethystInput": fittedFont(BodyFonts, InputSize * scale)
  else: name

proc addAmethystFonts*(sources: AtlasSources, root: string) =
  ## Share the two outlines across all sizes and subsequent zoom changes.
  try:
    let
      display = readTypeface(root / "fonts/Gelasio-Bold.ttf")
      body = readTypeface(DefaultFontPath)
    for (name, size) in DisplayFonts:
      sources.addFont(display, name, size)
    for (name, size) in BodyFonts:
      sources.addFont(body, name, size, HelperGlyphs)
  except PixieError as error:
    raise newException(
      SilkyAtlasError,
      "Could not load the Amethyst fonts. " & error.msg,
      error
    )

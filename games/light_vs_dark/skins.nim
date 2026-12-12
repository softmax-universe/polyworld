## Native-resolution controls and text alongside fixed-resolution game art.

import
  std/[algorithm, os, strutils],
  silky, vmath,
  polyworld/[assets, viewers]
when not defined(embedViewer):
  import polyworld/lobbies

const
  Skin = block:
    var
      paths: seq[string]
      entries: seq[tuple[name, svg: string]]
    for kind, path in walkDir(currentSourcePath().parentDir / "skin"):
      if kind == pcFile and path.endsWith(".svg"):
        paths.add path
    paths.sort()
    for path in paths:
      let name = path.splitFile.name
      when defined(embedViewer):
        if name.startsWith("home-"):
          continue
      entries.add (name, staticRead(path))
    entries
  ArtSize = when defined(embedViewer): 512 else: 4096

proc newLvdArt*(size = ArtSize): AtlasBuilder =
  ## Packs the icons and billboard font that never move during UI zoom.
  result = newAtlasBuilder(size, 4)
  result.addFont(DefaultFontPath, "WorldName", 32)
  when not defined(embedViewer):
    result.addHudGlyphs()

proc lvdSources*(art: AtlasBuilder): AtlasSources =
  ## Retains SVGs and outline fonts so zoom never resamples old UI pixels.
  result = newAtlasSources(art, 2)
  for (name, svg) in Skin:
    when defined(emscripten):
      if name.startsWith("home-button-"):
        result.addSvg(name, svg, vec2(480, 76))
        continue
    result.addSvg(name, svg)
    if name in ["check.on", "check.off"]:
      result.addSvg("diplomacy." & name, svg, vec2(32))
    elif name == "scrubber.handle":
      result.addSvg("team.handle", svg, vec2(24, 32))
  result.addDefaultFonts(subpixelText = not defined(embedViewer))
  when not defined(embedViewer):
    result.addLobbyFonts()

proc newLvdUi*(window: Window, art: AtlasBuilder, scale = 1.0'f): Silky =
  ## Matches each fixed corner slice to the outer radius of its SVG.
  result = newSilky(window, lvdSources(art), scale)
  result.theme.windowPatch = 9
  result.theme.headerPatch = 7
  result.theme.framePatch = 7
  result.theme.buttonPatch = 7
  result.theme.dropdownPatch = 7
  result.theme.textboxPatch = 5
  result.theme.tooltipPatch = 5
  result.theme.scrollbarPatch = 7
  result.theme.scrollbarTrackPatch = 5
  result.theme.progressBarPatch = 5
  result.theme.scrubberPatch = 5

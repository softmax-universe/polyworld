## Light vs Dark artwork and game-specific control sizes.

import
  silky,
  polyworld/[assets, viewers]
when not defined(embedViewer):
  import std/os, vmath, polyworld/lobbies

const
  ArtSize = when defined(embedViewer): 512 else: 4096
  ButtonHeight = when defined(emscripten): 76 else: 70

proc newLvdArt*(size = ArtSize): AtlasBuilder =
  ## Packs the icons and billboard font that never move during UI zoom.
  when defined(embedViewer):
    result = newAtlasBuilder(size, 4)
  else:
    result = newHudArt(size)
  result.addFont(DefaultFontPath, "WorldName", 32)

proc lvdSources*(art: AtlasBuilder): AtlasSources =
  ## Keeps larger variants of the team controls at native resolution.
  result = newHudSources(art, not defined(embedViewer), ButtonHeight)
  result.addDefaultFonts(subpixelText = not defined(embedViewer))
  when not defined(embedViewer):
    result.addLobbyFonts()
    const
      CheckOn = staticRead(HudSkinDir / "check.on.svg")
      CheckOff = staticRead(HudSkinDir / "check.off.svg")
      Handle = staticRead(HudSkinDir / "scrubber.handle.svg")
    result.addSvg("diplomacy.check.on", CheckOn, vec2(32))
    result.addSvg("diplomacy.check.off", CheckOff, vec2(32))
    result.addSvg("team.handle", Handle, vec2(24, 32))

proc newLvdUi*(window: Window, art: AtlasBuilder, scale = 1.0'f): Silky =
  ## Installs the shared live atlas at the current framebuffer density.
  newHudUi(window, lvdSources(art), scale)

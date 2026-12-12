import
  silky, vmath,
  amethystart

const
  Controls = block:
    var entries: seq[tuple[name, svg: string]]
    for name in AmethystSettingsAssets:
      entries.add (name, staticRead("settings/" & name & ".svg"))
    entries
  Icons = block:
    var entries: seq[tuple[name, svg: string]]
    for name in AmethystControlIcons:
      entries.add (name, staticRead("settings/" & name & ".svg"))
    entries

proc addSettingsArt*(sources: AtlasSources) =
  ## Rasterizes control glyphs at the sizes used by menus, decks and replays.
  const Prefix = "amethyst/settings/"
  for (name, svg) in Controls:
    sources.addSvg(Prefix & name, svg)
    case name
    of "radio-ring":
      sources.addSvg(Prefix & "radio-focus", svg, vec2(30))
    of "slider-thumb":
      sources.addSvg(Prefix & "replay-thumb", svg, vec2(20))
    else:
      discard
  for (name, svg) in Icons:
    let key = "amethyst/icon/" & name
    case name
    of "check-selected":
      let aspect = vec2(1, 29.0'f / 35)
      sources.addSvg(key, svg, aspect * 18)
      sources.addSvg(key & "-20", svg, aspect * 20)
      sources.addSvg(key & "-25", svg, aspect * 25)
    of "chevron-up", "chevron-down":
      let aspect =
        if name == "chevron-up":
          vec2(1, 24.0'f / 29)
        else:
          vec2(1, 26.0'f / 32)
      sources.addSvg(key, svg, aspect * 22)
      sources.addSvg(key & "-24", svg, aspect * 24)
    of "warning":
      sources.addSvg(key, svg, vec2(44))
      sources.addSvg(key & "-30", svg, vec2(30))
    of "marker-menu":
      sources.addSvg(key, svg, vec2(10, 440.0'f / 13))
    of "trash":
      sources.addSvg(key, svg, vec2(36, 44) * 1.15'f)
    else:
      sources.addSvg(key, svg)

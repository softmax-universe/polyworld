import
  std/tables,
  silky

proc checkWebAtlas*(sources: AtlasSources) =
  ## Checks the browser preload at a fractional zoom before starting WebGL.
  const Scale = 1.25'f
  let atlas = sources.build(Scale).atlas
  for key in [
    "amethyst/frame/match-hint", "amethyst/face/match-hint",
    "amethyst/frame/match-turn-seal", "amethyst/frame/match-player",
    "amethyst/face/match-player", "amethyst/light/match-player",
    "amethyst/result-frame/0", "amethyst/result-frame/2",
    "amethyst/face/match-result", "amethyst/result-divider/0"
  ]:
    doAssert key in atlas.entries, "Missing painted UI asset " & key
  for key in ["hud/status-line", "amethyst/settings/radio-ring", "home-player"]:
    doAssert atlas.entries[key].rasterScale == Scale
  for name in [
    "life-heart", "energy-gem", "energy-ready", "energy-spent", "energy-locked"
  ]:
    for prefix in ["amethyst/match-stat/", "hud/"]:
      doAssert atlas.entries[prefix & name].rasterScale == Scale
  for name in ["Default", "AmethystTitle", "AmethystHelper", "HomeTitle"]:
    doAssert atlas.fonts[name].rasterScale == Scale
  echo "CaC UI atlas check passed."
  quit(0)

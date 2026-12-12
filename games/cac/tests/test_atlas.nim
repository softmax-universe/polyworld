## The UI atlas the game builds at startup: every card face part, each
## choice's whole faces for the choose screen, the HUD's images and its
## fonts must fit it. Building it raises when they outgrow it.
import std/[os, tables]
import pixie, pixie/fileformats/svg, silky, vmath
import ../app, ../paths, ../ui/[amethystart, amethystmaterial, cardfaces]

proc testAtlasFits() =
  let originalDir = getCurrentDir()
  try:
    setCurrentDir(polyworldRoot())
    let cardAssets = artworkRoot() / "cards"
    initCardAssets(cardAssets)
    let builder = buildUiAtlas(cardAssets)
    for icon in AmethystIcons:
      let
        source = readImage(amethystRoot() / "icons/1x" / (icon & ".png"))
        entry = builder.atlas.entries["amethyst/icon/" & icon]
        packed = builder.atlasImage.subImage(entry.x, entry.y, entry.width, entry.height)
      doAssert packed.data == source.data, "Approved glyph changed during upload: " & icon
    for icon in AmethystMatchClassIcons:
      let
        source = readImage(amethystRoot() / "icons/hd" / (icon & ".png"))
        entry = builder.atlas.entries["amethyst/match-class/" & icon]
        packed = builder.atlasImage.subImage(entry.x, entry.y, entry.width, entry.height)
      doAssert packed.data == source.data, "High-resolution glyph changed during upload: " & icon
    for skin in AmethystSkins:
      if skin.id == "button-primary-focus": continue
      let
        entry = builder.atlas.entries["amethyst/face/" & skin.id]
        center = builder.atlasImage[entry.x + entry.width div 2,
          entry.y + entry.height div 2]
      doAssert abs(center.a.float32 / 255 - amethystFaceAlpha(skin.id)) < 0.003
    let turn = amethystTurnSkin()
    for layer in ["face", "frame", "glow", "light"]:
      doAssert "amethyst/" & layer & "/" & turn.id in builder.atlas.entries
    for skin in [AmethystTurnSeal, AmethystHintPanel, AmethystPlayerPanel]:
      for (layer, file) in [("frame", skin.frame), ("face", skin.face)]:
        let
          source = readImage(amethystRoot() / file)
          entry = builder.atlas.entries["amethyst/" & layer & "/" & skin.id]
        doAssert builder.atlasImage.subImage(entry.x, entry.y, entry.width,
          entry.height).data == source.data, "Match panel pixels/alpha changed during upload"
    let reconstructed = newImage(AmethystResultPanel.width, AmethystResultPanel.height)
    for i, tile in AmethystResultFrameTiles:
      if tile.file.len == 0: continue
      let entry = builder.atlas.entries["amethyst/result-frame/" & $i]
      let packed = builder.atlasImage.subImage(entry.x, entry.y, entry.width, entry.height)
      doAssert packed.data == readImage(amethystRoot() / tile.file).data
      reconstructed.draw(packed.subImage(tile.padding, tile.padding, tile.source[2], tile.source[3]),
        translate(vec2(tile.source[0].float32,
        tile.source[1].float32)), OverwriteBlend)
    doAssert reconstructed.data == readImage(amethystRoot() / AmethystResultPanel.frame).data,
      "Trimmed result-frame pieces must reproduce every original painted pixel"
    let resultFace = builder.atlas.entries["amethyst/face/match-result"]
    doAssert builder.atlasImage.subImage(resultFace.x, resultFace.y, resultFace.width,
      resultFace.height).data == readImage(amethystRoot() / AmethystResultPanel.face).data
    let divider = newImage(AmethystResultDividerSize[0], AmethystResultDividerSize[1])
    for i, tile in AmethystResultDividerTiles:
      let entry = builder.atlas.entries["amethyst/result-divider/" & $i]
      let packed = builder.atlasImage.subImage(entry.x, entry.y, entry.width, entry.height)
      doAssert packed.data == readImage(amethystRoot() / tile.file).data
      divider.draw(packed.subImage(tile.padding, tile.padding, tile.source[2], tile.source[3]),
        translate(vec2(tile.source[0].float32, tile.source[1].float32)), OverwriteBlend)
    doAssert divider.data == readImage(amethystRoot() / AmethystResultDivider).data
    doAssert "·" in builder.atlas.fonts["AmethystHelper"].entries,
      "Result details need a real middle-dot glyph, not fallback question marks"
    let light = builder.atlas.entries["amethyst/light/" & AmethystPlayerPanel.id]
    doAssert builder.atlasImage.subImage(light.x, light.y, light.width,
      light.height).data == amethystPlayerLight(readImage(amethystRoot() /
      AmethystPlayerPanel.frame)).data
    for (name, pixels) in [("life-heart", 86), ("energy-gem", 31),
        ("energy-ready", 19)]:
      let
        entry = builder.atlas.entries["amethyst/match-stat/" & name]
        source = newImage(parseSvg(readFile(artworkRoot() / "ui/hud" / (name & ".svg")),
          pixels, pixels))
        legacy = builder.atlas.entries["hud/" & name]
      doAssert builder.atlasImage.subImage(entry.x, entry.y, entry.width,
        entry.height).data == source.data, "Match symbol changed the source artwork"
      doAssert builder.atlasImage.subImage(legacy.x, legacy.y, legacy.width,
        legacy.height).data == readImage(artworkRoot() / "ui/hud" / (name & ".svg")).data,
        "Frozen HUD symbol pixels changed"
    let future = builder.atlas.entries["amethyst/match-stat/energy-locked"]
    doAssert builder.atlasImage[future.x + future.width div 2,
      future.y + future.height div 2].a == 0, "Future capacity should be a hollow ring"
    let
      zoomed = builder.rebuild(1.25'f)
      atlas = zoomed.atlas
    for key in ["card/back", "home-wordmark", "amethyst/frame/match-player"]:
      doAssert atlas.entries[key] == builder.atlas.entries[key]
    for key in [
      "hud/button", "home-player", "amethyst/settings/radio-ring",
      "amethyst/match-stat/life-heart", "button.9patch",
      "amethyst/frame/button-primary-normal", "amethyst/face/dropdown",
      "amethyst/frame/combo-open-36", "amethyst/icon/check-selected"
    ]:
      doAssert atlas.entries[key].rasterScale == 1.25'f
      doAssert atlas.entries[key].logicalSize ==
        builder.atlas.entries[key].logicalSize
    for key in ["Default", "Hud", "Heading", "AmethystHelper", "LobbyTitle"]:
      doAssert atlas.fonts[key].rasterScale == 1.25'f
      doAssert atlas.fonts[key].lineHeight ==
        builder.atlas.fonts[key].lineHeight
    doAssert atlas.entries["amethyst/settings/radio-ring"].width == 30
    doAssert not zoomed.needsRebuild(1.25'f)
    doAssert zoomed.needsRebuild(1.5'f)
    echo "Every card face part, the HUD and its fonts fit the UI atlas"
    echo "Original amethyst glyph pixels and alpha are preserved in the atlas"
    echo "Stronger face materials and the separate golden turn action are packed"
  finally:
    setCurrentDir(originalDir)

testAtlasFits()

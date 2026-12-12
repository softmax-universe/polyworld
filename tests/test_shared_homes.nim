import
  std/[os, tables],
  pixie, silky, vmath,
  polyworld/[homes, viewers]

block:
  let root = getTempDir() / "polyworld-shared-homes-" & $getCurrentProcessId()
  createDir(root)
  defer:
    removeDir(root)
  let
    images = ["backdrop", "crest"]
    art = newAtlasBuilder(1024, 1)
  for name in images:
    let picture = newImage(20, 20)
    picture.fill(rgba(50, 80, 100, 255))
    picture.writeFile(root / (name & ".png"))
  art.addHomeAssets(root, images)
  doAssert MenuImages == ["background", "logo"]
  doAssert "home-shade" in art.atlas.entries
  doAssert "home-backdrop" notin art.atlas.entries
  let sources = newHudSources(art, homeButtons = true)
  for scale in [1.0'f, 1.25'f, 2.0'f]:
    let atlas = sources.build(scale).atlas
    for name in MenuImages:
      let key = "home-" & name
      doAssert atlas.entries[key] == art.atlas.entries[key]
      doAssert atlas.entries[key].width == 20
    for name in ["single-player", "multiplayer", "settings", "exit"]:
      let key = "home-button-" & name
      doAssert key notin art.atlas.entries
      let entry = atlas.entries[key]
      doAssert entry.logicalSize == vec2(480, 76)
      doAssert entry.width == int(480 * scale)
      doAssert entry.height == int(76 * scale)

echo "Shared main menu asset tests passed"

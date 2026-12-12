import std/[unittest, sets]
import polyworld/assets
import ../assets as lvdassets

suite "LvD menu browser assets":
  test "browser loads only the backdrop and logo from menu PNGs":
    let declared = lvdassets.browserAssets()
    var names: HashSet[string]
    for asset in declared:
      names.incl asset.output
      check asset.source != MainThemeDir.assetName
    for name in ["background", "logo"]:
      check "themes/lvd/menu/" & name & ".png" in names
    for name in ["single-player", "multiplayer", "settings", "exit"]:
      check "themes/lvd/menu/button-" & name & ".png" notin names

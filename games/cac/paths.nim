import
  std/os,
  polyworld/common

const CacMusicPath* = DataRoot & "/music/cac/tavern-dance.ogg"

when not defined(emscripten):
  # This file is in games/cac; the repository is two folders up.
  const SourceRepo = currentSourcePath().parentDir.parentDir.parentDir

proc artworkRoot*(): string =
  ## Locate CaC artwork in the shared Polyworld data folder.
  when defined(emscripten):
    DataRoot / "cac"
  else:
    let repo = absolutePath(getEnv("POLYWORLD_REPO", SourceRepo))
    absolutePath(DataRoot, repo) / "cac"

proc menuArtworkRoot*(): string =
  ## Finds CaC's menu art: bundled with a desktop build, else in the shared
  ## Polyworld data folder, as in the browser pack.
  when defined(emscripten):
    DataRoot / "cac/ui/menu"
  else:
    let bundled = getAppDir() / "assets/menu"
    if fileExists(bundled / "binder-leather.png"): bundled
    else: artworkRoot() / "ui/menu"

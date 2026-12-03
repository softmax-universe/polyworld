import std/os
import "../../src/polyworld/emscripten.nims"

# Keep native LvD builds on the local Windy checkout, including in worktrees.
if not defined(emscripten) and not existsEnv("WINDY_PATH"):
  for directory in parentDirs(thisDir()):
    let source = directory / "windy" / "src"
    if fileExists(source / "windy.nim"):
      # Reinsert it in front of any cache path added by the root config.
      switch("excludePath", source)
      switch("path", source)
      break

setupEmscripten(thisDir(), "lvd")

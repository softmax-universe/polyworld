## A touchscreen tap (iPad Safari) reaches the game as a press and a release
## in the same frame. Silky's interact reports that frame as Pressed, never
## Released, so a click test of `interaction == Released` ignores every tap.
## Menu code must use isReleased (or the same press-and-release check).
import std/[os, strutils, unittest]

const
  CacDir = currentSourcePath().parentDir.parentDir
  RepoDir = CacDir.parentDir.parentDir
  SkippedDirs = ["tests", "build", "emscripten", "players", "tools"]

proc releasedComparisons(text: string): seq[int] =
  ## Line numbers comparing an interaction to Released by equality.
  let lines = text.splitLines()
  for number, line in lines:
    let code = line.split('#', maxsplit = 1)[0]
    var at = code.find("== Released")
    while at >= 0:
      let after = at + "== Released".len
      if after >= code.len or code[after] notin IdentChars:
        result.add number + 1
      at = code.find("== Released", after)

proc menuSources(): seq[string] =
  ## CaC's own code and the shared Polyworld UI its menus are built from.
  for kind, path in walkDir(CacDir):
    if kind == pcFile and path.endsWith(".nim"):
      result.add path
    elif kind == pcDir and path.extractFilename notin SkippedDirs:
      for nested in walkDirRec(path):
        if nested.endsWith(".nim"):
          result.add nested
  for path in walkFiles(RepoDir / "src" / "polyworld" / "*.nim"):
    result.add path

suite "taps click menu buttons":
  test "the check finds equality with Released and nothing else":
    check releasedComparisons("  if interaction == Released:") == @[1]
    check releasedComparisons("x\nresult = hit == Released") == @[2]
    check releasedComparisons("if hit == ReleasedOutside: discard").len == 0
    check releasedComparisons("hovered = hit in {Hovered, Released}").len == 0
    check releasedComparisons("if hit.isReleased(window): discard").len == 0
    check releasedComparisons("# a == Released comment").len == 0

  test "no menu code ignores a same-frame press and release":
    let sources = menuSources()
    check sources.len > 20
    check RepoDir / "src" / "polyworld" / "lobbies.nim" in sources
    check CacDir / "homes.nim" in sources
    for path in sources:
      let lines = releasedComparisons(readFile(path))
      if lines.len > 0:
        checkpoint path.relativePath(RepoDir) & " lines " & $lines &
          ": use interaction.isReleased(window)"
      check lines.len == 0

## The gameplay number is shared by replays, multiplayer and Windows packaging.
import std/strutils

const
  ## Bump only when rules change. Older replays use their archived client.
  ReplayGameVersion* = 154'u16
  LvdWindowsBuild* {.intdefine.} = 0

func versionLabel*(game: uint16, build: int): string =
  result = "v" & $game
  if build > 0:
    result.add "." & $build

const LvdVersion* = versionLabel(ReplayGameVersion, LvdWindowsBuild)

func nextWindowsBuild*(game: uint16, tags: string, previous = 0): int =
  ## Bare release tags predate build numbering. Only count exact numeric suffixes.
  let prefix = "lvd-v" & $game & "."
  var highest = previous
  for tag in tags.splitLines:
    if tag.startsWith(prefix):
      let suffix = tag[prefix.len .. ^1]
      if suffix.len > 0 and suffix.allCharsInSet(Digits):
        highest = max(highest, parseInt(suffix))
  if highest >= high(uint16).int:
    raise newException(ValueError, "Windows version fields cannot exceed 65535")
  highest + 1

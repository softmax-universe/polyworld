## Export and verify a private recording in a separate, offline process.
import std/[os, strutils]
import polyworld/[recordings, tapes]
import ../games/light_vs_dark/recordingexports as lvdExport
import ../games/light_vs_dark/replays as lvd
import ../games/gods_of_the_arena/recordingexports as gotaExport
import ../games/gods_of_the_arena/replays as gota
import ../games/cac/core/recordingexports as cacExport
import ../games/cac/core/replays as cac

const Usage = """
recording export INPUT.replay NEW_DIRECTORY --match ID --started-at-ms UNIX_MS --seats human,basic
recording verify DIRECTORY

Seats are in native order. Allowed types are human, basic, agent, aide, cogent.
Keep the opaque match ID, start time and roster stable for retries.
The directory contains the original replay, including names and private messages.
No data is sent over the network."""

proc verifyNativeReplay(bytes: string): VerifiedReplay =
  ## Dispatch from the common header rather than a user-controlled extension.
  case bytes.replayFileHeader().game
  of lvd.ReplayGame: verifyLvd(bytes)
  of gota.ReplayGame: verifyGota(bytes)
  of cac.ReplayGame: verifyCac(bytes)
  else: raise newException(ReplayError, "No recording adapter for this game.")

proc recording(args: seq[string]): string =
  if args.len == 2 and args[0] == "verify":
    return verifyRecording(args[1], verifyNativeReplay)
  if args.len != 9 or args[0] != "export":
    raise newException(ValueError, Usage)
  var request: RecordingRequest
  for index in countup(3, args.high, 2):
    let value = args[index + 1]
    case args[index]
    of "--match": request.matchId = value
    of "--started-at-ms": request.startedAtMs = parseBiggestInt(value)
    of "--seats":
      for kind in value.split(','):
        request.seats.add parseEnum[RecordingSeat](kind)
    else: raise newException(ValueError, Usage)
  exportRecording(args[1], args[2], request, verifyNativeReplay)

when isMainModule:
  let args = commandLineParams()
  if args == @["--help"]:
    echo Usage
    quit(0)
  try:
    echo recording(args)
  except CatchableError, IndexDefect, RangeDefect:
    quit("Recording failed: " & getCurrentExceptionMsg(), 1)

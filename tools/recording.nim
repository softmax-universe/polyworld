## Export and verify a private recording in a separate, offline process.
import std/[os, strutils]
import polyworld/recordings
import recordings/replay

const Usage = """
recording export INPUT.replay NEW_DIRECTORY --match ID --started-at-ms UNIX_MS --seats human,basic
recording verify DIRECTORY

Seats are in native order. Allowed types are human, basic, agent, aide, cogent.
Keep the opaque match ID, start time and roster stable for retries.
The directory contains the original replay, including names and private messages.
No data is sent over the network."""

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

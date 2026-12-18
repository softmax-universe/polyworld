## Single-process Polyworld Nifty Engine executable.
##
## Runs a sandboxed `.zip` game package (Nifty scripts + bundled art) with
## optional mounted art-pack `.zip` files.

import
  std/[os, strutils],
  polyworld/niftyengine

proc printUsage() =
  echo "Polyworld Nifty Engine"
  echo "Usage: polyworld_nifty <game.zip> [options]"
  echo ""
  echo "Options:"
  echo "  --art-pack <pack.zip>    Mount a read-only art pack zip (repeatable)"
  echo "  --require-native         Fail if main.nifty cannot compile to native ARM64/AMD64"
  echo "  --windowSize <WxH>       Window size (default 1280x720)"
  echo "  --vsync <true|false>     Enable/disable vsync (default true)"
  echo "  --screenshot <out.png>   Render N frames, save screenshot, and exit"
  echo "  --frames <N>             Frames before saving screenshot (default 20)"
  echo "  --benchmark-ticks <N>    Run N headless script ticks and print native speed"
  echo "  --help, -h               Show this help"

proc parseWindowSize(raw: string): tuple[w, h: int32] =
  let parts = raw.toLowerAscii().split('x')
  if parts.len != 2:
    raise newException(ValueError, "Expected WxH window size, got: " & raw)
  (parseInt(parts[0]).int32, parseInt(parts[1]).int32)

proc parseCli(args: seq[string]): EngineOptions =
  result = EngineOptions()
  var i = 0
  while i < args.len:
    let arg = args[i]
    case arg
    of "--help", "-h":
      printUsage()
      quit(0)
    of "--require-native":
      result.requireNative = true
    of "--art-pack":
      inc i
      if i >= args.len: raise newException(ValueError, "--art-pack requires a path")
      result.artPackPaths.add(args[i])
    of "--windowSize":
      inc i
      if i >= args.len: raise newException(ValueError, "--windowSize requires WxH")
      let sz = parseWindowSize(args[i])
      result.width = sz.w
      result.height = sz.h
    of "--vsync":
      inc i
      if i >= args.len: raise newException(ValueError, "--vsync requires true|false")
      result.vsync = parseBool(args[i])
    of "--screenshot":
      inc i
      if i >= args.len: raise newException(ValueError, "--screenshot requires a path")
      result.screenshotPath = args[i]
    of "--frames":
      inc i
      if i >= args.len: raise newException(ValueError, "--frames requires an integer")
      result.screenshotFrames = parseInt(args[i])
    of "--benchmark-ticks":
      inc i
      if i >= args.len: raise newException(ValueError, "--benchmark-ticks requires an integer")
      result.benchmarkTicks = parseInt(args[i])
    else:
      if arg.startsWith("--"):
        raise newException(ValueError, "Unknown option: " & arg)
      if result.gameZipPath.len == 0:
        result.gameZipPath = arg
      else:
        raise newException(ValueError, "Unexpected positional argument: " & arg)
    inc i

  if result.gameZipPath.len == 0:
    printUsage()
    quit(1)

when isMainModule:
  try:
    let options = parseCli(commandLineParams())
    runEngine(options)
  except CatchableError as e:
    stderr.writeLine("Error: " & e.msg)
    quit(1)

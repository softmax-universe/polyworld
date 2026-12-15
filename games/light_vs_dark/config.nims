import "../../src/polyworld/emscripten.nims"

setupEmscripten(thisDir(), "lvd")

when defined(windows) and not defined(emscripten) and not defined(headless):
  import "windowsbuild.nims"
  if projectName() == "lvd" and getCommand() in ["c", "cc", "compile", "cpp", "r", "run"]:
    setupWindowsBuild(thisDir())

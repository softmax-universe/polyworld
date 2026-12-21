## Run after building tmp/polyworld_nifty. An optional argument overrides its path.
## Exercise the real player, including its command line and interactive poll loop.
import std/[json, monotimes, os, osproc, strutils, tempfiles, times]
import zippy/ziparchives

let player = if paramCount() > 0: paramStr(1) else: "tmp" / "polyworld_nifty" & ExeExt

proc checkPlayer(flags: seq[string], packed = false) =
  let
    root = createTempDir("nifty_reload_", "", "tmp")
    game = root / "game"
    art = root / "art"
    target = if packed: root / "game.zip" else: game
    # The player's own status reports must never trigger reloads or asset rebuilds.
    status = (if packed: art else: game) / "status.json"
    signal = root / "signal"
  defer: removeDir(root)
  createDir(game)
  createDir(art)
  writeFile(game / "game.json", """{"api":"scene","title":"Reload test"}""")

  proc save(value: int) =
    writeFile(root / "next.nifty", """
import polyworld_scene
import windy
var scene: Scene
var camera: PerspectiveCamera
thread main() =
  if setupFrame:
    scene = newScene()
    camera = newPerspectiveCamera(60, 10, 10000)
  else:
    discard setHudNumber(0, $1)
    scene.render(camera)
    if $1 == 999: discard requestWindowClose()
""" % $value)
    moveFile(root / "next.nifty", game / "main.nifty")
    if packed:
      createZipArchive(game & "/", root / "next.zip")
      moveFile(root / "next.zip", target)

  save(1)
  let child = startProcess(player, args = @[target, "--windowSize", "320x240",
    "--art-pack", art, "--status-file", status, "--reload-signal", signal] & flags,
    options = {poParentStreams})
  defer:
    if child.running: child.terminate()
    child.close()

  proc expectFrame(count, value: int) =
    let deadline = getMonoTime() + initDuration(seconds = 30)
    while getMonoTime() < deadline:
      if fileExists(status):
        let info = parseFile(status)
        doAssert info["ok"].getBool, info["error"].getStr
        doAssert "(native)" in info["backend"].getStr
        let actual = info["reloadCount"].getInt
        doAssert actual <= count, $info
        if actual == count and info["hudNumbers"][0].getInt == value:
          if count == 1: doAssert info["reusedRuntime"].getBool, $info
          return
      doAssert child.running, "Player exited before the expected frame"
      sleep(25)
    raise newException(IOError, "Timed out waiting for reload " & $count)

  expectFrame(0, 1)
  if flags.len == 0: sleep(500)
  save(22)
  if "--no-auto-reload" in flags:
    sleep(800)
    removeFile(status)
    writeFile(signal, "status")
    expectFrame(0, 1)
    writeFile(signal, "reload")
  expectFrame(1, 22)
  if "--no-auto-reload" notin flags:
    writeFile(art / "asset.txt", "added")
    # The script is unchanged, so wait for the asset reload's own status.
    expectFrame(2, 22)
  save(999)
  if "--no-auto-reload" in flags: writeFile(signal, "reload")
  doAssert child.waitForExit(30_000) == 0

checkPlayer(@[])
checkPlayer(@[], packed = true)
checkPlayer(@["--no-auto-reload"])
checkPlayer(@["--auto-reload"])

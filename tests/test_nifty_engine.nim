## Tests for the sandboxed Polyworld Nifty Engine:
## - ZIP path traversal & art-pack isolation
## - Nifty scripting security (no extern/FFI, no OS/network imports, work budgets)
## - Native ARM64/AMD64 compilation and 3rd-person walker gameplay verification

import
  std/[os, unittest],
  nifty/scripting,
  zippy/ziparchives,
  polyworld/[niftypack, niftyvm]

proc buildZipFromFiles(zipPath: string, files: openArray[(string, string)]) =
  let stage = zipPath & "_stage"
  removeDir(stage)
  createDir(stage)
  for (relPath, content) in files:
    let full = stage / relPath
    createDir(full.parentDir)
    writeFile(full, content)
  if fileExists(zipPath):
    removeFile(zipPath)
  createZipArchive(stage & "/", zipPath)
  removeDir(stage)

suite "Polyworld Nifty Engine":
  let tmpDir = "tmp/test_nifty_engine"
  createDir(tmpDir)

  test "virtual path normalization rejects traversal and host paths":
    check normalizeVirtualPath("art/hero.glb") == "art/hero.glb"
    check normalizeVirtualPath("./art/./hero.glb") == "art/hero.glb"
    expect(NiftyPackError): discard normalizeVirtualPath("../etc/passwd")
    expect(NiftyPackError): discard normalizeVirtualPath("art/../../secret.txt")
    expect(NiftyPackError): discard normalizeVirtualPath("/etc/passwd")
    expect(NiftyPackError): discard normalizeVirtualPath("art\\hero.glb")
    expect(NiftyPackError): discard normalizeVirtualPath("C:hero.glb")
    expect(NiftyPackError): discard normalizeVirtualPath("")

    let parsed = parsePackRef("walker_art:characters/adventurer.glb")
    check parsed.packName == "walker_art"
    check parsed.path == "characters/adventurer.glb"
    expect(NiftyPackError): discard parsePackRef("bad/pack:hero.glb")
    expect(NiftyPackError): discard parsePackRef("walker_art:../escape.glb")

  test "script cannot use extern FFI or import OS/network modules":
    let externZip = tmpDir / "bad_extern.zip"
    buildZipFromFiles(externZip, [
      ("main.nifty", """
extern "libc.dylib":
  proc system(cmd: cstring): int32
thread main() =
  discard clearScene(0, 0, 0)
""")
    ])
    expect(ScriptError):
      let vm = initNiftyVm(externZip)
      vm.close()

    let importZip = tmpDir / "bad_import.zip"
    buildZipFromFiles(importZip, [
      ("main.nifty", """
import std/os
thread main() =
  discard clearScene(0, 0, 0)
""")
    ])
    expect(ScriptError):
      let vm = initNiftyVm(importZip)
      vm.close()

  test "init script cannot read files outside mounted zips":
    let escapeZip = tmpDir / "bad_escape.zip"
    buildZipFromFiles(escapeZip, [
      ("init.nifty", """
thread main() =
  discard loadCharacter("../../polyworld.nimble", 1800)
"""),
      ("main.nifty", """
thread main() =
  discard clearScene(0, 0, 0)
""")
    ])
    expect(NiftyPackError):
      let vm = initNiftyVm(escapeZip)
      vm.close()

  test "VM enforces work budget on runaway loops":
    let budgetZip = tmpDir / "budget_test.zip"
    buildZipFromFiles(budgetZip, [
      ("main.nifty", """
var acc: 0 .. 100000000
thread main() =
  for i in 0 ..< 10000:
    if acc < 50000000:
      acc = acc + i
  discard clearScene(0, 0, 0)
""")
    ])
    var tight = defaultVmLimits()
    tight.maxWork = 200
    let vm = initNiftyVm(budgetZip, limits = tight)
    defer: vm.close()
    expect(ExecutionLimitError):
      vm.step(FrameInput(frameIndex: 0, dtMilli: 16))

  test "walker demo compiles to native machine code and runs 3rd-person controls":
    let
      artZip = "build/nifty_walker/walker_art.zip"
      gameZip = "build/nifty_walker/walker_game.zip"
    require fileExists(artZip)
    require fileExists(gameZip)

    let vm = initNiftyVm(gameZip, [artZip], requireNative = true)
    defer: vm.close()

    when defined(arm64) or defined(amd64):
      check vm.mainBackend.isNativeBackend()
    check vm.hasInitScript
    check vm.assets.len == 1
    check vm.assets[0].kind == CharacterAsset

    # Initial frame at rest.
    vm.step(FrameInput(frameIndex: 0, dtMilli: 16, timeMilli: 0))
    check vm.scene.camera.configured
    check vm.scene.commands.len > 10
    let startZ = vm.scene.hudNumbers[2]
    let startEyeX = vm.scene.camera.eyeX

    # Walk forward with Up arrow for 40 frames.
    for f in 1 .. 40:
      vm.step(FrameInput(
        frameIndex: f.int64,
        dtMilli: 16,
        timeMilli: f.int64 * 16,
        keyUp: 1
      ))
    let walkedZ = vm.scene.hudNumbers[2]
    check walkedZ > startZ + 1500

    # Orbit 3rd-person camera with mouse look.
    vm.step(FrameInput(
      frameIndex: 41,
      dtMilli: 16,
      timeMilli: 41 * 16,
      mouseDeltaXMilli: 80000
    ))
    check vm.scene.camera.eyeX != startEyeX

    # Jump and verify vertical motion on character draw command.
    vm.step(FrameInput(
      frameIndex: 42,
      dtMilli: 16,
      timeMilli: 42 * 16,
      keyJump: 1
    ))
    var charY = -1.0'f32
    for cmd in vm.scene.commands:
      if cmd.kind == DrawCharacterCmd:
        charY = cmd.charY
    check charY > 0.05'f32

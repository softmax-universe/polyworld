## Number only graphical Windows executables. Release jobs start from Git tags,
## while ordinary compiles also remember unpublished builds in this checkout.
import std/[os, strutils]
import versions

proc setupWindowsBuild*(gameDir: string) =
  let
    root = gameDir.parentDir.parentDir
    cache = root / "tmp" / "lvd-windows"
    counter = cache / ($ReplayGameVersion & ".txt")
    (tags, status) = gorgeEx("git -C " & quoteShell(root) & " tag --list " &
      quoteShell("lvd-v" & $ReplayGameVersion & ".*"))
  var previous = 0
  when defined(lvdWindowsRelease):
    if status != 0:
      raise newException(IOError, "Cannot read Windows release tags: " & tags)
  else:
    if fileExists(counter):
      previous = parseInt(readFile(counter).strip)

  let
    build = nextWindowsBuild(ReplayGameVersion, tags, previous)
    label = versionLabel(ReplayGameVersion, build)
  mkDir(cache)
  switch("define", "LvdWindowsBuild:" & $build)
  echo "Light vs Dark Windows build ", label

  # Embed the same number in the file and product versions shown by Explorer.
  let windres = findExe("windres")
  if windres.len > 0:
    let
      rc = cache / "version.rc"
      obj = cache / "version.o"
    writeFile(rc, readFile(gameDir / "version.rc.in")
      .replace("@GAME@", $ReplayGameVersion).replace("@BUILD@", $build))
    exec quoteShell(windres) & " -O coff -i " & quoteShell(rc) & " -o " & quoteShell(obj)
    switch("passL", quoteShell(obj))
  elif defined(lvdWindowsRelease):
    raise newException(IOError, "Windows releases need windres to stamp the executable")

  when defined(lvdWindowsRelease):
    writeFile(cache / "release.txt", label)
  else:
    writeFile(counter, $build)

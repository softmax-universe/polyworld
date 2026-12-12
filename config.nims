import std/[os, strutils]

switch("hint", "[CC]:off")

--path:"src"
let
  projectRoot = currentSourcePath().parentDir
  # Use the local SVG checkout until these Silky changes are published.
  svgSource = projectRoot.parentDir / "silky-svg-atlas" / "src"
  checkoutRoot = getHomeDir() / "p"
  useCheckoutRoot = dirExists(checkoutRoot)
  localCache = projectRoot / "tmp" / "coworld" / "deps"
  dependencyRoot =
    if useCheckoutRoot: checkoutRoot
    else: getEnv("POLYWORLD_DEPS",
      if dirExists(localCache): localCache else: projectRoot.parentDir)
if useCheckoutRoot:
  switch("noNimblePath")
for line in readFile(projectRoot / "nimby.lock").splitLines():
  let fields = line.splitWhitespace()
  if fields.len == 0:
    continue
  let
    name = fields[0]
    overridePath = getEnv(name.toUpperAscii() & "_PATH",
      if name == "silky" and dirExists(svgSource): svgSource else: "")
    directory = dependencyRoot / name
    source =
      if dirExists(directory / "src"):
        directory / "src"
      else:
        directory
  if useCheckoutRoot:
    if overridePath.len == 0 and not dirExists(directory):
      raise newException(IOError, "Missing Polyworld dependency checkout at " & directory)
    switch("excludePath", source)
  switch("path", if overridePath.len > 0: overridePath else: source)

--define:nimTypeNames
--define:flatty64

# Native networking uses OpenSSL. Browser TLS is managed by the browser.
when not defined(emscripten):
  --define:ssl

# Compile BASIC policies to machine code on supported native targets.
--define:bassyNative

# The player's cogent, over the Softmax SDK's Nim client in aide-sdk/nim/src.
# Builds without -d:cogent do not need it.
when defined(cogent):
  when defined(emscripten):
    {.error: "The cogent connection is native. Build browser clients without -d:cogent.".}
  when defined(headless) or defined(coworld):
    {.error: "A headless build is the server's and has no cogent. Build the client, without -d:headless: its tests run without a window.".}
  if useCheckoutRoot:
    let aideSource = checkoutRoot / "aide-sdk" / "nim" / "src"
    if not dirExists(aideSource):
      raise newException(IOError, "Missing Polyworld SDK checkout at " & aideSource)
    switch("excludePath", aideSource)
    switch("path", aideSource)
  else:
    switch("path", getEnv("SOFTMAX_AIDE_PATH",
      getEnv("POLYWORLD_DEPS", projectRoot.parentDir) / "aide-sdk" / "nim" / "src"))

when defined(coworld):
  when defined(emscripten):
    error("Coworld servers are native. Build replay viewers without -d:coworld.")
  --define:headless
  --threads:on

when not defined(debug):
  --define:release
  --define:noAutoGLerrorCheck

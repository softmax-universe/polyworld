import std/[os, strutils]

switch("hint", "[CC]:off")

when (defined(useDirectX) and defined(useVulkan)) or
    (defined(useMetal4) and (defined(useDirectX) or defined(useVulkan))):
  error("Select one rendering backend per build.")

# nim check skips the external compiler that writes glTF's temporary SPIR-V.
# Use packaged shaders for semantic checks only, even on a clean checkout.
when defined(useVulkan):
  if getCommand() == "check":
    switch("define", "shadyBinaryShaders")

--path:"src"
let
  projectRoot = currentSourcePath().parentDir
  explicitDependencies = getEnv("POLYWORLD_DEPS")
  localDependencies = projectRoot / ".deps"
  checkoutRoot = getHomeDir() / "p"
  useCheckoutRoot = explicitDependencies.len == 0 and
    not dirExists(localDependencies) and dirExists(checkoutRoot)
  localCache = projectRoot / "tmp" / "coworld" / "deps"
  dependencyRoot =
    if explicitDependencies.len > 0: explicitDependencies
    elif dirExists(localDependencies): localDependencies
    elif useCheckoutRoot: checkoutRoot
    elif dirExists(localCache): localCache
    else: projectRoot.parentDir
# Never let an installed package silently override the selected checkout set.
switch("noNimblePath")
for line in readFile(projectRoot / "nimby.lock").splitLines():
  let fields = line.splitWhitespace()
  if fields.len == 0:
    continue
  let
    name = fields[0]
    overridePath = getEnv(name.toUpperAscii() & "_PATH")
    directory = dependencyRoot / name
    source =
      if dirExists(directory / "src"):
        directory / "src"
      else:
        directory
  if overridePath.len == 0 and not dirExists(directory):
    raise newException(IOError, "Missing Polyworld dependency checkout at " & directory)
  switch("excludePath", source)
  switch("path", if overridePath.len > 0: overridePath else: source)

--define:nimTypeNames
--define:flatty64

# Native Unix networking uses OpenSSL. Windows uses WinHTTP + Schannel via Windy,
# and browser TLS is managed by the browser.
when not defined(emscripten) and not defined(windows):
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
  let aideSource = getEnv("SOFTMAX_AIDE_PATH",
    dependencyRoot / "aide-sdk" / "nim" / "src")
  if not dirExists(aideSource):
    raise newException(IOError, "Missing Polyworld SDK checkout at " & aideSource)
  switch("excludePath", aideSource)
  switch("path", aideSource)

when defined(coworld):
  when defined(emscripten):
    error("Coworld servers are native. Build replay viewers without -d:coworld.")
  --define:headless
  --threads:on

when not defined(debug):
  --define:release
  --define:noAutoGLerrorCheck

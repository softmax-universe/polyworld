import std/[os, strutils]

switch("hint", "[CC]:off")

--path:"src"
let
  projectRoot = currentSourcePath().parentDir
  localCache = projectRoot / "tmp" / "coworld" / "deps"
  dependencyRoot = getEnv("POLYWORLD_DEPS",
    if dirExists(localCache): localCache else: projectRoot.parentDir)
for line in readFile(projectRoot / "nimby.lock").splitLines():
  let fields = line.splitWhitespace()
  if fields.len == 0:
    continue
  let
    name = fields[0]
    directory = dependencyRoot / name
    source =
      if dirExists(directory / "src"):
        directory / "src"
      else:
        directory
  switch("path", getEnv(name.toUpperAscii() & "_PATH", source))

--define:nimTypeNames
--define:flatty64

# Native networking uses OpenSSL. Browser TLS is managed by the browser.
when not defined(emscripten):
  --define:ssl

# Compile BASIC policies to machine code on supported native targets.
--define:bassyNative

# The player's cogent, over the Softmax SDK's Nim client. The client lives in
# the aide-sdk repository's nim directory, beside this checkout or wherever
# SOFTMAX_AIDE_PATH says. Builds without -d:cogent do not need it.
when defined(cogent):
  when defined(emscripten):
    {.error: "The cogent connection is native. Build browser clients without -d:cogent.".}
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

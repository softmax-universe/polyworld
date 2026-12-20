## Offline only. Run from the Polyworld root. Nothing from Node ships in the pack.
import std/[os, osproc, strutils]

const
  revision = "66be30773d9e396975f0b93f82faf935b3d9e141"
  repo = "tmp/tokyo-platform"
  source = repo / "src"
  outDir = "tmp/tokyo_art"

proc run(cmd: string) =
  echo cmd
  if execCmd(cmd) != 0: quit("Failed: " & cmd)

createDir(outDir)
if not dirExists(repo / ".git"):
  run("git init " & repo)
  run("git -C " & repo & " fetch --depth 1 https://github.com/norio/tokyo-platform " & revision)
  run("git -C " & repo & " checkout --detach FETCH_HEAD")
if execProcess("git -C " & repo & " rev-parse HEAD").strip != revision:
  quit("Expected norio/tokyo-platform " & revision & " under " & repo)

const npm = when defined(windows): "cmd /c npm.cmd" else: "npm"
run(npm & " install --prefix tmp --no-save --ignore-scripts --no-audit --no-fund " &
  "three@0.187.0 ktx-parse@1.1.0 @napi-rs/canvas@1.2.1 esbuild@0.28.2")
# Extract the train builder before the WebGPU compression and lighting steps.
# Use a separate entry to keep the original checkout untouched.
let train = readFile(source / "train.ts")
let split = train.find("  await compressCanvases")
doAssert split > 0
var builder = ""
for line in train[0..<split].splitLines():
  if "from './compress'" notin line and "from './materials'" notin line:
    builder.add line.replace("from './", "from './tokyo-platform/src/") & "\n"
writeFile("tmp/train.ts", builder & "}\n")
# Use the original ticket print and noise field without importing the
# interactive WebGPU scene, lighting or transit controller.
let
  lift = readFile(source / "lift.ts")
  sky = readFile(source / "singularity.ts")
  ticketStart = lift.find("function print()")
  ticketEnd = lift.find("function tickets()")
  noiseStart = sky.find("export function turbulence()")
  noiseEnd = sky.find("export function createEclipseSky")
doAssert ticketStart >= 0 and ticketEnd > ticketStart and noiseStart >= 0 and noiseEnd > noiseStart
writeFile("tmp/eclipse.ts", "import * as T from 'three'\n" &
  "import { random } from './tokyo-platform/src/parts'\nexport " &
  lift[ticketStart..<ticketEnd] & sky[noiseStart..<noiseEnd])
run("nim js -d:release -d:nodejs -o:tmp/export.mjs examples/nifty_tokyo/export_scene.nim")
run("node tmp/node_modules/esbuild/bin/esbuild tmp/export.mjs --bundle --platform=node --format=esm " &
  "--packages=external --define:import.meta.env.BASE_URL=\\\"./tmp/tokyo-platform/public/\\\" --outfile=tmp/bake.mjs")
run("node --max-old-space-size=8192 tmp/bake.mjs")
for name in ["LICENSE", "CREDITS.md"]:
  copyFile(repo / name, outDir / name)
for name in ["daylight.bin", "afterlight.bin"]:
  copyFile(repo / "public" / name, outDir / name)
echo "Ready: ", outDir

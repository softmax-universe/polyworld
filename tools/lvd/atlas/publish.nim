import std/[json, os, osproc, strutils, tables]

const
  bucket = "lvd-treeform-org"
  types = {".css":"text/css", ".js":"text/javascript", ".csv":"text/csv",
    ".ttf":"font/ttf", ".txt":"text/plain", ".json":"application/json",
    ".png":"image/png", ".mp4":"video/mp4", ".html":"text/html"}
  root = "../site"
  wrangler = "node_modules/wrangler/bin/wrangler.js"

proc run(args: seq[string]) =
  let p = startProcess("node.exe", args = @[wrangler] & args, options = {poUsePath, poParentStreams})
  defer: p.close()
  if p.waitForExit() != 0: quit("Wrangler operation failed", 1)

setCurrentDir(getAppDir())
let target = paramStr(1)
if target notin ["local","remote","prepare","viewer"]:
  quit("Usage: publish local|remote|prepare|viewer", 1)
var batches: Table[string, JsonNode]
var total = 0
for file in walkDirRec(root):
  let name = relativePath(file,root).replace('\\','/')
  let ext = splitFile(name).ext
  doAssert ext in types.toTable and not name.contains("..")
  inc total
  # Updating the hosted viewer should leave recordings and trial data alone.
  if target == "viewer" and not (name.startsWith("assets/counter-") or
      name in ["index.html","atlas.js","atlas.css","openings.js","counters.js","counters.css"]):
    continue
  let key = if '/' in name: "balance/" & name else: "balance/v2/" & name
  batches.mgetOrPut(ext, newJArray()).add %*{"key": key, "file":absolutePath(file)}
doAssert total == 222
if target == "viewer":
  doAssert batches[".png"].len == 13 and ".mp4" notin batches
else:
  doAssert batches[".mp4"].len == 57
echo total, " site files"
for (ext,mime) in types:
  if ext notin batches: continue
  let manifest = "batch-" & ext[1..^1] & ".json"
  writeFile(manifest, $batches[ext])
  if target != "prepare":
    let destination = if target == "viewer": "remote" else: target
    run(@["r2","bulk","put",bucket, "--" & destination, "--filename",manifest,
      "--content-type",mime,"--concurrency","8"])

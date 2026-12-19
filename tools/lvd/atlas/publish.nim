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
if target notin ["local","remote","prepare"]: quit("Usage: publish local|remote|prepare")
var batches: Table[string, JsonNode]
var total = 0
for file in walkDirRec(root):
  let name = relativePath(file,root).replace('\\','/')
  let ext = splitFile(name).ext
  doAssert ext in types.toTable and not name.contains("..")
  inc total
  let key = if '/' in name: "balance/" & name else: "balance/v2/" & name
  batches.mgetOrPut(ext, newJArray()).add %*{"key": key, "file":absolutePath(file)}
doAssert total == 207 and batches[".mp4"].len == 57
echo total, " site files"
for (ext,mime) in types:
  if ext notin batches: continue
  let manifest = "batch-" & ext[1..^1] & ".json"
  writeFile(manifest, $batches[ext])
  if target != "prepare":
    run(@["r2","bulk","put",bucket, "--" & target, "--filename",manifest,
      "--content-type",mime,"--concurrency","8"])

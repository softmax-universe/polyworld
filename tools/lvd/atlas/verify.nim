import std/[os, osproc, strutils, tables]
setCurrentDir(getAppDir())
let url = paramStr(1)
doAssert url in ["http://127.0.0.1:8994", "https://lvd.treeform.org"]
var expected: Table[string,int64]
var cfg = ""
for f in walkDirRec("../site"):
  let route = url & "/balance/" & relativePath(f,"../site").replace('\\','/')
  let path = if route.endsWith("/index.html"): url & "/balance/" else: route
  expected[path] = getFileSize(f)
  cfg.add "url = \"" & path & "\"\noutput = \"NUL\"\n"
writeFile("verify.cfg", cfg)
let p = startProcess("curl",args = ["--silent","--show-error","--parallel",
  "--parallel-max","6","--retry","2","--max-time","120","--write-out",
  "%{http_code} %{size_download} %{url_effective}\n","--config","verify.cfg"],
  options={poUsePath,poStdErrToStdOut})

let n = expected.len
for line in p.lines:
  let parts = line.split(' ')
  if parts.len != 3 or parts[0] != "200" or parts[2] notin expected or
      parseBiggestInt(parts[1]) != expected[parts[2]]:
    echo "Failed response ", line
  else:
    expected.del(parts[2])
doAssert expected.len == 0 and n == 207 and p.waitForExit == 0
p.close()
echo "Checked all ",n," file sizes and status codes."

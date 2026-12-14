## Check the extracted Light vs Dark Windows ZIP before publishing it.
import std/[algorithm, os, osproc, sequtils, sets, streams, strutils]
when defined(windows):
  import std/[dynlib, winlean]

const
  Game = "Light vs Dark.exe"
  # Keep runtime requirements explicit, including networking code that may
  # only be reached after startup. The PE import table alone misses these.
  Runtime = [
    ("libcurl.dll", "curl_easy_init"),
    ("soft_oal.dll", "alcOpenDevice"),
    ("libcrypto-3-x64.dll", "OPENSSL_init_crypto"),
    ("libssl-3-x64.dll", "OPENSSL_init_ssl")
  ]
  # Windows 10/11 components. A file being in System32 on a developer PC is
  # insufficient evidence: installers can put libcurl and VC runtimes there.
  WindowsDlls = [
    "advapi32.dll", "bcrypt.dll", "comdlg32.dll", "crypt32.dll", "dsound.dll",
    "dwmapi.dll", "gdi32.dll", "imm32.dll", "iphlpapi.dll", "kernel32.dll",
    "kernelbase.dll", "msvcrt.dll", "normaliz.dll", "ntdll.dll", "ole32.dll",
    "oleaut32.dll", "opengl32.dll", "secur32.dll", "shell32.dll", "ucrtbase.dll",
    "uiautomationcore.dll", "user32.dll", "winhttp.dll", "winmm.dll",
    "wldap32.dll", "ws2_32.dll"
  ]
  NameChars = Letters + Digits + {'-', '_', '.', '+'}

proc isWindowsDll*(name: string): bool =
  let dll = name.toLowerAscii
  dll in WindowsDlls or dll.startsWith("api-ms-win-") or dll.startsWith("ext-ms-win-")

proc peImports*(dump: string): HashSet[string] =
  ## Parse GNU objdump -p. Fail closed if the tool or the input changes.
  if "file format pei-x86-64" notin dump:
    raise newException(ValueError, "Expected an x64 Windows PE binary")
  for line in dump.splitLines:
    let text = line.strip
    if text.startsWith("DLL Name:"):
      let dll = text["DLL Name:".len .. ^1].strip.toLowerAscii
      if not dll.endsWith(".dll") or not dll.allCharsInSet(NameChars):
        raise newException(ValueError, "Unexpected DLL import: " & dll)
      result.incl dll
    elif text.startsWith("Entry d ") and "Delay Import Directory" in text:
      # objdump may omit names from the separate delay-load table.
      if not text.splitWhitespace()[2].allCharsInSet({'0'}):
        raise newException(ValueError, "Unverified delay-load imports")
  if result.len == 0:
    raise newException(ValueError, "No DLL imports found")

proc runtimeDlls*(image: string): HashSet[string] =
  ## Nim dynlib names are NUL-terminated literals, often prefixed with '@'.
  ## They do not appear in the PE import table. Scan the game only: a DLL's
  ## own export name (e.g. libcurl-x64.dll) need not match its packaged name.
  let data = image.toLowerAscii
  var first = 0
  for i, c in data:
    if c == '\0' and i > first and (first == 0 or data[first - 1] in {'\0', '@'}):
      if i - first > 4 and data[i - 4 ..< i] == ".dll":
        result.incl data[first ..< i]
      elif first > 0 and data[first - 1] == '@':
        # Windy's Win32 bindings also use extensionless dynlib names.
        let dll = data[first ..< i] & ".dll"
        if dll in WindowsDlls: result.incl dll
    if c notin NameChars: first = i + 1

proc dependencies(path: string): HashSet[string] =
  let tool = startProcess("objdump", args = ["-p", path],
    options = {poUsePath, poStdErrToStdOut})
  defer: tool.close()
  # Windows pipes can return a short read before objdump has finished.
  var
    dump: string
    buffer = newString(16384)
  while true:
    let count = tool.outputStream.readData(addr buffer[0], buffer.len)
    if count == 0: break
    dump.add buffer[0 ..< count]
  if tool.waitForExit() != 0:
    raise newException(IOError, "objdump failed for " & path)
  result = peImports(dump)
  if path.extractFilename == Game:
    result.incl runtimeDlls(readFile(path))
    for (dll, _) in Runtime: result.incl dll

proc checkPackage*(pkg: string,
    inspect: proc (path: string): HashSet[string] = dependencies) =
  ## Follow every non-Windows import, including imports of bundled DLLs.
  var
    queue = @[Game]
    seen: HashSet[string]
    missing: seq[string]
    index = 0
  while index < queue.len:
    let file = queue[index]
    inc index
    for dll in inspect(pkg / file).toSeq.sorted:
      if isWindowsDll(dll):
        echo file, " -> ", dll, " (Windows)"
        continue
      if not fileExists(pkg / dll):
        missing.add file & " requires missing " & dll
        continue
      echo file, " -> ", dll, " (bundled)"
      if not seen.containsOrIncl(dll):
        queue.add dll

  if missing.len > 0:
    raise newException(IOError, missing.join("\n"))
  for path in walkDirRec(pkg):
    let name = path.extractFilename.toLowerAscii
    if not name.endsWith(".dll"): continue
    if isWindowsDll(name):
      raise newException(IOError, "Do not ship Windows DLL: " & path)
    if path.parentDir != pkg or name notin seen:
      raise newException(IOError, "Unexpected DLL: " & path)

when defined(windows):
  proc loadLibraryExW(path: WideCString, file: Handle, flags: uint32): LibHandle
    {.stdcall, importc: "LoadLibraryExW", dynlib: "kernel32".}

  proc checkLoading(pkg: string) =
    ## Resolve dependencies only in the DLL's own directory and System32.
    ## The import audit above rejects third-party files found only on the host.
    const LoadDirAndSystem32 = 0x100'u32 or 0x800'u32
    for (dll, symbol) in Runtime:
      let
        path = pkg / dll
        lib = loadLibraryExW(newWideCString(path), 0, LoadDirAndSystem32)
      if lib == nil: raiseOSError(osLastError(), path)
      defer: unloadLib(lib)
      let loaded = newWideCString(32768)
      if getModuleFileNameW(cast[Handle](lib), loaded, 32768) == 0:
        raiseOSError(osLastError(), path)
      if not sameFile(path, $loaded) or symAddr(lib, symbol.cstring) == nil:
        raise newException(IOError, "Failed to resolve " & symbol & " from " & path)
      echo "Loaded ", $loaded, " (", symbol, ")"

when isMainModule:
  if paramCount() != 1:
    quit "Usage: windows_dlls PACKAGE_DIR"
  try:
    let pkg = absolutePath(paramStr(1)).normalizedPath
    checkPackage(pkg)
    when defined(windows):
      checkLoading(pkg)
  except CatchableError as error:
    quit error.msg

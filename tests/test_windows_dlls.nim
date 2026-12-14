## Exercise the release checks without loading platform DLLs or invoking objdump.
import std/[os, sets, strutils, tempfiles]
import ../tools/lvd/windows_dlls

echo "Testing the Windows release checker with simulated DLL imports"

block importTables:
  const dump = """
Light vs Dark.exe: file format pei-x86-64
Entry d 0000000000000000 00000000 Delay Import Directory
    DLL Name: KERNEL32.dll
    DLL Name: api-ms-win-crt-runtime-l1-1-0.dll
    DLL Name: VCRUNTIME140.dll
"""
  let imports = peImports(dump)
  doAssert imports.len == 3 and "vcruntime140.dll" in imports
  doAssert isWindowsDll("OpenGL32.DLL") and isWindowsDll("api-ms-win-crt-runtime-l1-1-0.dll")
  for dll in ["libcurl.dll", "VCRUNTIME140.dll", "libgcc_s_seh-1.dll"]:
    doAssert not isWindowsDll(dll)
  for bad in [dump.replace("pei-x86-64", "pei-i386"),
              dump.replace("Entry d 0", "Entry d 1"), "file format pei-x86-64"]:
    try:
      discard peImports(bad)
      doAssert false
    except ValueError:
      discard

block runtimeImports:
  let refs = runtimeDlls("MZ\0@libcurl.dll\0@WinHttp\0@OpenGL32.dll\0soft_oal.dll\0" &
    "@Error loading fake.dll\0@partial.dll")
  doAssert refs == ["libcurl.dll", "winhttp.dll", "opengl32.dll", "soft_oal.dll"].toHashSet

block portablePackage:
  let pkg = createTempDir("lvd-dll-test-", "")
  defer: removeDir(pkg)
  proc imports(path: string): HashSet[string] =
    case path.extractFilename
    of "Light vs Dark.exe": result = ["libcurl.dll", "opengl32.dll"].toHashSet
    of "libcurl.dll": result.incl "vcruntime140.dll"
    else: result.incl "kernel32.dll"

  proc expectFailure(message: string) =
    try:
      checkPackage(pkg, imports)
      doAssert false, "Expected rejection: " & message
    except IOError as error:
      doAssert message in error.msg, error.msg

  expectFailure("missing libcurl.dll")
  writeFile(pkg / "libcurl.dll", "")
  expectFailure("libcurl.dll requires missing vcruntime140.dll")
  writeFile(pkg / "vcruntime140.dll", "")
  checkPackage(pkg, imports)
  writeFile(pkg / "OpenGL32.dll", "")
  expectFailure("Do not ship Windows DLL")

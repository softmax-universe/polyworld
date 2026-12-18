## Process coordination only. The recording contents and catalogue stay in
## Windy. The OS releases this separate, nonblocking lease even on a crash.
import std/os
import crunchy/[common, sha256]

when defined(windows):
  import std/winlean
  import windy/platforms/win32/filesystem as platform
else:
  import std/posix
  when defined(macosx):
    import windy/platforms/macos/filesystem as platform
  else:
    import windy/platforms/linux/filesystem as platform

  proc flock(fd, operation: cint): cint {.importc, header: "<sys/file.h>".}

type DrainLease* = object
  when defined(windows): handle: Handle
  else: fd: cint

proc tryAcquire*(lease: var DrainLease, directory: string): bool =
  # Called after a successful Windy list or write has established this root.
  var root = getEnv("WINDY_FILE_STORE_DIR")
  if root.len == 0: root = platform.fileStoreDataDir() / "Windy Files"
  let path = root / ("polyworld-upload-" & sha256(directory).toHex & ".lock")
  when defined(windows):
    lease.handle = createFileW(newWideCString(path), GENERIC_READ or GENERIC_WRITE,
      0, nil, OPEN_ALWAYS, 0, 0)
    if lease.handle == INVALID_HANDLE_VALUE:
      let error = osLastError()
      if error == OSErrorCode(32): return false # ERROR_SHARING_VIOLATION
      raiseOSError(error)
  else:
    lease.fd = posix.open(path.cstring, O_RDWR or O_CREAT or O_CLOEXEC, 0o600.Mode)
    if lease.fd < 0: raiseOSError(osLastError())
    if flock(lease.fd, 2 or 4) != 0: # LOCK_EX | LOCK_NB
      let error = osLastError()
      discard posix.close(lease.fd)
      if error == OSErrorCode(EWOULDBLOCK): return false
      raiseOSError(error)
  true

proc release*(lease: DrainLease) =
  when defined(windows): discard closeHandle(lease.handle)
  else: discard posix.close(lease.fd)

const DrainArgument* = "--polyworld-recording-drain"
when defined(macosx):
  var closeByDefault {.importc: "POSIX_SPAWN_CLOEXEC_DEFAULT", header: "<spawn.h>".}: cint
else:
  import std/strutils

proc launchDrain*(directory, endpoint: string) =
  var lease: DrainLease
  if not lease.tryAcquire(directory): return
  defer: lease.release()

  # The child gets no game arguments, bot credentials or parent streams.
  let exe = getAppFilename()
  var env: seq[string]
  for key in ["APPDATA", "HOME", "LOCALAPPDATA", "POLYWORLD_RECORDINGS_URL",
              "SystemRoot", "USERPROFILE", "WINDY_FILE_STORE_DIR", "XDG_DATA_HOME"]:
    if key == "POLYWORLD_RECORDINGS_URL":
      env.add key & "=" & endpoint
    elif existsEnv(key):
      env.add key & "=" & getEnv(key)
  when defined(windows):
    var
      info = STARTUPINFO(cb: sizeof(STARTUPINFO).cint)
      child: PROCESS_INFORMATION
      command = newWideCString(quoteShellWindows(exe) & " " & DrainArgument)
      environment = newWideCString(env.join("\0") & "\0")
    if createProcessW(newWideCString(exe), command, nil, nil, 0,
        CREATE_UNICODE_ENVIRONMENT or CREATE_NO_WINDOW, environment, nil, info, child) == 0:
      raiseOSError(osLastError())
    discard closeHandle(child.hProcess)
    discard closeHandle(child.hThread)
  else:
    var
      actions: Tposix_spawn_file_actions
      attr: Tposix_spawnattr
      pid: Pid
    template check(call: cint) =
      let error = call
      if error != 0: raiseOSError(OSErrorCode(error))
    check posix_spawn_file_actions_init(actions)
    defer: discard posix_spawn_file_actions_destroy(actions)
    check posix_spawnattr_init(attr)
    defer: discard posix_spawnattr_destroy(attr)
    var flags = POSIX_SPAWN_SETPGROUP
    when defined(macosx):
      flags = flags or closeByDefault
    check posix_spawnattr_setflags(attr, flags.cshort)
    check posix_spawnattr_setpgroup(attr, 0.Pid)
    for fd in 0.cint..2.cint:
      check posix_spawn_file_actions_addopen(actions, fd, "/dev/null", O_RDWR, 0.Mode)
    when defined(linux):
      # Runners may pass additional pipes without marking them close-on-exec.
      for _, path in walkDir("/proc/self/fd"):
        let fd = parseInt(path.extractFilename).cint
        if fd > 2 and fcntl(fd, F_GETFD) == 0:
          check posix_spawn_file_actions_addclose(actions, fd)
    let
      args = allocCStringArray([exe, DrainArgument])
      environment = allocCStringArray(env)
    defer:
      deallocCStringArray(args)
      deallocCStringArray(environment)
    check posix_spawn(pid, exe.cstring, actions, attr, args, environment)

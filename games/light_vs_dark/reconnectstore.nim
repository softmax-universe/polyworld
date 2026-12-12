## Private, local credentials for returning to a relay room after restart.
import std/json
import crunchy
import polyworld/[connections, rooms]

when not defined(emscripten):
  import std/[os, tempfiles]
  import windy

const
  ReconnectApp = "Polyworld LvD"
  MaxRecordBytes = 16 * 1024

type SavedLvdRoom* = object
  server*, room*, token*: string

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(int, lvdReconnectRead, (const char* keyText, char* buffer, int capacity), {
    const key = UTF8ToString(keyText);
    let value = null;
    try { value = sessionStorage.getItem(key); } catch (_) {}
    if (value === null) {
      try { value = localStorage.getItem(key); } catch (_) {}
    }
    if (!value || lengthBytesUTF8(value) >= capacity) return 0;
    stringToUTF8(value, buffer, capacity);
    return lengthBytesUTF8(value);
  });
  EM_JS(int, lvdReconnectWrite, (const char* keyText, const char* data, int clear), {
    const key = UTF8ToString(keyText);
    const value = UTF8ToString(data);
    let success = false;
    try {
      if (!clear || sessionStorage.getItem(key) === value) {
        sessionStorage.setItem(key, clear ? "" : value);
      }
      success = true;
    } catch (_) {}
    try {
      if (!clear) localStorage.setItem(key, value);
      else if (localStorage.getItem(key) === value) localStorage.removeItem(key);
      success = true;
    } catch (_) {}
    return success;
  });
  """.}
  proc lvdReconnectRead(key, buffer: cstring, capacity: cint): cint {.importc, nodecl.}
  proc lvdReconnectWrite(key, data: cstring, clear: cint): cint {.importc, nodecl.}

proc recordName(server: string, identity: GameIdentity): string =
  ## Partitions credentials by relay and all protocol compatibility labels.
  let scope = server & "\x00" & identity.game & "\x00" &
    $identity.gameplay & ":" & $identity.protocol & ":" & $RoomProtocolVersion
  "reconnect-" & sha256(scope).toHex() & ".json"

proc encoded(saved: SavedLvdRoom): string =
  $(%*{"server": saved.server, "room": saved.room, "token": saved.token})

proc valid(saved: SavedLvdRoom): bool =
  saved.room.len in 1 .. 64 and saved.token.len in 1 .. 64

proc readRecord(app, name: string): string =
  when defined(emscripten):
    result = newString(MaxRecordBytes + 1)
    let length = lvdReconnectRead((app & ":" & name).cstring, result.cstring,
      result.len.cint)
    result.setLen(length)
  else:
    result = getConfig(app, name)

proc loadLvdRoom*(server: string, identity: GameIdentity,
    app = ReconnectApp): SavedLvdRoom =
  ## Loads matching credentials. Missing or unusable storage leaves Rejoin hidden.
  try:
    let address = serverUrl(server)
    let text = readRecord(app, recordName(address, identity))
    if text.len in 1 .. MaxRecordBytes:
      let node = parseJson(text)
      let saved = SavedLvdRoom(server: node{"server"}.getStr(),
        room: node{"room"}.getStr(), token: node{"token"}.getStr())
      if saved.server == address and saved.valid:
        return saved
  except CatchableError:
    discard

proc saveLvdRoom*(room: SavedLvdRoom, identity: GameIdentity,
    app = ReconnectApp): bool {.discardable.} =
  ## Remembers an accepted membership independently of ordinary preferences.
  try:
    var saved = room
    saved.server = serverUrl(saved.server)
    let bytes = saved.encoded
    if not saved.valid or bytes.len > MaxRecordBytes:
      return false
    let name = recordName(saved.server, identity)
    when defined(emscripten):
      result = lvdReconnectWrite((app & ":" & name).cstring, bytes.cstring, 0) != 0
    else:
      let directory = getConfigHome(app)
      createDir(directory)
      let (file, path) = createTempFile(".reconnect-", ".tmp", directory)
      defer: discard tryRemoveFile(path)
      try:
        file.write(bytes)
        file.flushFile()
      finally:
        file.close()
      moveFile(path, directory / name)
      result = true
  except CatchableError:
    discard

proc clearLvdRoom*(room: SavedLvdRoom, identity: GameIdentity,
    app = ReconnectApp): bool {.discardable.} =
  ## Removes credentials on leave only when they still describe this membership.
  if not room.valid:
    return true
  try:
    var saved = room
    saved.server = serverUrl(saved.server)
    let name = recordName(saved.server, identity)
    when defined(emscripten):
      result = lvdReconnectWrite((app & ":" & name).cstring, saved.encoded.cstring, 1) != 0
    else:
      if readRecord(app, name) == saved.encoded:
        removeFile(getConfigHome(app) / name)
      result = true
  except CatchableError:
    discard

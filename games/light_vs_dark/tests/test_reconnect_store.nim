import std/[os, sequtils, tempfiles]
import windy
import polyworld/rooms
import ../reconnectstore

const
  Identity = GameIdentity(game: "light-vs-dark", gameplay: 149, protocol: 10)
  NextIdentity = GameIdentity(game: "light-vs-dark", gameplay: 150, protocol: 10)
  Server = "wss://relay.example/ws"
  OtherServer = "wss://other-relay.example/ws"
  First = SavedLvdRoom(server: Server, room: "FIRST1", token: "first-test-token")
  Second = SavedLvdRoom(server: Server, room: "SECOND", token: "second-test-token")
  Other = SavedLvdRoom(server: OtherServer, room: "FIRST1", token: "other-test-token")

let scratch = getCurrentDir() / "tmp"
createDir(scratch)
let config = createTempDir("lvd-reconnect-store-", "", scratch)
let app = relativePath(config, getConfigHome(""))
try:
  doAssert loadLvdRoom(Server, Identity, app).token.len == 0
  doAssert saveLvdRoom(First, Identity, app)
  doAssert loadLvdRoom("wss://relay.example", Identity, app) == First
  doAssert loadLvdRoom(OtherServer, Identity, app).token.len == 0
  doAssert loadLvdRoom(Server, NextIdentity, app).token.len == 0
  let files = toSeq(walkFiles(config / "*.json"))
  doAssert files.len == 1
  let credential = files[0]
  when defined(posix):
    doAssert getFilePermissions(credential) == {fpUserRead, fpUserWrite}

  doAssert saveLvdRoom(Second, Identity, app)
  doAssert saveLvdRoom(Other, Identity, app)
  doAssert clearLvdRoom(First, Identity, app)
  doAssert loadLvdRoom(Server, Identity, app) == Second
  doAssert clearLvdRoom(Second, Identity, app)
  doAssert loadLvdRoom(Server, Identity, app).token.len == 0
  doAssert loadLvdRoom(OtherServer, Identity, app) == Other

  writeFile(credential, """{"server":""")
  doAssert loadLvdRoom(Server, Identity, app).token.len == 0
  doAssert saveLvdRoom(First, Identity, app)
  doAssert loadLvdRoom(Server, Identity, app) == First
finally:
  removeDir(config)

echo "Restart credentials persist, stay relay- and version-scoped, and clear by exact membership."

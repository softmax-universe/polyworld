import std/[os, sequtils, tempfiles]
import windy
import polyworld/[connections, recordingevidence, roomclients, rooms]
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

  block hostRecording:
    let
      setup = RoomMessage(kind: BeginMatch, room: First.room, participant: 7,
        match: 2, hash: high(uint64))
      client = RoomClient(began: true, welcomed: true, token: First.token,
        participant: setup.participant, match: setup.match,
        initialSnapshot: setup, snapshot: setup)
      relay = Connection(client: client, address: First.server)
      original = Recording(nonce: "0123456789abcdef0123456789abcdef", started: 100)
      fresh = Recording(nonce: "fedcba9876543210fedcba9876543210", started: 200,
        generation: 2)
    var session = original
    let bound = relay.roomRecording(SavedLvdRoom(), session, "")
    doAssert saveLvdRoom(bound, Identity, app)
    let restart = loadLvdRoom(Server, Identity, app)

    proc resume(saved: SavedLvdRoom, revision = ""): Recording =
      result = fresh
      discard relay.roomRecording(saved, result, revision)

    let resumed = resume(restart)
    doAssert resumed.started == original.started and resumed.nonce == original.nonce
    doAssert resumed.generation == fresh.generation
    doAssert resume(First).started == 0 # Legacy room with no recording context.
    doAssert resume(restart, "changed").started == 0
    client.token = Second.token
    doAssert resume(restart).started == 0
    client.token = First.token
    client.initialSnapshot.hash = 1
    doAssert resume(restart).started == 0
    client.initialSnapshot = setup
    inc client.match
    inc client.initialSnapshot.match
    inc client.snapshot.match
    doAssert resume(restart).started == 0
    doAssert resume(SavedLvdRoom()) == fresh
    doAssert clearLvdRoom(restart, Identity, app)
    doAssert loadLvdRoom(Server, Identity, app).token.len == 0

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

echo "Restart credentials and recording continuity stay scoped to the same eligible match."

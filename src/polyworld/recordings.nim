## Portable, private Polyworld recordings. Game adapters replay the native tape
## and return only facts that can be established without a controller transcript.
import std/[json, os, strutils, tempfiles]
import crunchy
import replaylibraries, tapes
when defined(windows):
  from std/winlean import moveFileW

const
  ReplaySuffix = ".replay"
  MaxRecordingTapeBytes = 25 * 1024 * 1024
  MaxEventsBytes = 64 * 1024 * 1024
  MaxManifestBytes = 64 * 1024
  MaxTimestampMs = 4_102_444_800_000'i64
  BatchActions = 1024

type
  RecordingSeat* {.pure.} = enum
    Human = "human", Basic = "basic", Agent = "agent", Aide = "aide", Cogent = "cogent"

  RecordingRequest* = object
    ## Supplied by the owner. The tape cannot prove the roster's identities.
    matchId*: string
    startedAtMs*: int64
    seats*: seq[RecordingSeat]

  RecordedAction* = object
    tick*: uint32
    seat*: int32
    kind*: uint8

  VerifiedReplay* = object
    ## The game's own playback must consume every action and check every hash.
    appId*, shortName*: string
    gameVersion*, tapeVersion*, tickRate*: uint16
    tickRateDenominator*: uint16 = 1
    seed*: int32
    maxTicks*: uint32
    seatCount*, totalTicks*: int
    initialHash*, finalHash*: uint64
    finished*, timedOut*: bool
    winners*: seq[int]
    actions*: seq[RecordedAction]

  ReplayVerifier* = proc(bytes: string): VerifiedReplay

  Recording = object
    traceId, tapeName, manifest, events: string

proc addWinners*(replay: var VerifiedReplay, scores: seq[int]) =
  for seat, score in scores:
    if score > 0:
      replay.winners.add seat

proc fail(message: string) {.noreturn.} =
  raise newException(ReplayError, message)

proc requireRecording*(condition: bool, message: string) =
  if not condition:
    fail(message)

proc digest(bytes: string): string =
  sha256(bytes).toHex().toLowerAscii()

proc hexHash(value: uint64): string =
  value.toHex(16).toLowerAscii()

proc dataOrigin(seats: seq[RecordingSeat]): string =
  if RecordingSeat.Human notin seats: return "autonomous_agent"
  for kind in seats:
    if kind != RecordingSeat.Human: return "human_ai_coplay"
  "human_only"

proc validate(request: RecordingRequest) =
  if request.matchId.len notin 1 .. 80 or
      not request.matchId.allCharsInSet(IdentChars + {'-'}):
    fail("Use 1 to 80 letters, digits, underscores or hyphens for the match ID.")
  if request.startedAtMs notin 1'i64 .. MaxTimestampMs:
    fail("Supply a positive Unix start time in milliseconds through 2100.")
  if request.seats.len notin 1 .. 256:
    fail("Supply one controller kind per native seat.")

proc emitActions(replay: VerifiedReplay, emit: proc(tick: int, body: JsonNode)) =
  # Keep the tape authoritative. Compact ordered rows support searches without
  # duplicating names, message bodies, recipients or per-tick simulation state.
  var previous = 0
  for start in countup(0, replay.actions.high, BatchActions):
    let rows = newJArray()
    for index in start ..< min(start + BatchActions, replay.actions.len):
      let action = replay.actions[index]
      if action.tick.int notin previous .. replay.totalTicks or
          action.seat notin -1 ..< replay.seatCount:
        fail("The action projection disagrees with the native timeline.")
      rows.add %*[action.tick, action.seat, action.kind]
      previous = action.tick.int
    emit(previous, %*{
      "type": "world_event", "eventType": "native_actions", "tick": previous,
      "data": {"startIndex": start, "columns": ["tick", "seat", "kind"], "rows": rows}
    })

proc buildRecording(bytes: string, request: RecordingRequest,
    verify: ReplayVerifier): Recording =
  request.validate()
  let
    header = bytes.replayFileHeader()
    replay = verify(bytes)
  if header.gameVersion != replay.gameVersion or
      header.formatVersion != ReplayFileVersion:
    fail("Recording and verifier versions disagree.")
  if replay.shortName.len notin 1 .. 24 or
      not replay.shortName.allCharsInSet({'a'..'z', '0'..'9'}):
    fail("Invalid game identifier.")
  if replay.seatCount != request.seats.len:
    fail("The supplied roster does not match the recording.")
  if replay.totalTicks <= 0:
    fail("Cannot export an empty match.")
  if not replay.finished and replay.winners.len > 0:
    fail("An unfinished match cannot have winners.")

  let
    traceId = "rec_" & request.matchId
    producer = "polyworld-" & replay.shortName
    tapeName = replay.shortName & ReplaySuffix
    release = $replay.gameVersion
    tapeSha = digest(bytes)
    initial = hexHash(replay.initialHash)
    final = hexHash(replay.finalHash)
    outcome = if replay.finished: "completed" else: "truncated"
    reason =
      if not replay.finished: "truncated"
      elif replay.timedOut: "time_limit"
      elif replay.winners.len > 0: "victory"
      else: "draw"
    identity = %*{
      "environmentRelease": release,
      "seed": replay.seed, "maxTicks": replay.maxTicks,
      "tapeSchema": "polyworld." & tapeName & ".v" & $replay.tapeVersion,
      "recordingDigest": tapeSha[0 ..< 16], "tapeSha256": tapeSha,
      "stateHashAlgorithm": "polyworld-state-hash-v1"
    }
    coverage = %*{
      "totalTicks": replay.totalTicks, "hashedTicks": replay.totalTicks,
      "verifiedThroughTick": replay.totalTicks, "complete": true
    }
    seats = newJArray()
  for seat, kind in request.seats:
    seats.add %*{"seat": seat, "kind": $kind}
  if replay.tickRate > 0:
    identity["tickRateHz"] = %(replay.tickRate.float64 / replay.tickRateDenominator.float64)
  let
    metadata = %*{
      "name": header.game, "gameVersion": replay.gameVersion,
      "fileVersion": header.formatVersion, "tapeVersion": replay.tapeVersion,
      "startedAtMs": request.startedAtMs, "seats": seats,
      "rosterSource": "declared",
      "clock": (if replay.tickRate > 0: "simulation" else: "action_order"),
      "executionIdentity": identity, "stateHashCoverage": coverage
    }
    verifier = %*{
      "name": producer, "version": release, "deterministic": true,
      "initialStateHash": initial, "finalStateHash": final,
      "executionIdentity": identity, "stateHashCoverage": coverage
    }
  var
    lines: string
    sequence = 0
  proc emit(tick: int, body: JsonNode) =
    # A turn-based tape has no physical time base. Leave timestamps tied and
    # retain its exact native order in the sequence and worldTick fields.
    let tsMs = request.startedAtMs +
      (if replay.tickRate > 0: tick.int64 * 1000 * replay.tickRateDenominator.int64 div replay.tickRate.int64 else: 0'i64)
    if tsMs > MaxTimestampMs:
      fail("Recording timestamps exceed the supported range.")
    inc sequence
    let event = %*{
      "schemaVersion": 2, "source": "game", "appId": replay.appId,
      "traceId": traceId, "sessionId": request.matchId,
      "eventId": traceId & ":" & producer & ":" & $sequence,
      "actorId": producer, "actorKind": "system", "generation": 0,
      "seq": sequence, "tsMs": tsMs, "worldTick": tick, "body": body
    }
    lines.add $event
    lines.add '\n'
    if lines.len > MaxEventsBytes:
      fail("Recording events exceed the 64 MiB limit.")

  emit(0, %*{
    "type": "episode_start", "dataOrigin": dataOrigin(request.seats),
    "environmentVersion": release,
    "environment": {"name": replay.appId, "version": release,
      "initialStateHash": initial, "seatCount": seats.len, "metadata": metadata}
  })
  for seat in seats:
    emit(0, %*{"type": "world_event", "eventType": "participant_bound",
      "tick": 0, "data": seat})

  replay.emitActions(emit)
  emit(replay.totalTicks, %*{
    "type": "world_event",
    "eventType": (if replay.finished: "native_attempt_ended" else: "native_recording_stopped"),
    "tick": replay.totalTicks, "stateHash": final,
    "data": {"reason": reason, "winners": replay.winners,
      "commandTapeSha256": tapeSha, "totalTicks": replay.totalTicks,
      "initialStateHash": initial, "finalStateHash": final}
  })
  emit(replay.totalTicks, %*{
    "type": "episode_end", "outcome": outcome, "verifier": verifier,
    "finalMetrics": {"totalTicks": replay.totalTicks},
    "summary": {"executionIdentity": identity, "stateHashCoverage": coverage,
      "reason": reason, "winners": replay.winners}
  })

  let game = metadata.copy()
  game["initialStateHash"] = %initial
  game["finalStateHash"] = %final
  game["totalTicks"] = %replay.totalTicks
  game["actionCount"] = %replay.actions.len
  game["outcome"] = %outcome
  game["winners"] = %replay.winners
  let manifest = %*{
    "schemaVersion": 1, "appId": replay.appId, "traceId": traceId,
    "sessionId": request.matchId, "producerId": producer, "game": game,
    "events": {"name": "events.ndjson", "sha256": digest(lines),
      "byteSize": lines.len, "eventCount": sequence},
    "artifacts": [{"name": tapeName, "sha256": tapeSha, "byteSize": bytes.len,
      "contentType": "application/octet-stream", "artifactRole": "canonical_tape",
      "schemaId": tapeName & ".v1"}]
  }
  result = Recording(traceId: traceId, tapeName: tapeName,
    manifest: $manifest & "\n", events: move(lines))

proc readMember(directory, name: string, limit: int): string =
  let path = directory / name
  if symlinkExists(directory) or symlinkExists(path) or not fileExists(path):
    fail("Expected a regular recording file named " & name)
  readReplayBytes(path, limit)

proc checkFiles(directory, bytes: string, recording: Recording) =
  if directory.readMember("manifest.json", MaxManifestBytes) != recording.manifest or
      directory.readMember("events.ndjson", MaxEventsBytes) != recording.events or
      directory.readMember(recording.tapeName, MaxRecordingTapeBytes) != bytes:
    fail("Recording contents do not match the verified match.")

proc exportRecording*(input, directory: string, request: RecordingRequest,
    verify: ReplayVerifier): string =
  ## Publish all three files together. Identical retries reuse the directory.
  if not fileExists(input):
    fail("Select an existing replay file.")
  let
    bytes = readReplayBytes(input, MaxRecordingTapeBytes)
    recording = buildRecording(bytes, request, verify)
    destination = directory.absolutePath()
  if directory.len == 0 or symlinkExists(destination) or fileExists(destination):
    fail("Choose a new directory for the recording.")
  if dirExists(destination):
    checkFiles(destination, bytes, recording)
    return recording.traceId

  createDir(destination.parentDir)
  let staging = createTempDir(".recording-", "", destination.parentDir)
  var published = false
  defer:
    if not published:
      removeDir(staging)
  when defined(posix):
    setFilePermissions(staging, {fpUserRead, fpUserWrite, fpUserExec})
  proc writePrivate(name, content: string) =
    let path = staging / name
    writeFile(path, content)
    when defined(posix):
      setFilePermissions(path, {fpUserRead, fpUserWrite})
  writePrivate(recording.tapeName, bytes)
  writePrivate("events.ndjson", recording.events)
  writePrivate("manifest.json", recording.manifest)
  checkFiles(staging, bytes, recording)
  try:
    when defined(windows):
      # moveDir can fall back to copying into a concurrent winner's directory.
      if moveFileW(newWideCString(staging), newWideCString(destination)) == 0:
        raiseOSError(osLastError())
    else:
      moveDir(staging, destination)
    published = true
  except OSError:
    if not dirExists(destination): raise
    checkFiles(destination, bytes, recording)
  recording.traceId

proc verifyRecording*(directory: string, verify: ReplayVerifier): string =
  ## Rebuild from native playback and compare exact bytes. Never open a path
  ## supplied by a manifest until it is confined to a single replay file name.
  let
    manifest = parseJson(directory.readMember("manifest.json", MaxManifestBytes))
    game = manifest{"game"}
    name = manifest{"artifacts"}{0}{"name"}.getStr()
  let (parent, stem, extension) = name.splitFile()
  if parent.len > 0 or extension != ReplaySuffix or stem.len notin 1 .. 24 or
      not stem.allCharsInSet({'a'..'z', '0'..'9'}):
    fail("Invalid recording artifact name.")
  var request = RecordingRequest(matchId: manifest{"sessionId"}.getStr(),
    startedAtMs: game{"startedAtMs"}.getBiggestInt())
  if game{"seats"}.isNil or game{"seats"}.kind != JArray:
    fail("Missing recording roster.")
  for seat in game["seats"]:
    request.seats.add parseEnum[RecordingSeat](seat{"kind"}.getStr())
  let
    bytes = directory.readMember(name, MaxRecordingTapeBytes)
    recording = buildRecording(bytes, request, verify)
  checkFiles(directory, bytes, recording)
  recording.traceId

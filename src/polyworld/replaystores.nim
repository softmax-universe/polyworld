## Stores managed game replays in Windy and lists them without loading tapes.
import std/[options, times]
import jsony
import windy/filesystem
import replaylibraries, tapes

export filesystem.FileStoreEntry, filesystem.FileStoreRequest,
  filesystem.FileStoreResponse, filesystem.pending, filesystem.pollFileRequest,
  filesystem.discardFileRequest

when defined(emscripten):
  export filesystem.downloadBrowserFile

const ReplayStore = FileStore(database: "polyworld-replays")

when defined(emscripten):
  const
    ReplayStoreLimits = FileStoreLimits(maxFiles: 40, maxBytes: 64 * 1024 * 1024,
      evictOldestOnQuota: true)
    ReplayStoreLocation* = "This browser | " & $ReplayStoreLimits.maxFiles &
      " replays or " & $(ReplayStoreLimits.maxBytes div (1024 * 1024)) &
      " MiB, oldest removed first"
else:
  const
    ReplayStoreLimits = FileStoreLimits()
    ReplayStoreLocation* = "This device"

type
  ReplayStoreMetadata = object
    name: string
    gameVersion, fileVersion, tapeVersion: uint16
    tapeGameVersion: Option[uint16]
    ticks: int

proc beginReplayStoreWrite(library: ReplayLibrary, bytes, id: string,
    metadata: ReplayStoreMetadata): FileStoreRequest =
  if bytes.len == 0 or bytes.len > library.format.maxBytes:
    raise newException(ReplayError, "The replay has an invalid size.")
  ReplayStore.beginFileWrite(library.format.game, id, bytes,
    metadata = metadata.toJson(), limits = ReplayStoreLimits)

proc beginReplayStoreWrite*(library: ReplayLibrary, bytes, name: string,
    ticks: int): FileStoreRequest =
  ## Saves a newly encoded recording under a unique storage identifier.
  library.beginReplayStoreWrite(bytes, "", ReplayStoreMetadata(
    name: name, gameVersion: library.format.gameVersion,
    fileVersion: ReplayFileVersion, tapeVersion: library.format.tapeVersion,
    tapeGameVersion: some(library.format.gameVersion),
    ticks: ticks))

proc beginReplayStoreImport*(library: ReplayLibrary, bytes, name: string,
    id = ""): tuple[request: FileStoreRequest, entry: ReplayEntry] =
  ## Validate before writing. Keep the original versions so incompatible
  ## recordings can be downloaded without offering to play them.
  result.entry = inspectImportedReplay(bytes, library.format, library.inspect)
  result.entry.name = name
  result.request = library.beginReplayStoreWrite(bytes, id, ReplayStoreMetadata(
    name: name, gameVersion: result.entry.gameVersion,
    fileVersion: result.entry.fileVersion, tapeVersion: result.entry.tapeVersion,
    tapeGameVersion: some(result.entry.tapeGameVersion), ticks: result.entry.ticks))

proc beginReplayStoreList*(library: ReplayLibrary): FileStoreRequest =
  ReplayStore.beginFileList(library.format.game)

proc beginReplayStoreLoad*(library: ReplayLibrary, id: string,
    maxBytes = 0): FileStoreRequest =
  let limit = if maxBytes > 0: min(maxBytes, library.format.maxBytes)
    else: library.format.maxBytes
  ReplayStore.beginFileRead(library.format.game, id, maxBytes = limit)

proc replayStoreEntries*(library: ReplayLibrary,
    files: openArray[FileStoreEntry]): seq[ReplayEntry] =
  for stored in files:
    var entry = ReplayEntry(path: stored.name, name: library.gamePrefix & ".replay",
      modified: fromUnix(stored.modifiedMs div 1000), size: stored.size)
    try:
      let metadata = stored.metadata.fromJson(ReplayStoreMetadata)
      if metadata.name.len > 0:
        entry.name = metadata.name
      entry.gameVersion = metadata.gameVersion
      entry.fileVersion = metadata.fileVersion
      entry.tapeVersion = metadata.tapeVersion
      entry.tapeGameVersion = metadata.tapeGameVersion.get(0)
      entry.ticks = metadata.ticks
      if metadata.fileVersion != ReplayFileVersion:
        entry.problem = "Incompatible replay format"
      elif metadata.gameVersion != library.format.gameVersion:
        entry.problem = "Requires " & library.gamePrefix & " v" & $metadata.gameVersion
      elif library.format.payloadHeader == TapePayloadHeader and
          metadata.tapeVersion != library.format.tapeVersion:
        entry.problem = "Incompatible replay format"
      elif library.format.payloadHeader == TapePayloadHeader and
          metadata.tapeGameVersion.isSome and
          entry.tapeGameVersion != library.format.gameVersion:
        entry.problem = "Requires " & library.gamePrefix & " v" & $entry.tapeGameVersion
      elif stored.size <= 0 or stored.size > library.format.maxBytes or metadata.ticks < 0:
        entry.problem = "Invalid replay metadata"
      else:
        entry.playable = true
    except JsonError:
      entry.problem = "Could not read replay metadata"
    result.add entry

when not defined(emscripten):
  import std/[os, strutils, sysrand]
  when defined(posix):
    from std/posix import usleep, Useconds

  proc waitForStore*(attempt: var int) =
    ## Windy replies asynchronously. Short operations typically finish within
    ## one scheduler turn. Back off to 1 ms for larger reads and writes.
    if attempt < 4:
      when defined(posix):
        discard usleep(Useconds(50 shl attempt))
      else:
        sleep(0)
      inc attempt
    else:
      sleep(1)

  proc uniqueReplayName*(stem: string): string =
    ## Gives concurrent desktop saves and imports distinct display names.
    var suffix: array[6, byte]
    if not urandom(suffix):
      raise newException(ReplayError, "Could not create a unique replay name.")
    result = stem & "-"
    for digit in suffix:
      result.add digit.toHex(2)
    result.add ".replay"

  proc finishReplayStoreRequest*(request: FileStoreRequest): FileStoreResponse =
    ## Waits for a native store operation from a synchronous caller.
    var pendingRequest = request
    var attempt = 0
    defer: pendingRequest.discardFileRequest()
    if not pendingRequest.pending:
      raise newException(ReplayError, "Could not start a replay storage request.")
    while true:
      result = pendingRequest.pollFileRequest()
      if result.ready:
        if result.error.len > 0:
          raise newException(ReplayError, result.error)
        return
      waitForStore(attempt)

  proc storeImportedReplay*(library: ReplayLibrary, bytes, name: string,
      id = ""): ReplayEntry =
    ## Copies an external recording into the store, including older formats.
    let imported = library.beginReplayStoreImport(bytes, name, id)
    result = imported.entry
    result.path = imported.request.finishReplayStoreRequest().data
    result.modified = getTime()

  proc importStoredReplay*(library: ReplayLibrary, source: string): ReplayEntry =
    let bytes = readReplayBytes(source, library.format.maxBytes)
    library.storeImportedReplay(bytes, uniqueReplayName(source.splitFile().name))

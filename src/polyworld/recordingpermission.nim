## Native games and command-line runners share an outbox. Windy's file store
## keeps the opt-out readable even when there is no windowing backend.
import std/strutils
import windy/filesystem
import replaystores

const
  Preferences = FileStore(database: "polyworld-recording-preferences")
  Directory = "uploads"

proc localPermission*(): tuple[allowed: bool, revision: string] {.gcsafe.} =
  try:
    let state = Preferences.beginFileList(Directory).finishReplayStoreRequest()
    if state.entries.len == 0: return (true, "")
    let value = state.entries[0].metadata
    if value.startsWith("on:"): return (true, value[3..^1])
    if value.startsWith("off:"): return (false, value[4..^1])
  except CatchableError:
    discard
  # Never override a setting we could not read.
  (false, "-")

proc localUploadsAllowed*(): bool {.gcsafe.} = localPermission().allowed

proc saveUploadPermission*(enabled: bool, revision: string) =
  let value = (if enabled: "on:" else: "off:") & revision
  discard Preferences.beginFileWrite(Directory, "permission", value, value).finishReplayStoreRequest()

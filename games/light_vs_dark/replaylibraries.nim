## Explicit file locations for replay exchange and compatibility tools.
## The game's managed library uses Windy through replaystores.
import polyworld/replaylibraries as sharedLibraries
import replays

export sharedLibraries.ReplayEntry, sharedLibraries.readReplayBytes

proc replayTicks(bytes: string): int =
  ## Validates this game's complete payload before marking a file playable.
  decodeReplay(bytes).hashes.len

const Library* = ReplayLibrary(
  gameFolder: "Light vs Dark",
  gamePrefix: "LvD",
  format: ReplayLibraryFormat(
    game: ReplayGame,
    gameVersion: ReplayGameVersion,
    tapeVersion: ReplayFormatVersion,
    maxBytes: MaxReplayBytes
  ),
  inspect: replayTicks
)

proc replayDirectory*(): string =
  ## Returns the old on-disk replay location under the game's data directory.
  sharedLibraries.replayDirectory(Library)

proc ensureReplayDirectory*(directory: string): string =
  ## Creates and returns an explicit replay directory.
  sharedLibraries.ensureReplayDirectory(Library, directory)

proc inspectReplay*(path: string): ReplayEntry =
  ## Describes a valid, incompatible, or unreadable LvD recording.
  sharedLibraries.inspectReplay(Library, path)

proc listReplays*(directory: string): seq[ReplayEntry] =
  ## Lists this game's recordings from an explicit directory.
  sharedLibraries.listReplays(Library, directory)

proc saveLibraryReplay*(
  data: ReplayData, directory: string
): string =
  ## Exports the complete match under a unique filename.
  sharedLibraries.saveLibraryReplay(Library, encodeReplay(data), directory)

proc importReplay*(source, directory: string): string =
  ## Copies a LvD recording into an explicit directory, preserving its bytes.
  sharedLibraries.importReplay(Library, source, directory)

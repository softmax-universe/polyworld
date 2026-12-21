## Sandboxed ZIP archive loader for Polyworld Nifty games and art packs.
##
## Scripts never receive OS filesystem paths or direct I/O. Every script module
## and art asset is loaded strictly from the opened game `.zip` and explicitly
## mounted read-only art-pack `.zip` archives with path normalization and
## zip-bomb byte limits.

import
  std/[algorithm, json, os, strutils, tables, times],
  zippy/ziparchives
from nifty/glsltypes import ShaderSource
from niftymaterials import MaterialLibrary

const
  MaxVirtualPathLen* = 256
  MaxScriptBytes* = 512 * 1024
  MaxManifestBytes* = 256 * 1024
  MaxAssetBytes* = 32 * 1024 * 1024
  MaxPackFiles* = 4096

type
  NiftyPackError* = object of CatchableError

  PackAssetKind* = enum
    CharacterAsset
    ModelAsset

  PackAssetDecl* = object
    id*: int
    kind*: PackAssetKind
    path*: string
    scale*: float32  ## Target height (meters) for characters, uniform scale for models.

  GameManifest* = object
    sceneApi*: bool
    handlesEscape*: bool  ## Forward Escape to the scene instead of quitting.
    title*: string
    entry*: string
    initScript*: string
    artPacks*: seq[string]
    assets*: seq[PackAssetDecl]

  MountedZip* = object
    name*: string
    sourcePath*: string
    isDir*: bool
    reader*: ZipArchiveReader
    entries*: Table[string, string]  ## normalized virtual path -> raw archive key or relative OS path

  GameShaders* = ref object
    stages*: seq[ShaderSource]
    materials*: MaterialLibrary

  PackBundle* = ref object
    shaders*: GameShaders   ## Compiled from the same virtual modules as gameplay.
    gameZip*: MountedZip
    artPacks*: seq[MountedZip]
    manifest*: GameManifest
    scripts*: OrderedTable[string, string]  ## virtual path -> Nifty source

proc normalizeVirtualPath*(raw: string): string =
  ## Validates and normalizes a virtual archive path. Rejects traversal,
  ## absolute paths, drive letters, backslashes, and control characters.
  if raw.len == 0 or raw.len > MaxVirtualPathLen:
    raise newException(NiftyPackError, "Invalid virtual path length: " & raw)
  if raw.startsWith("/") or raw.contains('\\') or raw.contains(':'):
    raise newException(NiftyPackError, "Forbidden path syntax: " & raw)
  for ch in raw:
    if ord(ch) < 32 or ord(ch) == 127:
      raise newException(NiftyPackError, "Control character in virtual path.")
  var parts: seq[string]
  for segment in raw.split('/'):
    if segment.len == 0 or segment == ".":
      continue
    if segment == "..":
      raise newException(NiftyPackError, "Path traversal is forbidden: " & raw)
    parts.add(segment)
  if parts.len == 0:
    raise newException(NiftyPackError, "Empty virtual path: " & raw)
  parts.join("/")

proc parsePackRef*(raw: string): tuple[packName, path: string] =
  ## Parses either `path/to/asset.glb` or `packName:path/to/asset.glb`.
  let colon = raw.find(':')
  if colon < 0:
    return ("", normalizeVirtualPath(raw))
  let
    packName = raw[0 ..< colon]
    rest = raw[colon + 1 .. ^1]
  if packName.len == 0 or packName.len > 64:
    raise newException(NiftyPackError, "Invalid art pack name: " & raw)
  for ch in packName:
    if ch notin {'a'..'z', 'A'..'Z', '0'..'9', '_', '-'}:
      raise newException(NiftyPackError, "Invalid character in art pack name: " & raw)
  (packName, normalizeVirtualPath(rest))

proc openMountedDir(dirPath, packName: string): MountedZip =
  ## Opens a local directory as a sandboxed virtual pack (for live hot-reload editing).
  result.name = packName
  result.sourcePath = dirPath
  result.isDir = true
  var count = 0
  for fullPath in walkDirRec(dirPath, yieldFilter = {pcFile}):
    inc count
    if count > MaxPackFiles:
      raise newException(NiftyPackError, "Directory exceeds maximum entry count.")
    let relPath = relativePath(fullPath, dirPath).replace('\\', '/')
    if relPath.startsWith("__MACOSX/") or relPath.endsWith("/.DS_Store") or
        relPath == ".DS_Store" or relPath.startsWith("."):
      continue
    let normalized = normalizeVirtualPath(relPath)
    if normalized in result.entries:
      raise newException(NiftyPackError, "Duplicate normalized path in directory: " & normalized)
    result.entries[normalized] = fullPath

proc openMountedZip(zipPath, packName: string): MountedZip =
  if dirExists(zipPath):
    return openMountedDir(zipPath, packName)
  if not fileExists(zipPath):
    raise newException(NiftyPackError, "Archive not found: " & zipPath)
  result.name = packName
  result.sourcePath = zipPath
  try:
    result.reader = openZipArchive(zipPath)
  except CatchableError as e:
    raise newException(NiftyPackError, "Failed to open zip " & zipPath & ": " & e.msg)

  var count = 0
  for rawPath in result.reader.walkFiles:
    inc count
    if count > MaxPackFiles:
      result.reader.close()
      raise newException(NiftyPackError, "Archive exceeds maximum entry count.")
    if rawPath.startsWith("__MACOSX/") or rawPath.endsWith("/.DS_Store") or rawPath == ".DS_Store":
      continue
    let normalized =
      try:
        normalizeVirtualPath(rawPath)
      except NiftyPackError as e:
        result.reader.close()
        raise e
    if normalized in result.entries:
      result.reader.close()
      raise newException(NiftyPackError, "Duplicate normalized path in zip: " & normalized)
    result.entries[normalized] = rawPath

proc readFromZip(mounted: MountedZip, normalizedPath: string, maxBytes: int): string =
  if normalizedPath notin mounted.entries:
    raise newException(NiftyPackError, "Entry not found in archive '" & mounted.name & "': " & normalizedPath)
  let rawKey = mounted.entries[normalizedPath]
  if mounted.isDir:
    let info =
      try:
        getFileInfo(rawKey)
      except CatchableError as e:
        raise newException(NiftyPackError, "Failed to stat '" & normalizedPath & "': " & e.msg)
    if info.size > maxBytes:
      raise newException(NiftyPackError, "File exceeds max byte limit: " & normalizedPath)
    try:
      return readFile(rawKey)
    except CatchableError as e:
      raise newException(NiftyPackError, "Failed to read '" & normalizedPath & "': " & e.msg)
  try:
    result = mounted.reader.extractFile(rawKey, maxOutputLen = maxBytes)
  except CatchableError as e:
    raise newException(NiftyPackError, "Failed to extract '" & normalizedPath & "': " & e.msg)

proc hasEntry*(mounted: MountedZip, normalizedPath: string): bool =
  normalizedPath in mounted.entries

proc parseManifest(jsonText: string): GameManifest =
  result = GameManifest(
    title: "Polyworld Nifty Game",
    entry: "main.nifty",
    initScript: ""
  )
  let node =
    try:
      parseJson(jsonText)
    except CatchableError as e:
      raise newException(NiftyPackError, "Invalid game.json: " & e.msg)
  if node.kind != JObject:
    raise newException(NiftyPackError, "game.json root must be an object.")
  result.sceneApi = node.getOrDefault("api").getStr("") == "scene"
  result.handlesEscape = result.sceneApi and node.getOrDefault("handlesEscape").getBool(false)
  if node.hasKey("title") and node["title"].kind == JString:
    result.title = node["title"].getStr()
  if node.hasKey("entry") and node["entry"].kind == JString:
    result.entry = normalizeVirtualPath(node["entry"].getStr())
  if node.hasKey("init") and node["init"].kind == JString:
    let initPath = node["init"].getStr()
    if initPath.len > 0:
      result.initScript = normalizeVirtualPath(initPath)
  if node.hasKey("artPacks") and node["artPacks"].kind == JArray:
    for item in node["artPacks"]:
      if item.kind != JString:
        raise newException(NiftyPackError, "artPacks entries must be strings.")
      result.artPacks.add(item.getStr())
  if node.hasKey("assets") and node["assets"].kind == JArray:
    for idx in 0 ..< node["assets"].len:
      let item = node["assets"][idx]
      if item.kind != JObject:
        raise newException(NiftyPackError, "assets entries must be objects.")
      let kindStr = item.getOrDefault("kind").getStr("model").toLowerAscii()
      let kind =
        case kindStr
        of "character": CharacterAsset
        of "model": ModelAsset
        else:
          raise newException(NiftyPackError, "Unknown asset kind: " & kindStr)
      let path = item.getOrDefault("path").getStr("")
      discard parsePackRef(path)
      let scale =
        if item.hasKey("scale"): item["scale"].getFloat(1.0).float32
        elif kind == CharacterAsset: 1.8'f32
        else: 1.0'f32
      let id =
        if item.hasKey("id"): item["id"].getInt(idx)
        else: idx
      result.assets.add(PackAssetDecl(
        id: id,
        kind: kind,
        path: path,
        scale: scale
      ))

proc close*(bundle: PackBundle) =
  ## Releases all opened zip archive handles.
  if bundle == nil:
    return
  if bundle.gameZip.reader != nil:
    try:
      bundle.gameZip.reader.close()
    except CatchableError:
      discard
    bundle.gameZip.reader = nil
  for i in 0 ..< bundle.artPacks.len:
    if bundle.artPacks[i].reader != nil:
      try:
        bundle.artPacks[i].reader.close()
      except CatchableError:
        discard
      bundle.artPacks[i].reader = nil

proc packNameFromPath(path: string): string =
  let stem = splitFile(path).name
  for ch in stem:
    if ch in {'a'..'z', 'A'..'Z', '0'..'9', '_', '-'}:
      result.add(ch)
  if result.len == 0:
    result = "pack"

proc mountArtPacks*(bundle: PackBundle, paths: openArray[string]) =
  for path in paths:
    bundle.artPacks.add(openMountedZip(path, packNameFromPath(path)))

proc openPackBundle*(gameZipPath: string, artPackPaths: openArray[string] = []): PackBundle =
  ## Opens a game `.zip` and optional read-only art-pack `.zip` files.
  result = PackBundle()
  try:
    result.gameZip = openMountedZip(gameZipPath, "game")
    result.mountArtPacks(artPackPaths)

    if result.gameZip.hasEntry("game.json"):
      let rawManifest = readFromZip(result.gameZip, "game.json", MaxManifestBytes)
      result.manifest = parseManifest(rawManifest)
    else:
      result.manifest = GameManifest(
        title: packNameFromPath(gameZipPath),
        entry: "main.nifty",
        initScript: if result.gameZip.hasEntry("init.nifty"): "init.nifty" else: ""
      )

    if result.manifest.initScript.len == 0 and result.gameZip.hasEntry("init.nifty"):
      result.manifest.initScript = "init.nifty"

    if not result.gameZip.hasEntry(result.manifest.entry):
      raise newException(NiftyPackError,
        "Game archive is missing entry script: " & result.manifest.entry)

    # Extract all .nifty scripts from the game zip in deterministic order.
    var scriptPaths: seq[string]
    for path in result.gameZip.entries.keys:
      if path.endsWith(".nifty"):
        scriptPaths.add(path)
    scriptPaths.sort()
    for path in scriptPaths:
      result.scripts[path] = readFromZip(result.gameZip, path, MaxScriptBytes)
  except CatchableError as e:
    result.close()
    raise e

proc readAssetBytes*(bundle: PackBundle, assetRef: string, maxBytes = MaxAssetBytes): string =
  ## Reads an art asset strictly from the game zip or mounted art-pack zips.
  ## Supports `path/to/file.glb` (searches game zip first, then art packs) or
  ## `packName:path/to/file.glb` (searches only the named pack).
  let (packName, path) = parsePackRef(assetRef)
  if packName.len == 0 or packName == "game":
    if bundle.gameZip.hasEntry(path):
      return readFromZip(bundle.gameZip, path, maxBytes)
    if packName == "game":
      raise newException(NiftyPackError, "Asset not found in game zip: " & path)
  for pack in bundle.artPacks:
    if packName.len == 0 or pack.name == packName:
      if pack.hasEntry(path):
        return readFromZip(pack, path, maxBytes)
  raise newException(NiftyPackError, "Asset not found in mounted zips: " & assetRef)

proc listMountedPacks*(bundle: PackBundle): seq[string] =
  result.add(bundle.gameZip.name)
  for pack in bundle.artPacks:
    result.add(pack.name)

proc listAssetFiles*(bundle: PackBundle): seq[string] =
  ## Lists non-script files available across the game zip and mounted art packs.
  for path in bundle.gameZip.entries.keys:
    if not path.endsWith(".nifty") and path != "game.json":
      result.add("game:" & path)
  for pack in bundle.artPacks:
    for path in pack.entries.keys:
      result.add(pack.name & ":" & path)
  result.sort()

proc fingerprintPath(path: string, lines: var seq[string], ignoredFile = "", assetsOnly = false) =
  if dirExists(path):
    let ignored = if ignoredFile.len > 0: relativePath(ignoredFile, path) else: ""
    var files: seq[string]
    for rel in walkDirRec(path, relative = true):
      if assetsOnly and (rel.endsWith(".nifty") or rel == "game.json"):
        continue
      if rel.startsWith(".") or rel.endsWith(DirSep & ".DS_Store"):
        continue
      if ignored.len > 0 and cmpPaths(rel, ignored) == 0:
        continue
      files.add(path / rel)
    files.sort()
    for f in files:
      try:
        let info = getFileInfo(f)
        lines.add(f & "|" & $info.size & "|" & $info.lastWriteTime.toUnix() & "." & $info.lastWriteTime.nanosecond)
      except CatchableError:
        lines.add(f & "|missing")
  elif fileExists(path):
    try:
      let info = getFileInfo(path)
      lines.add(path & "|" & $info.size & "|" & $info.lastWriteTime.toUnix() & "." & $info.lastWriteTime.nanosecond)
    except CatchableError:
      lines.add(path & "|missing")
  else:
    lines.add(path & "|missing")

proc sourceFingerprint*(gamePath: string, artPackPaths: openArray[string] = [],
    ignoredFile = ""): string =
  ## Computes a deterministic size+mtime fingerprint of the game source (zip or
  ## directory) and all mounted art packs to detect live edits for hot reload.
  var lines: seq[string]
  fingerprintPath(gamePath, lines, ignoredFile)
  for packPath in artPackPaths:
    fingerprintPath(packPath, lines, ignoredFile)
  lines.join("\n")

proc assetFingerprint*(game: MountedZip, artPackPaths: openArray[string],
    ignoredFile = ""): string =
  ## Script-only ZIPs can be replaced without invalidating the scene. For
  ## archives with embedded art, conservatively treat a repack as an art edit.
  var lines: seq[string]
  if game.isDir:
    fingerprintPath(game.sourcePath, lines, ignoredFile, assetsOnly = true)
  else:
    for path in game.entries.keys:
      if path != "game.json" and not path.endsWith(".nifty"):
        fingerprintPath(game.sourcePath, lines)
        break
  for path in artPackPaths:
    fingerprintPath(path, lines, ignoredFile)
  lines.join("\n")

## Persistent compiler state for a single game. The provider only sees sources
## admitted by the pack loader, never filesystem or art-pack paths.
import std/[sets, strutils, tables]
import nifty/[hotreload, lexer, scripting]
import niftypack

export ReloadStats

type
  GameCompiler* = ref object
    hot: HotProgram
    store: MemoryFileStore
    reserved: HashSet[string]

proc program*(compiler: GameCompiler): Program = compiler.hot.program

proc sync*(compiler: GameCompiler, runtime: Runtime): bool =
  compiler.hot.syncRuntime(runtime)

proc install(compiler: GameCompiler, bundle: PackBundle, previous: PackBundle = nil) =
  for path, source in bundle.scripts:
    if path == bundle.manifest.initScript: continue
    if path in compiler.reserved:
      raise newException(ScriptError, "Reserved host module: " & path)
    if previous == nil or source != previous.scripts[path]:
      compiler.store.setFile(path, source)

proc newGameCompiler*(bundle: PackBundle, host: Host, limits: Limits,
    backend: ScriptBackend): GameCompiler =
  result = GameCompiler(store: newMemoryFileStore())
  result.reserved.incl "host.nifty"
  for name in host.hostModules.keys: result.reserved.incl name
  result.install(bundle)
  result.hot = initHotProgram(bundle.manifest.entry, result.store.provider(),
    host = host, limits = limits, backend = backend)

proc sameProject*(a, b: PackBundle): bool =
  # New files can shadow a previously resolved import even if its importer
  # didn't change. Re-resolve the project when the virtual namespace changes.
  if a.manifest != b.manifest or a.scripts.len != b.scripts.len: return false
  for path in a.scripts.keys:
    if path notin b.scripts: return false
  true

proc sameInitSources*(a, b: PackBundle): bool =
  # The legacy init script can import any other game module except main.
  for path, source in a.scripts:
    if path != a.manifest.entry and source != b.scripts[path]: return false
  true

proc shaderModule(source: string): bool =
  ## A dedicated shader module cannot change CPU definitions or setup code.
  var depth = 0
  var header = false
  for t in lexer.tokenize(source):
    case t.kind
    of IndentToken: inc depth
    of DedentToken: dec depth
    of NewlineToken: header = false
    of EofToken: break
    else:
      if depth == 0 and not header:
        if t.kind != IdentToken or t.text notin ["shader", "shaderlib"]: return false
        header = true
        result = true

proc onlyShaderEdits*(a, b: PackBundle): bool =
  ## Caller has already checked that the two packs have the same file list.
  for path, source in a.scripts:
    if source != b.scripts[path]:
      if not shaderModule(source) or not shaderModule(b.scripts[path]): return false
      result = true

proc refresh*(compiler: GameCompiler, previous, next: PackBundle): ReloadStats =
  compiler.install(next, previous)
  try:
    result = compiler.hot.checkForChanges()
  except CatchableError:
    # The hot program retains the last verified definitions. Restore the
    # provider too, including files that the next edit may revert verbatim.
    compiler.install(previous, next)
    raise

proc setupInputs*(bundle: PackBundle): Table[string, seq[string]] =
  ## Changing a helper reached by setupFrame can invalidate retained handles.
  ## Track that branch and the identifiers it references across game modules.
  ## Overloads and same-named helpers are grouped conservatively. Nifty itself
  ## owns all parsing, invalidation and compilation decisions.
  var routines: Table[string, seq[string]]
  var pending: seq[string]
  for path, source in bundle.scripts:
    if path == bundle.manifest.initScript: continue
    let tokens = tokenize(source)
    var depth = 0
    var name = ""
    var inThread, inSetup, inConst, skipElse: bool
    var lineStart = true
    for i, t in tokens:
      if t.kind == IndentToken: inc depth
      if t.kind == DedentToken: dec depth
      if t.kind in {IndentToken, DedentToken, NewlineToken, EofToken}:
        if name.len > 0 and not skipElse:
          routines[name].add($t.kind)
        if depth == 0 and (inConst or t.kind == DedentToken): name = ""
        lineStart = true
        continue
      if lineStart and depth == 0:
        name = ""
        inThread = t.text == "thread"
        inSetup = false
        skipElse = false
        inConst = t.text == "const"
        if inThread or inConst or t.text in ["func", "proc"]:
          let j = if inThread and tokens[i+1].kind == IntToken: i+2 else: i+1
          name = tokens[j].text
          routines.mgetOrPut(name, @[]).add(path)
          if inThread: pending.add(name)
      elif lineStart and depth == 1 and inThread:
        # Only skip the opposite arm of a direct "if setupFrame:".
        # Other control flow is included, so unfamiliar shapes rebuild safely.
        skipElse = inSetup and t.text in ["else", "elif"]
        inSetup = skipElse or (t.text == "if" and tokens[i+1].text == "setupFrame" and
          tokens[i+2].text == ":")
      lineStart = false
      if name.len > 0 and not skipElse:
        routines[name].add(t.text)
        # A property in setup can call a script-defined helper implicitly.
        # A component write such as rig.pose.x = v can reach both accessors.
        if t.kind == IdentToken and i > 0 and tokens[i-1].text == "." and
            tokens[i+1].text != "(":
          let suffix = t.text.capitalizeAscii()
          if tokens[i+1].text != "=": routines[name].add("get" & suffix)
          if tokens[i+1].text in ["=", "."]: routines[name].add("set" & suffix)
  while pending.len > 0:
    let name = pending.pop()
    if name in result or name notin routines: continue
    result[name] = routines[name]
    for word in result[name]:
      if word in routines and word notin result: pending.add(word)

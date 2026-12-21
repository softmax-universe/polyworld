## Connect named game passes to OpenGL once at setup and on shader edits.
import passapi, ../../niftypack
from nifty/glsltypes import nil

type
  Stages = array[glsltypes.ShaderStage, string]
  PassSlot* = tuple[name: string, program: ptr ShaderProgram]

proc find(sources: GameShaders, name: string): Stages =
  if sources == nil: return
  var id: int64
  for stage in sources.stages:
    if stage.name == name:
      if id != 0 and id != stage.id:
        raise newException(NiftyPackError, "Ambiguous Nifty shader " & name)
      result[stage.stage] = stage.source
      id = stage.id

proc linkPasses*(current: var GameShaders, next: GameShaders,
    passes: openArray[PassSlot], computePasses: openArray[PassSlot] = []) =
  ## Link every replacement first. A broken edit keeps all active programs.
  if current != nil and current == next: return
  var changes: seq[tuple[slot: ptr ShaderProgram, replacement: ShaderProgram]]
  try:
    for i in 0 ..< passes.len + computePasses.len:
      let isCompute = i >= passes.len
      let (name, slot) = if isCompute: computePasses[i - passes.len] else: passes[i]
      let stages = next.find(name)
      if slot[] != nil and stages == current.find(name): continue
      let vertex = stages[glsltypes.shaderVertex]
      let fragment = stages[glsltypes.shaderFragment]
      let compute = stages[glsltypes.shaderCompute]
      if (isCompute and compute.len == 0) or
          (not isCompute and (vertex.len == 0 or fragment.len == 0)):
        raise newException(NiftyPackError, "Missing Nifty shader stage for " & name)
      try:
        let program = if isCompute: newComputeProgram(compute)
          else: newProgram(vertex, fragment)
        changes.add (slot, program)
      except GpuError as e:
        raise newException(NiftyPackError, "Nifty shader " & name & ": " & e.msg)
  except CatchableError:
    for change in changes: change.replacement.destroy()
    raise
  for change in changes:
    change.slot[].destroy()
    change.slot[] = change.replacement
  current = next

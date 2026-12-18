## Authoring export of the same original procedural model used at runtime.
import std/os
import gltf
import ../critterforms

if paramCount()!=1:
  quit("Usage: export_critter <output.glb>",1)
critterFile().root.writeGLB(paramStr(1))

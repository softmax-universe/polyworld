## Export only the parts and two animations used by each Sanctum actor.
import gltf
import polyworld/chargen

let library = readManifest(ChargenLibrary)
for (name, asset, idle) in [("Vanguard Knight", "vanguard", "Idle_Loop"),
                            ("Purple Creep", "sentinel", "Sword_Idle")]:
  let model = readPresetCharacter(ChargenLibrary, library,
    library.namedPreset(name), [idle, "Jog_Fwd_Loop"])
  model.root.writeGLB("examples/nifty_sanctum/game/" & asset & ".glb")

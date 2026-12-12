## Team-color overrides for independently selectable character parts.
import parts

proc tintVanguardTeam*(preset: var Preset, rgb: array[3, float32]) =
  ## Tint only Vanguard's cape, plume and shield face, not armor or other parts.
  ## The per-slot materials are defined by the Vanguard part sidecars.
  for channel in rgb:
    if not (channel >= 0 and channel <= 1):
      raise newException(ChargenError, "Team RGB is outside zero to one.")
  for part in preset.parts.mitems:
    if (part.category == "Chest" and part.item == "Vanguard Knight body") or
        (part.category == "Headgear" and part.item == "Vanguard Knight helmet") or
        (part.category == "Left hand" and part.item == "Vanguard shield"):
      part.rgb = @[rgb[0], rgb[1], rgb[2]]

proc tintRangerTeam*(preset: var Preset, rgb: array[3, float32]) =
  ## Gives Ranger fabric a lighter team dye mixed with warm tan and cream.
  const
    Tan = [0.70'f, 0.59'f, 0.43'f]
    Cream = [0.96'f, 0.91'f, 0.81'f]
  var tint: array[3, float32]
  for i, channel in rgb:
    if not (channel >= 0 and channel <= 1):
      raise newException(ChargenError, "Team RGB is outside zero to one.")
    tint[i] = channel * 0.55'f + Tan[i] * 0.30'f + Cream[i] * 0.15'f
  for part in preset.parts.mitems:
    if (part.category == "Chest" and part.item == "Ranger tunic and cape") or
        (part.category == "Headgear" and part.item == "Ranger fitted hood"):
      part.rgb = @[tint[0], tint[1], tint[2]]

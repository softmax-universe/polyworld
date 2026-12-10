## Loads a modular character library with individually shippable assets.

import
  common,
  chargen/[brows, clothes, eyes, hairs, models, parts, presets]

export brows, clothes, eyes, hairs, models, parts, presets

const ChargenLibrary* = DataRoot & "/characters/chargen"

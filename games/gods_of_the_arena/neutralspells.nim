## Functional close-range neutral spell profiles, traced to archived 6.78c.
import neutralprofiles

type
  NeutralSpell* = enum NoNeutralSpell, GroundRupture, SeismicCrash
  NeutralSpellSpec* = object
    name*, reference*: string
    mana*, cost*, cooldownMs*, castPointMs*, castBackswingMs*, radius*, damage*: int32
    heroStunMs*, unitStunMs*, slowMs*, slowPercent*: int32
  NeutralCast* = object
    mana*, started*, release*, nextCast*, flashUntil*, recoverUntil*: int32

const NeutralSpellSpecs*: array[NeutralSpell, NeutralSpellSpec] = [
  NeutralSpellSpec(),
  NeutralSpellSpec(name:"Ground Rupture",reference:"Awrs",mana:200,cost:100,
    cooldownMs:20000,castPointMs:500,castBackswingMs:510,radius:250,damage:25,
    heroStunMs:2000,unitStunMs:3000),
  NeutralSpellSpec(name:"Seismic Crash",reference:"A0WZ",mana:300,cost:100,
    cooldownMs:12000,castPointMs:500,castBackswingMs:510,radius:300,damage:150,
    slowMs:3000,slowPercent:25)
]

proc neutralSpell*(kind:NeutralKind):NeutralSpell =
  case kind
  of HornColossus:GroundRupture
  of BrambleCrusher:SeismicCrash
  else:NoNeutralSpell

proc spellSpec*(spell:NeutralSpell):NeutralSpellSpec = NeutralSpellSpecs[spell]

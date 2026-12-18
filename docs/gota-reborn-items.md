# GotA Reborn shop

This table covers the 25 reference items in the GotA shop. The reference is the local
`DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
IDs are the values for `buyItem(id)` in replay version 170. Prices are the
total gold cost before credit for components. Movement speed is in reference
units per second. One GotA tile corresponds to 128 units.

| ID | DotA 6.78c | Object | GotA | Gold | Effect in GotA |
|---:|---|---|---|---:|---|
| 1 | Healing Salve | `I05F` | Dew Balm | 100 | Restores 400 HP over 10 seconds. Damage interrupts recovery. |
| 2 | Ring of Regeneration | `I04V` | Bud Band | 350 | +2 HP per second. |
| 3 | Void Stone | `I054` | Deepglass | 875 | +100% mana regeneration. |
| 4 | Ironwood Branch | `I04G` | Sun Sprig | 53 | +1 strength, +1 agility, +1 intellect. |
| 5 | Chainmail | `I047` | Copperweave | 550 | +5 armor. |
| 6 | Plate Mail | `I04Q` | Glacier Shell | 1400 | +10 armor. |
| 7 | Gloves of Haste | `I02P` | Spark Grip | 500 | +15 attack speed. |
| 8 | Boots of Speed | `I02O` | Gale Spurs | 450 | +50 movement speed. |
| 9 | Vitality Booster | `I053` | Heartfruit | 1100 | +250 HP. |
| 10 | Energy Booster | `I04B` | Moonwell Urn | 1000 | +250 mana. |
| 11 | Blades of Attack | `I045` | Twin Fangs | 450 | +9 attack damage. |
| 12 | Robe of the Magi | `I04W` | Inkwing | 450 | +6 intellect. |
| 13 | Belt of Giant Strength | `I043` | Ember Sash | 450 | +6 strength. |
| 14 | Boots of Elvenskin | `I02R` | Leafstep | 450 | +6 agility. |
| 15 | Ring of Health | `I04T` | Orchard Seal | 875 | +5 HP per second. |
| 16 | Helm of Iron Will | `I04E` | Briar Crown | 950 | +5 armor and +3 HP per second. |
| 17 | Perseverance | `I062` | Everflame | 1750 | +10 attack damage, +5 HP per second and +125% mana regeneration. Combines Orchard Seal and Deepglass. |
| 18 | Demon Edge | `I049` | Rift Cleaver | 2400 | +46 attack damage. |
| 19 | Hyperstone | `I04F` | Frenzy Wheel | 2100 | +55 attack speed. |
| 20 | Power Treads | `I05Y/I05Z/I02T` | Prism Striders | 1400 | +55 movement speed, +30 attack speed and +8 to one attribute. Use to cycle strength, intellect and agility. Combines Gale Spurs, Spark Grip and one of Ember Sash, Inkwing or Leafstep. |
| 21 | Scroll of Town Portal | `I05I` | Hearth Map | 135 | Travel home or to an allied tower. Costs 75 mana. Channels for at least 3 seconds and has a 65-second cooldown. |
| 22 | Clarity Potion | `I05D` | Mist Phial | 50 | Restores 100 mana over 30 seconds. Damage interrupts recovery. |
| 23 | Point Booster | `I04R` | Dawn Vessel | 1200 | +200 HP and +150 mana. |
| 24 | Arcane Boots | `I0MI` | Tidewalkers | 1450 | +60 movement speed and +250 mana. Spend 25 mana to restore 135 mana to yourself and allies within 4.88 tiles. Recharges in 55 seconds. Combines Gale Spurs and Moonwell Urn. |
| 25 | Soul Booster | `I091` | Star Crucible | 3300 | +450 HP, +400 mana, +4 HP per second and +100% mana regeneration. Combines Dawn Vessel, Moonwell Urn and Heartfruit. |

## Reborn utility items

The merge keeps two wards, the flask and a spell-immunity item from Reborn.
Veil Pearl takes the role of Abyssal Pearl. The original components were
retired, so buying it directly credits Copperweave and Inkwing. The two parts
can be held together without forcing a conversion.

| ID | GotA | Gold | Effect |
|---:|---|---:|---|
| 26 | Watch Ward | 150 | Place a vision ward at your feet for six minutes. |
| 27 | Reveal Ward | 200 | Place a detection ward for three minutes. Approach a revealed ward to remove it. |
| 28 | River Flask | 600 | Store and release a river rune or drink a charge for 135 HP and 70 mana over three seconds. Refills at spawn. |
| 29 | Veil Pearl | 1000 | +28 attack damage. Use for five seconds of spell immunity with an 80-second cooldown. Buy directly for credit on Copperweave and Inkwing. |

## Reference checks

- Traced normal shop entries from the unit shop lists and the script's
  `F90` registrations to the inventory objects in `ItemData`. Checked the
  ability lists against `AbilityData` and level-one modifications. Read the
  normal recipe scan (`Y90` through `YE0`) for the four upgrades and their
  components. Special-mode prices and extra starting resources are excluded.
- `AIpr` and `AIpl` give the two recovery totals and durations. The self-use
  path also goes through `ZVO` and `A1WA`. No added cooldown appears in those
  item records. The exact inherited Warcraft target and damage filters
  remain unresolved.
- `VOO` cycles strength → intellect → agility → strength. The inventory
  check permits one pair. `MoveSpeedBonusesStack=0` governs boots.
  `UnitBalance` identifies agility as the primary attribute for both
  `Ewar` and `Huth`, including for item damage before their full kit ports.
- `A0K7` supplies the cost and cooldown. The script (`ZNO`, `ZMO`, `ZLO`)
  grants 135 mana in a 625-unit search radius (600 plus 25), including
  the caster. A caster with 25 mana ends at 135 given sufficient capacity.
- `A1R5` and the `DVO`, `DZO`, `E1O` paths govern travel. Count allied
  tower casts within 1,100 units in the preceding 25 seconds. Zero through
  four prior casts give 3, 5, 6, 7 and 8 seconds. Home travel is exempt.
  The mana, charge and cooldown are spent at channel start.

## GotA implementation choices

- Heroes start with 603 gold and earn one gold every 800 ms. The keep
  delivers immediately and the courier handles remote orders. Components
  are consumed at checkout, and the courier carries the finished item.
  Six slots, stacks of eight and half-price resale remain.
  The three historical tournament policies Co-gas, Khors and Lane Sustain
  retain their published strategies and may try obsolete purchases or uses.
- A final part combines automatically even in a full inventory. Clicking an
  upgrade buys missing parts at their combined cost. Prism Striders inherit
  the purchased attribute component or default to strength. Switching
  preserves the remaining fraction of each resource, rounded down with
  a one-HP minimum for a living hero.
- Durations round up to 30 ms ticks. Recovery can target the caster or
  another allied hero within three tiles. Damage cancels recovery.
  Another dose of the same type refreshes it. Health and mana can recover
  together. Tidewalkers affect living allied heroes, the mana users in GotA.
- Hearth Map uses the generated terrain, walkable landing points within
  525 units of a friendly tower and the home spawn. Roots and stuns
  interrupt travel. Warcraft-specific building and terrain offsets are
  outside the port.
- Old numeric IDs changed meaning. Replays use a new version so an old
  purchase cannot silently select a different item. Original icons and
  generation prompts are in `polyworld_art/items/reborn_shop_provenance.md`.

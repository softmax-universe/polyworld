# Five distinct GotA Reborn character assemblies

Iron Guardian, Venom Archer, Stormcaller, Frost Warden and Hexcaster now use
their own existing-part presets and matching rendered portraits. They replace
the shared Vanguard/Ranger/Arcanist/Warlock placeholders. This is a visual
change to the existing fifteen-hero roster, with no new hero IDs, stats, spell
rules, equipment bonuses or replay version.

The art is in `polyworld_art` branch `gota-reborn-kitbash`, commit `ccdc444`.
Recipes and provenance are in
`characters/chargen/source/gota/reborn_kitbash/README.md`. No new geometry,
external reference assets or generated concept paintings were used. Existing
rigged clothing, weapons, face parts, palettes and Quaternius clips are reused.
All original presets are preserved unchanged; five new presets are appended.

| Hero | Visual identity | Visible triangles |
| --- | --- | --- |
| Iron Guardian | Spiked plate, dark cape, gold crest and a single axe | 18,264 |
| Venom Archer | Green hood, dark harness, angular leggings and bow/quiver | 19,092 |
| Stormcaller | White hair/beard, gold laurel, violet robe and lightning props | 17,171 |
| Frost Warden | White hair, circlet, blue/ivory robe and crystal staff/orb | 19,142 |
| Hexcaster | Purple pointed hat, burgundy robes, branch staff and green soul | 18,350 |

`HeroPresets` and `HeroPortraitPaths` bind these names and portraits in both
native rendering and browser asset declarations. Existing equipment is bound
to the original skeleton, retaining normal animation and weapon attachments.
The existing character fixture now recognizes staffs as melee weapons, so it
also validates Grove Sentinel's previously ported staff instead of expecting
a sword/axe/dagger only.

Standalone review exports use the same runtime assemblies:

```
nim c -r games/gods_of_the_arena/tools/export_kitbash_heroes.nim <chargen-library> <output-directory>
```

The exporter omits hidden mesh parts, retains skeleton and clips, writes each
GLB, reloads it and checks every hero animation's duration. Exports and render
sheets remain local review artifacts, not additional runtime assets.

Validation passed: all fifteen hero and five neutral character assemblies,
grounding/height, idle/walk/attack/death/spell poses and weapon-tip animation;
native picker rendering with ready/selected/waiting state checks; five exported
GLB reloads and animation checks; art SHA-256/size records, portrait dimensions,
original-preset preservation and Git LFS integrity. All five assemblies are
below 20,000 visible triangles. Front/back/walk evidence was rendered and reviewed.
The broad art inventory validator still reports the same pre-existing unrelated
unregistered icon/music paths; the gap set is unchanged from the art baseline.

Integration is on the isolated `gota-hero-kitbash` branch, based on the grouped
picker branch. The main worktree's concurrent item merge is left untouched.

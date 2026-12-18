#!/usr/bin/env python3
"""Audit compiled GotA hero stats against the ignored, hash-pinned 6.78c map.

Run from any directory. Reads only the explicit project reference directory;
never downloads or commits source files. Native ability inheritance and scripted
mechanics still require the per-hero source traces and functional tests.
"""
import configparser
import hashlib
import re
import json
from decimal import Decimal
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[3]
REFERENCE = ROOT / 'tmp/dota-6.78c'
SHA256 = 'ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087'
# Stable GotA class order; reference identifiers are research metadata only.
HEROES = [('H001', 'Sven'), ('Nbrn', 'Drow Ranger'), ('H004', 'Lina'),
          ('Harf', 'Omniknight'), ('Ewar', 'Phantom Assassin'), ('Udea', 'Abaddon'),
          ('Usyl', 'Sniper'), ('Ulic', 'Lich'), ('N01W', 'Dazzle'), ('Huth', 'Ursa'),
          ('Opgh', 'Axe'), ('EC77', 'Viper'), ('Hmbr', 'Zeus'),
          ('Hjai', 'Crystal Maiden'), ('UC18', 'Lion')]
REFERENCE_SPELLS = """Storm Bolt|Great Cleave|Warcry|God's Strength|Frost Arrows|Silence|
Precision Aura|Marksmanship|Dragon Slave|Light Strike Array|Fiery Soul|Laguna Blade|
Purification|Repel|Degen Aura|Guardian Angel|Stifling Dagger|Phantom Strike|Blur|
Coup de Grace|Mist Coil|Aphotic Shield|Curse of Avernus|Borrowed Time|Shrapnel|
Headshot|Take Aim|Assassinate|Frost Nova|Frost Armor|Dark Ritual|Chain Frost|
Poison Touch|Shallow Grave|Shadow Wave|Weave|Earthshock|Overpower|Fury Swipes|Enrage|
Berserker's Call|Battle Hunger|Counter Helix|Culling Blade|Poison Attack|Nethertoxin|
Corrosive Skin|Viper Strike|Arc Lightning|Lightning Bolt|Static Field|Thundergod's Wrath|
Crystal Nova|Frostbite|Brilliance Aura|Freezing Field|Impale|Voodoo|Mana Drain|Finger of Death"""


def normalized(name):
    return re.sub(r'[^a-z0-9]', '', name.casefold())


DUMP = '''import std/json
import ../../games/gods_of_the_arena/content
var rows=newJArray()
for hero in HeroClass:
  let s=hero.heroSpec
  var row= %*{"id":hero.ord,"name":s.name,"reference":s.reference,
    "move":s.baseMovePerTick,"range":s.attackRange,
    "hp1":hero.heroMaxHp(1),"hp25":hero.heroMaxHp(25),
    "mana1":hero.heroMaxMana(1),"mana25":hero.heroMaxMana(25)}
  row["abilities"]=newJArray()
  for slot in HeroAbilitySlot:
    let ability=hero.heroAbility(slot)
    var gates=newJArray()
    for rank in 1'i32 .. (if slot==UltimateAbility:3'i32 else:4'i32):
      gates.add %slot.abilityRequiredLevel(rank)
    row["abilities"].add %*{"name":ability.abilitySpec(1).name,"gates":gates}
  rows.add row
echo $rows
'''


def scaled(value, scale=100):
    return int(Decimal(str(value)) * scale)


def audit():
    archive = REFERENCE / 'DotA v6.78c.w3x'
    if hashlib.sha256(archive.read_bytes()).hexdigest() != SHA256:
        raise ValueError('Reference archive SHA-256 mismatch')
    scratch = ROOT / 'tmp/gota-hero-audit'
    scratch.mkdir(parents=True, exist_ok=True)
    source = scratch / 'dump.nim'
    source.write_text(DUMP)
    try:
        result = subprocess.run(['nim', 'c', '-r', '--hints:off', '-d:headless',
                                 '-o:' + str(scratch / 'dump'),
                                 '--nimcache:' + str(scratch / 'nimcache'), str(source)],
                                cwd=ROOT, text=True, capture_output=True, check=True)
    except subprocess.CalledProcessError as error:
        raise RuntimeError(error.stderr.strip() or error.stdout.strip()) from error
    rows = json.loads(result.stdout)
    def table(name, key):
        return {r[key]: r for r in json.loads(
            (REFERENCE / 'extracted/Units' / (name + '.json')).read_text())}
    balance = table('UnitBalance', 'unitBalanceID')
    weapons = table('UnitWeapons', 'unitWeapID')
    data = table('UnitData', 'unitID')
    misc = configparser.ConfigParser(strict=False)
    misc.read(REFERENCE / 'extracted/war3mapMisc.txt')
    hp_bonus = Decimal(misc['Misc']['StrHitPointBonus'])
    mana_bonus = Decimal(misc['Misc']['IntManaBonus'])
    errors = []
    checks = 0
    def equal(name, field, got, expected):
        nonlocal checks
        checks += 1
        if got != expected:
            errors.append(f'{name}: {field}: GotA {got!r}, map {expected!r}')
    equal('Roster', 'count', len(rows), len(HEROES))
    names = []
    forbidden = {normalized(n.strip()) for n in REFERENCE_SPELLS.split('|')}
    reference_names = {normalized(n) for _, n in HEROES}
    for row, (raw, original) in zip(rows, HEROES):
        name = row['name']
        b, w, d = balance[raw], weapons[raw], data[raw]
        r = row['reference']
        equal(name, 'reference enabled', r['enabled'], True)
        equal(name, 'distinct name', normalized(name) in reference_names, False)
        equal(name, 'primary', r['primary'], {'STR': 'StrengthAttribute',
              'AGI': 'AgilityAttribute', 'INT': 'IntellectAttribute'}[b['Primary']])
        for field, key in [('strength', 'STR'), ('agility', 'AGI'),
                           ('intelligence', 'INT'), ('strengthGrowth', 'STRplus'),
                           ('agilityGrowth', 'AGIplus'), ('intelligenceGrowth', 'INTplus')]:
            equal(name, field, r[field], scaled(b[key]))
        for field, key in [('daySight', 'sight'), ('nightSight', 'nsight')]:
            equal(name, field, r[field], b[key])
        equal(name, 'movement per 30ms', row['move'],
              (b['spd'] * 60000 * 30 + 64000) // 128000)
        equal(name, 'attack range', row['range'], w['rangeN1'] * 60000 // 128)
        for field, key in [('baseDamage', 'dmgplus1'), ('damageSides', 'sides1')]:
            equal(name, field, r[field], w[key])
        equal(name, 'attack dice', r['damageDice'] or 1, w['dice1'])
        equal(name, 'base attack ms', r['baseAttackMilliseconds'], scaled(w['cool1'], 1000))
        equal(name, 'attack point ms', r['attackPointMilliseconds'], scaled(w['dmgpt1'], 1000))
        equal(name, 'turn rate', r['turnRateHundredths'], scaled(d['turnRate']))
        equal(name, 'base HP regen', r['baseHealthRegenHundredths'] or 25, scaled(b['regenHP']))
        for level in [1, 25]:
            strength = (scaled(b['STR']) + scaled(b['STRplus']) * (level - 1)) // 100
            intellect = (scaled(b['INT']) + scaled(b['INTplus']) * (level - 1)) // 100
            equal(name, f'HP level {level}', row[f'hp{level}'], int(b['HP'] + strength * hp_bonus))
            equal(name, f'mana level {level}', row[f'mana{level}'], int(intellect * mana_bonus))
        for slot, ability in enumerate(row['abilities']):
            equal(name, f'slot {slot} gates', ability['gates'],
                  [6, 11, 16] if slot == 3 else [1, 3, 5, 7])
            equal(name, f'slot {slot} distinct name', normalized(ability['name']) in forbidden, False)
            names.append(normalized(ability['name']))
    equal('Roster', 'distinct ability names', len(set(names)), 60)
    if errors:
        raise ValueError('\n'.join(errors))
    print(f'Passed {checks} source/stat/name/unlock checks for 15 heroes / 60 abilities.')
    print('Scope: compiled core stats and gates vs extracted SLK records; not scripted/native mechanics parity.')
    print('| DotA reference | GotA hero | HP 1 / 25 | Mana 1 / 25 | Q · W · E · R |')
    print('| --- | --- | --- | --- | --- |')
    for row, (_, original) in zip(rows, HEROES):
        spells = ' · '.join(a['name'] for a in row['abilities'])
        print(f"| {original} | {row['name']} | {row['hp1']} / {row['hp25']} | "
              f"{row['mana1']} / {row['mana25']} | {spells} |")


if __name__ == '__main__':
    audit()

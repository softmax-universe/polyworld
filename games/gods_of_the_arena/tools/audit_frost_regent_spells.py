#!/usr/bin/env python3
"""Compare compiled Frost Regent spell fields with the ignored 6.78c records.

This supplements audit_hero_sources.py and the functional spell tests. It does
not prove scripted/native runtime parity or authenticate every extracted file.
"""
import hashlib
import json
from decimal import Decimal, ROUND_CEILING
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[3]
REFERENCE = ROOT / 'tmp/dota-6.78c'
SHA256 = 'ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087'
CARRIERS = ['A07F', 'A08R', 'A053', 'A05T']
NORMAL_RANKS = [4, 4, 4, 3]
DUMP = '''import std/json
import ../../games/gods_of_the_arena/content
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=FrostRegent.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    ranks.add %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,
      "level":ability.abilityRequiredLevel(rank)}
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_reference(unit_id='Ulic'):
    if hashlib.sha256((REFERENCE / 'DotA v6.78c.w3x').read_bytes()).hexdigest() != SHA256:
        raise ValueError('Reference archive SHA-256 mismatch')
    extracted = REFERENCE / 'extracted'
    abilities = {row['alias']: row for row in json.loads(
        (extracted / 'Units/AbilityData.json').read_text())}
    modifications = json.loads((extracted / 'ability-modifications.json').read_text())
    weapon = next(row for row in json.loads(
        (extracted / 'Units/UnitWeapons.json').read_text()) if row['unitWeapID'] == unit_id)
    return abilities, modifications, weapon


def ticks(seconds):
    return int((Decimal(str(seconds)) * 1000 / 30).to_integral_value(rounding=ROUND_CEILING))


def validate(compiled, abilities, modifications, weapon):
    checks = 0
    errors = []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), len(CARRIERS))
    # These records currently have no normal-rank binary overrides. Stop rather
    # than silently relying on the SLK if future inspection inputs add any.
    for alias, maximum in zip(CARRIERS + ['A091'], NORMAL_RANKS + [3]):
        normal = [m for m in modifications.get(alias, {}).get('mods', [])
                  if m['level'] <= maximum]
        equal(f'{alias} unsupported normal overrides', normal, [])
    if errors:
        raise ValueError('\n'.join(errors))
    for slot, (alias, maximum) in enumerate(zip(CARRIERS, NORMAL_RANKS)):
        source = abilities[alias]
        ranks = compiled[slot]['ranks']
        equal(f'{alias} normal rank count', len(ranks), source['levels'])
        if len(ranks) != maximum:
            errors.append(f'{alias}: expected {maximum} compiled normal ranks')
            continue
        for rank, actual in enumerate(ranks, 1):
            label = f'{compiled[slot]["name"]} rank {rank}'
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            distance = Decimal(str(source[f'Rng{rank}'])) * 60000 / 128
            equal(label + ' range', actual['range'], int(distance))
            cast = Decimal(str(weapon['castpt'])) + Decimal(str(source.get(f'Cast{rank}', 0)))
            equal(label + ' cast point', actual['cast'], ticks(cast))
            skip = source.get('levelSkip', 0) or 2
            equal(label + ' level gate', actual['level'], source['reqLevel'] + (rank - 1) * skip)
            if slot == 0:
                # Native Frost Nova adds selected-target damage to area damage.
                equal(label + ' selected damage', actual['damage'],
                      source[f'DataA{rank}'] + source[f'DataB{rank}'])
            elif slot == 3:
                equal(label + ' bounce damage', actual['damage'],
                      abilities['A091'][f'DataB{rank}'])
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_reference()
    scratch = ROOT / 'tmp/gota-frost-regent-audit'
    scratch.mkdir(parents=True, exist_ok=True)
    source = scratch / 'dump.nim'
    source.write_text(DUMP)
    run = subprocess.run(['nim', 'c', '-r', '--hints:off', '-d:headless',
                          '-o:' + str(scratch / 'dump'),
                          '--nimcache:' + str(scratch / 'nimcache'), str(source)],
                         cwd=ROOT, text=True, capture_output=True)
    if run.returncode:
        raise RuntimeError(run.stderr.strip() or run.stdout.strip())
    compiled = json.loads(run.stdout)
    (scratch / 'compiled.json').write_text(json.dumps(compiled, indent=2) + '\n')
    count = validate(compiled, *reference)
    print(f'Passed {count} Frost Regent spell-object checks across all 15 normal ranks.')
    print('Scope: mana, cooldown, range, cast point, gates, selected Q damage and R helper damage.')
    print('Scripted effects, native inheritance and extract provenance still require the port notes/tests.')


if __name__ == '__main__':
    audit()

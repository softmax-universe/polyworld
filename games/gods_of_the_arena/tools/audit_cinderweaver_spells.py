#!/usr/bin/env python3
"""Audit normal Cinderweaver spell fields and passive helpers against 6.78c.

Uses the shared hash-pinned reference loader and tick conversion from the
Frost Regent auditor. Script/native runtime parity remains separately tested.
"""
import json
from decimal import Decimal
import subprocess

from audit_frost_regent_spells import ROOT, load_reference, ticks

CARRIERS = ['A01F', 'A027', 'A18X', 'A01P']
NORMAL_RANKS = [4, 4, 4, 3]
HELPERS = [['A18Y', 'A18Z', 'A19J'], ['A19I', 'A19H', 'A19G'],
           ['A19K', 'A19E', 'A19D'], ['A19L', 'A196', 'A195']]
DUMP = '''import std/json
import ../../games/gods_of_the_arena/content
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=Arcanist.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    ranks.add %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,
      "level":ability.abilityRequiredLevel(rank),"delay":s.effectDelayTicks,
      "stun":s.controlTicks,"cap":s.maxTotalDamage,"duration":s.durationTicks,
      "attackSpeed":s.bonusPercent,"movement":s.movePercent,"passive":s.passive}
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def validate(compiled, abilities, modifications, weapon):
    checks = 0
    errors = []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), len(CARRIERS))
    records = list(zip(CARRIERS, NORMAL_RANKS))
    records += [(alias, 1) for group in HELPERS for alias in group]
    for alias, maximum in records:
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
            skip = source.get('levelSkip', 0) or 2
            equal(label + ' level gate', actual['level'], source['reqLevel'] + (rank - 1) * skip)
            if slot == 2:
                equal(label + ' passive', actual['passive'], True)
                for stacks, helper_id in enumerate(HELPERS[rank - 1], 1):
                    helper = abilities[helper_id]
                    equal(helper_id + ' attack speed', actual['attackSpeed'] * stacks,
                          Decimal(str(helper['DataA1'])) * 100)
                    equal(helper_id + ' movement', actual['movement'] * stacks,
                          Decimal(str(helper['DataB1'])) * 100)
                    equal(helper_id + ' duration', actual['duration'], ticks(helper['HeroDur1']))
                continue
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' range', actual['range'],
                  int(Decimal(str(source[f'Rng{rank}'])) * 60000 / 128))
            cast = Decimal(str(weapon['castpt'])) + Decimal(str(source.get(f'Cast{rank}', 0)))
            equal(label + ' cast point', actual['cast'], ticks(cast))
            equal(label + ' damage', actual['damage'], source[f'DataA{rank}'])
            if slot == 0:
                equal(label + ' nominal wave cap', actual['cap'], source[f'DataB{rank}'])
            elif slot == 1:
                equal(label + ' eruption delay', actual['delay'], ticks(source[f'DataC{rank}']))
                equal(label + ' stun', actual['stun'], ticks(source[f'HeroDur{rank}']))
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_reference('H004')
    scratch = ROOT / 'tmp/gota-cinderweaver-audit'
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
    print(f'Passed {count} Cinderweaver spell-object/helper checks across all 15 normal ranks.')
    print('Scope: active mana/cooldown/range/cast/damage, wave cap, delayed stun, gates and 12 passive helpers.')
    print('Script/native ordering, geometry, stacking and extract provenance still require the port notes/tests.')


if __name__ == '__main__':
    audit()

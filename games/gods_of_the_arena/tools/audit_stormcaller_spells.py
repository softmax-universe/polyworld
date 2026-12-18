#!/usr/bin/env python3
"""Audit Stormcaller helper overrides and selected live passive values."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A020', 'A0JC', 'A0N5', 'A29G']
MAXIMUMS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/metrics
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=Stormcaller.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"extra":s.extraTargets,
      "controlTicks":s.controlTicks,"bonus":s.bonusPercent,"passive":s.passive,
      "level":ability.abilityRequiredLevel(rank)}
    if slot==PassiveAbility:
      var samples=newJArray()
      for hp in [60'i32,59,20,1]:
        for remainder in [0'i32,1,5000]:
          let h=Hero(id:100,class:Stormcaller,team:RedTeam,level:25,hp:1000,maxHp:1000)
          h.abilityLevels[slot]=rank
          let w=World(heroes: @[h],stats:newCombatStats(1),footmen: @[
            Footman(id:1000,team:BlueTeam,hp:hp,damageRemainder:remainder,state:Marching)])
          var spell=SpellCast(ability:CircuitSurge,heroId:100,targetId:1000,level:1)
          let before=int64(hp)*10000-remainder
          w.releaseStormSpell(spell)
          let after=int64(w.footmen[0].hp)*10000-w.footmen[0].damageRemainder
          samples.add %*{"hp":hp,"remainder":remainder,"damage":before-after}
      data["samples"]=samples
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Hmbr')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(name, pattern):
        body = re.search(r'^function ' + name + r' takes .*?^endfunction$', script, re.M | re.S)
        matches = re.findall(pattern, body.group(), re.M) if body else []
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    base, step, raw = capture('MA3', r'^local real MC3=([\d.]+)\+([\d.]+)\*GetUnitAbilityLevel\(GetTriggerUnit\(\),\((\d+)\)\)$')
    if int(raw).to_bytes(4, 'big').decode() != 'A0N5':
        raise ValueError('Passive carrier linkage changed')
    radius = capture('ME3', r'^call GroupEnumUnitsInRange\(CM1,x,y,(\d+),MY1\)$')
    offset = capture('M73', r'^set DII=GetUnitAbilityLevel\(GetTriggerUnit\(\),1093810503\)\+(\d+)$')
    return (*reference, {'base': Decimal(base), 'step': Decimal(step),
                         'radius': int(radius), 'offset': int(offset)})


def effective(abilities, modifications, field, level):
    raw = {'DataA': 'Ocl1', 'DataB': 'Ocl2'}[field]
    mods = [m for m in modifications.get('A05S', {}).get('mods', [])
            if m['field'] == raw and m['level'] == level]
    if len(mods) > 1:
        raise ValueError(f'Ambiguous A05S {field} level {level} overrides')
    if mods:
        return mods[0]['value']
    key = f'{field}{level}'
    if key not in abilities['A05S']:
        raise ValueError(f'Missing A05S {field} level {level}')
    return abilities['A05S'][key]


def validate(compiled, abilities, modifications, weapon, script):
    checks, errors = 0, []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + ['A1FM'], MAXIMUMS + [4]):
        normal = [m for m in modifications.get(alias, {}).get('mods', []) if m['level'] <= maximum]
        equal(alias + ' unsupported normal overrides', normal, [])
    unknown = [m for m in modifications.get('A05S', {}).get('mods', [])
        if m['level'] <= 7 and m['field'] not in {'Ocl1', 'Ocl2', 'aran', 'amcs', 'acdn'}]
    equal('A05S unsupported normal helper overrides', unknown, [])
    if errors:
        raise ValueError('\n'.join(errors))
    for slot, (alias, maximum) in enumerate(zip(CARRIERS, MAXIMUMS)):
        source = abilities[alias]
        ranks = compiled[slot]['ranks']
        equal(alias + ' ranks', len(ranks), source['levels'])
        if len(ranks) != maximum:
            errors.append(f'{alias}: expected {maximum} compiled ranks')
            continue
        for rank, actual in enumerate(ranks, 1):
            label = f'{compiled[slot]["name"]} rank {rank}'
            equal(label + ' gate', actual['level'], source['reqLevel'] + (rank - 1) * (source.get('levelSkip', 0) or 2))
            equal(label + ' passive', actual['passive'], slot == 2)
            if slot == 2:
                percent = script['base'] + script['step'] * rank
                equal(label + ' percent', actual['bonus'], percent * 100)
                equal(label + ' radius', actual['range'], script['radius'] * 60000 // 128)
                samples = actual['samples']
                equal(label + ' sample coverage', [(s['hp'], s['remainder']) for s in samples],
                      [(hp, rem) for hp in [60, 59, 20, 1] for rem in [0, 1, 5000]])
                for sample in samples:
                    life = Decimal(sample['hp'] * 10000 - sample['remainder'])
                    equal(f'{label} life {life} live pulse', sample['damage'], int(life * percent))
                continue
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' cast', actual['cast'], ticks(weapon['castpt']))
            if slot in (0, 1):
                equal(label + ' range', actual['range'], source[f'Rng{rank}'] * 60000 // 128)
            if slot == 0:
                helper = abilities['A1FM']
                equal(label + ' damage', actual['damage'], helper[f'DataA{rank}'])
                equal(label + ' total targets', actual['extra'] + 1, helper[f'DataB{rank}'])
            else:
                level = rank if slot == 1 else rank + script['offset']
                equal(label + ' helper damage', actual['damage'], effective(abilities, modifications, 'DataA', level))
                equal(label + ' helper target count', effective(abilities, modifications, 'DataB', level), 1)
                if slot == 1:
                    equal(label + ' carrier stun', actual['controlTicks'], ticks(source[f'HeroDur{rank}']))
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-stormcaller-audit'
    scratch.mkdir(parents=True, exist_ok=True)
    source = scratch / 'dump.nim'
    source.write_text(DUMP)
    run = subprocess.run(['nim', 'c', '-r', '--hints:off', '-d:headless',
        '-o:' + str(scratch / 'dump'), '--nimcache:' + str(scratch / 'nimcache'), str(source)],
        cwd=ROOT, text=True, capture_output=True)
    if run.returncode:
        raise RuntimeError(run.stderr.strip() or run.stdout.strip())
    compiled = json.loads(run.stdout)
    (scratch / 'compiled.json').write_text(json.dumps(compiled, indent=2) + '\n')
    count = validate(compiled, *reference)
    print(f'Passed {count} Stormcaller object/helper/script/live-pulse checks across all 15 normal ranks.')
    print('Scope: costs, gates, helper damage/targets, carrier stun and 48 fractional-life passive samples.')
    print('Native chain timing/selection, full script/event execution and extraction provenance remain separate.')


if __name__ == '__main__':
    audit()

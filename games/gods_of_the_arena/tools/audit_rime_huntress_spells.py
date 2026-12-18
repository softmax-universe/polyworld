#!/usr/bin/env python3
"""Check Rime Huntress's normal fields and effective hidden aura tables."""
import json
from decimal import Decimal
import re
import subprocess

from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A026', 'A0QB', 'A029', 'A0VC']
NORMAL_RANKS = [4, 4, 4, 3]
HELPERS = ['A2NY', 'A2O3']
FIELDS = {'DataA': 'Ear1', 'DataD': 'Ear4', 'Area': 'aare'}
DUMP = '''import std/json
import polyworld/metrics
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=Ranger.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"level":ability.abilityRequiredLevel(rank),
      "duration":s.durationTicks,"control": $s.control,"controlTicks":s.controlTicks,
      "radius":s.area.radius,"slow":s.slowPercent,"bonus":s.bonusPercent,
      "agility":s.agilityBonus,"passive":s.passive,"toggle":s.toggle,"autocast":s.autocast}
    if slot==PassiveAbility:
      let h=Hero(id:100,class:Ranger,team:RedTeam,level:1,hp:1000,maxHp:1000,
        mana:1000,maxMana:1000,state:Marching)
      h.abilityLevels[slot]=rank
      let w=World(phase:Playing,heroes: @[h],stats:newCombatStats(1))
      var samples=newJArray()
      for agility in 1'i32 .. 600:
        h.ranger.bonusAgility=agility-Ranger.heroAgility(1) div 100
        doAssert w.applyCastTarget(h.id,slot.ord.int32,h.id)
        samples.add %*{"agility":agility,"damage":h.ranger.auraOutput}
      data["samples"]=samples
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def effective(abilities, modifications, alias, stem, rank):
    """Resolve only known aura numerical overrides and repeated SLK tails."""
    overrides = [m for m in modifications.get(alias, {}).get('mods', [])
                 if m['level'] == rank and m['field'] == FIELDS[stem]]
    if len(overrides) > 1:
        raise ValueError(f'Ambiguous {alias} rank {rank} {stem} overrides')
    if overrides:
        return overrides[0]['value']
    cells = [(int(key[len(stem):]), value) for key, value in abilities[alias].items()
             if key.startswith(stem) and key[len(stem):].isdigit()
             and int(key[len(stem):]) <= rank]
    if not cells:
        raise ValueError(f'Missing {alias} {stem} value at rank {rank}')
    return max(cells, key=lambda item: item[0])[1]


def load_inputs():
    reference = load_reference('Nbrn')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(name, pattern):
        body = re.search(r'^function ' + name + r' takes .*?^endfunction$', script,
                         flags=re.M | re.S)
        if not body:
            raise ValueError(f'Missing reference function {name}')
        matches = re.findall(pattern, body.group(), flags=re.M)
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    base, growth = capture('JI5', r'^local real J15=DD3\*\(([\d.]+)\+([\d.]+)\*LUI\)$')
    divisor, rounding = capture('JI5', r'^local integer LD2=R2I\(J15/([\d.]+)\+([\d.]+)\)$')
    radius = capture('YQ5', r'^call GroupEnumUnitsInRange\(g,GetUnitX\(MUI\),GetUnitY\(MUI\),(\d+)\+(\d+),Condition\(function I91\)\)$')
    return (*reference, {'base': Decimal(base), 'growth': Decimal(growth),
                         'divisor': Decimal(divisor), 'rounding': Decimal(rounding),
                         'radius': sum(map(int, radius))})


def validate(compiled, abilities, modifications, weapon, script):
    checks = 0
    errors = []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + ['A2NX'], NORMAL_RANKS + [3]):
        normal = [m for m in modifications.get(alias, {}).get('mods', []) if m['level'] <= maximum]
        equal(f'{alias} unsupported normal overrides', normal, [])
    for alias in HELPERS:
        equal(alias + ' helper levels', abilities[alias]['levels'], 46)
        unknown = [m for m in modifications.get(alias, {}).get('mods', [])
                   if m['level'] <= 46 and (m['level'] < 1 or m['field'] not in {'Ear1', 'Ear4', 'aare', 'atar'})]
        equal(alias + ' unsupported helper overrides', unknown, [])
    if errors:
        raise ValueError('\n'.join(errors))
    # Interpret Ear4 as the established flat-bonus flag, not a percentage.
    for level in range(1, 47):
        for alias in HELPERS:
            equal(f'{alias} rank {level} flat flag', effective(abilities, modifications, alias, 'DataD', level), 1)
        equal(f'aura rank {level} shared damage', effective(abilities, modifications, 'A2NY', 'DataA', level),
              effective(abilities, modifications, 'A2O3', 'DataA', level))
        equal(f'aura rank {level} global hero radius', effective(abilities, modifications, 'A2NY', 'Area', level),
              abilities['A029']['Area1'])
    for slot, (alias, maximum) in enumerate(zip(CARRIERS, NORMAL_RANKS)):
        source = abilities[alias]
        ranks = compiled[slot]['ranks']
        equal(alias + ' normal rank count', len(ranks), source['levels'])
        if len(ranks) != maximum:
            errors.append(f'{alias}: expected {maximum} compiled normal ranks')
            continue
        for rank, actual in enumerate(ranks, 1):
            label = f'{compiled[slot]["name"]} rank {rank}'
            skip = source.get('levelSkip', 0) or 2
            equal(label + ' level gate', actual['level'], source['reqLevel'] + (rank - 1) * skip)
            if slot == 0:
                equal(label + ' autocast', actual['autocast'], True)
                equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
                equal(label + ' range', actual['range'], int(Decimal(str(source[f'Rng{rank}'])) * 60000 / 128))
                equal(label + ' slow', actual['slow'], Decimal(str(source[f'DataB{rank}'])) * 100)
                equal(label + ' hero slow duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
            elif slot == 1:
                equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
                equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
                equal(label + ' range', actual['range'], int(Decimal(str(source[f'Rng{rank}'])) * 60000 / 128))
                equal(label + ' cast point', actual['cast'], ticks(weapon['castpt']))
                equal(label + ' area', actual['radius'], int(Decimal(str(source[f'Area{rank}'])) * 60000 / 128))
                equal(label + ' control mask', source[f'DataA{rank}'], 8)
                equal(label + ' silence', actual['control'], 'SilenceControl')
                equal(label + ' duration', actual['controlTicks'], ticks(source[f'HeroDur{rank}']))
            elif slot == 2:
                equal(label + ' toggle', actual['toggle'], True)
                percent = script['base'] + script['growth'] * rank
                equal(label + ' agility percent', actual['bonus'], percent * 100)
                samples = {sample['agility']: sample['damage'] for sample in actual['samples']}
                equal(label + ' sample coverage', sorted(samples), list(range(1, 601)))
                for level in range(1, 47):
                    equal(f'{label} helper {level} creep radius', actual['range'],
                          int(Decimal(str(effective(abilities, modifications, 'A2O3', 'Area', level))) * 60000 / 128))
                    eligible = [agi for agi in samples if int(agi * percent / script['divisor'] + script['rounding']) == level]
                    if not eligible:
                        raise ValueError(f'No in-range sample for {label} helper {level}')
                    damage = effective(abilities, modifications, 'A2NY', 'DataA', level)
                    for agi in {min(eligible), max(eligible)}:
                        equal(f'{label} agility {agi} live aura', samples[agi], damage)
            else:
                equal(label + ' passive', actual['passive'], True)
                equal(label + ' agility', actual['agility'], abilities['A2NX'][f'DataA{rank}'])
                equal(label + ' proximity radius', actual['range'], script['radius'] * 60000 // 128)
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-rime-huntress-audit'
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
    print(f'Passed {count} Rime Huntress object/aura/script-value checks across all 15 normal ranks.')
    print('Scope: arrows, silence, gates, agility helper and 46-level aura tables with live rounding samples.')
    print('Native acquisition, clamping outside the helper table, targeting and extract provenance remain separate.')


if __name__ == '__main__':
    audit()

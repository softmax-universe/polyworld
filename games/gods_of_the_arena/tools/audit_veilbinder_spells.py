#!/usr/bin/env python3
"""Audit selected Veilbinder fields, scripts and live armor progression."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A0NQ', 'A10L', 'A0OR', 'A10Q']
MAXIMUMS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=Warlock.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"heal":s.heal,
      "duration":s.durationTicks,"extra":s.extraTargets,"kind": $s.damageKind,
      "passive":s.passive,"level":ability.abilityRequiredLevel(rank)}
    if slot==UltimateAbility:
      let h=Hero(id:100,class:Warlock,team:RedTeam,level:25,hp:1000,maxHp:1000,
        mana:10000,maxMana:10000,state:Marching)
      let enemy=Hero(id:101,class:Berserker,team:BlueTeam,hp:1000,maxHp:1000,
        state:Marching,position:WorldPoint(x:referenceDistance(100)))
      h.abilityLevels[slot]=rank
      let w=World(phase:Playing,heroes: @[h,enemy],stats:newCombatStats(2))
      w.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
      for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
      doAssert w.applyCastTarget(100,slot.ord.int32,101)
      for i in 0 ..< s.castTicks:
        inc w.tick
        w.advanceSpells()
      doAssert h.mana<10000
      let released=w.tick
      var samples=newJArray()
      for second in 0'i32 .. (12+6*(rank-1)):
        while w.tick<released+ticks(second):
          inc w.tick
          w.advanceSpells()
        samples.add %*{"second":second,"ally":h.veil.loomArmor,"enemy":enemy.veil.loomArmor}
      data["samples"]=samples
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('N01W')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(name, pattern):
        body = re.search(r'^function ' + name + r' takes .*?^endfunction$', script, re.M | re.S)
        matches = re.findall(pattern, body.group(), re.M) if body else []
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    heal = capture('N44', r'^local real N1I=(\d+)\+LUI\*(\d+)$')
    budget = capture('N44', r'^if LUI==1 then\nset N84=(\d+)\nelseif LUI==2 then\nset N84=(\d+)\nelseif LUI==3 then\nset N84=(\d+)\nelseif LUI==4 then\nset N84=(\d+)\nendif$')
    poison = capture('ND4', r'^local real N1I=(\d+)\*LUI$')
    grave = capture('NP4', r'^call TriggerRegisterTimerEvent\(t,(\d+),false\)\ncall TriggerRegisterUnitEvent\(t,N0I,EVENT_UNIT_DAMAGED\)$')
    duration = capture('NV4', r'^local integer IV1=(\d+)\+(\d+)\*LUI$')
    return (*reference, {'heal': list(map(int, heal)), 'budget': list(map(int, budget)),
        'poison': int(poison), 'grave': int(grave), 'duration': list(map(int, duration))})


def armor(abilities, modifications, alias, level):
    overrides = [m for m in modifications.get(alias, {}).get('mods', [])
                 if m['field'] == 'Idef' and m['level'] == level]
    if len(overrides) > 1:
        raise ValueError(f'Ambiguous {alias} rank {level} armor overrides')
    if overrides:
        return overrides[0]['value']
    key = f'DataA{level}'
    if key not in abilities[alias]:
        raise ValueError(f'Missing {alias} rank {level} armor value')
    return abilities[alias][key]


def validate(compiled, abilities, modifications, weapon, script):
    checks, errors = 0, []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS, MAXIMUMS):
        normal = [m for m in modifications.get(alias, {}).get('mods', []) if m['level'] <= maximum]
        equal(alias + ' unsupported normal overrides', normal, [])
    for alias, sign in [('A0NW', 1), ('A0NU', -1)]:
        equal(alias + ' helper levels', abilities[alias]['levels'], 40)
        unknown = [m for m in modifications.get(alias, {}).get('mods', [])
                   if m['field'] != 'Idef' or m['type'] != 0 or m['column'] != 1 or not 1 <= m['level'] <= 40]
        equal(alias + ' unsupported helper overrides', unknown, [])
        for level in range(1, 41):
            equal(f'{alias} armor {level}', armor(abilities, modifications, alias, level), sign * level)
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
            equal(label + ' active', actual['passive'], False)
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' cast', actual['cast'], ticks(weapon['castpt']))
            equal(label + ' range', actual['range'], int(Decimal(str(source[f'Rng{rank}'])) * 60000 / 128))
            if slot == 0:
                equal(label + ' pulse damage', actual['damage'], script['poison'] * rank)
                equal(label + ' physical pulses', actual['kind'], 'PhysicalDamage')
            elif slot == 1:
                equal(label + ' rescue duration', actual['duration'], ticks(script['grave']))
            elif slot == 2:
                base, step = script['heal']
                for field in ['damage', 'heal']:
                    equal(label + ' ' + field, actual[field], base + step * rank)
                equal(label + ' additional patients', actual['extra'], script['budget'][rank - 1])
                equal(label + ' physical bursts', actual['kind'], 'PhysicalDamage')
            else:
                base, step = script['duration']
                seconds = base + step * rank
                equal(label + ' lifetime', actual['duration'], ticks(seconds))
                samples = actual['samples']
                equal(label + ' sample coverage', [s['second'] for s in samples], list(range(seconds + 1)))
                for sample in samples:
                    second = sample['second']
                    for team, helper in [('ally', 'A0NW'), ('enemy', 'A0NU')]:
                        expected = armor(abilities, modifications, helper, second + 1) * 100 if second < seconds else 0
                        equal(f'{label} {team} second {second}', sample[team], expected)
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-veilbinder-audit'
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
    print(f'Passed {count} Veilbinder object/helper/script/live-armor checks across all 15 normal ranks.')
    print('Scope: fields, gates, poison damage, healing budget, rescue duration and signed armor tables/progression.')
    print('Native timing, full scripts, targeting and extraction provenance remain separate.')


if __name__ == '__main__':
    audit()

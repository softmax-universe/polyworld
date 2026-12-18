#!/usr/bin/env python3
"""Audit selected Duskwarden object/script fields and real spell releases."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A0I3', 'A0MF', 'A0MG', 'A0NS']
MAXIMUMS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=DeathKnight.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"heal":s.heal,
      "selfDamage":s.selfDamage,"duration":s.durationTicks,
      "bonus":s.bonusPercent,"movement":s.movePercent,"passive":s.passive,
      "level":ability.abilityRequiredLevel(rank)}
    if slot!=PassiveAbility:
      let h=Hero(id:100,class:DeathKnight,team:RedTeam,level:25,
        hp:1000,maxHp:2000,mana:10000,maxMana:10000,state:Marching)
      h.abilityLevels[slot]=rank
      let patient=Hero(id:101,class:Berserker,team:RedTeam,level:1,
        hp:100,maxHp:2000,state:Marching,position:WorldPoint(x:referenceDistance(100)))
      let w=World(phase:Playing,heroes: @[h,patient],stats:newCombatStats(2))
      w.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
      for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
      let target=if slot==UltimateAbility:100'i32 else:101'i32
      doAssert w.applyCastTarget(100,slot.ord.int32,target)
      for i in 0 ..< max(1'i32,s.castTicks):
        inc w.tick
        w.advanceSpells()
      if slot==PrimaryAbility:
        data["actualHeal"]= %(patient.hp-100)
        data["actualSelfCost"]= %(1000-h.hp)
      elif slot==SecondaryAbility:
        data["pool"]= %patient.dusk.shellRemaining
        data["appliedDuration"]= %patient.dusk.shellTicks
        data["storedRank"]= %patient.dusk.shellRank
      else:data["appliedDuration"]= %h.dusk.reclaimTicks
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Udea')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(function, pattern):
        body = re.search(r'^function ' + function + r' takes .*?^endfunction$', script, re.M | re.S)
        matches = re.findall(pattern, body.group(), re.M) if body else []
        if len(matches) != 1:
            raise ValueError(f'Unsupported {function} expression; reconcile the source trace')
        return matches[0]

    base, step, raw = capture('MY3', r'^local real N1I=(\d+)\+(\d+)\*GetUnitAbilityLevel\(KCI,\((\d+)\)\)$')
    if int(raw).to_bytes(4, 'big').decode() != 'A0I3':
        raise ValueError('Coil script carrier linkage changed')
    multiplier = capture('MY3', r'^call SetUnitState\(N0I,UNIT_STATE_LIFE,GetUnitState\(N0I,UNIT_STATE_LIFE\)\+(\d+)\*N1I\)$')
    capacity = capture('MN3', r'^if LUI==1 then\nset MM3=(\d+)\nelseif LUI==2 then\nset MM3=(\d+)\nelseif LUI==3 then\nset MM3=(\d+)\nelse\nset MM3=(\d+)\nendif$')
    lifetime = capture('MN3', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),false\)$')
    duration = capture('MU3', r'^local integer IV1=(\d+)\+LUI$')
    cooldown = capture('MU3', r'^call TimerStart\(EA0\[GetPlayerId\(GetOwningPlayer\(KCI\)\)\],(\d+)-(\d+)\*LUI,false,null\)$')
    return (*reference, {'base': int(base), 'step': int(step), 'multiplier': int(multiplier),
        'capacity': list(map(int, capacity)), 'lifetime': Decimal(lifetime),
        'duration': int(duration), 'cooldown': list(map(int, cooldown))})


def validate(compiled, abilities, modifications, weapon, script):
    checks, errors = 0, []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + ['A0MH', 'A0MJ'], MAXIMUMS + [4, 4]):
        normal = [m for m in modifications.get(alias, {}).get('mods', []) if m['level'] <= maximum]
        equal(alias + ' unsupported normal overrides', normal, [])
    if errors:
        raise ValueError('\n'.join(errors))
    for slot, (alias, maximum) in enumerate(zip(CARRIERS, MAXIMUMS)):
        source = abilities[alias]
        ranks = compiled[slot]['ranks']
        equal(alias + ' rank count', len(ranks), source['levels'])
        if len(ranks) != maximum:
            errors.append(f'{alias}: expected {maximum} compiled ranks')
            continue
        for rank, actual in enumerate(ranks, 1):
            label = f'{compiled[slot]["name"]} rank {rank}'
            equal(label + ' gate', actual['level'], source['reqLevel'] + (rank - 1) * (source.get('levelSkip', 0) or 2))
            if slot == 2:
                helper = abilities['A0MH']
                equal(label + ' passive', actual['passive'], True)
                equal(label + ' attacker speed', actual['bonus'], Decimal(str(helper[f'DataA{rank}'])) * 100)
                equal(label + ' movement', actual['movement'], Decimal(str(helper[f'DataB{rank}'])) * 100)
                equal(label + ' boon duration', actual['duration'], ticks(helper[f'HeroDur{rank}']))
                continue
            equal(label + ' mana', actual['mana'], source.get(f'Cost{rank}', 0))
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' cast', actual['cast'], 0 if slot == 3 else ticks(weapon['castpt']))
            equal(label + ' range', actual['range'], int(Decimal(str(source.get(f'Rng{rank}', 0))) * 60000 / 128))
            if slot == 0:
                cost = script['base'] + script['step'] * rank
                amount = script['multiplier'] * cost
                for field in ['damage', 'heal', 'actualHeal']:
                    equal(label + ' ' + field, actual[field], amount)
                for field in ['selfDamage', 'actualSelfCost']:
                    equal(label + ' ' + field, actual[field], cost)
            elif slot == 1:
                capacity = script['capacity'][rank - 1]
                equal(label + ' capacity', actual['damage'], capacity)
                equal(label + ' explosion helper', actual['damage'], abilities['A0MJ'][f'DataA{rank}'])
                equal(label + ' stored pool', actual['pool'], capacity * 10000)
                equal(label + ' stored rank', actual['storedRank'], rank)
                for field in ['duration', 'appliedDuration']:
                    equal(label + ' ' + field, actual[field], ticks(script['lifetime']))
                equal(label + ' carrier lifetime', actual['duration'], ticks(source[f'HeroDur{rank}']))
            else:
                for field in ['duration', 'appliedDuration']:
                    equal(label + ' ' + field, actual[field], ticks(script['duration'] + rank))
                base, step = script['cooldown']
                equal(label + ' scripted cooldown', actual['cooldown'], ticks(base - step * rank))
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-duskwarden-audit'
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
    print(f'Passed {count} Duskwarden object/helper/script/release checks across all 15 normal ranks.')
    print('Scope: normal fields, gates, Coil healing/self-cost, Shell capacity/lifetime, boon fields and ultimate duration.')
    print('Native poison, damage reactions, full script execution and extract provenance remain separate.')


if __name__ == '__main__':
    audit()

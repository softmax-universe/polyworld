#!/usr/bin/env python3
"""Check Embermaw normal fields and selected live combat adapters."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A03Y', 'A1P9', 'ANic', 'A0LC']
MAXIMUMS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=Berserker.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"slow":s.slowPercent,
      "duration":s.durationTicks,"extra":s.extraTargets,"bonus":s.bonusPercent,
      "passive":s.passive,"level":ability.abilityRequiredLevel(rank)}
    let h=Hero(id:100,class:Berserker,team:RedTeam,level:25,hp:1000,maxHp:20000,
      mana:10000,maxMana:10000,state:Marching)
    h.abilityLevels[slot]=rank
    let enemy=Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:1000,maxHp:1000,
      state:Marching,position:WorldPoint(x:referenceDistance(100)))
    let w=World(phase:Playing,heroes: @[h,enemy],stats:newCombatStats(2))
    w.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
    if slot==PassiveAbility:
      data["firstScar"]= %w.scarDamage(100,101)
      data["secondScar"]= %w.scarDamage(100,101)
    elif slot in {SecondaryAbility,UltimateAbility}:
      doAssert w.applyCastTarget(100,slot.ord.int32,100)
      for i in 0 ..< max(1'i32,s.castTicks):
        inc w.tick
        w.advanceSpells()
      if slot==SecondaryAbility:
        data["appliedDuration"]= %h.ember.tempoTicks
        data["budget"]= %h.ember.tempoLimit
      else:
        data["appliedDuration"]= %h.ember.furnaceTicks
        var samples=newJArray()
        for hp in [1'i32,19,20,999,1000,10000]:
          for remainder in [0'i32,1,5000]:
            h.hp=hp
            h.damageRemainder=remainder
            h.ember.furnaceMilliseconds=0
            h.ember.furnaceDamage=0
            for i in 0 ..< millisecondsToTicks(250):
              inc w.tick
              w.updateEmberMechanics()
            samples.add %*{"hp":hp,"remainder":remainder,"damage":h.ember.furnaceDamage}
        data["samples"]=samples
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Huth')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(name, pattern):
        body = re.search(r'^function ' + name + r' takes .*?^endfunction$', script, re.M | re.S)
        matches = re.findall(pattern, body.group(), re.M) if body else []
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    base, step = capture('JE3', r'^set PJO=R2I\(GetUnitState\(MUI,UNIT_STATE_LIFE\)\*\(([\d.]+)\+([\d.]+)\*LUI\)\)$')
    budget = capture('JB3', r'^local integer Z6O=(\d+)\+LUI$')
    duration = capture('JC3', r'^call TriggerRegisterTimerEvent\(t,(\d+),false\)$')
    interval = capture('JG3', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),true\)$')
    helpers = re.findall(r'^set NN\[(\d+)\]=(\d+)$', script, re.M)
    if [int(i) for i, _ in helpers] != list(range(9)):
        raise ValueError('Unsupported NN damage helper initialization')
    return (*reference, {'base': Decimal(base), 'step': Decimal(step),
        'budget': int(budget), 'duration': int(duration), 'interval': Decimal(interval),
        'helpers': [int(raw).to_bytes(4, 'big').decode() for _, raw in helpers]})


def validate(compiled, abilities, modifications, weapon, script):
    checks, errors = 0, []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    helpers = script['helpers']
    for alias, maximum in zip(CARRIERS + ['A1N3'] + helpers, MAXIMUMS + [1] * (1 + len(helpers))):
        normal = [m for m in modifications.get(alias, {}).get('mods', []) if m['level'] <= maximum]
        equal(alias + ' unsupported normal overrides', normal, [])
    for bit, alias in enumerate(helpers):
        equal(alias + ' helper levels', abilities[alias]['levels'], 1)
        equal(alias + ' bit damage', abilities[alias]['DataA1'], 1 << bit)
    equal('tempo helper levels', abilities['A1N3']['levels'], 1)
    # The probe advances through this authored first timer interval.
    equal('furnace polling interval', script['interval'], Decimal('0.25'))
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
                for field, multiple in [('damage', 1), ('firstScar', 1), ('secondScar', 2)]:
                    equal(label + ' ' + field, actual[field], source[f'DataA{rank}'] * multiple)
                equal(label + ' stack duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
                continue
            equal(label + ' mana', actual['mana'], source.get(f'Cost{rank}', 0))
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' cast', actual['cast'], 0 if slot == 3 else ticks(weapon['castpt']))
            if slot == 0:
                equal(label + ' damage', actual['damage'], source[f'DataA{rank}'])
                equal(label + ' slow', actual['slow'], Decimal(str(source[f'DataC{rank}'])) * 100)
                equal(label + ' radius', actual['range'], source[f'Area{rank}'] * 60000 // 128)
                equal(label + ' duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
            elif slot == 1:
                equal(label + ' speed bonus', actual['bonus'], abilities['A1N3']['DataA1'] * 100)
                for field in ['extra', 'budget']:
                    equal(label + ' ' + field, actual[field], script['budget'] + rank)
                for field in ['duration', 'appliedDuration']:
                    equal(label + ' ' + field, actual[field], ticks(script['duration']))
            else:
                percent = script['base'] + script['step'] * rank
                equal(label + ' health percent', actual['bonus'], percent * 100)
                for field in ['duration', 'appliedDuration']:
                    equal(label + ' ' + field, actual[field], ticks(source[f'HeroDur{rank}']))
                samples = actual['samples']
                equal(label + ' sample coverage', [(s['hp'], s['remainder']) for s in samples],
                      [(hp, rem) for hp in [1, 19, 20, 999, 1000, 10000] for rem in [0, 1, 5000]])
                for sample in samples:
                    life = Decimal(sample['hp']) - Decimal(sample['remainder']) / 10000
                    bonus = int(life * percent)
                    damage = sum(abilities[h]['DataA1'] for bit, h in enumerate(helpers) if bonus & (1 << bit))
                    equal(f'{label} life {life} live damage', sample['damage'], damage)
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-embermaw-audit'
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
    print(f'Passed {count} Embermaw object/helper/script/live-value checks across all 15 normal ranks.')
    print('Scope: fields, gates, attack budget, first two scars and 54 fractional-life damage samples.')
    print('Native Incinerate, event ordering, full script execution and extraction provenance remain separate.')


if __name__ == '__main__':
    audit()

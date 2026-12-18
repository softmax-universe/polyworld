#!/usr/bin/env python3
"""Check Iron Guardian fields, selected scripts and real-cast boundaries."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A0I6', 'A0S1', 'A0C6', 'A0E2']
MAXIMUMS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
proc fixture(slot:HeroAbilitySlot,rank:int32,hp=1000'i32,remainder=0'i32):World =
  let h=Hero(id:100,class:IronGuardian,team:RedTeam,level:25,hp:1000,maxHp:1000,
    mana:10000,maxMana:10000,state:Marching)
  h.abilityLevels[slot]=rank
  let enemy=Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:hp,maxHp:1000,
    damageRemainder:remainder,state:Marching,position:WorldPoint(x:referenceDistance(100)))
  result=World(phase:Playing,heroes: @[h,enemy],stats:newCombatStats(2))
  result.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
  for cell in result.teamVisible[RedTeam.ord].mitems:cell=255
  let target=if slot==PrimaryAbility:100'i32 else:101'i32
  doAssert result.applyCastTarget(100,slot.ord.int32,target)
  for i in 0 ..< IronGuardian.heroAbility(slot).abilitySpec(rank).castTicks:
    inc result.tick
    result.advanceSpells()
  doAssert h.mana<10000
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=IronGuardian.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"slow":s.slowPercent,
      "duration":s.durationTicks,"armor":s.armorBonus,"threshold":s.bonusPercent,
      "chance":s.procPercent,"kind": $s.damageKind,
      "passive":s.passive,"level":ability.abilityRequiredLevel(rank)}
    if slot==PrimaryAbility:
      let w=fixture(slot,rank)
      data["appliedDuration"]= %w.heroes[0].guardian.callTicks
      data["tauntDuration"]= %w.heroes[1].guardian.tauntTicks
    elif slot==SecondaryAbility:
      let w=fixture(slot,rank)
      doAssert w.grudges.len==1
      data["pulseLimit"]= %w.grudges[0].limit
      data["storedRank"]= %w.grudges[0].rank
    elif slot==UltimateAbility:
      var samples=newJArray()
      for offset in [-1'i32,0,1]:
        for remainder in [0'i32,1]:
          let hp=s.bonusPercent+offset
          let w=fixture(slot,rank,hp,remainder)
          samples.add %*{"hp":hp,"remainder":remainder,"executed":w.heroes[1].hp<=0}
      data["samples"]=samples
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Opgh')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(name, pattern):
        body = re.search(r'^function ' + name + r' takes .*?^endfunction$', script, re.M | re.S)
        matches = re.findall(pattern, body.group(), re.M) if body else []
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    curse = capture('N23', r'^if LUI==1 then\nset N1I=(\d+)\nset IV1=(\d+)\nelseif LUI==2 then\nset N1I=(\d+)\nset IV1=(\d+)\nelseif LUI==3 then\nset N1I=(\d+)\nset IV1=(\d+)\nelseif LUI==4 then\nset N1I=(\d+)\nset IV1=(\d+)\nendif$')
    call = capture('ND3', r'^if JTI==\((\d+)\+(\d+)\*LUI\)then$')
    interval = capture('NF3', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),true\)$')
    radius = capture('NF3', r'^call GroupEnumUnitsInRange\(g,GetUnitX\(KCI\),GetUnitY\(KCI\),(\d+),Condition\(function N93\)\)$')
    spin_radius = capture('NZ3', r'^call GroupEnumUnitsInRange\(g,GetUnitX\(KCI\),GetUnitY\(KCI\),(\d+),Condition\(function UZI\)\)$')
    spin = capture('NH3', r'^call MQI\(GetTriggerUnit\(\),GetEnumUnit\(\),2,GetUnitAbilityLevel\(GetTriggerUnit\(\),(\d+)\)\*(\d+)\+(\d+)\)$')
    if int(spin[0]).to_bytes(4, 'big').decode() != 'A0C6':
        raise ValueError('Spin carrier linkage changed')
    cooldown = capture('NZ3', r'^call K9I\(KCI,4267,([\d.]+)-([\d.]+)\*GetUnitAbilityLevel\(GetTriggerUnit\(\),1093681974\)\)$')
    chance = capture('NV3', r'GetRandomReal\(0,100\)<(\d+) and')
    thresholds = capture('NY3', r'^if\(MM3<=(\d+) and LUI==1\)or\(MM3<=(\d+) and LUI==2\)or\(MM3<=(\d+) and LUI==3\)then$')
    return (*reference, {'curse': list(map(int, curse)), 'call': list(map(int, call)),
        'interval': Decimal(interval), 'radius': int(radius), 'spin': list(map(int, spin[1:])),
        'cooldown': list(map(Decimal, cooldown)), 'chance': int(chance), 'spinRadius': int(spin_radius),
        'thresholds': list(map(int, thresholds))})


def validate(compiled, abilities, modifications, weapon, script):
    checks, errors = 0, []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + ['A0I5', 'A1W2'], MAXIMUMS + [4, 1]):
        normal = [m for m in modifications.get(alias, {}).get('mods', []) if m['level'] <= maximum]
        equal(alias + ' unsupported normal overrides', normal, [])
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
            if slot != 2:
                equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
                equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
                equal(label + ' cast', actual['cast'], ticks(weapon['castpt']))
            if slot == 0:
                base, step = script['call']
                for field in ['duration', 'appliedDuration', 'tauntDuration']:
                    equal(label + ' ' + field, actual[field], ticks((base + step * rank) * script['interval']))
                equal(label + ' armor', actual['armor'], abilities['A0I5'][f'DataA{rank}'])
                equal(label + ' radius', actual['range'], script['radius'] * 60000 // 128)
            elif slot == 1:
                damage, duration = script['curse'][2 * (rank - 1):2 * rank]
                equal(label + ' pulse damage', actual['damage'], damage)
                equal(label + ' duration', actual['duration'], ticks(duration))
                equal(label + ' pulse limit', actual['pulseLimit'], duration)
                equal(label + ' stored rank', actual['storedRank'], rank)
                equal(label + ' slow', actual['slow'], -Decimal(str(abilities['A1W2']['DataA1'])) * 100)
                equal(label + ' range', actual['range'], source[f'Rng{rank}'] * 60000 // 128)
                equal(label + ' magical damage', actual['kind'], 'MagicDamage')
            elif slot == 2:
                step, base = script['spin']
                equal(label + ' damage', actual['damage'], base + step * rank)
                base, step = script['cooldown']
                equal(label + ' internal cooldown', actual['cooldown'], ticks(base - step * rank))
                equal(label + ' spin radius', actual['range'], script['spinRadius'] * 60000 // 128)
                equal(label + ' uniform chance', actual['chance'], script['chance'])
                equal(label + ' physical damage', actual['kind'], 'PhysicalDamage')
            else:
                threshold = script['thresholds'][rank - 1]
                equal(label + ' threshold', actual['threshold'], threshold)
                equal(label + ' ordinary damage', actual['damage'], source[f'DataA{rank}'])
                equal(label + ' range', actual['range'], source[f'Rng{rank}'] * 60000 // 128)
                samples = actual['samples']
                equal(label + ' sample coverage', [(s['hp'], s['remainder']) for s in samples],
                      [(threshold + offset, rem) for offset in [-1, 0, 1] for rem in [0, 1]])
                for sample in samples:
                    life = Decimal(sample['hp']) - Decimal(sample['remainder']) / 10000
                    equal(f'{label} life {life} executed at release', sample['executed'], life <= threshold)
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-iron-guardian-audit'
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
    print(f'Passed {count} Iron Guardian object/script/cast checks across all 15 normal ranks.')
    print('Scope: fields, gates, taunt duration, curse limit, spin values and 18 live execution boundaries.')
    print('Native chance sequences, full event/script execution and extraction provenance remain separate.')


if __name__ == '__main__':
    audit()

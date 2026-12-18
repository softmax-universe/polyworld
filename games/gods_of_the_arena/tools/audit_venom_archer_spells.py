#!/usr/bin/env python3
"""Check Venom Archer fields and selected live health-band calculations."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A09V', 'A1A3', 'A0MM', 'A080']
MAXIMUMS = [4, 4, 4, 3]
SLOW_HELPERS = ['A23S', 'A23P', 'A23Q', 'A23R']
DUMP = '''import std/json
import polyworld/metrics
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=VenomArcher.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"slow":s.slowPercent,
      "duration":s.durationTicks,"bonus":s.bonusPercent,"attackBonus":s.attackBonus,
      "autocast":s.autocast,"passive":s.passive,"level":ability.abilityRequiredLevel(rank)}
    if slot==SecondaryAbility:
      let h=Hero(id:100,class:VenomArcher,team:RedTeam,level:25,hp:1000,maxHp:1000)
      h.abilityLevels[slot]=rank
      let enemy=Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:1000,maxHp:1000)
      let w=World(heroes: @[h,enemy],stats:newCombatStats(2),footmen: @[
        Footman(id:1000,team:BlueTeam,hp:FootmanHp,state:Marching)])
      var samples=newJArray()
      for heroTarget in [true,false]:
        let maximum=if heroTarget:1000'i32 else:FootmanHp
        for hp in [maximum,maximum*80 div 100+1,maximum*80 div 100,
            maximum*60 div 100+1,maximum*60 div 100,maximum*40 div 100+1,
            maximum*40 div 100,maximum*20 div 100+1,maximum*20 div 100,1'i32]:
          for remainder in [0'i32,1]:
            let target=if heroTarget:101'i32 else:1000'i32
            if heroTarget:
              enemy.hp=hp
              enemy.damageRemainder=remainder
            else:
              w.footmen[0].hp=hp
              w.footmen[0].damageRemainder=remainder
            samples.add %*{"hero":heroTarget,"hp":hp,"maxHp":maximum,
              "remainder":remainder,"damage":w.venomBandBonus(h,target)}
      data["samples"]=samples
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('EC77')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def body(name):
        found = re.search(r'^function ' + name + r' takes .*?^endfunction$', script, re.M | re.S)
        if not found:
            raise ValueError(f'Missing reference function {name}')
        return found.group()

    def capture(name, pattern):
        matches = re.findall(pattern, body(name), re.M)
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    base, raw = capture('S84', r'^local real PJO=([\d.]+)\*GetUnitAbilityLevel\(ASO,(\d+)\)$')
    if int(raw).to_bytes(4, 'big').decode() != 'A1A3':
        raise ValueError('Health-band carrier linkage changed')
    divisor = capture('S84', r'^if IsUnitType\(N0I,UNIT_TYPE_HERO\)==false then\nset PJO=PJO/(\d+)\nendif$')
    duration = capture('S84', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),false\)$')
    bounds = re.findall(r'^(?:if|elseif) FZ4>(\d+) then$', body('S84'), re.M)
    factors = re.findall(r'^call B61\(ASO,R2I\(PJO((?:\*\d+)*)\)\)$', body('S84'), re.M)
    if len(bounds) != 4 or len(factors) != 5:
        raise ValueError('Unsupported health-band branches')
    multipliers = []
    for expression in factors:
        value = 1
        for factor in re.findall(r'\d+', expression):
            value *= int(factor)
        multipliers.append(value)
    retaliation = capture('SA4', r'^call MQI\(MUI,N0I,1,(\d+)\+(\d+)\*LUI\)$')
    deadlines = re.findall(r'^constant real GJI=([\d.]+)$', script, re.M)
    if len(deadlines) != 1:
        raise ValueError('Unsupported retaliation deadline constant')
    return (*reference, {'base': Decimal(base), 'divisor': int(divisor),
        'duration': Decimal(duration), 'bounds': list(map(int, bounds)),
        'factors': multipliers, 'retaliation': list(map(int, retaliation)),
        'deadline': Decimal(deadlines[0])})


def validate(compiled, abilities, modifications, weapon, script):
    checks, errors = 0, []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + SLOW_HELPERS, MAXIMUMS + [1] * 4):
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
            equal(label + ' passive', actual['passive'], slot in (1, 2))
            if slot in (0, 3):
                equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
                equal(label + ' cooldown', actual['cooldown'], ticks(source.get(f'Cool{rank}', 0)))
                equal(label + ' range', actual['range'], source[f'Rng{rank}'] * 60000 // 128)
                equal(label + ' duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
                equal(label + ' damage', actual['damage'], source[f'DataB{rank}' if slot == 0 else f'DataA{rank}'])
                equal(label + ' slow', actual['slow'], Decimal(str(source[f'DataC{rank}'])) * 100)
                if slot == 0:
                    equal(label + ' autocast', actual['autocast'], True)
                    equal(label + ' attack bonus', actual['attackBonus'], source[f'DataA{rank}'])
                else:
                    equal(label + ' cast point', actual['cast'], ticks(weapon['castpt']))
            elif slot == 1:
                equal(label + ' base bonus', actual['damage'], int(script['base'] * rank))
                equal(label + ' maximum hero bonus', actual['bonus'], int(script['base'] * rank * script['factors'][-1]))
                equal(label + ' bonus duration', actual['duration'], ticks(script['duration']))
                samples = actual['samples']
                # Fixed probe coverage, not a second source-derived balance table.
                coverage = [(hero, maximum, hp, rem) for hero, maximum in [(True, 1000), (False, 60)]
                    for hp in [maximum, maximum*80//100+1, maximum*80//100, maximum*60//100+1,
                               maximum*60//100, maximum*40//100+1, maximum*40//100,
                               maximum*20//100+1, maximum*20//100, 1] for rem in [0, 1]]
                equal(label + ' sample coverage', [(s['hero'], s['maxHp'], s['hp'], s['remainder']) for s in samples], coverage)
                for sample in samples:
                    percent = (Decimal(sample['hp']) - Decimal(sample['remainder']) / 10000) * 100 / sample['maxHp']
                    band = next((i for i, bound in enumerate(script['bounds']) if percent > bound), 4)
                    bonus = script['base'] * rank * script['factors'][band]
                    if not sample['hero']:
                        bonus /= script['divisor']
                    equal(f'{label} target {sample["hero"]} life {sample["hp"]}/{sample["remainder"]}', sample['damage'], int(bonus))
            else:
                base, step = script['retaliation']
                equal(label + ' retaliation', actual['damage'], base + step * rank)
                equal(label + ' resistance', actual['bonus'], (1 - Decimal(str(source[f'DataE{rank}']))) * 100)
                helper = abilities[SLOW_HELPERS[rank - 1]]
                for field in ['DataA1', 'DataB1']:
                    equal(label + ' helper ' + field, actual['slow'], -Decimal(str(helper[field])) * 100)
                equal(label + ' deadline duration', actual['duration'], ticks(script['deadline']))
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-venom-archer-audit'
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
    print(f'Passed {count} Venom Archer object/script/live-band checks across all 15 normal ranks.')
    print('Scope: fields, gates, resistance, retaliation helpers and 160 fractional hero/creep health samples.')
    print('Native poison/orb behavior, full script/event execution and extraction provenance remain separate.')


if __name__ == '__main__':
    audit()

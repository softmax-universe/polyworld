#!/usr/bin/env python3
"""Check Nightveil's normal object fields and selected researched script values."""
import json
from decimal import Decimal
import re
import subprocess

from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A0YM', 'A0PL', 'A03P', 'A03Q']
NORMAL_RANKS = [4, 4, 4, 3]
DUMP = '''import std/json
import ../../games/gods_of_the_arena/content
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=DemonHunter.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    ranks.add %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,
      "level":ability.abilityRequiredLevel(rank),"kind": $s.damageKind,
      "duration":s.durationTicks,"bonus":s.bonusPercent,"chance":s.procPercent,
      "slow":s.slowPercent,"passive":s.passive,"tickMs":TickMilliseconds,
      "projectileStep":s.projectileSpeed}
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Ewar')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(name, pattern):
        body = re.search(r'^function ' + name + r' takes .*?^endfunction$', script,
                         flags=re.M | re.S)
        if body is None:
            raise ValueError(f'Missing reference function {name}')
        matches = re.findall(pattern, body.group(), flags=re.M)
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    # Read only established expression forms; this is not a JASS interpreter.
    damage = int(capture('VZ4', r'^local real N1I=LUI\*(\d+)$'))
    mode = int(capture('VZ4', r'^call MQI\(MUI,N0I,(\d+),N1I\)$'))
    if mode not in (1, 2, 3):
        raise ValueError('Unsupported dagger damage mode')
    speed = Decimal(capture('VV4', r'^local trigger t=R9I\(KCI,N0I,\d+,"VZ4",([\d.]+)\)$'))
    period = Decimal(capture('R9I', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),true\)$'))
    motion = Decimal(capture('RII', r'^local real R4I=ROI\*([\d.]+)$'))
    haste_duration = capture('VY4', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),false\)$')
    radius = int(capture('VL4', r'^call GroupEnumUnitsInRange\(g,GetUnitX\(MUI\),GetUnitY\(MUI\),(\d+),Condition\(function UXI\)\)$'))
    return (*reference, {'damage': damage, 'mode': mode, 'speed': speed,
                         'period': period, 'motion': motion,
                         'hasteDuration': haste_duration, 'radius': radius})


def validate(compiled, abilities, modifications, weapon, script):
    checks = 0
    errors = []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + ['A0YL', 'A1CO'], NORMAL_RANKS + [4, 1]):
        normal = [m for m in modifications.get(alias, {}).get('mods', [])
                  if m['level'] <= maximum]
        equal(f'{alias} unsupported normal overrides', normal, [])
    equal('dagger motion/timer interval', script['motion'], script['period'])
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
            if slot in (2, 3):
                equal(label + ' passive', actual['passive'], True)
                if slot == 2:
                    equal(label + ' nominal evasion', actual['bonus'], Decimal(str(source[f'DataA{rank}'])) * 100)
                    equal(label + ' detection radius', actual['range'], script['radius'] * 60000 // 128)
                else:
                    equal(label + ' nominal critical chance', actual['chance'], source[f'DataA{rank}'])
                    equal(label + ' critical multiplier', actual['bonus'], Decimal(str(source[f'DataB{rank}'])) * 100)
                continue
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' range', actual['range'], int(Decimal(str(source[f'Rng{rank}'])) * 60000 / 128))
            cast = Decimal(str(weapon['castpt'])) + Decimal(str(source.get(f'Cast{rank}', 0)))
            equal(label + ' cast point', actual['cast'], ticks(cast))
            if slot == 0:
                equal(label + ' creep damage', actual['damage'], script['damage'] * rank)
                equal(label + ' damage kind', actual['kind'], {1: 'MagicDamage', 2: 'PhysicalDamage', 3: 'PureDamage'}[script['mode']])
                equal(label + ' projectile timer', actual['tickMs'], script['period'] * 1000)
                step = int((script['speed'] * 60000 * actual['tickMs'] + 64000) // 128000)
                equal(label + ' projectile step', actual['projectileStep'], step)
                slow = abilities['A0YL']
                equal(label + ' slow', actual['slow'], Decimal(str(slow[f'DataA{rank}'])) * 100)
                equal(label + ' slow duration', actual['duration'], ticks(slow[f'HeroDur{rank}']))
            else:
                equal(label + ' haste', actual['bonus'], Decimal(str(abilities['A1CO']['DataA1'])) * 100)
                equal(label + ' haste duration', actual['duration'], ticks(script['hasteDuration']))
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-nightveil-audit'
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
    print(f'Passed {count} Nightveil spell/helper/script-value checks across all 15 normal ranks.')
    print('Scope: active costs, dagger/slow values, blink haste, nominal chances/multipliers, radius and gates.')
    print('Native RNG, complete targeting/event behavior, override resolution and extract provenance remain separate.')


if __name__ == '__main__':
    audit()

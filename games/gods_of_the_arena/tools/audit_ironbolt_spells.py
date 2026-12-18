#!/usr/bin/env python3
"""Audit Ironbolt's normal object/upgrade fields and selected script constants."""
import configparser
import json
from decimal import Decimal
import re
import subprocess

from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A064', 'A03S', 'A03U', 'A04P']
NORMAL_RANKS = [4, 4, 4, 3]
DUMP = '''import std/json
import ../../games/gods_of_the_arena/content
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=Crossbowman.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    ranks.add %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,
      "level":ability.abilityRequiredLevel(rank),"stun":s.controlTicks,
      "duration":s.durationTicks,"chance":s.bonusPercent,"slow":s.slowPercent,
      "rangeBonus":s.rangeBonusUnits,"passive":s.passive,
      "radius":s.area.radius,"projectileStep":s.projectileSpeed}
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Usyl')
    extracted = REFERENCE / 'extracted'
    upgrade = next(row for row in json.loads(
        (extracted / 'Units/UpgradeData.json').read_text()) if row['upgradeid'] == 'R005')
    script = (extracted / 'scripts/war3map.readable.j').read_text()

    def body(name):
        match = re.search(r'^function ' + name + r' takes .*?^endfunction$', script,
                          flags=re.M | re.S)
        if not match:
            raise ValueError(f'Missing reference function {name}')
        return match.group()

    def capture(name, pattern):
        matches = re.findall(pattern, body(name), flags=re.M)
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    # Recognize only the researched normal path; never evaluate arbitrary JASS.
    pulse = int(capture('HO3', r'^set BEI=LUI\*(\d+)$'))
    radius = capture('HO3', r'^call GroupEnumUnitsInRange\(g,x,y,(\d+)\+(\d+),Condition\(function UNI\)\)$')
    lifetime = capture('H33', r'^call TMI\(GetOwningPlayer\(MUI\),([\d.]+),x,y,360\)$')
    linkage = capture('HI3', r'^call SetPlayerTechResearchedSwap\((\d+),GetUnitAbilityLevelSwapped\((\d+),GetTriggerUnit\(\)\),GetOwningPlayer\(GetLearningUnit\(\)\)\)$')
    if tuple(int(raw).to_bytes(4, 'big').decode('ascii') for raw in linkage) != ('R005', 'A03U'):
        raise ValueError('Farwatch research linkage changed')
    metadata = configparser.ConfigParser(strict=False, interpolation=None,
        allow_no_value=True, comment_prefixes=('//', ';', '#'))
    metadata.read(extracted / 'Units/HumanAbilityFunc.txt')
    speed = metadata.get('A04P', 'Missilespeed', fallback=None)
    if speed is None:
        speed = metadata['AHtb']['Missilespeed']
    return (*reference, upgrade, {'pulse': pulse, 'radius': sum(map(int, radius)),
                                  'lifetime': lifetime}, Decimal(speed))


def validate(compiled, abilities, modifications, weapon, upgrade, script, missile_speed):
    checks = 0
    errors = []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + ['A19F'], NORMAL_RANKS + [4]):
        normal = [m for m in modifications.get(alias, {}).get('mods', [])
                  if m['level'] <= maximum]
        equal(f'{alias} unsupported normal overrides', normal, [])
    equal('R005 effect', upgrade['effect1'], 'ratr')
    equal('R005 rank count', upgrade['maxlevel'], NORMAL_RANKS[2])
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
            if slot in (1, 2):
                equal(label + ' passive', actual['passive'], True)
                if slot == 1:
                    equal(label + ' nominal chance', actual['chance'], source[f'DataA{rank}'])
                    equal(label + ' bonus damage', actual['damage'], source[f'DataC{rank}'])
                    equal(label + ' stun', actual['stun'], ticks(source[f'HeroDur{rank}']))
                else:
                    bonus = upgrade['base1'] + upgrade['mod1'] * (rank - 1)
                    equal(label + ' range bonus', actual['rangeBonus'], bonus)
                    equal(label + ' converted range bonus', actual['range'], int(Decimal(bonus) * 60000 / 128))
                continue
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' range', actual['range'], int(Decimal(str(source[f'Rng{rank}'])) * 60000 / 128))
            cast = Decimal(str(weapon['castpt'])) + Decimal(str(source.get(f'Cast{rank}', 0)))
            equal(label + ' cast point/aim', actual['cast'], ticks(cast))
            if slot == 0:
                equal(label + ' pulse damage', actual['damage'], script['pulse'] * rank)
                equal(label + ' pulse radius', actual['radius'], script['radius'] * 60000 // 128)
                equal(label + ' point-vision lifetime', actual['duration'], ticks(script['lifetime']))
                equal(label + ' slow', actual['slow'], Decimal(str(abilities['A19F'][f'DataA{rank}'])) * 100)
            else:
                equal(label + ' damage', actual['damage'], source[f'DataA{rank}'])
                equal(label + ' stun', actual['stun'], ticks(source[f'HeroDur{rank}']))
                step = int((missile_speed * 60000 * 30 + 64000) // 128000)
                equal(label + ' projectile step', actual['projectileStep'], step)
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-ironbolt-audit'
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
    print(f'Passed {count} Ironbolt spell/upgrade/script-constant checks across all 15 normal ranks.')
    print('Scope: active costs/aim, gates, nominal bash, range upgrade, selected field constants and missile speed.')
    print('Native RNG, visibility, script scheduling, complete override resolution and extract provenance remain separate.')


if __name__ == '__main__':
    audit()

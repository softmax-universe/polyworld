#!/usr/bin/env python3
"""Check Stormbound Knight's normal spell data, helper books and selected scripts."""
import json
from decimal import Decimal
import re
import subprocess

from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A190', 'A01K', 'A2IS', 'A1WH']
NORMAL_RANKS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=VanguardKnight.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,
      "level":ability.abilityRequiredLevel(rank),"stun":s.controlTicks,
      "duration":s.durationTicks,"bonus":s.bonusPercent,
      "armor":s.armorBonus,"movement":s.movePercent,"passive":s.passive,
      "radius":s.area.radius,"projectileStep":s.projectileSpeed}
    if slot==UltimateAbility:
      let h=Hero(id:100,class:VanguardKnight,team:RedTeam,level:25,
        hp:1000,maxHp:1000,mana:10000,maxMana:10000,state:Marching)
      h.abilityLevels[slot]=rank
      let w=World(phase:Playing,heroes: @[h],stats:newCombatStats(1))
      w.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
      for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
      doAssert w.applyCastTarget(h.id,slot.ord.int32,h.id)
      for i in 0 ..< s.castTicks:
        inc w.tick
        w.advanceSpells()
      doAssert h.knight.mightTicks>0 and h.mana<10000
      data["activationDelay"]= %h.knight.mightDelayTicks
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('H001')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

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

    def raw(value):
        return int(value).to_bytes(4, 'big').decode('ascii')

    # These patterns recognize researched paths, not arbitrary JASS expressions.
    damage = capture('HL3', r'^call MQI\(BGI,GetEnumUnit\(\),1,BHI\*(\d+)\+(\d+)\)$')
    stun = capture('HL3', r'^call IW1\(BGI,GetEnumUnit\(\),([\d.]+)\)$')
    blast = capture('HM3', r'^call GroupEnumUnitsInRange\(g,GetUnitX\(N0I\),GetUnitY\(N0I\),(\d+),Condition\(function UWI\)\)$')
    speed, motion = capture('HN3', r'^local real R4I=([\d.]+)\*([\d.]+)$')
    period = capture('HS3', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),true\)$')
    books = re.findall(r'^(?:if|elseif) LUI==(\d+) then\nset BFI=(\d+)$', body('HW3'), re.M)
    if [int(rank) for rank, _ in books] != [1, 2, 3, 4]:
        raise ValueError('Unsupported rally rank/book selection')
    rally_radius = capture('HW3', r'^call GroupEnumUnitsInRange\(g,GetUnitX\(MUI\),GetUnitY\(MUI\),(\d+),Condition\(function UQI\)\)$')
    rally_duration = capture('HV3', r'^call Q6I\(GetEnumUnit\(\),BFI,1,([\d.]+),\d+\)$')
    might_book = raw(capture('HY3', r'^call TQI\(KCI,(\d+)\)$'))
    might_timers = re.findall(r'^call TriggerRegisterTimerEvent\(t,([\d.]+),false\)$', body('HJ3'), re.M)
    if len(might_timers) != 2:
        raise ValueError('Unsupported ultimate lifetime/activation timers')
    return (*reference, {'damageMultiplier': int(damage[0]), 'damageBase': int(damage[1]),
        'stun': stun, 'blast': int(blast), 'speed': Decimal(speed),
        'motion': Decimal(motion), 'period': Decimal(period),
        'rallyBooks': [raw(value) for _, value in books], 'rallyRadius': int(rally_radius),
        'rallyDuration': rally_duration, 'mightBook': might_book,
        'mightDuration': might_timers[0], 'mightDelay': might_timers[1]})


def validate(compiled, abilities, modifications, weapon, script):
    checks = 0
    errors = []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    equal('hammer motion/timer interval', script['motion'], script['period'])
    records = dict(zip(CARRIERS, NORMAL_RANKS))
    for book in script['rallyBooks']:
        records[book] = 1
        for alias in abilities[book]['DataA1'].split(','): records[alias] = 1
    records[script['mightBook']] = 3
    for rank in range(1, 4):
        records[abilities[script['mightBook']][f'DataA{rank}']] = 1
    for alias, maximum in records.items():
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
            if slot == 1:
                equal(label + ' passive', actual['passive'], True)
                equal(label + ' cleave percentage', actual['bonus'], Decimal(str(source[f'DataA{rank}'])) * 100)
                equal(label + ' cleave radius', actual['range'], int(Decimal(str(source[f'Area{rank}'])) * 60000 / 128))
                continue
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' cast point', actual['cast'], ticks(weapon['castpt']))
            if slot == 0:
                equal(label + ' range', actual['range'], int(Decimal(str(source[f'Rng{rank}'])) * 60000 / 128))
                equal(label + ' damage', actual['damage'], script['damageBase'] + script['damageMultiplier'] * rank)
                equal(label + ' stun', actual['stun'], ticks(script['stun']))
                equal(label + ' blast radius', actual['radius'], script['blast'] * 60000 // 128)
                step = int((script['speed'] * 60000 * 30 + 64000) // 128000)
                equal(label + ' nominal projectile step', actual['projectileStep'], step)
            elif slot == 2:
                equal(label + ' rally radius', actual['range'], script['rallyRadius'] * 60000 // 128)
                equal(label + ' rally duration', actual['duration'], ticks(script['rallyDuration']))
                helpers = [abilities[item] for item in abilities[script['rallyBooks'][rank - 1]]['DataA1'].split(',')]
                if any(h['code'] not in ('AIde', 'Aasl') for h in helpers):
                    raise ValueError('Unsupported rally helper kind')
                # Compare authored armor values. The common A1FE row has no
                # numerical field; this does not prove its native default.
                blank = [h for h in helpers if h['code'] == 'AIde' and 'DataA1' not in h]
                if any(h['alias'] != 'A1FE' for h in blank):
                    raise ValueError('Unresolved rally armor helper value')
                armor = sum(Decimal(str(h['DataA1'])) for h in helpers if h['code'] == 'AIde' and 'DataA1' in h)
                move = sum(Decimal(str(h['DataA1'])) for h in helpers if h['code'] == 'Aasl') * 100
                equal(label + ' rally armor', actual['armor'], armor)
                equal(label + ' rally movement', actual['movement'], move)
            else:
                helper = abilities[abilities[script['mightBook']][f'DataA{rank}']]
                equal(label + ' might bonus', actual['bonus'], Decimal(str(helper['DataA1'])) * 100)
                equal(label + ' object duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
                equal(label + ' script duration', actual['duration'], ticks(script['mightDuration']))
                equal(label + ' activation delay', actual['activationDelay'], ticks(script['mightDelay']))
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-stormbound-knight-audit'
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
    print(f'Passed {count} Stormbound Knight object/helper/script-value checks across all 15 normal ranks.')
    print('Scope: costs, gates, hammer fields, cleave, rally books, might bonus/lifetime and pending activation delay.')
    print('Native geometry, event order, complete override resolution and extract provenance remain separate.')


if __name__ == '__main__':
    audit()

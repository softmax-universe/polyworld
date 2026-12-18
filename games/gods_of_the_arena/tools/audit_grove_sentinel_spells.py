#!/usr/bin/env python3
"""Check Grove Sentinel's spell records and selected real-cast outcomes."""
import json
from decimal import Decimal
import re
import subprocess

from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A08N', 'A08V', 'A06A', 'A0ER']
NORMAL_RANKS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
proc released(slot:HeroAbilitySlot,rank:int32,hp=100'i32):World =
  let h=Hero(id:100,class:DruidWarden,team:RedTeam,level:25,
    hp:hp,maxHp:1000,mana:10000,maxMana:10000,state:Marching)
  h.abilityLevels[slot]=rank
  result=World(phase:Playing,heroes: @[h],stats:newCombatStats(1),footmen: @[
    Footman(id:1000,team:RedTeam,hp:30,state:Marching,
      position:WorldPoint(z:referenceDistance(100)))])
  result.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
  for cell in result.teamVisible[RedTeam.ord].mitems:cell=255
  doAssert result.applyCastTarget(h.id,slot.ord.int32,h.id)
  for i in 0 ..< DruidWarden.heroAbility(slot).abilitySpec(rank).castTicks:
    inc result.tick
    result.advanceSpells()
  doAssert h.mana<10000

proc life(unit:Footman):int64 = int64(unit.hp)*10000-unit.damageRemainder
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=DruidWarden.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"heal":s.heal,
      "level":ability.abilityRequiredLevel(rank),"kind": $s.damageKind,
      "duration":s.durationTicks,"armor":s.armorBonus,"attackSlow":s.bonusPercent,
      "slow":s.slowPercent,"passive":s.passive,"radius":s.area.radius}
    if slot==PrimaryAbility:
      let w=released(slot,rank)
      data["actualHeal"]= %(w.heroes[0].hp-100)
      let guarded=released(slot,rank,1)
      data["oneHpHeal"]= %(guarded.heroes[0].hp-1)
    elif slot==SecondaryAbility:
      let w=released(slot,rank)
      data["appliedDuration"]= %w.heroes[0].grove.repelTicks
    elif slot==UltimateAbility:
      let w=released(slot,rank)
      doAssert w.footmen[0].grove.guardTicks>0
      let before=life(w.footmen[0])
      w.towerShots.add TowerShot(sourceId:999,targetId:1000,team:BlueTeam,
        damage:1000,position:w.footmen[0].position,started:w.tick-1)
      w.advanceTowerShots()
      data["physicalDamage"]= %(before-life(w.footmen[0]))
      let injured=life(w.footmen[0])
      for i in 0 ..< millisecondsToTicks(600):
        inc w.tick
        w.tickGroveStatus(w.footmen[0])
      data["regenerationGain"]= %(life(w.footmen[0])-injured)
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Harf')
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

    heal, raw = capture('EK3', r'^set KO=(\d+)\*GetUnitAbilityLevel\(GetTriggerUnit\(\),\((\d+)\)\)$')
    if int(raw).to_bytes(4, 'big').decode('ascii') != 'A08N':
        raise ValueError('Healing script carrier linkage changed')
    guard = capture('EK3', r'^if GetUnitState\(GetSpellTargetUnit\(\),UNIT_STATE_LIFE\)>([\d.]+) then$')
    radius = capture('EK3', r'^call GroupEnumUnitsInRange\(CM1,x,y,(\d+),MY1\)$')
    mode = int(capture('EJ3', r'^call MQI\(GetTriggerUnit\(\),GetEnumUnit\(\),(\d+),KO\)$'))
    if mode not in (1, 2, 3):
        raise ValueError('Unsupported burst damage mode')
    return (*reference, {'heal': int(heal), 'guard': Decimal(guard),
                         'radius': int(radius), 'mode': mode})


def validate(compiled, abilities, modifications, weapon, script):
    checks = 0
    errors = []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS, NORMAL_RANKS):
        normal = [m for m in modifications.get(alias, {}).get('mods', []) if m['level'] <= maximum]
        equal(f'{alias} unsupported normal overrides', normal, [])
    if errors:
        raise ValueError('\n'.join(errors))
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
            if slot == 2:
                equal(label + ' passive', actual['passive'], True)
                equal(label + ' attack slow', actual['attackSlow'], -Decimal(str(source[f'DataA{rank}'])) * 100)
                equal(label + ' movement slow', actual['slow'], -Decimal(str(source[f'DataB{rank}'])) * 100)
                equal(label + ' radius', actual['range'], int(Decimal(str(source[f'Area{rank}'])) * 60000 / 128))
                continue
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' cast point', actual['cast'], ticks(weapon['castpt']))
            distance = source[f'Area{rank}'] if slot == 3 else source[f'Rng{rank}']
            equal(label + ' range/area', actual['range'], int(Decimal(str(distance)) * 60000 / 128))
            if slot == 0:
                amount = script['heal'] * rank
                equal(label + ' healing', actual['heal'], amount)
                equal(label + ' burst damage', actual['damage'], amount)
                equal(label + ' burst radius', actual['radius'], script['radius'] * 60000 // 128)
                equal(label + ' damage kind', actual['kind'], {1: 'MagicDamage', 2: 'PhysicalDamage', 3: 'PureDamage'}[script['mode']])
                equal(label + ' actual healing', actual['actualHeal'], amount)
                equal(label + ' one-HP guard', actual['oneHpHeal'], amount if Decimal(1) > script['guard'] else 0)
            elif slot == 1:
                equal(label + ' duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
                equal(label + ' applied duration', actual['appliedDuration'], ticks(source[f'HeroDur{rank}']))
            else:
                armor = Decimal(str(source[f'DataB{rank}']))
                regeneration = Decimal(str(source[f'DataC{rank}']))
                equal(label + ' duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
                equal(label + ' armor', actual['armor'], armor)
                equal(label + ' regeneration', actual['heal'], regeneration)
                # Isolated zero-base-armor creep; use the existing positive-
                # armor adapter (0.06), not a new native damage-matrix claim.
                damage = int(Decimal(1000 * 10000 * 10000) / (10000 + 6 * armor * 100))
                equal(label + ' physical damage probe', actual['physicalDamage'], damage)
                equal(label + ' 600ms regeneration probe', actual['regenerationGain'], int(regeneration * Decimal('0.6')) * 10000)
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-grove-sentinel-audit'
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
    print(f'Passed {count} Grove Sentinel object/script/cast-outcome checks across all 15 normal ranks.')
    print('Scope: costs, gates, healing/guard, ward duration, signed aura fields and protection armor/regeneration.')
    print('Native dispels, full damage/event rules, override resolution and extract provenance remain separate.')


if __name__ == '__main__':
    audit()

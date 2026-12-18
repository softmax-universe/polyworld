#!/usr/bin/env python3
"""Check Frost Warden fields, selected scripts and isolated mana pulses."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A1E9', 'A04C', 'AHab', 'A03R']
MAXIMUMS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=FrostWarden.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"radius":s.area.radius,
      "duration":s.durationTicks,"bonus":s.bonusPercent,"slow":s.slowPercent,
      "passive":s.passive,"level":ability.abilityRequiredLevel(rank)}
    if slot==PassiveAbility:
      let h=Hero(id:100,class:FrostWarden,team:RedTeam,level:25,hp:1000,maxHp:1000,
        mana:0,maxMana:100,state:Marching)
      h.abilityLevels[slot]=rank
      let w=World(heroes: @[h],stats:newCombatStats(1))
      var samples=newJArray()
      for step in 1'i32 .. 100:
        inc w.tick
        w.updateWinterMechanics()
        if step in [8'i32,9,17,100]:
          samples.add %*{"milliseconds":step*TickMilliseconds,
            "mana":h.mana,"credit":h.winter.selfRemainder}
      data["samples"]=samples
    elif slot==SecondaryAbility:
      for heroTarget in [true,false]:
        let h=Hero(id:100,class:FrostWarden,team:RedTeam,level:25,hp:1000,maxHp:1000,
          mana:10000,maxMana:10000,state:Marching)
        h.abilityLevels[slot]=rank
        let enemy=Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:1000,maxHp:1000,
          state:Marching,position:WorldPoint(x:referenceDistance(100)))
        let w=World(phase:Playing,heroes: @[h,enemy],stats:newCombatStats(2),footmen: @[
          Footman(id:1000,team:BlueTeam,hp:1000,state:Marching,
            position:WorldPoint(x:referenceDistance(100)))])
        w.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
        for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
        doAssert w.applyCastTarget(100,slot.ord.int32,if heroTarget:101'i32 else:1000'i32)
        for i in 0 ..< s.castTicks:
          inc w.tick
          w.advanceSpells()
        doAssert w.winterBinds.len==1 and h.mana<10000
        data[if heroTarget:"heroBind" else:"creepBind"]= %(w.winterBinds[0].ends-w.tick)
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('Hjai')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()

    def capture(name, pattern):
        body = re.search(r'^function ' + name + r' takes .*?^endfunction$', script, re.M | re.S)
        matches = re.findall(pattern, body.group(), re.M) if body else []
        if len(matches) != 1:
            raise ValueError(f'Unsupported {name} expression; reconcile the source trace')
        return matches[0]

    damage = capture('T52', r'^if LUI==1 then\nset O8I=(\d+)\nelseif LUI==2 then\nset O8I=(\d+)\nelseif LUI==3 then\nset O8I=(\d+)\nelseif LUI==4 then\nset O8I=\d+\nendif$')
    radius = capture('T72', r'^call GroupEnumUnitsInRange\(g,GetUnitX\(KCI\),GetUnitY\(KCI\),(\d+),Condition\(function UWI\)\)$')
    pulse = capture('TD2', r'^call SetUnitState\(MUI,UNIT_STATE_MANA,GetUnitState\(MUI,UNIT_STATE_MANA\)\+\(([\d.]+)\+([\d.]+)\*LUI\)\*([\d.]+)\)$')
    interval = capture('TE2', r'^call TriggerRegisterTimerEvent\(t,([\d.]+),true\)$')
    return (*reference, {'damage': list(map(int, damage)), 'radius': int(radius),
        'pulse': list(map(Decimal, pulse)), 'interval': Decimal(interval)})


def validate(compiled, abilities, modifications, weapon, script):
    checks, errors = 0, []

    def equal(label, actual, expected):
        nonlocal checks
        checks += 1
        if actual != expected:
            errors.append(f'{label}: GotA {actual!r}, map {expected!r}')

    equal('spell count', len(compiled), 4)
    for alias, maximum in zip(CARRIERS + ['A01D', 'A10T'], MAXIMUMS + [4, 1]):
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
            if slot == 2:
                equal(label + ' aura regeneration', actual['bonus'], Decimal(str(source[f'DataA{rank}'])) * 100)
                equal(label + ' radius', actual['range'], source[f'Area{rank}'] * 60000 // 128)
                samples = actual['samples']
                equal(label + ' sample coverage', [s['milliseconds'] for s in samples], [240, 270, 510, 3000])
                base, step, factor = script['pulse']
                for sample in samples:
                    callbacks = int(Decimal(sample['milliseconds']) / (script['interval'] * 1000))
                    credit = (base + step * rank) * factor * callbacks
                    equal(f'{label} {sample["milliseconds"]}ms mana', sample['mana'], int(credit))
                    equal(f'{label} {sample["milliseconds"]}ms credit', sample['credit'], int((credit - int(credit)) * 10000))
                continue
            equal(label + ' mana', actual['mana'], source[f'Cost{rank}'])
            equal(label + ' cooldown', actual['cooldown'], ticks(source[f'Cool{rank}']))
            equal(label + ' cast', actual['cast'], ticks(weapon['castpt']))
            if slot in (0, 1):
                equal(label + ' range', actual['range'], source[f'Rng{rank}'] * 60000 // 128)
            if slot == 0:
                helper = abilities['A01D']
                equal(label + ' area damage', actual['damage'], helper[f'DataA{rank}'])
                equal(label + ' radius', actual['radius'], source[f'Area{rank}'] * 60000 // 128)
                equal(label + ' helper radius', actual['radius'], helper[f'Area{rank}'] * 60000 // 128)
                equal(label + ' frost duration', actual['duration'], ticks(helper[f'HeroDur{rank}']))
            elif slot == 1:
                equal(label + ' DPS', actual['damage'], source[f'DataA{rank}'])
                equal(label + ' hero duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
                equal(label + ' applied hero duration', actual['heroBind'], ticks(source[f'HeroDur{rank}']))
                equal(label + ' applied creep duration', actual['creepBind'], ticks(source[f'Dur{rank}']))
            else:
                equal(label + ' explosion damage', actual['damage'], script['damage'][rank - 1])
                equal(label + ' channel duration', actual['duration'], ticks(source[f'DataA{rank}']))
                equal(label + ' slow radius', actual['range'], script['radius'] * 60000 // 128)
                equal(label + ' slow', actual['slow'], Decimal(str(abilities['A10T']['DataA1'])) * 100)
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-frost-warden-audit'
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
    print(f'Passed {count} Frost Warden object/helper/script/mana checks across all 15 normal ranks.')
    print('Scope: fields, gates, nova helper, hero/creep roots, channel values and 16 live mana samples.')
    print('Native root clocks, channel RNG/endcast priority and extraction provenance remain separate.')


if __name__ == '__main__':
    audit()

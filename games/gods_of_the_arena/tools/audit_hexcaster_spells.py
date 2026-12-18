#!/usr/bin/env python3
"""Audit Hexcaster normal spell fields and selected live mana transfers."""
import json
import re
import subprocess
from decimal import Decimal
from audit_frost_regent_spells import ROOT, REFERENCE, load_reference, ticks

CARRIERS = ['A0X5', 'A0MN', 'A02N', 'A095']
MAXIMUMS = [4, 4, 4, 3]
DUMP = '''import std/json
import polyworld/[metrics,pathing]
import ../../games/gods_of_the_arena/[content,sim]
var rows=newJArray()
for slot in HeroAbilitySlot:
  let ability=Hexcaster.heroAbility(slot)
  var ranks=newJArray()
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let s=ability.abilitySpec(rank)
    var data= %*{"mana":s.manaCost,"cooldown":s.cooldownTicks,
      "range":s.range,"cast":s.castTicks,"damage":s.damage,"control":s.controlTicks,
      "duration":s.durationTicks,"bonus":s.bonusPercent,"passive":s.passive,
      "level":ability.abilityRequiredLevel(rank)}
    if slot==PassiveAbility:
      let h=Hero(id:100,class:Hexcaster,team:RedTeam,level:25,hp:1000,maxHp:1000,
        mana:1000,maxMana:10000,state:Marching)
      h.abilityLevels[slot]=rank
      let victim=Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:1000,maxHp:1000,
        mana:10000,maxMana:10000,state:Marching,position:WorldPoint(x:referenceDistance(100)))
      let w=World(phase:Playing,heroes: @[h,victim],stats:newCombatStats(2))
      w.teamVisible[RedTeam.ord]=newSeq[uint8](GridTiles*GridTiles)
      for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
      doAssert w.applyCastTarget(100,slot.ord.int32,101)
      for i in 0 ..< s.castTicks:
        inc w.tick
        w.advanceSpells()
      doAssert h.mana==1000-s.manaCost
      let released=w.tick
      var samples=newJArray()
      for elapsed in 1'i32 .. s.durationTicks:
        inc w.tick
        w.advanceSpells()
        if elapsed==millisecondsToTicks(250) or elapsed==s.durationTicks:
          samples.add %*{"milliseconds":(w.tick-released)*TickMilliseconds,
            "received":h.mana-(1000-s.manaCost),"lost":10000-victim.mana}
      data["samples"]=samples
    ranks.add data
  rows.add %*{"name":ability.abilitySpec(1).name,"ranks":ranks}
echo $rows
'''


def load_inputs():
    reference = load_reference('UC18')
    script = (REFERENCE / 'extracted/scripts/war3map.readable.j').read_text()
    body = re.search(r'^function EP4 takes .*?^endfunction$', script, re.M | re.S)
    if not body:
        raise ValueError('Missing reference function EP4')
    matches = re.findall(r'^if LUI==1 then\nset N1I=(\d+)\nset IV1=([\d.]+)\nelseif LUI==2 then\nset N1I=(\d+)\nset IV1=([\d.]+)\nelseif LUI==3 then\nset N1I=(\d+)\nset IV1=([\d.]+)\nelseif LUI==4 then\nset N1I=(\d+)\nset IV1=([\d.]+)\nendif$', body.group(), re.M)
    flight = re.findall(r'^call O11\(KCI,OO1,N1I,IV1,([\d.]+),x1,y1,x2,y2,150,null,true,1600\)$', body.group(), re.M)
    if len(matches) != 1 or len(flight) != 1:
        raise ValueError('Unsupported EP4 expression; reconcile the source trace')
    helper = re.search(r'^function IW1 takes .*?^endfunction$', script, re.M | re.S)
    if not helper or not re.search(r'^local integer LUI=IZ1\(IV1\)$', helper.group(), re.M):
        raise ValueError('Unsupported landing helper level lookup')
    raw = re.findall(r'^call UnitAddAbility\(IX1,(\d+)\)$', helper.group(), re.M)
    if len(raw) != 1:
        raise ValueError('Unsupported landing helper linkage')
    alias = int(raw[0]).to_bytes(4, 'big').decode()
    if not re.search(r'^call SetUnitAbilityLevel\(IX1,' + raw[0] + r',LUI\)$', helper.group(), re.M):
        raise ValueError('Unsupported landing helper assignment')
    mapping = re.search(r'^function IZ1 takes real IV1 returns integer\n(.*?)\nendfunction$', script, re.M | re.S)
    if not mapping:
        raise ValueError('Missing landing duration mapping')
    branches = re.findall(r'(?:if|elseif) IV1>=([\d.]+) then\nreturn (\d+)', mapping[1])
    expected = '\n'.join(('if' if i == 0 else 'elseif') + f' IV1>={duration} then\nreturn {level}'
                         for i, (duration, level) in enumerate(branches)) + '\nendif\nreturn 1'
    if not branches or mapping[1] != expected:
        raise ValueError('Unsupported landing duration mapping expression')
    return (*reference, {'helper': alias,
        'mapping': [(Decimal(duration), int(level)) for duration, level in branches],
        'damage': list(map(int, matches[0][::2])),
        'stun': list(map(Decimal, matches[0][1::2])), 'flight': Decimal(flight[0])})


def helper_value(abilities, modifications, alias, field, level):
    fields = {'HeroDur': ('ahdu', 2, 0), 'Dur': ('adur', 2, 0),
              'DataA': ('Htb1', 2, 1), 'Cost': ('amcs', 0, 0), 'Cool': ('acdn', 2, 0)}
    raw, kind, column = fields[field]
    matches = [m for m in modifications.get(alias, {}).get('mods', [])
               if m['field'] == raw and m['level'] == level]
    if len(matches) > 1:
        raise ValueError(f'Ambiguous {alias} {field} rank {level} overrides')
    if matches:
        if (matches[0]['type'], matches[0]['column']) != (kind, column):
            raise ValueError(f'Unsupported {alias} {field} override metadata')
        return matches[0]['value']
    key = f'{field}{level}'
    if key in abilities[alias]:
        return abilities[alias][key]
    if field in ('DataA', 'Cost', 'Cool'):
        # Established zero-valued blank cells in this AHtb SLK helper.
        return 0
    raise ValueError(f'Missing {alias} {field} rank {level}')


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
    if errors:
        raise ValueError('\n'.join(errors))
    equal('landing helper code', abilities[script['helper']]['code'], 'AHtb')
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
            equal(label + ' range', actual['range'], source[f'Rng{rank}'] * 60000 // 128)
            equal(label + ' cast', actual['cast'], ticks(weapon['castpt']))
            if slot == 0:
                equal(label + ' landing damage', actual['damage'], script['damage'][rank - 1])
                equal(label + ' landing stun', actual['control'], ticks(script['stun'][rank - 1]))
                duration = script['stun'][rank - 1]
                level = next((level for minimum, level in script['mapping'] if duration >= minimum), 1)
                helper = script['helper']
                equal(label + ' helper level available', 1 <= level <= abilities[helper]['levels'], True)
                supported = {'ahdu', 'adur', 'Htb1', 'amcs', 'acdn', 'atar'}
                unknown = [m for m in modifications.get(helper, {}).get('mods', [])
                           if m['level'] == level and m['field'] not in supported]
                equal(label + ' helper unsupported overrides', unknown, [])
                for field in ['HeroDur', 'Dur']:
                    equal(label + ' helper ' + field, helper_value(abilities, modifications, helper, field, level), duration)
                for field in ['DataA', 'Cost', 'Cool']:
                    equal(label + ' helper zero ' + field, helper_value(abilities, modifications, helper, field, level), 0)
                equal(label + ' nominal flight', actual['duration'], ticks(script['flight']))
            elif slot == 1:
                equal(label + ' hex duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
            elif slot == 2:
                interval = Decimal(str(source[f'DataC{rank}']))
                transfer = Decimal(str(source[f'DataB{rank}']))
                equal(label + ' recipient transfer', transfer, source[f'DataE{rank}'])
                equal(label + ' rate', actual['bonus'], transfer / interval)
                equal(label + ' channel duration', actual['duration'], ticks(source[f'HeroDur{rank}']))
                samples = actual['samples']
                equal(label + ' sample coverage', [s['milliseconds'] for s in samples],
                      [ticks(interval) * 30, ticks(source[f'HeroDur{rank}']) * 30])
                maximum = int(Decimal(str(source[f'HeroDur{rank}'])) / interval)
                for sample in samples:
                    pulses = min(maximum, int(Decimal(sample['milliseconds']) / (interval * 1000)))
                    for field in ['received', 'lost']:
                        equal(f'{label} {sample["milliseconds"]}ms {field}', sample[field], transfer * pulses)
            else:
                equal(label + ' damage', actual['damage'], source[f'DataA{rank}'])
    if errors:
        raise ValueError('\n'.join(errors))
    return checks


def audit():
    reference = load_inputs()
    scratch = ROOT / 'tmp/gota-hexcaster-audit'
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
    print(f'Passed {count} Hexcaster object/script/live-transfer checks across all 15 normal ranks.')
    print('Scope: fields, gates, spike damage/stun/flight and landing helpers, hex duration and first/full mana transfers.')
    print('Native hex/siphon behavior, wave/landing phase and extraction provenance remain separate.')


if __name__ == '__main__':
    audit()

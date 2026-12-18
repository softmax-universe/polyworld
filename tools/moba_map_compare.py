#!/usr/bin/env python3
"""Inspect local WC3 terrain/pathing and compare generated GotA tile exports.

Reference inputs and outputs should stay in ignored tmp/. No reference bytes
are included in this tool. Dependencies: numpy scipy matplotlib pillow.
This reads JASS literals as data; it never executes map scripts.
"""
import argparse
import json
import re
import struct
from pathlib import Path

import numpy as np
from scipy.ndimage import distance_transform_edt
from scipy.spatial import ConvexHull
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt


def terrain(path):
    data = path.read_bytes()
    if data[:4] != b'W3E!' or struct.unpack_from('<I', data, 4)[0] != 11:
        raise ValueError('Expected classic version-11 W3E terrain')
    offset = 13
    count, = struct.unpack_from('<I', data, offset)
    offset += 4
    textures = [data[offset+i*4:offset+i*4+4].decode('ascii') for i in range(count)]
    offset += count*4
    count, = struct.unpack_from('<I', data, offset)
    offset += 4+count*4
    width, height, ox, oy = struct.unpack_from('<IIff', data, offset)
    offset += 16
    if len(data) != offset+width*height*7:
        raise ValueError('Truncated or unexpected W3E tilepoint payload')
    points = np.frombuffer(data, np.dtype([('ground','<u2'),('water','<u2'),
        ('flags','u1'),('variation','u1'),('cliff','u1')]), offset=offset).reshape(height,width)
    return points, textures, (ox,oy)


def pathing(path):
    data = path.read_bytes()
    if data[:4] != b'MP3W' or len(data) < 16:
        raise ValueError('Expected WPM pathing header')
    version,width,height = struct.unpack_from('<III',data,4)
    if version != 0 or len(data) != 16+width*height:
        raise ValueError('Unsupported or truncated WPM pathing payload')
    return np.frombuffer(data,np.uint8,offset=16).reshape(height,width)


def trees(path,origin):
    data=path.read_bytes()
    if len(data)<24 or data[:4]!=b'W3do' or struct.unpack_from('<I',data,4)[0]!=7:
        raise ValueError('Expected classic version-7 doodad records')
    count,=struct.unpack_from('<I',data,12)
    end=16+42*count
    if len(data)<end+8:raise ValueError('Truncated doodad payload')
    result=[]
    for offset in range(16,end,42):
        ident=data[offset:offset+4]
        x,y=struct.unpack_from('<ff',data,offset+8)
        flags,life=struct.unpack_from('<BB',data,offset+36)
        if ident in [b'ATtr',b'NTtw',b'NTtc',b'LTlt'] and flags==2 and life>0:
            result.append((np.array([x,y])-origin)/128)
    return result


def vector(value):
    return np.asarray(value['arr'],float)


def reference(directory):
    points,textures,origin = terrain(directory/'war3map.w3e')
    flags = pathing(directory/'war3map.wpm')
    size = points.shape[0]-1
    if points.shape != (size+1,size+1) or flags.shape != (size*4,size*4):
        raise ValueError('Terrain and pathing dimensions disagree')
    names = {}
    for path in (directory/'Units').glob('*UnitStrings.txt'):
        text=path.read_text(errors='replace')
        for section in re.finditer(r'^\[([^\]]+)\]\n(.*?)(?=^\[|\Z)',text,re.M|re.S):
            name=re.search(r'^Name=(.*)',section[2],re.M)
            if name:names[section[1]]=name[1].strip('"')
    source=(directory/'scripts/war3map.readable.j').read_text()
    units=[]
    for owner,number,x,y,angle in re.findall(
        r'CreateUnit\(([^,]+),(\d+),([-\d.]+),([-\d.]+),([-\d.]+)\)',source):
        if owner != 'p':continue
        ident=int(number).to_bytes(4,'big').decode('ascii')
        pos=(np.array([float(x),float(y)])-origin)/128
        if not (0<=pos[0]<size and 0<=pos[1]<size):continue
        units.append(dict(id=ident,name=names.get(ident,''),position=pos))
    towers=[u for u in units if re.search('Ancient Protector|Spirit Tower',u['name'])]
    forts=[u for u in units if u['id'] in ['etol','unpl']]
    if len(towers)!=22 or len(forts)!=2:
        raise ValueError(f'Expected 22 literal towers / 2 ancients, found {len(towers)} / {len(forts)}')
    groups=[]
    for team,fort in enumerate(forts):
        own=[u for u in towers if u['id'].startswith('e' if fort['id']=='etol' else 'u')]
        origin_pos=fort['position']
        guards=sorted(own,key=lambda u:np.linalg.norm(u['position']-origin_pos))[:2]
        lanes=[[],[],[]]
        directions=np.array([[0,1],[1,1],[1,0]],float)
        directions/=np.linalg.norm(directions,axis=1)[:,None]
        for unit in own:
            unit['team']=team
            if any(unit is g for g in guards):unit['tier']=4;continue
            delta=(unit['position']-origin_pos)*(1 if fort['id']=='etol' else -1)
            lane=np.argmax(directions@(delta/np.linalg.norm(delta)))
            lanes[lane].append(unit)
        if any(len(lane)!=3 for lane in lanes):
            raise ValueError('Could not classify three tower tiers on each reference lane')
        for lane_index,lane in enumerate(lanes):
            for unit in lane:unit['lane']=lane_index
            lane.sort(key=lambda u:np.linalg.norm(u['position']-origin_pos))
            for tier,u in zip([3,2,1],lane):u['tier']=tier
        groups.append(lanes)
    walkable=(flags&2)==0
    rgb=np.zeros((*flags.shape,3),np.uint8);rgb[:]=[72,78,73]
    rgb[walkable]=[133,163,111]
    # Trees are runtime destructables, not fully represented in baked WPM.
    # A one-tile square is a stated footprint approximation, not engine proof.
    tree_points=trees(directory/'war3map.doo',origin)
    for point in tree_points:
        x,y=np.round(point*4).astype(int)
        walkable[max(0,y-2):y+2,max(0,x-2):x+2]=False
        rgb[max(0,y-2):y+2,max(0,x-2):x+2]=[32,66,48]
    water=(flags&64)==0
    rgb[water&walkable]=[65,133,153]
    return dict(size=size,rgb=np.flipud(rgb),walkable=np.flipud(walkable),
        towers=[dict(u,position=np.array([u['position'][0],size-u['position'][1]])) for u in towers],
        forts=np.array([[u['position'][0],size-u['position'][1]] for u in forts]),
        groups=groups,origin=origin,textures=textures,source='WC3 W3E/WPM/DOO + literal structure placements')


def generated(path):
    data=json.loads(path.read_text());b=data['blueprint'];g=data['grid'];size=g['resolution']
    cells=g['cells'];walkable=np.array([c['surface'] not in ['TreeSurface','WallSurface'] for c in cells]).reshape(size,size)
    rgb=np.zeros((size,size,3),np.uint8)
    for i,c in enumerate(cells):
        color=[133,163,111]
        if c['terrain']=='LakeGround':color=[65,133,153]
        if c['surface']=='TreeSurface':color=[32,66,48]
        if c['surface']=='WallSurface':color=[72,78,73]
        rgb[i//size,i%size]=color
    scale=size/data['canvasSize']
    towers=[dict(t,position=vector(t['position'])*scale,team=0 if t['team']=='Southwest' else 1,
        tier=4 if t['guardsGod'] else None) for t in b['towers']]
    # Prefer the game's authoritative lane/tier assignment over blueprint order.
    if 'layout' not in data:
        raise ValueError('Re-export this map with the authoritative runtime layout')
    towers=[]
    for lane,teams in enumerate(data['layout']['towers']):
        for team,tiers in enumerate(teams):
            for tier,site in enumerate(tiers):
                p=site['position']
                towers.append(dict(position=np.array([p['x']/32+size/2,p['z']/32+size/2]),
                    team=1-team,tier=tier+1,lane=lane))
    for team,guards in enumerate(data['layout']['guards']):
        for site in guards:
            p=site['position']
            towers.append(dict(position=np.array([p['x']/32+size/2,p['z']/32+size/2]),
                team=1-team,tier=4))
    return dict(size=size,rgb=rgb,walkable=walkable,towers=towers,
        forts=np.array([vector(p)*scale for p in b['forts']]),
        camps=np.array([vector(c['position'])*scale for c in b['camps']]),
        roads=[np.array([vector(p)*scale for p in r]) for r in b['roads']],
        keeps=[np.array([vector(p)*scale for p in r]) for r in b['keeps']],
        config=b['config'],source='GotA procedural terrain / structural landmarks')


def metrics(data):
    towers=data['towers'];size=data['size'];gaps=[];fronts=[];base=[]
    for team in [0,1]:
        own=[t for t in towers if t['team']==team]
        for tier in [1,2]:
            for t in [t for t in own if t['tier']==tier]:
                gaps.append(min(np.linalg.norm(t['position']-v['position']) for v in own if v['tier']==tier+1 and v['lane']==t['lane']))
        pts=[data['forts'][team]]+[t['position'] for t in own if t['tier']>=3]
        base.append(float(ConvexHull(np.array(pts)).volume))
    for t in towers:
        if t['tier']==1:
            fronts.append(min(np.linalg.norm(t['position']-v['position']) for v in towers if v['tier']==1 and v['team']!=t['team']))
    clearance=distance_transform_edt(data['walkable'])/(data['walkable'].shape[0]/size)
    widths=[]
    for t in towers:
        if t['tier'] not in [1,2]:continue
        others=[v for v in towers if v['team']==t['team'] and v['tier']==t['tier']+1 and v['lane']==t['lane']]
        nxt=min(others,key=lambda v:np.linalg.norm(v['position']-t['position']))
        # Broad corridor width proxy at tower-chain midpoint, not texture width.
        p=(t['position']+nxt['position'])/2
        k=data['walkable'].shape[0]/size;x,y=np.clip((p*k).astype(int),0,data['walkable'].shape[0]-1)
        r=clearance[max(0,y-int(k*2)):y+int(k*2)+1,max(0,x-int(k*2)):x+int(k*2)+1]
        widths.append(float(2*np.max(r)))
    return dict(tiles=size,towers_per_team=len(towers)//2,
        adjacent_tower_gap_tiles=round(float(np.median(gaps)),2),
        opposing_outer_tower_gap_tiles=round(float(np.median(fronts)),2),
        core_structure_envelope_tiles2=round(float(np.mean(base)),2),
        walkable_fraction_proxy=round(float(np.mean(data['walkable'])),3),
        corridor_clearance_proxy_tiles=round(float(np.median(widths)),2),
        **({'camps_per_team':len(data['camps'])//2,
            'nominal_lane_width_tiles':round(data['config']['roadWidth']*size/1000,2),
            'keep_area_tiles2':round(float(ConvexHull(data['keeps'][0]).volume),2)} if 'config' in data else {}))


def draw(ax,data,title,view):
    rgb=data['rgb']
    if view=='passability':
        rgb=np.zeros((*data['walkable'].shape,3),np.uint8)+[24,36,30]
        rgb[data['walkable']]=[222,231,211]
    ax.imshow(rgb,extent=[0,data['size'],data['size'],0],interpolation='nearest')
    ax.set_xlim(0,data['size']);ax.set_ylim(data['size'],0);ax.set_aspect('equal')
    ax.set_xticks(range(0,data['size']+1,16));ax.set_yticks(range(0,data['size']+1,16))
    ax.grid(alpha=.15,color='white',linewidth=.5);ax.tick_params(colors='#a9b8b4',labelsize=8)
    ax.set_title(title,color='#e8eeea',fontsize=14,loc='left',pad=12)
    colors=['#ffbd78','#b2caff']
    for team in [0,1]:
        own=[t for t in data['towers'] if t['team']==team]
        pts=np.array([t['position'] for t in own]);ax.scatter(pts[:,0],pts[:,1],s=24,c=colors[team],edgecolors='#13241e',linewidths=.6,zorder=4)
        for t in own:ax.text(t['position'][0]+1,t['position'][1]-.6,str(t['tier']),fontsize=6,color='white',zorder=5)
    ax.scatter(data['forts'][:,0],data['forts'][:,1],marker='*',s=130,c=colors,edgecolors='#13241e',zorder=5)
    if 'camps' in data:
        pts=data['camps'];ax.scatter(pts[:,0],pts[:,1],marker='D',s=25,c='#e5d779',edgecolors='#13241e',zorder=5)
    ax.set_facecolor('#10221c')


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--reference',type=Path,help='Local extracted WC3 reference directory')
    p.add_argument('--generated',type=Path,nargs='+',required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--titles',nargs='+')
    p.add_argument('--view',choices=['terrain','passability'],default='terrain')
    args=p.parse_args();datasets=([reference(args.reference)] if args.reference else [])+[generated(f) for f in args.generated]
    titles=(['DotA 6.78c · reference'] if args.reference else [])+(args.titles or [f'GotA · seed {d["config"]["seed"]}' for d in datasets if 'config' in d])
    if len(titles)!=len(datasets):p.error('Provide one title per generated map')
    fig,axes=plt.subplots(1,len(datasets),figsize=(6*len(datasets),7.8),facecolor='#10221c',squeeze=False)
    for ax,d,title in zip(axes[0],datasets,titles):draw(ax,d,title,args.view)
    fig.text(.035,.97,('OPEN-CELL VIEW' if args.view=='passability' else 'SHARED PALETTE')+' · 128 × 128',fontsize=18,color='#e8eeea',weight='bold')
    fig.text(.035,.095,'● Towers (tier number)   ★ Ancient / god   ◆ GotA neutral camp     Grid interval: 16 terrain tiles',color='#c2cfc8',fontsize=10)
    fig.text(.035,.06,('Light: potentially open cells   Dark: blocked cells' if args.view=='passability' else 'Green: open ground   Dark green: trees   Gray: other blockers   Blue: water'),color='#94aaa0',fontsize=9)
    fig.text(.035,.03,'Reference tree footprints are estimates. Open cells do not guarantee hero clearance or connections across cliff edges. Reference pathing: ¼ tile; GotA terrain: 1 tile.',color='#94aaa0',fontsize=9)
    fig.subplots_adjust(left=.035,right=.98,top=.89,bottom=.15,wspace=.12)
    args.output.parent.mkdir(parents=True,exist_ok=True);fig.savefig(args.output,dpi=150,facecolor=fig.get_facecolor());plt.close(fig)
    result={title:metrics(d) for title,d in zip(titles,datasets)}
    args.output.with_suffix('.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))

if __name__=='__main__':main()

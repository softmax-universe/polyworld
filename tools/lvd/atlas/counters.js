'use strict';

// Only the fielded unit can earn a counter. Keep different budgets as separate tests.
function counterData(cases) {
  const units = {
    Soldiers: ['Soldiers','Soldier',480,212],
    Riders: ['Riders','Rider',273,346],
    Archers: ['Archers','Archer',687,346],
    Catapults: ['Catapults','Catapult',480,511],
    GuardTowers: ['Guard towers','GuardTowers',103,108],
    CannonTowers: ['Cannon towers','CannonTowers',103,480],
    Spiders: ['Spiders','Spider',857,108],
    Skeletons: ['Skeletons','Skeleton',857,480],
    Daemon: ['Daemon','Daemon',480,67],
    Workers: ['Workers','Worker',104,295],
    Mages: ['Warlocks','Warlock',672,132],
    Necrolytes: ['Necrolytes','Necrolyte',856,295]
  };
  const keys=Object.keys(units), pairs=[], related=new Map(keys.map(k=>[k,[]]));
  const fielded=a=>summons[a.summon]||a.kind;
  const pairFor=(a,b)=>pairs.find(p=>p.units.includes(a)&&p.units.includes(b)&&a!==b);
  keys.forEach((a,i)=>keys.slice(i+1).forEach(b=>{
    pairs.push({key:a+'-'+b,units:[a,b],tests:[]});
  }));
  for(const c of cases){
    if(c.group===4)continue;
    const sides=[c.a,c.b], [a,b]=sides.map(fielded);
    const mixed=sides.some(u=>u.soldiers||u.healers);
    if(!mixed&&a!==b)pairFor(a,b).tests.push(c);
    for(const u of sides){
      if(u.summon)related.get(u.kind).push(c);
      if(u.healers)related.get('Necrolytes').push(c);
    }
  }
  const tested=pairs.filter(p=>p.tests.length), missing=pairs.filter(p=>!p.tests.length);
  for(const p of tested){
    p.results=new Set();
    p.goals=new Set();
    for(const c of p.tests){
      p.goals.add(fielded(c.a));
      if(c.wA>=groupTarget(c))p.results.add(fielded(c.a));
      if(c.wB>=groupTarget(c))p.results.add(fielded(c.b));
    }
  }
  return {units,keys,pairs,tested,missing,related};
}

let counterChart;
function openCounters(push){
  stopPreview();
  film.pause();
  $('featured').hidden=$('browse').hidden=document.querySelector('footer a').hidden=true;
  $('counters').hidden=false;
  for(const b of $('sections').children)b.setAttribute('aria-pressed',b.id==='countersTab');
  document.title='Counter chart · Balance Atlas';
  if(push)history.pushState(null,'','#counters');
  counterChart??=createCounterChart(counterData(battles));
  counterChart();
  window.scrollTo(0,0);
}

function createCounterChart({units,keys,pairs,tested,missing,related}){
  const root=$('counters');
  const triangle=['Soldiers','Riders','Archers'];
  const active=keys.filter(k=>tested.some(p=>p.units.includes(k)));
  const reserve=keys.filter(k=>!active.includes(k));
  const name=k=>units[k][0];
  const img=k=>`<img alt="" draggable="false" src="assets/counter-${units[k][1]}.png">`;
  const unitButton=k=>{
    const n=missing.filter(p=>p.units.includes(k)).length;
    return `<button data-unit="${k}" aria-label="${name(k)}" aria-pressed="false">${img(k)}<span>${name(k)}</span><em title="${n} missing pairs">${n}</em></button>`;
  };
  root.innerHTML=`
    <div class="charthead">
      <div><h2 id="counterTitle">Counter chart</h2>
        <p>Select a unit to trace its counters or an arrow to see the battles.</p></div>
      <div class="charttools">
        <div role="group" aria-label="Arrow direction">
          <button data-mode="results">Results</button><button data-mode="goals">Goals</button>
        </div>
        <button class="outline" data-view="missing">Missing pairs <b>${missing.length}</b></button>
      </div>
    </div>
    <div class="chartbody">
      <div class="mapwrap">
        <div id="counterMap">
          <svg id="paths" aria-label="Tested pairs"></svg>
          ${active.map(unitButton).join('')}
        </div>
        <div class="reserve" ${reserve.length?'':'hidden'}>
          <span>No direct tests</span>${reserve.map(unitButton).join('')}
        </div>
      </div>
      <aside id="inspector" aria-label="Matchup details">
        <div class="paneltabs">
          <button data-view="triangle">${icon('network')}Triangle</button>
          <button data-view="all">Tested <b>${tested.length}</b></button>
        </div>
        <div id="pairInfo" aria-live="polite"></div>
      </aside>
    </div>
    <div class="chartkey" id="chartKey"></div>`;
  const map=$('counterMap'), svg=$('paths'), info=$('pairInfo');
  let view,mode,focus,chosen,previous;
  const pairByKey=k=>pairs.find(p=>p.key===k);
  const inTriangle=p=>p.units.every(k=>triangle.includes(k));
  const engaged=p=>chosen?p===chosen:focus?p.units.includes(focus):view==='triangle'?inTriangle(p):view==='all';
  const summary=p=>{
    const [a,b]=p.units, d=p[mode];
    if(!d||d.size===0)return [a,b,'vs'];
    if(d.size===2)return [a,b,'↔'];
    return d.has(a)?[a,b,'→']:[b,a,'→'];
  };
  const linkTitle=p=>{
    const [a,b,arrow]=summary(p);
    return name(a)+({'→':mode==='goals'?' targets ':' counters ','↔':' and ','vs':' versus '}[arrow])+name(b);
  };

  // Quadratic bends keep the long diagonals clear of the other unit portraits.
  const bends={
    'Riders-Archers':[0,26],
    'GuardTowers-Daemon':[-10,-40], 'Spiders-Daemon':[10,-40],
    'CannonTowers-Daemon':[-248,-62], 'Skeletons-Daemon':[248,-62],
    'Soldiers-GuardTowers':[0,-41], 'Soldiers-Spiders':[0,-41],
    'Soldiers-CannonTowers':[-115,-125], 'Soldiers-Skeletons':[115,-125],
    'Riders-GuardTowers':[-58,25], 'Archers-Spiders':[58,25],
    'Riders-CannonTowers':[-18,-4], 'Archers-Skeletons':[18,-4],
    'Riders-Spiders':[110,86], 'Archers-GuardTowers':[-110,86],
    'Riders-Skeletons':[30,62], 'Archers-CannonTowers':[-30,62],
    'Catapults-GuardTowers':[85,-72], 'Catapults-Spiders':[-85,-72],
    'Catapults-CannonTowers':[-10,54], 'Catapults-Skeletons':[10,54]
  };
  function draw(){
    const small=matchMedia('(max-width:630px)').matches;
    const w=small?560:960,h=small?650:590;
    const points={};
    svg.setAttribute('viewBox',`0 0 ${w} ${h}`);
    for(const k of active){
      const [,,x,y]=units[k];
      points[k]=[x*w/960,y*h/590];
      const button=map.querySelector('[data-unit="'+k+'"]');
      button.style.left=x/9.6+'%';
      button.style.top=y/5.9+'%';
      const lit=chosen?chosen.units.includes(k):k===focus||view==='triangle'&&triangle.includes(k);
      const gap=focus&&missing.some(p=>p.units.includes(k)&&p.units.includes(focus));
      button.classList.toggle('lit',lit);
      button.classList.toggle('gap',!!gap);
    }
    function edge(p){
      const [a,b]=p.units, from=points[a], to=points[b];
      const bend=bends[p.key]||[0,0];
      const ctrl=from.map((v,i)=>(v+to[i])/2+bend[i]*(i?h/590:w/960));
      const at=t=>from.map((v,i)=>v*(1-t)**2+2*t*(1-t)*ctrl[i]+to[i]*t*t);
      // Clip the shaft and arrowheads to each medallion, including its nameplate.
      function trim(start){
        const origin=start?from:to, scale=small?0.73:1;
        let lo=0,hi=0.5;
        for(let i=0;i<12;i++){
          const t=(lo+hi)/2,[x,y]=at(start?t:1-t);
          const dx=Math.abs(x-origin[0])/scale,dy=(y-origin[1])/scale;
          if(Math.hypot(dx,dy)<58||(dy>27&&dy<65&&dx<59))lo=t;
          else hi=t;
        }
        return start?hi:1-hi;
      }
      const first=trim(true),last=trim(false);
      const start=at(first),end=at(last);
      const middle=start.map((v,i)=>v+(last-first)*((1-first)*(ctrl[i]-from[i])+first*(to[i]-ctrl[i])));
      const path=`M${start} Q${middle} ${end}`;
      const d=p[mode];
      function tip(t,dir,target){
        const [x,y]=at(t), [x2,y2]=at(t+dir*0.002);
        const angle=Math.atan2(y-y2,x-x2)*180/Math.PI;
        const defense=mode==='goals'&&!p.tests.some(c=>c.goal==='winA'&&(summons[c.b.summon]||c.b.kind)===target);
        return `<path class="tip${defense?' defense':''}" data-to="${target}" transform="translate(${x} ${y}) rotate(${angle}) scale(${small?0.8:1})" d="M0 0L-16 -7L-12 0L-16 7Z"/>`;
      }
      return `<g data-edge="${p.key}" role="button" tabindex="0" aria-label="${linkTitle(p)}"
          class="${engaged(p)?'strong':'soft'} ${!d.size?'unclear':''}">
        <title>${linkTitle(p)}</title>
        <path class="hit" d="${path}"/><path class="shaft" d="${path}"/>
        ${d.has(b)?tip(first,1,a):''}${d.has(a)?tip(last,-1,b):''}</g>`;
    }
    svg.innerHTML=tested.slice().sort((a,b)=>Number(engaged(a))-Number(engaged(b))).map(edge).join('');
  }

  function pairRow(p){
    const [a,b,arrow]=summary(p);
    return `<button class="duel" data-view="${p.key}" aria-label="${linkTitle(p)}">
      ${img(a)}<span>${name(a)} <i>${arrow}</i> ${name(b)}</span>${img(b)}${icon('next')}</button>`;
  }
  function battleRow(c){
    const goal={winA:'Win',holdA:'Hold',surviveA:'Outlast'}[c.goal];
    const armyInfo=a=>label(a)+(a.summon?' · '+packageText(a):'');
    return `<button class="duel recording" data-film="${c.id}">
      <span class="shot"><img src="media/${c.id}.png" alt="">${icon('play')}</span>
      <span><strong>${armyInfo(c.a)} vs ${armyInfo(c.b)}</strong>
        <small>${fmt(c.a.cost)} vs ${fmt(c.b.cost)} gold equivalent</small>
        <small>${c.wA} – ${c.wB} wins${c.other?' · '+c.other+' undecided':''}</small>
        <small class="${c.met>=groupTarget(c)?'meets':'misses'}">${goal} with ${army(c.a)} · ${c.met}/${c.trials.length} met</small>
      </span></button>`;
  }
  const headings=(text,n)=>`<h4>${text} <b>${n}</b></h4>`;
  const note=s=>`<p>${s}</p>`;
  const back=(where,title)=>`<button class="return" data-view="${where}">${icon('back')}${title}</button>`;
  function panel(){
    if(chosen){
      const [a,b]=chosen.units;
      const origin=previous||(!chosen.tests.length?'missing':inTriangle(chosen)?'triangle':'all');
      const title=units[origin]?name(origin):({triangle:'Field triangle',all:'Tested pairs',missing:'Missing pairs'})[origin];
      const chip=k=>`<button data-view="${k}">${img(k)}${name(k)}</button>`;
      return back(origin,title)+`<div class="duelunits">${chip(a)}<i>vs</i>${chip(b)}</div>`+
        (chosen.tests.length?headings('Recorded battles',chosen.tests.length)+chosen.tests.map(battleRow).join('')+
          note('Select a recording to play trial 1. Win counts follow the army order above.') :
          '<h3>No direct test</h3>'+note('These units have no head-to-head battle in this version. Select either unit to explore its other matchups.'));
    }
    if(focus){
      const fights=tested.filter(p=>p.units.includes(focus));
      const gaps=missing.filter(p=>p.units.includes(focus));
      const support=related.get(focus);
      const other=p=>p.units.find(k=>k!==focus);
      return `<h3>${name(focus)}</h3>`+
        note(`${fights.length} of ${keys.length-1} opponents tested`)+
        (gaps.length?headings('Missing',gaps.length)+`<div class="gaps">${gaps.map(p=>
          `<button data-view="${p.key}">${name(other(p))}</button>`).join('')}</div>`:'')+
        (fights.length?headings('Tested',fights.length)+fights.map(pairRow).join(''):'')+
        (support.length?headings('Support & summoning',support.length)+support.map(battleRow).join(''):'');
    }
    if(view==='triangle'){
      return '<h3>Field triangle</h3>'+
        note(mode==='results'?'Gold arrows point from the winner to the unit it beats.':'Arrows start at the side with the goal. A hollow tip means hold or outlast.')+
        tested.filter(inTriangle).map(pairRow).join('')+
        `<div class="coverage">
          <h4>Matchup coverage</h4>
          <strong>${tested.length} <span>of ${pairs.length} pairs tested</span></strong>
          <meter min="0" max="${pairs.length}" value="${tested.length}" aria-label="Tested pairs"></meter>
          <button data-view="missing">Explore ${missing.length} missing pairs ${icon('arrow')}</button>
        </div>`;
    }
    const gaps=view==='missing',list=gaps?missing:tested;
    return `<h3>${gaps?'Missing':'Tested'} pairs</h3>`+
      note(gaps?'Numbers show how many direct tests each unit is missing. Select a unit to see its list.':
        'Choose a pair to check army sizes, costs and battle results.')+list.map(pairRow).join('');
  }

  function update(){
    const [,layer,unit]=location.hash.split('/');
    mode=layer==='goals'?'goals':'results';
    chosen=pairByKey(unit);
    focus=keys.includes(unit)?unit:null;
    view=chosen||focus||['missing','all'].includes(unit)?unit:'triangle';
    for(const b of root.querySelectorAll('[data-mode]'))b.setAttribute('aria-pressed',mode===b.dataset.mode);
    for(const b of root.querySelectorAll('[data-unit]')){
      b.setAttribute('aria-pressed',focus===b.dataset.unit);
      b.classList.toggle('paired',!!chosen?.units.includes(b.dataset.unit));
    }
    for(const b of root.querySelectorAll('.paneltabs button,.charttools [data-view]'))b.setAttribute('aria-pressed',view===b.dataset.view);
    root.dataset.view=view;
    root.dataset.mode=mode;
    draw();
    info.innerHTML=panel();
    info.scrollTop=0;
    $('chartKey').innerHTML=mode==='results'?
      `<span><i>→</i> At least ${pct(db.target)} wins</span><span><i>↔</i> Winner varies by army size</span><span><i>···</i> No clear winner</span><span>No line · No direct test</span>`:
      '<span><i>→</i> Win</span><span><i>▷</i> Hold or outlast</span><span><i>↔</i> Goals in both directions</span><span>No line · No direct test</span>';
  }
  root.addEventListener('click',e=>{
    const target=e.target.closest('button,[data-edge]');
    if(!target)return;
    const d=target.dataset;
    if(d.film){
      pick(battles.find(c=>c.id===d.film),true,true);
      $('toggle').focus({preventScroll:true});
      return;
    }
    const key=d.unit||d.edge||d.view;
    const next=d.mode?view:key===view&&view!=='triangle'?'triangle':key;
    if(!d.mode)previous=pairByKey(next)&&!chosen?view:null;
    const inPanel=info.contains(target);
    history.replaceState(null,'','#counters/'+(d.mode||mode)+'/'+next);
    update();
    if(inPanel||d.edge)info.querySelector('button')?.focus({preventScroll:true});
    if(matchMedia('(max-width:1000px)').matches&&(d.edge||d.unit||d.view==='missing')){
      $('inspector').scrollIntoView({block:'nearest'});
    }
  });
  svg.addEventListener('keydown',e=>{
    if(e.key==='Enter'||e.key===' '){
      e.preventDefault();
      e.target.dispatchEvent(new MouseEvent('click',{bubbles:true}));
    }
  });
  new ResizeObserver(()=>{if(!root.hidden)draw()}).observe(map);
  return update;
}

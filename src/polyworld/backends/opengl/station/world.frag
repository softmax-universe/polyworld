// Material, probe and weathering functions ported from materials.ts,
// foliage.ts and patina.ts in norio/tokyo-platform (MIT).
in vec3 pos, geom;
in vec2 st;
in vec4 paint;
out vec4 rgb;
uniform sampler3D probes;
uniform samplerCube environment;
uniform bool capturing;
uniform sampler2D albedo, normalMap, aggregate, scuffs, erosion, moss, rust, litter, bank;
uniform sampler2D windowLight, orm;
uniform bool litWindows, hasOrm;
uniform vec3 tint, emission, offset;
uniform float roughness, metal, opacity, cutoff, strength, ao, nose;
uniform bool textured, packedRoughness, emissionMap, paintGlow, organic;
uniform int finish;
const float PI = 3.14159265;

// Probe texels are six side-by-side 32 x 12 x 224 half-float volumes.
vec3 irradiance(vec3 n){
  float ext=smoothstep(6.4,8.,abs(pos.x))+smoothstep(51.,56.,abs(pos.z))
            +smoothstep(3.9,5.,pos.y)+smoothstep(.3,1.8,-pos.y);
  vec3 outside=mix(vec3(.125,.098,.082),vec3(.48,.57,.73),n.y*.5+.5);
  if (ext>=1.) return outside;
  vec3 size=vec3(32.,12.,224.);
  vec3 p=(pos+n*.185-vec3(-7.75,-.75,-55.75))*2.;
  vec3 uv=(clamp(p,vec3(0.),size-1.)+.5)/size;
  vec3 face=(vec3(1.,3.,5.)-step(vec3(0.),n)+uv.x)/6.;
  vec3 w=n*n;
  return mix(w.x*textureLod(probes,vec3(face.x,uv.yz),0.).rgb+
             w.y*textureLod(probes,vec3(face.y,uv.yz),0.).rgb+
             w.z*textureLod(probes,vec3(face.z,uv.yz),0.).rgb,outside,ext);
}

vec3 slopeNormal(vec3 n, vec2 slope){
  vec3 dx=cross(dFdy(pos),n), dy=cross(n,dFdx(pos));
  vec3 t=dx*dFdx(st.x)+dy*dFdy(st.x);
  vec3 b=dx*dFdx(st.y)+dy*dFdy(st.y);
  float scale=inversesqrt(max(max(dot(t,t),dot(b,b)),1e-15));
  return normalize(n*sqrt(max(.01,1.-dot(slope,slope)))+(t*slope.x+b*slope.y)*scale);
}

void paving(inout vec3 base, inout float r, inout vec3 n) {
  vec2 tiles=pos.xz/(finish==3 ? vec2(.32,.45) : vec2(.295,.59));
  vec2 g=fract(tiles)-.5, dist=.5-abs(g), w=min(fwidth(tiles),vec2(.28));
  vec2 grout=1.-smoothstep(vec2(.003,.001)-w*.5,vec2(.009,.005)+w*.5,dist);
  vec2 bevel=(1.-smoothstep(vec2(.002),vec2(.019,.012)+w*.45,dist))
            *(1.-smoothstep(vec2(.024),vec2(.097),w));
  float t=fract(fract(dot(floor(tiles),vec2(.06711,.5306)))*52.982);
  float groove=max(grout.x,grout.y);
  float scuff=texture(scuffs,pos.xz*.126).r;
  float pits=texture(aggregate,pos.xz*.525).g;
  float dirt=texture(aggregate,pos.xz*.089).g;
  float edge=1.-smoothstep(0.,.43,abs(abs(pos.x)-3.));
  base*=vec3(.96,.99,1.)*(.875+t*.2)*(.97+clamp((pits-.108)*1.12,-.13,.21))
        *clamp(scuff*1.05-.05,.28,1.)*mix(.965,1.125,smoothstep(.06,.29,dirt))
        *(1.-edge*.22)*(1.-groove*.71);
  r=clamp(r-.105+t*.072+groove*.35+abs(pits-.09)*.34+(1.-scuff)*.36,.32,.94);
  n=normalize(n+vec3(sign(g.x)*bevel.x,0.,sign(g.y)*bevel.y)*.184);
}

void patina(inout vec3 base, inout float r, inout float m, inout vec3 n, bool pavement){
  vec3 dir=abs(geom);
  vec2 q=dir.y>.68 ? pos.xz : vec2(dir.x>.7 ? pos.z-offset.z : pos.x,-pos.y);
  if(mode!=1){
    if (pavement || textured || opacity<1. || length(emission)>0.) return;
    q.y= -q.y;
    float fine=texture(aggregate,q*.78).g;
    float stains=texture(aggregate,q*vec2(.21,.094)).g;
    float cracks=texture(scuffs,q*.4).r;
    float pits=smoothstep(.21,.52,fine*1.2+stains*.3);
    base*=clamp(.86+min(.31,fine)*.84+(stains-.11)*.66,.54,1.23)*(.74+cracks*.26)
         *(1.-(1.-smoothstep(.018,.51,abs(pos.y)))*(.14+stains*.46));
    base=mix(base,vec3(.106,.056,.027),pits*.4*(1.-m*.6));
    r=clamp(r+pits*.25+(1.-cracks)*.22,.08,.98);
    return;
  }
  if (organic) return;
  float stain=texture(erosion,q*.143).r;
  vec3 detail=texture(erosion,q*.851).rgb;
  float runs=texture(erosion,q*vec2(2.64,.149)).r;
  float grain=texture(aggregate,q*.7).r;
  float seam=texture(erosion,q*.151).g;
  vec3 velvet=vec3(.098,.233,.019)*(.26+detail.r*.85+grain*2.24);
  vec3 green=mix(texture(moss,q*.39).rgb*vec3(1.08,1.77,.94),velvet,.43);
  float mask=stain*.58+detail.r*.35+runs*.26+detail.b*.076+.052+grain*.63;
  float solid=smoothstep(.08,.52,m);
  float loss=smoothstep(.77,1.08,mask+solid*.078);
  float relief=grain*.002+detail.r*.0014+loss*.00085-seam*.002;
  if (pavement){
    float edge=abs(pos.x);
    float banks=1.-smoothstep(.21,1.23,min(edge,abs(edge-3.86)));
    float margin=(texture(bank,q/vec2(8.5,108.)+.5).r-.5)*1.244;
    float rim=1.-smoothstep(.015,.35,abs(margin));
    float growth=smoothstep(.623,.851,stain*.57+detail.r*.46+grain*.69+banks*.29+rim*.31);
    vec3 ground=mix(green,texture(litter,q*.364).rgb,smoothstep(.7,.95,stain)*.47);
    float pool=smoothstep(-.022,.091,margin);
    base=mix(base*1.27*(.57+detail.r),ground,growth*(1.-pool*.81))*(1.-seam*.81);
    relief=(relief+growth*.006+dot(base,vec3(.3,.62,.08))*.006-seam*.009)*(1.-pool*.7);
    r=.9;
  } else {
    float corrosion=clamp(.07+solid*.84+step(2.8,pos.y)*.26,0.,.89);
    vec3 faded=pow(max(vec3(.001),mix(base,vec3(dot(base,vec3(.26,.6,.14))),.43)),vec3(.84))
               *vec3(.89,.93,.887);
    if(finish==4){loss*=.47;corrosion=.3;faded*=1.14;}
    vec3 oxide=texture(rust,q*vec2(.445,.42)).rgb;
    vec3 scale=mix(vec3(.115,.124,.103)*(grain*4.+.5),oxide,corrosion);
    vec3 worn=mix(faded,scale,loss*.94)*clamp(.89+grain*.22+detail.r*.26-
      smoothstep(.47,.99,mask)*.35-seam*.25,.14,1.05);
    float growth=smoothstep(.92,1.21,mask+(1.-smoothstep(.05,.89,abs(pos.y)))*.348+step(.68,dir.y)*.141);
    vec3 finishColor=mix(worn,green,growth*.94);
    if (pos.y < -1.07 && abs(abs(pos.x)-6.3)<2.05) {
      float gauge=abs(abs(pos.x)-5.99);
      bool rail=abs(gauge-.5675)<.083 && pos.y> -1.27;
      finishColor=rail ? mix(vec3(.37,.12,.04),oxide,.48) :
        mix(base*vec3(1.47,1.34,1.14),green,.72*smoothstep(.54,.87,detail.r*.66+stain*.41+grain*.22));
    }
    base=finishColor;
    r=clamp(.66+detail.r*.27-solid*.14,.47,1.);
  }
  m*=.24*(1.-loss);
  vec3 dx=dFdx(pos), dy=dFdy(pos), rx=cross(dy,n), ry=cross(n,dx);
  float det=dot(dx,rx);
  n=normalize(n-sign(det)*(rx*dFdx(relief)+ry*dFdy(relief))/max(abs(det),.000001));
}

float visibility(vec3 n){
  vec3 p=pos+n*.008+sun*.002873;
  vec3 shadow=(lightVP*vec4(p,1.)).xyz*.5+.5;
  float v=1.;
  if(all(lessThan(abs(shadow-.5),vec3(.5)))){
    float angle=6.2831853*fract(52.9829189*fract(dot(gl_FragCoord.xy,vec2(.06711056,.00583715))));
    vec2 radius=1.58/vec2(textureSize(sunDepth,0));
    v=0.;
    for(int i=0;i<5;i++){
      vec2 offset=radius*sqrt((float(i)+.5)/5.)*vec2(cos(angle),sin(angle));
      v+=.2*texture(sunDepth,shadow+vec3(offset,0.));
      angle+=2.3999632;
    }
  }
  if(mode!=1 && offset.x==0.){
    vec3 a=(vec3(-7.42,-.37,nose-240.)-pos)/sun;
    vec3 b=(vec3(-4.56,2.72,nose)-pos)/sun;
    vec3 l=min(a,b), h=max(a,b);
    v*=1.-smoothstep(0.,.138,min(h.x,min(h.y,h.z))-max(0.,max(l.x,max(l.y,l.z))));
  }
  return v;
}

void main(){
  vec4 texel=textured ? texture(albedo,st) : vec4(1.);
  if(texel.a < cutoff) discard;
  vec3 n=normalize(gl_FrontFacing ? geom : -geom);
  if (strength!=0.) n=slopeNormal(n,(texture(normalMap,st).rg*2.-1.)*strength);
  vec3 base=tint*paint.rgb*texel.rgb;
  float r=finish==1 ? st.x : roughness*(packedRoughness ? texel.a : 1.);
  float m=finish==1 ? st.y : metal;
  if(hasOrm){
    vec2 rm=texture(orm,st).gb;
    r*=rm.x;
    m*=rm.y;
  }
  bool tile=finish==2 || finish==3;
  if(tile) paving(base,r,n);
  patina(base,r,m,n,tile);
  vec3 view=normalize(eye-pos), halfV=normalize(view+sun);
  float nl=dot(n,sun), nv=max(.001,dot(n,view)), nh=max(dot(n,halfV),0.);
  r=clamp(r,.065,1.);
  float a2=r*r*r*r, d=nh*nh*(a2-1.)+1.;
  float g=.5/max(.00001,max(nl,0.)*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2));
  vec3 f0=mix(vec3(.04),base,m);
  float fresnel=pow(clamp(1.-dot(view,halfV),0.,1.),5.);
  vec3 f=f0+(1.-f0)*fresnel;
  vec3 diffuse=base*(1.-m);
  vec3 direct=(diffuse*.96*(1.-fresnel)+f*g*a2/max(d*d,.0000001))*max(nl,0.)/PI;
  vec3 ambient=irradiance(n);
  // Split-sum environment BRDF and multiple scattering compensation.
  vec4 k=vec4(-1.,-.0275,-.572,.022)*r+vec4(1.,.0425,1.04,-.04);
  vec2 ab=vec2(-1.04,1.04)*(min(k.x*k.x,exp2(-9.28*nv))*k.x+k.y)+k.zw;
  vec3 single=f0*ab.x+ab.y;
  float missing=1.-ab.x-ab.y;
  vec3 avg=f0+(1.-f0)/21.;
  vec3 multi=single*avg*missing/(1.-avg*missing);
  float dielectric=(.04*ab.x+ab.y)/(1.-(.04+.96/21.)*missing);
  vec3 bounce=ambient*(diffuse*(1.-dielectric)+multi)*(mode==1 ? 1.28 : 1.);
  if(!capturing){
    vec3 refl=normalize(mix(reflect(-view,n),n,a2));
    bounce+=textureLod(environment,refl,5.*r*(2.-r)).rgb*single*.88;
  }
  if (finish>=5){
    float thickness=finish==6 ? 1.04-.51*smoothstep(.04,.45,texel.g)+4.*(1.-smoothstep(-.005,.04,texel.g-texel.r))
                    : finish==7 ? st.x : mix(1.25,.4,fract(st.y*2.));
    vec3 tau=vec3(.82,.73,1.95)*thickness;
    vec3 trans=mix(base,sqrt(base),.54)*exp(-tau);
    float phase=.7296*pow(max(.01,1.2704+1.04*dot(view,sun)),-1.5);
    direct+=trans*exp(-tau*.42*(1.-abs(nl)))*max(0.,(.24-nl)/1.24)*(.63+.33*phase)/PI;
    bounce+=irradiance(-n)*trans*.46;
  }
  vec3 power=mode==1 ? vec3(9.6,9.26,8.12) : vec3(15.8,9.18,4.77);
  direct*=power*visibility(n);
  vec3 glow=emission*paint.a*(paintGlow ? base : litWindows ? texture(windowLight,st).rgb :
    emissionMap ? texel.rgb : vec3(1.));
  bounce*=mix(1.,texel.a,ao);
  vec3 color=direct+bounce;
  if(transit.x>=0.){
    // The light failure travels out from the player. Only every third
    // emergency tube retains power at the height of the eclipse.
    float t=transit.x, corona=transit.z;
    float delay=clamp((pos.z-transit.w)*.021,-.53,.61);
    float loss=smoothstep(.52,.596,t-delay)*(1.-smoothstep(12.53,12.63,t+delay*.78));
    float alive=step(1.5,mod(floor(pos.z*.25),3.));
    float bulb=step(3.14,pos.y)*step(pos.y,3.25);
    vec3 electrical=mix(vec3(1.),vec3(.061,.118,.18),loss);
    glow*=electrical*mix(vec3(1.),mix(vec3(.045),vec3(1.1,2.77,3.21),alive*corona),loss*bulb);
    float night=smoothstep(.46,1.,t-delay)*(1.-smoothstep(12.25,12.71,t+delay*.46));
    float surge=exp(-9.*abs(t-2.26-delay*.75))+.84*exp(-7.*abs(t-12.25-delay*.39));
    float phase=sin(motionTime*3.04+pos.z*.23);
    vec3 shade=bounce*vec3(.036,.119,.211)*(.53+corona*.62);
    shade+=direct*(vec3(.26,.088,.028)*corona*(1.+.071*phase)+vec3(.012,.035,.058));
    vec3 lamp=vec3(sign(pos.x)*2.97,3.2,floor((pos.z-4.)/12.)*12.+10.)-pos;
    lamp.z=sign(lamp.z)*max(0.,abs(lamp.z)-1.28);
    shade+=vec3(.057,.238,.385)*max(0.,dot(n,normalize(lamp+.0001)))*base*corona/(1.+dot(lamp,lamp)*.15);
    color=mix(color,shade,night)+surge*(direct*vec3(1.4,.96,.72)+base*vec3(.63,.45,.26));
  }
  vec3 haze=mode==1 ? vec3(.255,.529,.83) : mix(vec3(.65,.556,.46),vec3(.037,.082,.106),transit.y);
  float fog=(mode==1 ? .0079 : .0076+.003*transit.y)/gl_FragCoord.w;
  rgb=vec4(mix(haze,color+glow,exp(-fog*fog)),opacity*(packedRoughness || ao>0. ? 1. : texel.a));
}

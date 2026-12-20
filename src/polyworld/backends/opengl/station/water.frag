// Reflection, refraction and caustics for both water levels. Adapted
// from water.ts, ripples.ts and ssr.ts in norio/tokyo-platform (MIT).
uniform sampler2D waves, bank, erosion;
uniform samplerCube environment;
uniform vec3 steps[6];

// Ray march in homogeneous clip coordinates, matching the spacing in ssr.ts.
// Clip W is the linear view depth for our perspective projection.
float gap(vec2 st, float w){
  const float nearPlane=.045, farPlane=420.;
  float d=depthAt(st);
  return w-(nearPlane*farPlane)/(farPlane-d*(farPlane-nearPlane));
}
vec3 traceWater(vec3 hit, vec3 reflected){
  vec4 origin=vp*vec4(hit,1.), dir=vp*vec4(reflected,0.);
  bool inFront=true;
  float last=0.;
  for(int i=1;i<=40;i++){
    float j=float(i);
    float t=.018+j*(.042+j*(.011+j*.00062));
    vec4 q=origin+t*dir;
    vec2 st=q.xy/q.w*.5+.5;
    if(q.w<=.05 || any(greaterThan(abs(st-.5),vec2(.5))))break;
    float delta=gap(st,q.w);
    if(inFront && delta>=0.){
      float lo=last, hi=t, residual=delta;
      for(int k=0;k<5;k++){
        float mid=(lo+hi)*.5;
        vec4 p=origin+mid*dir;
        vec2 m=p.xy/p.w*.5+.5;
        float d=gap(m,p.w);
        if(d>=0.){hi=mid;st=m;residual=d;}
        else lo=mid;
      }
      float thickness=.04+(origin.w+dir.w*hi)*.012;
      if(residual<thickness){
        vec2 edge=min(st,1.-st);
        float fade=smoothstep(.003,.054,min(edge.x,edge.y));
        return vec3(st,fade*(1.-smoothstep(thickness*.24,thickness,residual)));
      }
    }
    inFront=delta<0.;
    last=t;
  }
  return vec3(0.);
}
vec2 ring(vec2 delta, float age, float speed) {
  float r=length(delta), x=r-age*speed;
  float band=exp(-abs(x)*11.)+.44*exp(-abs(x+.19)*6.);
  return delta/max(.014,r)*cos(x*59.)*band*smoothstep(0.,.09,age)*(1.-smoothstep(.17,1.68,age));
}
vec2 waterSlope(vec2 p, bool channel){
  vec2 drift=vec2(.028,-.052)*time;
  vec2 a=textureLod(waves,p*vec2(.33,.51)+drift,0.).rg-.5;
  vec2 b=textureLod(waves,p.yx*vec2(.61,.38)-drift*.77,0.).gr-.5;
  vec2 c=textureLod(waves,p*vec2(1.64,2.1)+drift*1.62,0.).rg-.5;
  vec2 slope=(a*.047+b*.031+c*.015)*(channel ? 1. : .33);
  vec2 cell=floor(p*.48);
  float seed=noise(cell);
  vec2 origin=(cell+.3+vec2(seed,noise(cell+16.))*.4)/.48;
  slope+=ring(p-origin,mod(time+seed*24.,4.8),.47)*.023;
  if(!channel){
    for(int i=0;i<6;i++){
      float age=time-steps[i].z;
      if(age<1.68) slope+=ring(p-steps[i].xy,age,.9)*.13;
    }
  }
  return slope;
}
vec3 water(vec3 base, vec2 u, vec3 bottom, vec3 ray, inout float viewDepth){
  bool channel=bottom.y<-.5;
  float level=channel ? -.5 : .008;
  if(ray.y>=0. || bottom.y>=level) return base;
  float dist=(level-eye.y)/ray.y;
  vec3 hit=eye+ray*dist;
  vec2 p=hit.xz;
  float wet=1.;
  if(channel){
    bool stairs=abs(p.x)<.96 && p.y< -12. && p.y> -19.5;
    if(abs(p.x)>8.35 || abs(p.y)>177. ||
        (abs(p.x)<4.25 && abs(p.y)<54. && !stairs)) return base;
  }else{
    if(bottom.y<-.014 || abs(p.x)>4.25 || abs(p.y)>54.) return base;
    wet=smoothstep(-.018,.026,(textureLod(bank,p/vec2(8.5,108.)+.5,0.).r-.5)*1.244);
    if(wet<=0.) return base;
  }
  viewDepth=max(1.,(vp*vec4(hit,1.)).w);
  vec2 slope=waterSlope(p,channel)*(1.-.83*smoothstep(6.,25.,dist));
  vec3 n=normalize(vec3(slope.x,1.,slope.y));
  vec3 reflected=reflect(ray,n);
  vec3 trace=reflected.y>0. ? traceWater(hit,reflected) : vec3(0.);
  vec3 mirror=mix(textureLod(environment,reflected,.95).rgb,
                  textureLod(frame,trace.xy,0.).rgb,trace.z);
  float fresnel=.024+.957*pow(1.-clamp(dot(n,-ray),0.,1.),4.7);
  float lit=shadeAt(hit+vec3(0.,.019,0.));
  vec3 result;
  if(channel){
    vec3 refracted=refract(ray,n,.751);
    vec4 clip=vp*vec4(hit+refracted*(.69/max(-refracted.y,.3)),1.);
    vec2 bent=mix(u,clip.xy/clip.w*.5+.5,.24)+slope*.116;
    vec3 candidate=worldAt(bent,depthAt(bent));
    if(all(lessThan(abs(bent-.5),vec2(.499))) && candidate.y<level && abs(candidate.x)<=8.36){
      bottom=candidate;
      base=contactColor(textureLod(frame,bent,0.).rgb,bent,surfaceAt(bent));
    }
    float depth=clamp(level-bottom.y,0.,2.);
    vec2 q=(bottom.xz+sun.xz*depth*.72)*.446, drift=vec2(.019,-.031)*time;
    float a=textureLod(waves,q+drift,0.).b;
    float b=textureLod(waves,q.yx*1.38-drift*.81,0.).b;
    float shimmer=min(2.6,(a*b*1.8+(a+b)*.54)*1.43)*shadeAt(bottom+vec3(0.,.045,0.))*smoothstep(0.,.34,depth);
    vec3 bed=base*(.93+shimmer);
    vec3 transmit=exp(-vec3(.66,.28,.19)*depth/max(-refracted.y,.3));
    vec3 scatter=mix(vec3(.009,.153,.205),vec3(.016,.47,.54),lit);
    scatter*=mix(vec3(.86,1.17,.83),vec3(.81,.82,1.17),textureLod(erosion,p*.123,0.).r);
    vec3 color=bed*transmit+scatter*(1.-transmit)*(.74+shimmer*.49);
    result=mix(color,mirror*vec3(.88,.99,1.04),min(.94,.047+fresnel*.86));
  }else{
    result=mix(base,mix(base*vec3(.53,.59,.61),mirror,min(.96,.25+fresnel*.95)),wet);
  }
  float spec=max(dot(reflected,sun),0.);
  result+=vec3(1.,.99,.91)*lit*wet*(pow(spec,1860.)*17.+pow(spec,140.)*.67);
  return mix(vec3(.255,.529,.83),result,exp(-dist*dist*.000045));
}

void main(){
  vec3 p=surfaceAt(uv);
  vec3 c=contactColor(textureLod(frame,uv,0.).rgb,uv,p);
  float viewDepth=max(1.,(vp*vec4(p,1.)).w);
  c=water(c,uv,p,normalize(p-eye),viewDepth);
  rgb=vec4(c,viewDepth);
}

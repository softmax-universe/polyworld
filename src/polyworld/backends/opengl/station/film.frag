// Native adaptation of water.ts and optics.ts in norio/tokyo-platform (MIT).
in vec2 uv;
out vec4 rgb;
uniform sampler2D frame, depthMap, trackMirror, puddleMirror, waves, bank;
uniform mat4 vp;
uniform vec3 steps[6];

float noise(vec2 p){return fract(52.982*fract(dot(p,vec2(.06711,.005837))));}
float depthAt(vec2 u){return textureLod(depthMap,u,0.).r;}
vec3 filmic(vec3 inputColor){
  vec3 x=max(inputColor-.004,vec3(0.));
  float y=dot(x,vec3(.24,.68,.08));
  x=mix(x,vec3(y),smoothstep(1.,4.,y)*.09);
  return clamp(x*(x*2.46+.04)/(x*(x*2.43+.76)+.147),0.,1.);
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
vec3 water(vec3 base, vec2 u, vec3 bottom, vec3 ray){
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
  vec2 slope=waterSlope(p,channel)*(1.-.83*smoothstep(6.,25.,dist));
  vec3 n=normalize(vec3(slope.x,1.,slope.y));
  vec3 reflected=reflect(ray,n);
  vec4 reflectedClip=vp*vec4(reflected*vec3(1.,-1.,1.),0.);
  vec2 lookup=reflectedClip.xy/reflectedClip.w*.5+.5;
  vec3 mirror=channel ? textureLod(trackMirror,lookup,0.).rgb : textureLod(puddleMirror,lookup,0.).rgb;
  float fresnel=.024+.957*pow(1.-clamp(dot(n,-ray),0.,1.),4.7);
  float lit=shadeAt(hit+vec3(0.,.019,0.));
  vec3 result;
  if(channel){
    float depth=clamp(level-bottom.y,0.,2.);
    vec2 q=(bottom.xz+sun.xz*depth*.72)*.446, drift=vec2(.019,-.031)*time;
    float a=textureLod(waves,q+drift,0.).b;
    float b=textureLod(waves,q.yx*1.38-drift*.81,0.).b;
    float shimmer=min(2.6,(a*b*1.8+(a+b)*.54)*1.43)*lit*smoothstep(0.,.34,depth);
    vec3 bed=textureLod(frame,u+slope*.116,0.).rgb*(.93+shimmer);
    vec3 transmit=exp(-vec3(.66,.28,.19)*depth/max(-refract(ray,n,.751).y,.3));
    vec3 scatter=mix(vec3(.009,.153,.205),vec3(.016,.47,.54),lit);
    vec3 color=bed*transmit+scatter*(1.-transmit)*(.74+shimmer*.49);
    result=mix(color,mirror*vec3(.88,.99,1.04),min(.94,.047+fresnel*.86));
  }else{
    result=mix(base,mix(base*vec3(.53,.59,.61),mirror,min(.96,.25+fresnel*.95)),wet);
  }
  float spec=max(dot(reflected,sun),0.);
  result+=vec3(1.,.99,.91)*lit*wet*(pow(spec,1860.)*17.+pow(spec,140.)*.67);
  return mix(vec3(.255,.529,.83),result,exp(-dist*dist*.000045));
}

vec3 sunlight(vec2 u){
  vec4 h=vp*vec4(eye+sun,1.);
  vec2 center=h.xy/h.w*.5+.5;
  if(h.w<.01 || max(abs(center.x-.5),abs(center.y-.5))>.49) return vec3(0.);
  float amount=0.;
  for(int i=0;i<5;i++){
    float t=float(i)*1.257;
    amount+=step(.999999,depthAt(center+.004*vec2(cos(t),sin(t))))*.2;
  }
  vec2 size=vec2(textureSize(frame,0));
  vec2 r=(u-center)*vec2(size.x/size.y,1.);
  float l=length(r);
  float star=pow(abs(cos(atan(r.y,r.x)*5.+.325)),68.)*exp(-l*47.);
  vec3 halo=vec3(1.,.462,.104)*(exp(-l*4.9)*.128+exp(-l*24.)*.52)+vec3(1.,.77,.47)*star*3.4;
  return halo*amount;
}

// Match the centres of the nearest depth texels even through lens distortion.
vec3 surfaceAt(vec2 u){
  vec2 size=vec2(textureSize(depthMap,0));
  return worldAt((floor(u*size)+.5)/size,depthAt(u));
}
float contact(vec2 u, vec3 p, float d, float jitter){
  if(d>40.) return 1.;
  vec2 px=1./vec2(textureSize(depthMap,0));
  vec3 dx=surfaceAt(u+vec2(px.x,0.))-p, dy=surfaceAt(u+vec2(0.,px.y))-p;
  vec3 n=normalize(cross(dx,dy));
  float occlusion=0.;
  for(int i=0;i<12;i++){
    float a=float(i)*2.4+jitter*6.28;
    vec2 tap=u+vec2(cos(a)*.56,sin(a))*(.018+float(i)*.029)/max(.8,d);
    vec3 v=surfaceAt(tap)-p;
    float len=length(v);
    occlusion+=max(0.,(dot(n,v)-.003)/max(.0001,len)-.07)*(1.-smoothstep(.04,.58,len));
  }
  return clamp(1.-occlusion*.165,.29,1.);
}

void main(){
  vec2 lens=uv*2.-1.;
  float r2=dot(lens,lens);
  vec2 u=lens*(.935+r2*.032)*.5+.5;
  vec2 ca=lens*r2*.00036;
  vec3 p=surfaceAt(u), ray=normalize(p-eye);
  float d=length(p-eye);
  float jitter=noise(gl_FragCoord.xy);
  vec3 c=vec3(textureLod(frame,u+ca,0.).r,textureLod(frame,u,0.).g,textureLod(frame,u-ca,0.).b);
  c*=mix(contact(u,p,d,jitter),1.,smoothstep(.35,1.,dot(c,vec3(.33))));
  if (mode==1) c=water(c,u,p,ray);
  vec3 flare=vec3(0.);
  for(int i=1;i<=5;i++){
    vec3 sampleColor=textureLod(frame,u,float(i)+.7).rgb;
    flare+=max(vec3(0.),min(vec3(9.),sampleColor)-.69)*.2;
  }
  c+=flare*(mode==1?.063:mode==2?.151:.105);
  if(mode!=2){
    float lit=0.;
    float len=min(39.,d);
    for(int i=0;i<20;i++) lit+=shadeAt(eye+ray*((float(i)+jitter)*len/20.));
    float phase=1./(.056+max(0.,1.-dot(ray,sun)));
    c+=(mode==1 ? vec3(.94,.98,.89) : vec3(1.,.557,.187))*lit*.05*len*(.00052+phase*.0004);
    c+=sunlight(u)*(mode==1 ? vec3(.71,1.26,2.1) : vec3(1.));
  }
  c*=1.-(mode==1?.109:.204)*r2;
  vec3 tone=filmic(c*(mode==1?1.15:1.08));
  float luma=dot(tone,vec3(.23,.69,.08));
  tone=mix(vec3(luma),tone,mode==1?1.086:.868);
  if(mode==1) tone*=mix(vec3(.78,.996,1.17),vec3(1.014,1.005,.978),smoothstep(.03,.55,luma));
  tone+=(mode==1 ? vec3(.0075,.018,.025) : vec3(.0015,.006,.012))*(1.-smoothstep(0.,.32,luma));
  tone=max(vec3(0.),tone);
  vec3 encoded=mix(12.92*tone,1.055*pow(tone,vec3(1./2.4))-.055,step(vec3(.0031308),tone));
  float grain=noise(gl_FragCoord.xy+fract(time*13.)*243.)-.5;
  rgb=vec4(encoded+grain*((mode==1?.016:.025)-luma*.012),1.);
}

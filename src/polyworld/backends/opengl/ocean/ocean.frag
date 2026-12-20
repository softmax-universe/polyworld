in vec2 worldXZ;
in vec3 world;
out vec4 color;
const vec3 up=vec3(0,1,0);
const float eta=1./1.34;

float fresnel(float ci,float ratio){
  float ct=sqrt(max(0.,1.-ratio*ratio*(1.-ci*ci)));
  float rs=(ratio*ci-ct)/max(1e-5,ratio*ci+ct);
  float rp=(ratio*ct-ci)/max(1e-5,ratio*ct+ci);
  return (rs*rs+rp*rp)*.5;
}
float forwardLobe(float c){
  float r=.38*.38/max(1.+.62*.62-1.24*c,1e-4);
  return r*sqrt(r);
}
float soften(float x,float k){return .5+.5*x/(abs(x)+k);}
float positive(float x,float k){return .5*(x+sqrt(x*x+k*k));}
vec4 ripple(vec2 uv){
  vec4 a=texture(detailTex,uv);
  vec4 b=texture(detailTex,uv+vec2(2.5/512.,0))-a;
  vec4 c=texture(detailTex,uv+vec2(0,2.5/512.))-a;
  return vec4(b.b+.7*b.a,c.b+.7*c.a,b.r+.6*b.g,c.r+.6*c.g);
}
vec3 reflection(vec3 v,vec3 n,float rough,float variance){
  vec3 r=normalize(mix(reflect(-v,n),reflect(-v,up),sat(rough*1.7)*.74));
  vec2 az=normalize(r.xz+1e-4);
  float el=max(r.y,-.35*r.y+.007), radial=sqrt(sat(1.-el*el));
  vec3 c=sky(vec3(az.x*radial,el,az.y*radial))*(1.-sat(-r.y*5.)*.6);
  c/=1.+max(peak(c)-1.,0.)*rough*.9;
  c*=mix(vec3(1),vec3(.88,1.,1.10),rough);
  float band=1.-sat(el*13.)*.4;
  float warm=sat((c.r-c.b)*3.5), lum=dot(c,luma);
  c=mix(c,vec3(.86,.99,1.16)*lum,warm*band*.8*sat((3.-lum)*.5));
  vec3 grey=vec3(.84,1.,1.21);
  c=mix(c,mix(grey*dot(c,luma),c,.62),sat(rough*1.8)*.6);
  return mix(c,grey*dot(c,luma),sat(variance*2.5)*.55);
}
// Foam lives in the advected frame of the two large cascades. Warp a pair of
// rotated cellular fields to cut holes in the sheet and feather its boundary.
vec3 whitecaps(vec3 water, vec3 broad, vec3 mu, vec3 v, vec3 n, vec2 relief,
               float env,float foot,float visibility,float fwd,float fres){
  vec2 p=worldXZ;
  float a=texture(displacement,vec3(p/1024.,0)).w;
  float b=texture(displacement,vec3(p/144.,1)).w;
  float cov=sat((sat((foam.x-a)*foam.y)+sat((foam.x-b)*foam.y))*env*env);
  vec2 warp=texture(detailTex,p/110.+.23).ba-.4089;
  warp.y=(warp.y-warp.x*.249)/sqrt(1.-.249*.249);
  vec2 q=p+warp*8.;
  vec2 rotated=mat2(.850650808,.525731112,-.525731112,.850650808)*q;
  float coarse=texture(detailTex,q/17.+vec2(.012,.008)*time).b;
  vec2 fine=texture(detailTex,rotated/(17./4.618033989)+vec2(-.02,.015)*time).rg;
  float fade=sat(.15/foot);
  float sparse=mix(.25,1.,smoothstep(.1,.8,cov))*fade;
  float medium=.5*smoothstep(.45,.8,cov)*fade;
  float dev=coarse-.4089+max(.4089-fine.r,-.2656)*sparse+(fine.g-.4089)*medium;
  float carve=.4089+dev*sqrt((.38*.38*fade*fade+.62*.62)/(sparse*sparse+medium*medium+1.));
  float edge=.60-.42*cov;
  float coverage=smoothstep(edge,edge+.15,carve)*sat(cov*2.4);
  // White water below the cap, seen through a short refracted path.
  vec2 uv=(p-v.xz*.12/max(v.y,.20))/5.3+vec2(-.011,.007)*time;
  float lod=max(log2(foot*512./5.3),3.);
  float plume=clamp(1.+(textureLod(detailTex,uv,lod).b-.4089)/.1328*.45,0.,1.9);
  float nl=dot(n,sun);
  vec3 tint=pow((vec3(220,231,234)/255.+.055)/1.055,vec3(2.4));
  vec3 scud=tint*(.18/.475);
  vec3 milk=scud*exp(-mu*sqrt(.6*3.))*(.55+sat(nl)*.6*.525)*visibility;
  water=mix(water,milk,sat(cov*plume)*bubbles.z*(1.-fres));
  float outer=edge-1.6*.1328*length(vec2(.62,.38));
  float apron=smoothstep(outer,outer+.30,carve)*sat(cov*4.8)*sat(3./foot);
  scud*=(.55+sat(nl)*.6)*max(visibility,.45);
  water=mix(water,scud,sat(apron-coverage)*(1.-coverage)*.40);
  // Age, lace and sun-facing micro-relief vary the whitecap albedo.
  float age=pow(sat(1.-min(a,b)),4.), farFade=sat((foot-1.125)/3.375);
  float ageP=mix(age,.5,farFade);
  float death=pow(.68,4.);
  float ageF=clamp(.72+(age-death)*.28/(1.-death),.72,1.);
  float lace=mix(.78,1.,sat((fine.g-.4089)/.2656*.5+.5));
  float tone=mix(max(ageF*lace,.45),.78,farFade);
  float direct=min(sat((nl+.3)/1.3)*.6+fwd*(1.-sat(dot(n,v)))*ageF*.15,.6);
  float bump=clamp(dot(-relief,sun.xz),-2.,2.)*bubbles.y;
  tint/=max(dot(tint,luma),.0001);
  tint.r*=mix(.889,1.,ageP);
  tint*=tone*bubbles.x*(.55+direct)*(1.+bump);
  tint*=min(1.,1.05/max(peak(tint),.0001));
  return mix(water,tint,coverage)+broad*coverage*.5*(1.-ageP);
}

void main(){
  vec2 p=worldXZ;
  float foot=max(max(fwidth(p.x),fwidth(p.y)),.001);
  float env=envelope(p);
  vec4 d=vec4(0);
  float lost=0.,swell=0.,crest=0.,level=0.;
  float localEnv=envelope(origin);
  for(int i=0;i<3;i++){
    float scale=scales[i], texel=scale/256.;
    float lod=max(log2(foot/texel),0.);
    vec3 uv=vec3(p/scale,i);
    vec4 s=textureLod(derivatives,uv,lod)*(i<2?env:1.);
    float w=sat(scale/45./foot);
    d+=s*w;
    lost+=dot(s.xy,s.xy)*(1.-w*w);
    if(i<2){
      float here=textureLod(displacement,uv,lod).y*env;
      float wide=textureLod(displacement,uv,max(lod,log2(5./texel))).y*env;
      crest+=here-wide;
      if(i==0)swell=here;
      level+=textureLod(displacement,vec3(origin/scale,i),0.).y*localEnv;
    }
  }
  vec2 slope=d.xy/(1.+d.zw);
  vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
  float fa=sat(.22/foot), fb=sat(.055/foot);
  vec4 ga=ripple(p*.55+vec2(.035,.022)*time);
  vec4 gb=ripple(p*2.2+vec2(-.09,.06)*time);
  vec2 ripples=(ga.xy*fa+gb.xy*.85*fb)*2.6*detail;
  vec2 relief=(gb.zw*fb+ga.zw*.55*fa)/(.01906*length(vec2(.55,1)));
  lost+=detail*detail*(2.-fa-fb)*.35;
  n=normalize(n-vec3(ripples.x,0,ripples.y));
  float rough=min(sqrt(.075*.075+lost*.60+sat(foot*.55)*.30),.6);
  vec3 v=normalize(eye-world);
  float dist=length(eye-world), nv=sat(dot(n,v)), nl=dot(n,sun);
  float specF=fresnel(nv,eta), farF=sat(dist/4000.);
  float fres=min(mix(specF*mix(.26,1.,farF),1.,farF*.15),.86);
  float variance=fwidth(n.x)+fwidth(n.z);
  vec3 refl=reflection(v,n,rough,variance);

  float h=world.y/2.6,lift=soften(h,1.3),facing=sat(n.y),group=soften(swell/3.4,1.);
  float chop=positive((world.y-swell)/1.6,.30);
  chop/=chop+1.;
  float thin=positive(crest/.8,.15);
  thin/=thin+.7;
  float mass=texture(detailTex,p*.0055+vec2(.0016,-.0011)*time).b
            +texture(detailTex,p*.021+vec2(-.01,.008)*time).b*.6
            +texture(detailTex,p*.11+vec2(.02,.03)*time).a*.30;
  mass=soften((mass/1.9-.5)*1.35,.55);
  // Jerlov 3C to 1C diffusion attenuation, reduced scattering g=.924.
  vec3 a=vec3(.239,.082,.154), b=vec3(.916,1.06,1.5);
  vec3 mu=sqrt(3.*a*(a+b*.076));
  a=vec3(.236,.076,.105); b=vec3(.314,.365,.514);
  mu=mix(mu,sqrt(3.*a*(a+b*.076)),mass);
  vec3 abyss=mix(vec3(.017,.044,.040),vec3(.0091,.0237,.0539),palette);
  vec3 deep=mix(vec3(.028,.093,.0995),vec3(.0192,.0497,.113),palette);
  deep=mix(deep,mix(vec3(.00212469,.01032982,.01938236),abyss,.65),mass);
  float hue=(texture(detailTex,p*.003+vec2(-.0022,.0017)*time).a-.5)*2.2;
  deep=mix(deep,mix(vec3(.021,.072,.115),vec3(.0155,.0401,.0911),palette),soften(hue,.9)*.5);
  vec3 trough=mix(vec3(.008,.019,.016),vec3(.004,.0103,.0233),palette);
  vec3 body=mix(trough,deep,soften(h+1.07,.27));
  float sh=positive((lift-.46)*2.+thin*1.6+chop*.8,.22);
  float shallow=sh/(sh+1.)*.88*mix(.30,1.,thin)*(.85+facing*.15);
  vec3 lip=mix(vec3(.165,.520,.470),vec3(.1283,.3668,.567),palette);
  body=mix(body,mix(vec3(.02732089,.27467731,.27467731),lip,.72),shallow);
  float vis=.34+sat(lift*1.15)*.66;
  float occ=1.-.5*(1.-group)+chop*.55*(1.-group);
  float wrap=pow(sat(nl*.55+.45),1.7);
  body*=mix(.36+facing*.64,.72+facing*.28,thin)*vis*occ;
  vec3 shadow=ambient/max(dot(ambient,luma),1e-4)*.487;
  body*=mix(shadow,mix(radiance,vec3(1),.28)*1.26,sat(wrap+thin*.35));
  vec3 inScatter=mix(vec3(.088,.3,.282),vec3(.0713,.1847,.4197),palette);
  body+=inScatter*radiance*sat(nl)*mix(.16,1.,thin)*occ*.72;
  refl*=.55+vis*.5;
  float ci=sat(-nl), fwd=forwardLobe(sat(dot(v,-sun)));
  float ct=sqrt(1.-eta*eta*(1.-nv*nv));
  float path=mix(3.,.6,thin)/max(ct,.1);
  float sss=fwd*ci*(1.-fresnel(ci,eta))*thin*(.25+lift*.9)*scatter*1.7;
  vec3 glow=exp(-mu*path)*radiance*(sss/(sss+1.)*.75);
  vec3 water=mix(body+glow,refl,fres);
  water=max(mix(vec3(dot(water,luma)),water,mix(1.12,1.,palette)),vec3(0));

  float foamRough=sat((foam.x-textureLod(displacement,vec3(p/144.,1),3.).w)*foam.y);
  float r=clamp(sqrt(rough*rough+farF*.035+sat(variance*6.)*.06+foamRough*.22),.12,.4);
  float a2=r*r*r*r, nh=sat(dot(n,normalize(v+sun)));
  float den=nh*nh*(a2-1.)+1.;
  float ggx=a2/(den*den*pi)*sat(nl);
  vec3 tint=mix(radiance,vec3(1),.25);
  tint=mix(tint,vec3(dot(tint,luma)),sat(variance*3.)*.6);
  vec3 broad=tint*ggx/(ggx+3.)*4.*specF;
  float glint=max(ggx-1.5,0.);
  water+=broad+tint*glint/(glint+6.)*2.*(golden?0.:12.)*specF;
  vec3 surface=whitecaps(water,broad,mu,v,n,relief,env,foot,vis*occ,fwd,fres);

  // Below the waves, refraction makes Snell's window. Grazing rays reflect.
  float submerged=sat((level-eye.y)*3.+.5);
  float under=sat(-dot(n,v)*8.)*submerged;
  vec3 windowLight=sky(refract(-v,-n,1.34)+vec3(0,1e-5,0));
  vec3 below=mix(windowLight,deep*(.30+facing*.5),fresnel(sat(dot(-n,v)),1.34));
  surface=mix(surface,below,under);
  vec3 haze=sky(vec3(-v.x,.004,-v.z))*.820;
  float tau=dist/(golden?3200.:9000.)*exp(-max((world.y+eye.y)*.5,0.)/450.);
  vec3 air=mix(surface*mix(1.,.78,farF),haze,1.-exp(-tau));
  color=vec4(mix(air,mix(deep*.35,surface,exp(-mu*dist)),submerged),1.);
}

// Reproject the nearest surface, then clip history to a 3x3 neighbourhood
// in bounded YCoCg, following the station's optics.ts (MIT).
in vec2 uv;
out vec4 rgb;
uniform sampler2D frame, history, depthMap;
uniform mat4 previousVP;
uniform vec2 jitter;
uniform bool reset;

vec3 packColor(vec3 c){
  c/=1.+dot(c,vec3(.2126,.7152,.0722));
  float t=(c.r+c.b)*.5;
  return vec3((c.g+t)*.5,c.r-c.b,c.g-t);
}
vec3 unpackColor(vec3 v){
  float t=v.x-.5*v.z;
  vec3 c=max(vec3(t+.5*v.y,t+v.z,t-.5*v.y),vec3(0.));
  return c/max(.001,1.-dot(c,vec3(.2126,.7152,.0722)));
}
// Five bilinear samples retain detail on the signs during subpixel motion.
vec3 sampleHistory(vec2 past, vec2 size){
  vec2 pos=vec2(past.x,1.-past.y)*size;
  vec2 base=floor(pos-.5)+.5, f=pos-base, f2=f*f, f3=f2*f;
  vec2 a=f2-.5*(f3+f), b=1.+1.5*f3-2.5*f2, d=.5*(f3-f);
  vec2 mid=1.-a-d;
  vec2 l=(base-1.)/size, r=(base+2.)/size, m=(base+(mid-b)/mid)/size;
  l.y=1.-l.y; r.y=1.-r.y; m.y=1.-m.y;
  vec3 sum=textureLod(history,m,0.).rgb*(mid.x*mid.y)
          +textureLod(history,vec2(l.x,m.y),0.).rgb*(a.x*mid.y)
          +textureLod(history,vec2(r.x,m.y),0.).rgb*(d.x*mid.y)
          +textureLod(history,vec2(m.x,l.y),0.).rgb*(mid.x*a.y)
          +textureLod(history,vec2(m.x,r.y),0.).rgb*(mid.x*d.y);
  return max(vec3(0.),sum/(mid.x+mid.y-mid.x*mid.y));
}
void main(){
  ivec2 size=textureSize(frame,0);
  ivec2 center=ivec2(gl_FragCoord.xy);
  vec3 current=texelFetch(frame,center,0).rgb;
  rgb=vec4(current,1.);
  if (reset) return;
  vec3 sum=vec3(0.), sq=vec3(0.);
  ivec2 nearest=center;
  float best=2.;
  for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
    ivec2 c=clamp(center+ivec2(i,j),ivec2(0),size-1);
    vec3 col=packColor(texelFetch(frame,c,0).rgb);
    sum+=col;
    sq+=col*col;
    float d=texelFetch(depthMap,c,0).r;
    if(d<best){ nearest=c; best=d; }
  }
  vec2 u=(vec2(nearest)+.5)/vec2(size);
  vec4 prev=previousVP*vec4(worldAt(u,best),1.);
  if(prev.w<.01) return;
  vec2 motion=u-jitter-prev.xy/prev.w*.5-.5;
  vec2 past=uv-motion;
  if(any(greaterThan(abs(past-.5),vec2(.5)))) return;
  vec3 mean=sum/9.;
  vec3 span=1.25*sqrt(max(vec3(0.),sq/9.-mean*mean));
  vec3 hist=clamp(packColor(sampleHistory(past,vec2(size))),mean-span,mean+span);
  float alpha=mix(.08,.22,clamp(length(motion*vec2(size))*.25,0.,1.));
  rgb=vec4(unpackColor(mix(hist,packColor(current),alpha)),1.);
}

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
  vec3 hist=clamp(packColor(textureLod(history,past,0.).rgb),mean-span,mean+span);
  float alpha=mix(.09,.23,clamp(length(motion*vec2(size))*.25,0.,1.));
  rgb=vec4(unpackColor(mix(hist,packColor(current),alpha)),1.);
}

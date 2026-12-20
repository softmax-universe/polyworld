#version 410 core
// Half-resolution contact shadows from the original optics.ts horizon pass.
in vec2 uv;
out vec4 rgb;
uniform sampler2D depthMap;
uniform vec2 projScale;

float viewZ(ivec2 texel){
  const float nearPlane=.045, farPlane=420.;
  float z=texelFetch(depthMap,clamp(texel,ivec2(0),textureSize(depthMap,0)-1),0).r;
  return (nearPlane*farPlane)/(farPlane-z*(farPlane-nearPlane));
}

vec3 delta(ivec2 texel, vec2 offset, vec3 p){
  float z=viewZ(texel+ivec2(offset));
  vec2 q=uv+offset/vec2(textureSize(depthMap,0));
  return vec3((2.*q-1.)*projScale*z,-z)-p;
}

void main(){
  ivec2 size=textureSize(depthMap,0);
  ivec2 texel=ivec2(uv*vec2(size));
  float depth=viewZ(texel);
  rgb=vec4(1.,depth,0.,1.);
  if(depth>40.)return;
  vec3 p=vec3((2.*uv-1.)*projScale*depth,-depth);
  vec3 a=delta(texel,vec2(1,0),p), b=-delta(texel,vec2(-1,0),p);
  vec3 c=delta(texel,vec2(0,1),p), d=-delta(texel,vec2(0,-1),p);
  vec3 normal=normalize(cross(abs(a.z)<abs(b.z)?a:b,abs(c.z)<abs(d.z)?c:d));
  float angle=6.283*fract(52.9829189*fract(dot(gl_FragCoord.xy,vec2(.06711056,.00583715))));
  vec2 dir=vec2(cos(angle),sin(angle));
  float radius=min(128.,.38*float(size.y)/depth)/324.;
  float occlusion=0.;
  for(int i=0;i<18;i++){
    float t=float(i)+.5;
    vec3 v=delta(texel,round(dir*(1.5+radius*t*t)),p);
    float dist2=dot(v,v);
    float horizon=max(0.,dot(normal,v)*inversesqrt(max(dist2,1.e-8))-.075);
    occlusion+=horizon*max(0.,1.-dist2*3.);
    dir=mat2(-.73737,.67549,-.67549,-.73737)*dir;
  }
  rgb.x=clamp(1.-.128*occlusion,.34,1.);
}

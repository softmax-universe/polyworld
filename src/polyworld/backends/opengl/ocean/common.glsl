#version 430 core
// Native port of owenyuwono/poseidon (MIT). Radiance is linear until resolve.
layout(binding=1) uniform sampler2DArray displacement;
layout(binding=2) uniform sampler2DArray derivatives;
layout(binding=3) uniform sampler2D detailTex;
layout(binding=4) uniform sampler2D panorama;
uniform mat4 vp;
uniform vec3 eye, sun, radiance, ambient;
uniform vec2 origin;
uniform float time, palette, detail, scatter;
uniform bool golden;
uniform vec4 foam;
uniform vec3 bubbles;
const float pi=3.14159265359;
const float scales[3]=float[3](1024.,144.,24.);
const vec3 luma=vec3(.2126,.7152,.0722);
float sat(float x){return clamp(x,0.,1.);}
float peak(vec3 c){return max(max(c.r,c.g),c.b);}
float envelope(vec2 p){
  float a=textureLod(detailTex,p/2400.,0.).b;
  float b=textureLod(detailTex,p/770.+.37,0.).a;
  return clamp((a-.4089)*1.35+(b-.4089)*.75+1.,.6,1.4);
}
vec3 sky(vec3 ray){
  vec3 d=normalize(ray);
  d.y=mix(.03,max(d.y,0.),smoothstep(-.03,.03,d.y));
  d=normalize(d);
  vec2 uv=vec2(atan(d.z,d.x)/6.28318530718+.5,.5-asin(clamp(d.y,-1.,1.))/pi);
  vec3 c=textureLod(panorama,uv,0.).rgb;
  c=mix(c,vec3(dot(c,luma)),.22);
  float knee=golden?.88:.965;
  float over=sat((peak(c)-knee)/(1.-knee));
  return c+c*pow(over,4.)*(golden?11.:9.)*(radiance/max(peak(radiance),.0001));
}

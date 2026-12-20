#version 410 core
// Suspended sparks from lift.ts (norio, MIT). Depth test in world space,
// then expand the billboard in pixels to keep the core visible at a distance.
layout(location=0) in vec4 seed;
uniform mat4 vp;
uniform vec3 eye;
uniform vec4 transit;
uniform float motionTime;
uniform vec2 viewport;
out vec2 uv;
out float bright, slant;
void main(){
  const vec2 corners[6]=vec2[6](vec2(0,0),vec2(1,0),vec2(1,1),
                                vec2(0,0),vec2(1,1),vec2(0,1));
  uv=corners[gl_VertexID]-.5;
  float id=float(gl_InstanceID), phase=id*2.413;
  float air=smoothstep(3.9,4.6,abs(seed.x));
  float age=motionTime-.78-seed.y*3.42;
  float rush=smoothstep(10.93,12.93,transit.x);
  float k=smoothstep(0.,1.,age*.19)+rush;
  float y=seed.y*(3.6+air*15.)*k;
  float travel=min(motionTime,11.)+sin(max(0.,motionTime-11.)*.18)/.18;
  vec3 p=vec3(seed.x,y,seed.z)+k*vec3(sin(phase+age)*.43+rush*2.1,
    cos(phase+age*.81)*.26,sin(phase+age*.65)*.53-travel*.232-rush*4.);
  float d=distance(p,eye);
  float rhythm=.61+sin(id*.98+motionTime*1.22)*.39;
  float b=transit.y*(1.-smoothstep(6.,23.,d))*smoothstep(.21,1.,d)*smoothstep(.02,.49,y);
  bright=b*rhythm*rhythm*(1.14+seed.y*5.2);
  slant=1.-rush*.79;
  float size=clamp((seed.y*37.+7.)/max(d,.2),3.1,26.);
  gl_Position=vp*vec4(p,1.);
  gl_Position.xy+=uv*size*2./viewport*gl_Position.w;
}

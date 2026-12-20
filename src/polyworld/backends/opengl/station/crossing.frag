#version 410 core
// Port of the depth-dependent time front from chronology.ts (norio, MIT).
in vec2 uv;
out vec4 rgb;
uniform sampler2D present, ruins, erosion;
uniform float age, time;

void main(){
  vec4 a=texture(present,uv), b=texture(ruins,uv);
  vec2 u=(uv-.5)*vec2(1.78,1.);
  float terrain=max(0.,min(a.a,b.a));
  float local=texture(erosion,u*.59+time*vec2(.04,.012)).r;
  float edge=texture(erosion,u*2.8-time*vec2(.02,.1)).r;
  float span=.72*exp(-terrain*.117)+length(u)*.18+(local-.5)*.22+(edge-.5)*.085+.045;
  float x=mix(-.28,1.31,age)-span;
  float f=smoothstep(-.145,.145,x);
  float glow=exp(-16.*abs(x)), rim=exp(-66.*abs(x));
  vec2 shift=(.5-uv)*(glow*.041+rim*.018)*(local+.8);
  vec3 c=mix(texture(present,uv+shift).rgb,texture(ruins,uv-shift).rgb,f);
  c.r=mix(c.r,a.r,glow*.43*(1.-f));
  c.b=mix(c.b,b.b,glow*.43*f);
  c+=vec3(1.,.68,.27)*(glow*.41+rim*.51)*(.22+edge*.8);
  c+=vec3(.055,.081,.093)*sin(age*3.14159265)*(local+.65);
  c=max(vec3(0.),c);
  rgb=vec4(mix(12.92*c,1.055*pow(c,vec3(1./2.4))-.055,step(vec3(.0031308),c)),1.);
}

#version 430 core
// Four linear HDR samples are resolved before Khronos PBR Neutral and sRGB.
layout(binding=5) uniform sampler2DMS hdr;
out vec4 color;
void main(){
  vec3 c=vec3(0);
  for(int i=0;i<4;i++)c+=texelFetch(hdr,ivec2(gl_FragCoord.xy),i).rgb;
  c*=1.2*.25;
  float x=min(c.r,min(c.g,c.b));
  c-=x<.08?x-6.25*x*x:.04;
  float peak=max(c.r,max(c.g,c.b));
  if(peak>=.76){
    float next=1.-.24*.24/(peak-.52);
    c=mix(c*(next/peak),vec3(next),1.-1./(.15*(peak-next)+1.));
  }
  c=max(c,vec3(0));
  color=vec4(mix(c*12.92,1.055*pow(c,vec3(1./2.4))-.055,step(vec3(.0031308),c)),1.);
}

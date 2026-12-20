#version 410 core
in vec2 uv;
in float bright, slant;
out vec4 rgb;
void main(){
  float r=length(uv), a=length(uv*vec2(1.,slant));
  float core=1.-smoothstep(.011,.129,a);
  vec3 spark=vec3(1.,.283,.038)*(exp(-8.*r)*.24+core*2.3);
  rgb=vec4(spark,bright*(1.-smoothstep(.33,.5,r)));
}

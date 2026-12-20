#version 410 core
uniform sampler2D albedo;
uniform float cutoff;
in vec2 st;
void main(){
  if (cutoff > 0. && texture(albedo,st).a < cutoff) discard;
}

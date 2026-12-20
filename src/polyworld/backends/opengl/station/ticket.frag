#version 410 core
in vec2 uv;
in vec3 lighting;
uniform sampler2D ticket;
out vec4 rgb;
void main(){
  vec3 ink=texture(ticket,uv).rgb;
  if(!gl_FrontFacing)ink=vec3(.26,.29,.3)*(.59+ink*.4);
  rgb=vec4(ink*lighting,1.);
}

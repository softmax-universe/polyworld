#version 410 core
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec2 uv;
layout(location=3) in vec4 tint;
layout(location=4) in vec3 instanceOffset;
uniform mat4 vp;
uniform vec3 offset;
uniform float time, clipFloor;
uniform bool sway;
out vec3 pos, geom;
out vec2 st;
out vec4 paint;

void main(){
  pos = position + instanceOffset + offset;
  if (sway) {
    float wave = sin(pos.x*2.48 + pos.z*1.76 + time*2.3);
    float pulse = sin(pos.z*4.61 - time*4.1);
    pos += fract(uv.y*2.) * vec3(.014*wave + .008*pulse, .006*wave,
                                 .012*cos(pos.x+pos.z+time*2.));
  }
  geom = normal;
  st = uv;
  paint = tint;
  gl_Position = vp * vec4(pos,1.);
  gl_ClipDistance[0] = pos.y - clipFloor;
}

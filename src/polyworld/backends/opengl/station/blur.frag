#version 410 core
// Five successively smaller HDR targets, as in tokyo-platform's optics.ts.
in vec2 uv;
out vec4 rgb;
uniform sampler2D source;
uniform bool first;

vec3 tap(vec2 stepUV){
  vec3 c=textureLod(source,uv+stepUV,0.).rgb;
  return first ? max(min(c,vec3(9.))-.69,vec3(0.)) : c;
}

void main(){
  vec2 pixel=1./vec2(textureSize(source,0));
  vec3 sum=tap(vec2(0.))*4.;
  for(int x=-1;x<=1;x+=2) for(int y=-1;y<=1;y+=2){
    vec2 offset=vec2(x,y)*pixel;
    sum+=2.*tap(offset*.95)+tap(offset*2.16);
  }
  rgb=vec4(sum/16.,1.);
}

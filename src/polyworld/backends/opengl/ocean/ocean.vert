layout(location=0) in vec2 grid;
out vec2 worldXZ;
out vec3 world;
void main(){
  worldXZ=grid+origin;
  float env=envelope(worldXZ);
  vec3 d=vec3(0);
  for(int i=0;i<3;i++)
    d+=textureLod(displacement,vec3(worldXZ/scales[i],i),0.).xyz*(i<2?env:1.);
  world=vec3(worldXZ.x,0.,worldXZ.y)+d;
  gl_Position=vp*vec4(world,1.);
}

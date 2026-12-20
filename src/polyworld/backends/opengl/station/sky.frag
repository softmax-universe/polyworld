in vec2 uv;
out vec4 rgb;
void main(){
  rgb=vec4(sky(normalize(worldAt(uv,.5)-eye)),1.);
}

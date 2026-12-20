in vec2 ndc;
out vec4 color;
uniform mat4 rayMatrix;
void main(){
  color=vec4(sky((rayMatrix*vec4(ndc,0.,1.)).xyz),1.);
}

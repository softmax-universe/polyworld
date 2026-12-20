#version 410 core
// Preintegrate the station's specular environment once for each lighting
// condition. Importance sample the GGX lobe with the view along the normal.
in vec2 uv;
out vec4 rgb;
uniform samplerCube environment;
uniform mat4 invVP;
uniform float roughness;

void main(){
  vec4 h=invVP*vec4(uv*2.-1.,0.,1.);
  vec3 n=normalize(h.xyz);
  if(roughness==0.){
    rgb=textureLod(environment,n,0.);
    return;
  }
  vec3 tangent=normalize(cross(abs(n.z)<.999 ? vec3(0,0,1) : vec3(1,0,0),n));
  vec3 bitangent=cross(n,tangent);
  float a2=pow(roughness,4.);
  float size=float(textureSize(environment,0).x);
  const int samples=128;
  float bias=log2(size)+.5*log2(6./(float(samples)*a2))+.5;
  vec3 sum=vec3(0.);
  float weight=0.;
  for(int i=0;i<samples;i++){
    float t=(float(i)+.5)/float(samples);
    float phi=float(i)*2.39996323;
    float cos2=(1.-t)/(1.-t+a2*t);
    float nl=2.*cos2-1.;
    if(nl<=0.)break;
    vec3 l=nl*n+sqrt(max(0.,1.-nl*nl))*(tangent*cos(phi)+bitangent*sin(phi));
    float lod=bias+log2(1.+(a2-1.)*cos2);
    sum+=textureLod(environment,l,lod).rgb*nl;
    weight+=nl;
  }
  rgb=vec4(sum/weight,1.);
}

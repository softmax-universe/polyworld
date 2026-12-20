// Shared depth reconstruction and contact shadows for both presentation paths.
in vec2 uv;
out vec4 rgb;
uniform sampler2D frame, depthMap;
uniform mat4 vp;
float noise(vec2 p){return fract(52.9829189*fract(dot(p,vec2(.06711056,.00583715))));}
float depthAt(vec2 u){return textureLod(depthMap,u,0.).r;}
// Match the centres of the nearest depth texels even through lens distortion.
vec3 surfaceAt(vec2 u){
  vec2 size=vec2(textureSize(depthMap,0));
  return worldAt((floor(u*size)+.5)/size,depthAt(u));
}

// Depth-weighted bilinear upsampling keeps contact shadows on their surface.
uniform sampler2D occlusion;
vec3 contactColor(vec3 color, vec2 st, vec3 p){
  float d=(vp*vec4(p,1.)).w;
  float luma=dot(color,vec3(.33));
  if(d>40. || luma>=1.)return color;
  ivec2 size=textureSize(occlusion,0);
  vec2 pos=st*vec2(size)-.5;
  ivec2 base=ivec2(floor(pos));
  vec2 f=fract(pos);
  float total=0., weight=0.;
  for(int y=0;y<2;y++) for(int x=0;x<2;x++){
    vec2 sampleAO=texelFetch(occlusion,clamp(base+ivec2(x,y),ivec2(0),size-1),0).rg;
    float dz=(sampleAO.g-d)/max(.15,d);
    float w=(x==0?1.-f.x:f.x)*(y==0?1.-f.y:f.y)/(.002+180.*dz*dz);
    total+=sampleAO.r*w;
    weight+=w;
  }
  return color*mix(total/weight,1.,smoothstep(.35,1.,luma));
}

// Kōenji daylight and summer panoramas. Adapted from norio/tokyo-platform,
// MIT, see examples/nifty_tokyo/LICENSE.
uniform int mode;
uniform vec3 eye, sun;
uniform mat4 lightVP, invVP;
uniform sampler2D panorama;
uniform sampler2DShadow sunDepth;
uniform float time;

vec3 worldAt(vec2 uv, float depth) {
  vec4 h = invVP * vec4(uv*2.-1.,depth*2.-1.,1.);
  return h.xyz/h.w;
}
float shadeAt(vec3 p) {
  vec3 q=(lightVP*vec4(p,1.)).xyz*.5+.5;
  if (any(greaterThan(abs(q-.5),vec3(.4999)))) return 1.;
  return texture(sunDepth,q);
}
vec3 sky(vec3 ray){
  float d=length(ray-sun);
  float el=asin(clamp(ray.y,-1.,1.));
  float az=atan(ray.z,ray.x)-atan(sun.z,sun.x);
  float h=asin(sun.y);
  float tilt=(h-.0399)*(1.-smoothstep(h,1.55,el));
  vec2 uv = mode==1 ? vec2(.595+az*.15915494,.5+el*.31830989) :
    vec2(.60034+az*.15915494,.5+(el-tilt)*.31830989);
  vec3 hdr=max(vec3(0.),textureLod(panorama,uv,0.).rgb);
  if (mode==1) {
    float clouds=smoothstep(.46,.93,hdr.r/max(.001,hdr.b));
    vec3 clear=mix(vec3(.097,.41,1.04),vec3(.012,.146,.69),smoothstep(.02,.75,ray.y));
    vec3 blue=clear*(.67+min(2.,hdr.b)*1.34);
    return min(vec3(42.),mix(blue,hdr*vec3(1.83,2.02,2.26),clouds)
      + vec3(1.,.94,.82)*(.006/(d*d+.002)+(1.-smoothstep(.005,.008,d))*35.));
  }
  if (mode==2) {
    vec3 night=mix(vec3(.07,.106,.16),vec3(.004,.009,.03),smoothstep(0.,.48,ray.y));
    return night+vec3(.026,.067,.14)*min(hdr,vec3(.51))
      +vec3(.58,.75,1.)*(.00017/(d*d+.002)+1.5*(1.-smoothstep(.012,.013,d)));
  }
  vec3 high=mix(vec3(.19,.4,.78),hdr*vec3(.38,.46,.65),.71);
  vec3 horizon=mix(vec3(.89,.485,.232),vec3(.27,.51,.85),smoothstep(.015,.52,ray.y));
  vec3 halo=vec3(1.,.465,.091)*(.047/(d*d+.014)+(1.-smoothstep(.007,.009,d))*38.);
  return mix(horizon,high,smoothstep(.23,.57,ray.y))+halo+
    vec3(1.,.53,.19)*min(vec3(.53),hdr*.049)*exp(-d*2.9);
}

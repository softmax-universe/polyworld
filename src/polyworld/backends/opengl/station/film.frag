// Native film pass adapted from optics.ts in norio/tokyo-platform (MIT).
uniform sampler2D blur0, blur1, blur2, blur3, blur4;
vec3 filmic(vec3 inputColor){
  vec3 x=max(inputColor-.004,vec3(0.));
  float y=dot(x,vec3(.24,.68,.08));
  x=mix(x,vec3(y),smoothstep(1.,4.,y)*.09);
  return clamp(x*(x*2.46+.04)/(x*(x*2.43+.76)+.147),0.,1.);
}
vec3 sunlight(vec2 u){
  vec4 h=vp*vec4(eye+sun,1.);
  vec2 center=h.xy/h.w*.5+.5;
  if(h.w<.01 || max(abs(center.x-.5),abs(center.y-.5))>.49) return vec3(0.);
  float amount=0.;
  for(int i=0;i<5;i++){
    float t=float(i)*1.257;
    amount+=step(.999999,depthAt(center+.004*vec2(cos(t),sin(t))))*.2;
  }
  vec2 size=vec2(textureSize(frame,0));
  vec2 r=(u-center)*vec2(size.x/size.y,1.);
  float l=length(r);
  float star=pow(abs(cos(atan(r.y,r.x)*5.+.325)),68.)*exp(-l*47.);
  vec3 halo=vec3(1.,.462,.104)*(exp(-l*4.9)*.128+exp(-l*24.)*.52)+vec3(1.,.77,.47)*star*3.4;
  return halo*amount;
}

void main(){
  vec2 lens=uv*2.-1.;
  float r2=dot(lens,lens);
  vec2 u=lens*(.935+r2*.032)*.5+.5;
  vec2 ca=(u*2.-1.)*r2*.00037;
  vec3 p=surfaceAt(u), ray=normalize(p-eye);
  float d=length(p-eye);
  float jitter=noise(gl_FragCoord.xy);
  vec3 c=vec3(textureLod(frame,u+ca,0.).r,textureLod(frame,u,0.).g,textureLod(frame,u-ca,0.).b);
  if(mode!=1) c=contactColor(c,u,p);
  vec3 flare=texture(blur0,u).rgb*.25+texture(blur1,u).rgb*.23+
    texture(blur2,u).rgb*.22+texture(blur3,u).rgb*.3+texture(blur4,u).rgb*.35;
  c+=flare*(mode==1?.063:mode==2?.151:.105);
  if(mode!=2){
    float lit=0.;
    float len=min(39.,d);
    for(int i=0;i<20;i++) lit+=shadeAt(eye+ray*((float(i)+jitter)*len/20.));
    float phase=1./(.056+max(0.,1.-dot(ray,sun)));
    c+=(mode==1 ? vec3(.94,.98,.89)*.82 : vec3(1.,.557,.187))*lit*.05*len*(.00052+phase*.0004);
    c+=sunlight(u)*(mode==1 ? vec3(.71,1.26,2.1) : vec3(1.));
  }
  c*=1.-(mode==1?.109:.204)*r2;
  vec3 tone=filmic(c*(mode==1?1.15:1.08));
  float luma=dot(tone,vec3(.23,.69,.08));
  tone=mix(vec3(luma),tone,mode==1?1.086:.868);
  if(mode==1) tone*=mix(vec3(.78,.996,1.17),vec3(1.014,1.005,.978),smoothstep(.03,.55,luma));
  tone+=(mode==1 ? vec3(.0075,.018,.025) : vec3(.0015,.006,.012))*(1.-smoothstep(0.,.32,luma));
  tone=max(vec3(0.),tone);
  vec3 encoded=mix(12.92*tone,1.055*pow(tone,vec3(1./2.4))-.055,step(vec3(.0031308),tone));
  float grain=noise(gl_FragCoord.xy+fract(time*13.)*243.)-.5;
  rgb=vec4(encoded+grain*((mode==1?.016:.025)-luma*.012),1.);
}

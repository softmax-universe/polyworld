in vec2 uv;
out vec4 rgb;
uniform sampler2D eddies;

// Cold haze, gravitational lensing and the two images of an orbiting disc.
// Adapted from tokyo-platform's singularity.ts (norio, MIT).
float cloud(vec2 p){
  float v=0.;
  for(int i=0;i<6;i++){
    v+=texture(eddies,p/256.).r*exp2(-.8*float(i));
    p=mat2(1.73,-1.27,1.27,1.73)*p+vec2(4.7,3.2);
  }
  return v*.457;
}
vec3 stars(vec2 p){
  vec4 s=textureLod(eddies,(mod(floor(p),256.)+.5)/256.,0.);
  vec2 d=fract(p)-.14-s.xy*.72;
  float mag=pow(s.z,26.)*exp(-116.*dot(d,d));
  return mix(vec3(.33,.66,1.),vec3(1.,.74,.57),s.w)*(mag*2.6);
}
vec3 plasma(float r,float phi,float t,float strength){
  float inner=smoothstep(1.42,1.84,r);
  float outer=exp(-.43*max(0.,r-2.18))*(1.-smoothstep(7.,11.,r));
  float orbit=phi-t*3.8*pow(max(r,1.35),-1.29);
  vec2 p=vec2(cos(orbit),sin(orbit));
  float jitter=textureLod(eddies,(p*r*1.42+9.)/256.,0.).r-.5;
  float band=log(max(1.,r))+jitter*.042;
  vec2 f=vec2(band*69.,p.x*4.+p.y*3.);
  float gas=.5*textureLod(eddies,f/256.,0.).r+
            .3*textureLod(eddies,(f*3.3+vec2(0.,t*.38))/256.,0.).g+
            .2*textureLod(eddies,f*8.7/256.,0.).b;
  float edge=.67+2.4*exp(-2.6*abs(r-1.86));
  float e=inner*outer*edge*strength*(.27+gas*gas*3.7);
  return mix(vec3(1.,.158,.024),vec3(1.,.74,.4),smoothstep(.25,3.9,e))*e;
}
vec3 eclipseSky(vec3 ray){
  float t=motionTime, size=transit.z;
  vec3 center=normalize(sun+vec3(.041,.061,.03)*size);
  vec3 east=normalize(cross(center,vec3(0,1,0))), up=cross(east,center);
  float side=dot(ray,center);
  vec2 v=vec2(dot(east,ray),dot(up,ray));
  float dist=length(v), radius=size*.136;
  float bend=smoothstep(0.,.8,side)*radius*radius/max(.0001,dist*dist);
  vec3 bent=normalize(ray-(east*v.x+up*v.y)*bend);
  vec2 ang=vec2(atan(bent.z,bent.x),asin(clamp(bent.y,-1.,1.)));
  float haze=cloud(ang*vec2(4.,7.)+vec2(t*.024,0.));
  float wisps=cloud(ang*vec2(11.,24.)+haze*2.);
  vec3 cold=mix(vec3(.044,.129,.176),vec3(.001,.004,.019),smoothstep(-.14,.56,ray.y));
  cold*=.62+haze*.92;
  cold+=vec3(.017,.116,.173)*smoothstep(.43,.76,haze*.56+wisps*.44);
  cold+=(stars(ang*114.)+stars(ang*232.)*.44)*smoothstep(.07,.37,ray.y);
  cold*=.34+size*.66;
  if(side<=0. || size<=.003)return cold;
  vec2 p=mat2(.985,-.173,.173,.985)*v/max(radius,.0001);
  float d=max(.001,length(p)), rim=abs(d-1.);
  float eastGlow=.93-clamp(p.x*.51,-1.,1.)*.48;
  float cloudLight=.35+wisps*.95+haze*.45;
  vec3 fire=vec3(1.,.292,.058);
  vec3 color=cold+fire*cloudLight*(exp(-rim*1.91)*.35+exp(-d*.6)*.095);
  color+=vec3(1.,.45,.138)*.128*exp(-abs(p.y)*4.6-abs(p.x)*.21);
  vec2 imagePos=p*(1.-1./(d*d));
  imagePos.y*=p.y>0.?5.3:13.;
  float phi=atan(abs(imagePos.y),imagePos.x);
  color+=plasma(length(imagePos),phi,t,eastGlow*(p.y>0.?1.21:.42))*smoothstep(1.,1.04,d);
  color*=smoothstep(.986,1.009,d);
  float flare=textureLod(eddies,p*.054+vec2(.024,.006)*t,0.).r;
  color+=vec3(1.,.56,.227)*(.52+flare)*eastGlow*(exp(-rim*166.)*8.4+exp(-rim*24.)*.87);
  vec2 front=vec2(p.x,(p.y+.015)*8.7);
  vec3 dust=plasma(length(front),atan(front.y,front.x),t,eastGlow*1.97);
  color=mix(color,color*exp(-dust.r*.82)+dust,1.-smoothstep(-.036,.022,p.y));
  color+=fire*cloudLight*.077*exp(-abs(p.y+.18)*2.)*smoothstep(.8,1.5,d);
  float pulse=transit.x-2.05;
  color+=fire*exp(-abs(dist-pulse*.85)*54.-max(0.,pulse)*2.)*2.3;
  return mix(cold,color,smoothstep(0.,.59,side));
}
void main(){
  vec3 ray=normalize(worldAt(uv,.5)-eye);
  vec3 c=sky(ray);
  if(transit.y>0.)c=mix(c,eclipseSky(ray),transit.y);
  rgb=vec4(c,1.);
}

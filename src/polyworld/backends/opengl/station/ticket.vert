#version 410 core
// The return tickets from lift.ts. Each is a 10 by 2 sheet with cylindrical
// curl and torsion. The deformation goes to zero as it lands.
layout(location=0) in vec4 seed;
uniform mat4 vp;
uniform vec3 eye;
uniform vec4 transit;
uniform float motionTime;
out vec2 uv;
out vec3 lighting;

mat2 rot(float a){
  float s=sin(a), c=cos(a);
  return mat2(c,s,-s,c);
}
void main(){
  const vec2 corners[6]=vec2[6](vec2(0,0),vec2(1,0),vec2(1,1),
                                vec2(0,0),vec2(1,1),vec2(0,1));
  int cell=gl_VertexID/6;
  uv=(vec2(cell%10,cell/10)+corners[gl_VertexID%6])/vec2(10.,2.);
  float lag=clamp((seed.y-transit.w)*.021,-.5,.64);
  float t=motionTime-.86-lag*.48-seed.w*2.16;
  float rise=smoothstep(0.,1.83+seed.z*1.7,t);
  float fall=max(0.,transit.x-12.25+lag*.37+seed.z*.28);
  float phase=seed.z*161.+t*(.45+seed.w*.8);
  float lift=max(0.,rise*(.36+seed.z*2.29+sin(phase)*.175)-fall*fall*2.98);
  float free=rise*(1.-smoothstep(0.,.96,fall));
  // Continue circulating in the held eclipse without drifting off the platform.
  float travel=min(t,11.)+sin(max(0.,t-11.)*.18)/.18;
  vec3 center=vec3(seed.x+free*(sin(phase)*.22+cos(phase*1.87)*.13),
                   lift+.013,seed.y+free*(cos(phase)*.54-travel*.275));
  float drift=motionTime-5.12;
  if(gl_InstanceID==0){
    float advance=min(drift,6.)+sin(max(0.,drift-6.)*.24)/.24;
    center.x=seed.x+sin(drift*1.08)*.286;
    center.y=.014+max(0.,(1.49+sin(drift*.67)*.45)*smoothstep(0.,1.46,t)-fall*fall*2.98);
    center.z=seed.y-advance*.117-max(0.,advance-.97)*.43;
    lift=center.y-.014;
  }
  float fade=smoothstep(0.,.53,t)*(1.-smoothstep(.24,1.16,fall))*smoothstep(.25,.69,distance(eye,center));
  float loose=smoothstep(0.,.15,lift);
  float curve=loose*(sin(phase*3.)*.34+.21);
  vec3 p=vec3((uv-.5)*vec2(1.,.5),0.);
  p.z=curve*p.x*p.x+p.x*p.y*loose*.078;
  vec3 n=vec3(-2.*curve*p.x,-.078*p.x*loose,1.);
  mat2 spin=rot(phase*3.+seed.w*7.);
  mat2 roll=rot(-1.57+loose*(1.37+sin(phase*1.81)*1.23));
  mat2 yaw=rot(phase+seed.z*32.);
  if(gl_InstanceID==0){
    spin=rot(.26+drift*.55);
    roll=rot(-1.57+loose*(1.42+sin(drift*3.7)*.29));
    yaw=rot(.15+drift*.53+max(0.,drift-.85)*1.47);
  }
  p.xy=spin*p.xy; n.xy=spin*n.xy;
  p.yz=roll*p.yz; n.yz=roll*n.yz;
  p.xz=yaw*p.xz; n.xz=yaw*n.xz;
  float warm=pow(abs(dot(normalize(n),normalize(vec3(.55,.29,-.8)))),2.);
  lighting=(vec3(.145,.287,.364)+vec3(1.41,.51,.109)*warm*transit.z)*mix(.4,1.,loose);
  gl_Position=vp*vec4(center+p*(.103+seed.w*.088)*fade,1.);
}

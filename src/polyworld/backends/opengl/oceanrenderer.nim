## Poseidon's three-band ocean, native OpenGL 4.3 compute and HDR rendering.
## Adapted from owenyuwono/poseidon, MIT (examples/nifty_poseidon/LICENSE).
import std/[math, tables]
import pixie/fileformats/png, vmath, passapi, ocean/noise, niftyprograms
import ../../[niftypack, oceans, niftygraph]

const
  Target = GL_TEXTURE_2D_ARRAY
  Samples = 4
  N = 256
  Layers = 3
  Count = N*N*Layers
  Rings = 620
  Sectors = 1280
  Cell = 0.35
  IndexCount = (2*Rings-1)*Sectors*3

type
  OceanRenderer* = object
    shaders: GameShaders
    ocean: Ocean
    spectrum, waves, water, sky, resolve: ShaderProgram
    vao, vertices, indices: GLuint
    buffers: array[4, GLuint]
    displacement, derivatives, detail: GLuint
    skies, history: array[2, GLuint]
    parity: int
    wind: Vec4
    lastChop: float32
    frame, depth, hdr: GLuint
    size: IVec2

proc active*(r: OceanRenderer): bool = r.ocean != nil

proc close*(r: var OceanRenderer) =
  if not r.active: return
  for p in [r.spectrum,r.waves,r.water,r.sky,r.resolve]: p.destroy()
  glDeleteVertexArrays(1,r.vao.addr)
  glDeleteBuffers(1,r.vertices.addr)
  glDeleteBuffers(1,r.indices.addr)
  glDeleteBuffers(4,r.buffers[0].addr)
  glDeleteFramebuffers(1,r.frame.addr)
  glDeleteRenderbuffers(1,r.depth.addr)
  glDeleteTextures(1,r.hdr.addr)
  glDeleteTextures(1,r.displacement.addr)
  glDeleteTextures(1,r.derivatives.addr)
  glDeleteTextures(1,r.detail.addr)
  glDeleteTextures(2,r.history[0].addr)
  glDeleteTextures(2,r.skies[0].addr)
  r = OceanRenderer()

proc loc(p: ShaderProgram, name: string): GLint = p.uniforms.getOrDefault(name,-1)
proc set(p: ShaderProgram, key: string, v: Vec2) = glUniform2f(p.loc(key),v.x,v.y)
proc set(p: ShaderProgram, key: string, v: Vec3) = glUniform3f(p.loc(key),v.x,v.y,v.z)
proc set(p: ShaderProgram, key: string, v: Vec4) = glUniform4f(p.loc(key),v.x,v.y,v.z,v.w)
proc set(p: ShaderProgram, key: string, v: Mat4) =
  glUniformMatrix4fv(p.loc(key),1,GL_FALSE,cast[ptr GLfloat](v.addr))
proc set(p: ShaderProgram, key: string, v: float32) = glUniform1f(p.loc(key),v)
proc set(p: ShaderProgram, key: string, v: bool) = glUniform1i(p.loc(key),v.GLint)

proc textureAt(slot: int, target: GLenum, id: GLuint) =
  glActiveTexture((GL_TEXTURE0.uint32+slot.uint32).GLenum)
  glBindSampler(slot.GLuint,0)
  glBindTexture(target,id)

proc texture2d(w,h: int, pixels: pointer, sky: bool): GLuint =
  glGenTextures(1,result.addr)
  glBindTexture(GL_TEXTURE_2D,result)
  let format = if sky: GL_SRGB8_ALPHA8 else: GL_RGBA8
  glTexImage2D(GL_TEXTURE_2D,0,format.GLint,w.GLsizei,h.GLsizei,0,GL_RGBA,GL_UNSIGNED_BYTE,pixels)
  glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR.GLint)
  if sky:
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE.GLint)
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR.GLint)
  else:
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR.GLint)
    glGenerateMipmap(GL_TEXTURE_2D)

proc map(history = false): GLuint =
  glGenTextures(1,result.addr)
  glBindTexture(Target,result)
  let format = if history: GL_R16F else: GL_RGBA16F
  glTexStorage3D(Target,if history: 1 else: 9,format,N,N,Layers)
  glTexParameteri(Target,GL_TEXTURE_MAG_FILTER,GL_LINEAR.GLint)
  if history:
    glTexParameteri(Target,GL_TEXTURE_MIN_FILTER,GL_LINEAR.GLint)
    let zero = newSeq[uint8](Count)
    glTexSubImage3D(Target,0,0,0,0,N,N,Layers,GL_RED,GL_UNSIGNED_BYTE,zero[0].addr)
  else:
    glTexParameteri(Target,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR.GLint)

proc radialGrid(r: var OceanRenderer) =
  # Offset alternate rings by half a sector. Split each quad on its short
  # diagonal so radial spokes do not print through the near water.
  var grid = newSeq[Vec2](1+Rings*Sectors)
  var indices = newSeqOfCap[uint32](IndexCount)
  var radius = 0.0
  for i in 1..Rings:
    let growth = 1.0+(i-1)/41
    radius += Cell*growth*growth
    let a = 1+(i-1)*Sectors
    let b = a+Sectors
    for j in 0..<Sectors:
      let angle = (j.float+0.5*(i mod 2).float)*2*PI/Sectors
      grid[a+j] = vec2((radius*cos(angle)).float32,(radius*sin(angle)).float32)
      let k = (j+1) mod Sectors
      template tri(x,y,z: int) =
        indices.add (x).uint32
        indices.add (y).uint32
        indices.add (z).uint32
      if i==1: tri(0,a+j,a+k)
      if i<Rings:
        if i mod 2==0:
          tri(a+j,b+j,a+k)
          tri(a+k,b+j,b+k)
        else:
          tri(a+j,b+k,b+j)
          tri(a+j,a+k,b+k)
  doAssert indices.len == IndexCount
  glGenVertexArrays(1,r.vao.addr)
  glBindVertexArray(r.vao)
  glGenBuffers(1,r.vertices.addr)
  glBindBuffer(GL_ARRAY_BUFFER,r.vertices)
  glBufferData(GL_ARRAY_BUFFER,(grid.len*sizeof(Vec2)).GLsizeiptr,grid[0].addr,GL_STATIC_DRAW)
  glEnableVertexAttribArray(0)
  glVertexAttribPointer(0,2,cGL_FLOAT,GL_FALSE,8,nil)
  glGenBuffers(1,r.indices.addr)
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,r.indices)
  glBufferData(GL_ELEMENT_ARRAY_BUFFER,(indices.len*4).GLsizeiptr,indices[0].addr,GL_STATIC_DRAW)

proc linkShaders*(r: var OceanRenderer, next: GameShaders) =
  let spectrum = r.spectrum
  r.shaders.linkPasses(next, [
    ("oceanWater", addr r.water), ("oceanSky", addr r.sky),
    ("oceanResolve", addr r.resolve)], [
    ("oceanSpectrum", addr r.spectrum), ("oceanWaves", addr r.waves)])
  # Sampler slots belong to the engine's texture bindings, not gameplay.
  for program in [r.water, r.sky, r.resolve, r.waves]:
    glUseProgram(program.handle)
    for unit, key in ["history", "displacement", "derivatives", "detailTex", "panorama", "hdr"]:
      if program != r.waves or unit == 0:
        glUniform1i(program.loc(key), unit.GLint)
  glUseProgram(0)
  if r.spectrum != spectrum: r.wind.x = -1

proc prepare(r: var OceanRenderer, o: Ocean, pack: PackBundle) =
  var major,minor: GLint
  glGetIntegerv(GL_MAJOR_VERSION,major.addr)
  glGetIntegerv(GL_MINOR_VERSION,minor.addr)
  if major*10+minor<43:
    raise newException(ValueError,"Poseidon needs OpenGL 4.3 compute shaders")
  r.ocean = o
  r.linkShaders(pack.shaders)
  glActiveTexture(GL_TEXTURE0)
  for i,path in o.skies:
    let bytes = pack.readAssetBytes(path)
    let info = decodePngDimensions(bytes)
    if info.width > 4096 or info.height > 2048 or info.width != 2*info.height:
      raise newException(NiftyPackError,"Use a 2:1 panorama up to 4096 by 2048")
    let image = decodePng(bytes)
    r.skies[i] = texture2d(image.width,image.height,image.data[0].addr,true)
  let detail = detailPixels()
  r.detail = texture2d(512,512,detail[0].addr,false)
  r.displacement = map()
  r.derivatives = map()
  for h in r.history.mitems: h = map(true)
  glGenBuffers(4,r.buffers[0].addr)
  let gaussianField = gaussian()
  var twiddles: array[N div 2,Vec2]
  for j,t in twiddles.mpairs:
    let angle = 2*PI*j.float/N
    t = vec2(cos(angle).float32,sin(angle).float32)
  # Modes and transformed fields each occupy two vec4 columns in std430.
  for i,buf in r.buffers:
    glBindBuffer(GL_SHADER_STORAGE_BUFFER,buf)
    let bytes = [N*N*8,Count*32,Count*32,N*4][i]
    let data = case i
      of 0: cast[pointer](gaussianField[0].addr)
      of 3: cast[pointer](twiddles[0].addr)
      else: nil
    glBufferData(GL_SHADER_STORAGE_BUFFER,bytes.GLsizeiptr,data,GL_STATIC_DRAW)
  glBindBuffer(GL_SHADER_STORAGE_BUFFER,0)
  r.wind.x = -1
  r.radialGrid()
  glGenFramebuffers(1,r.frame.addr)
  glGenTextures(1,r.hdr.addr)
  glGenRenderbuffers(1,r.depth.addr)

proc resize(r: var OceanRenderer, size: IVec2) =
  if r.size==size: return
  glBindFramebuffer(GL_FRAMEBUFFER,r.frame)
  glBindTexture(GL_TEXTURE_2D_MULTISAMPLE,r.hdr)
  glTexImage2DMultisample(GL_TEXTURE_2D_MULTISAMPLE,Samples,GL_RGBA16F.GLint,
    size.x,size.y,GL_TRUE)
  glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D_MULTISAMPLE,r.hdr,0)
  glBindRenderbuffer(GL_RENDERBUFFER,r.depth)
  glRenderbufferStorageMultisample(GL_RENDERBUFFER,Samples,GL_DEPTH_COMPONENT24,size.x,size.y)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER,GL_DEPTH_ATTACHMENT,GL_RENDERBUFFER,r.depth)
  glBindRenderbuffer(GL_RENDERBUFFER,0)
  if glCheckFramebufferStatus(GL_FRAMEBUFFER)!=GL_FRAMEBUFFER_COMPLETE:
    raise newException(ValueError,"Cannot create the multisampled ocean target")
  r.size = size

proc simulate(r: var OceanRenderer) =
  let o = r.ocean
  if o.dt==0 and r.wind==o.wind and r.lastChop==o.chop: return
  for i,buf in r.buffers: glBindBufferBase(GL_SHADER_STORAGE_BUFFER,i.GLuint,buf)
  if r.wind!=o.wind:
    r.wind=o.wind
    glUseProgram(r.spectrum.handle)
    r.spectrum.set("wind",o.wind)
    glDispatchCompute(N div 16,N div 16,Layers)
    glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT)
  r.lastChop=o.chop
  let p = r.waves
  let heading = degToRad(o.wind.y)
  let dir = vec2(cos(heading),sin(heading))
  glUseProgram(p.handle)
  p.set("time",o.time.float32)
  p.set("dt",o.dt)
  p.set("chop",o.chop)
  p.set("direction",dir)
  p.set("drift",dir*o.wind.x*0.03'f32)
  p.set("decay",o.foam.z)
  p.set("spread",o.foam.w)
  textureAt(0,Target,r.history[r.parity])
  r.parity = 1-r.parity
  for i,id in [r.displacement,r.derivatives,r.history[r.parity]]:
    glBindImageTexture(i.GLuint,id,0,GL_TRUE,0,GL_WRITE_ONLY,if i==2: GL_R16F else: GL_RGBA16F)
  p.set("vertical",false)
  glDispatchCompute(N,Layers,1)
  glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT)
  p.set("vertical",true)
  glDispatchCompute(N,Layers,1)
  glMemoryBarrier(GL_TEXTURE_FETCH_BARRIER_BIT or GL_TEXTURE_UPDATE_BARRIER_BIT or
    GL_SHADER_IMAGE_ACCESS_BARRIER_BIT or GL_SHADER_STORAGE_BARRIER_BIT)
  for i in 0..2:
    glBindImageTexture(i.GLuint,0,0,GL_FALSE,0,GL_WRITE_ONLY,GL_RGBA16F)
  for i in 0..3: glBindBufferBase(GL_SHADER_STORAGE_BUFFER,i.GLuint,0)

proc linear(rgb: int): Vec3 =
  proc channel(x: int): float32 =
    pow(((x and 255).float32/255+0.055'f32)/1.055'f32,2.4'f32)
  vec3(channel(rgb shr 16),channel(rgb shr 8),channel(rgb))

proc drawOcean*(r: var OceanRenderer, o: Ocean, pack: PackBundle, lens: CameraState,
                cmd: DrawCommand, size: IVec2, output: GLuint) =
  ## A zero viewport advances just the simulation for fixed-step captures.
  if cmd.kind != DrawOceanCmd: raise newException(ValueError, "Expected an ocean node")
  beginSceneDraws()
  defer:
    glBindVertexArray(0)
    glBindFramebuffer(GL_FRAMEBUFFER,output)
    glActiveTexture(GL_TEXTURE0)
    endSceneDraws()
  if r.ocean!=o:
    r.close()
    r.prepare(o,pack)
  elif r.shaders != pack.shaders:
    r.linkShaders(pack.shaders)
  r.simulate()
  if size.x<=0 or size.y<=0: return
  r.resize(size)
  for i,id in [r.displacement,r.derivatives]:
    textureAt(i+1,Target,id)
    glGenerateMipmap(Target)
  textureAt(3,GL_TEXTURE_2D,r.detail)
  textureAt(4,GL_TEXTURE_2D,r.skies[o.golden.int])
  let
    # Keep the FFT grid in local ocean space and orient it using the graph.
    local = inverse(cmd.matrixWorld)
    eye = local * vec3(lens.eyeX, lens.eyeY, lens.eyeZ)
    proj = lens.cameraMatrices(size).projection
    view = lookAt(vec3(0), (local * vec4(lens.direction, 0)).xyz,
      (local * vec4(lens.up, 0)).xyz)
    az = degToRad(o.sun.x)
    el = degToRad(o.sun.y)
    sun = normalize(vec3(cos(el)*sin(az),sin(el),cos(el)*cos(az)))
    radiance = linear(if o.golden: 0xffd395 else: 0xfffbf2)*o.sun.z
    cellSize = Cell.float32
    origin = vec2(floor(eye.x/cellSize+0.5'f32),floor(eye.z/cellSize+0.5'f32))*cellSize
  glBindFramebuffer(GL_FRAMEBUFFER,r.frame)
  glViewport(0,0,size.x,size.y)
  glDisable(GL_CULL_FACE)
  glDisable(GL_BLEND)
  glDisable(GL_SCISSOR_TEST)
  glDisable(GL_STENCIL_TEST)
  glEnable(GL_MULTISAMPLE)
  glDepthMask(GL_TRUE)
  glClear(GL_DEPTH_BUFFER_BIT)
  glEnable(GL_DEPTH_TEST)
  glDepthFunc(GL_LESS)
  glBindVertexArray(r.vao)
  let p = r.water
  glUseProgram(p.handle)
  p.set("eye",eye)
  p.set("origin",origin)
  p.set("vp",proj*view*translate(-eye))
  p.set("sun",sun)
  p.set("radiance",radiance)
  p.set("golden",o.golden)
  p.set("ambient",linear(if o.golden: 0xa3939b else: 0x5d86d5))
  p.set("time",o.time.float32)
  p.set("foam",o.foam)
  p.set("bubbles",o.bubbles)
  p.set("palette",o.palette)
  p.set("detail",o.detail)
  p.set("scatter",o.scatter)
  glDrawElements(GL_TRIANGLES,IndexCount,GL_UNSIGNED_INT,nil)
  glDepthFunc(GL_LEQUAL)
  glUseProgram(r.sky.handle)
  r.sky.set("rayMatrix",inverse(proj*view))
  r.sky.set("radiance",radiance)
  r.sky.set("golden",o.golden)
  glDrawArrays(GL_TRIANGLES,0,3)
  glDisable(GL_DEPTH_TEST)
  glBindFramebuffer(GL_FRAMEBUFFER,output)
  textureAt(5,GL_TEXTURE_2D_MULTISAMPLE,r.hdr)
  glUseProgram(r.resolve.handle)
  glDrawArrays(GL_TRIANGLES,0,3)

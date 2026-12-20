## Native station passes. All shader code ships with Polyworld. The art pack
## supplies only the bounded mesh, texture and probe streams.
import std/[math, options, tables]
import vmath, passapi
import ../../[stations, niftypack, niftygraph]

type
  Surface = object
    fbo, color, depth: GLuint
    size: IVec2
  Batch = object
    vao: GLuint
    buffers: array[3, GLuint]
    mesh: StationMesh
    finish: int
    visible, submitted: bool
    world: Mat4
  Drifters = object
    vao, seeds: GLuint
    count: GLsizei
    program: ShaderProgram
  StationRenderer* = object
    station: Station
    textures: seq[GLuint]
    probes: array[2, GLuint]
    environments: array[2, GLuint]
    batches: array[3, seq[Batch]]
    solid, sky, depth, film, temporal, blur, prefilter, water, occlusion: ShaderProgram
    front: ShaderProgram
    tickets, embers: Drifters
    triangle: GLuint
    shadows, eras: array[2, Surface]
    hdr, flooded, contactShadows: Surface
    history: array[2, Surface]
    bloom: array[5, Surface]
    previousVP: Mat4
    mode, previousMode: StationMode
    sample: int
    lightVP: Mat4
    sun: Vec3
    nose: float32

const
  WorldVertex = staticRead("station/world.vert")
  ScreenVertex = staticRead("station/screen.vert")
  Light = "#version 410 core\n" & staticRead("station/light.glsl") & "\n"
  WorldFragment = Light & staticRead("station/world.frag")
  SkyFragment = Light & staticRead("station/sky.frag")
  Contact = Light & staticRead("station/contact.glsl") & "\n"
  FilmFragment = Contact & staticRead("station/film.frag")
  WaterFragment = Contact & staticRead("station/water.frag")
  OcclusionFragment = staticRead("station/occlusion.frag")
  TemporalFragment = Light & staticRead("station/temporal.frag")
  BlurFragment = staticRead("station/blur.frag")
  PrefilterFragment = staticRead("station/prefilter.frag")
  DepthFragment = staticRead("station/depth.frag")
  FrontFragment = staticRead("station/crossing.frag")
  TicketVertex = staticRead("station/ticket.vert")
  TicketFragment = staticRead("station/ticket.frag")
  EmberVertex = staticRead("station/embers.vert")
  EmberFragment = staticRead("station/embers.frag")

proc destroy(t: var Surface) =
  glDeleteTextures(1, t.color.addr)
  glDeleteTextures(1, t.depth.addr)
  glDeleteFramebuffers(1, t.fbo.addr)
  t = Surface()

proc close*(r: var StationRenderer) =
  if r.station == nil: return
  for layer in r.batches.mitems:
    for b in layer.mitems:
      glDeleteVertexArrays(1, b.vao.addr)
      glDeleteBuffers(3, b.buffers[0].addr)
  if r.textures.len > 0:
    glDeleteTextures(r.textures.len.GLsizei, r.textures[0].addr)
  glDeleteTextures(2, r.probes[0].addr)
  glDeleteTextures(r.environments.len.GLsizei, r.environments[0].addr)
  for d in [r.tickets, r.embers]:
    glDeleteVertexArrays(1, d.vao.addr)
    glDeleteBuffers(1, d.seeds.addr)
    d.program.destroy()
  glDeleteVertexArrays(1, r.triangle.addr)
  r.hdr.destroy()
  r.flooded.destroy()
  r.contactShadows.destroy()
  for t in r.shadows.mitems: t.destroy()
  for t in r.eras.mitems: t.destroy()
  for t in r.history.mitems: t.destroy()
  for t in r.bloom.mitems: t.destroy()
  for shader in [r.solid, r.sky, r.depth, r.film, r.temporal, r.blur, r.prefilter,
                 r.water, r.occlusion, r.front]:
    shader.destroy()
  r = StationRenderer()

proc setupTexture(id: GLuint, filter: GLint, repeat = false, target = GL_TEXTURE_2D) =
  glBindTexture(target, id)
  let mode = if repeat: GL_REPEAT else: GL_CLAMP_TO_EDGE
  glTexParameteri(target, GL_TEXTURE_WRAP_S, mode.GLint)
  glTexParameteri(target, GL_TEXTURE_WRAP_T, mode.GLint)
  glTexParameteri(target, GL_TEXTURE_MIN_FILTER, filter.GLint)
  glTexParameteri(target, GL_TEXTURE_MAG_FILTER,
    (if filter == GL_NEAREST: GL_NEAREST else: GL_LINEAR).GLint)

proc resize(t: var Surface, size: IVec2, shadow = false, withDepth = true,
            format = GL_RGBA16F) =
  if t.size == size: return
  t.destroy()
  t.size = size
  glGenFramebuffers(1, t.fbo.addr)
  glBindFramebuffer(GL_FRAMEBUFFER, t.fbo)
  if withDepth:
    glGenTextures(1, t.depth.addr)
    setupTexture(t.depth, if shadow: GL_LINEAR else: GL_NEAREST)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT32F.GLint, size.x, size.y,
      0, GL_DEPTH_COMPONENT, cGL_FLOAT, nil)
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, t.depth, 0)
  if shadow:
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL.GLint)
    glDrawBuffer(GL_NONE)
    glReadBuffer(GL_NONE)
  else:
    glGenTextures(1, t.color.addr)
    setupTexture(t.color, GL_LINEAR)
    glTexImage2D(GL_TEXTURE_2D, 0, format.GLint, size.x, size.y,
      0, GL_RGBA, cGL_FLOAT, nil)
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, t.color, 0)
  require(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "render target")

proc uploadTexture(id: GLuint, t: StationTexture, pixels: var string) =
  let fmt = case t.format
    of "bc5": GL_COMPRESSED_RG_RGTC2
    of "bc6": GL_COMPRESSED_RGB_BPTC_UNSIGNED_FLOAT_ARB
    of "bc7": GL_COMPRESSED_SRGB_ALPHA_BPTC_UNORM_ARB
    of "srgb": GL_SRGB8_ALPHA8
    of "r": GL_R8
    else: GL_RGBA8
  setupTexture(id, GL_LINEAR_MIPMAP_LINEAR, t.repeat)
  glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT, 8)
  if t.format in ["bc5", "bc6", "bc7"]:
    var start = 0
    for level in 0..<t.levels:
      let
        w = max(1, t.w shr level)
        h = max(1, t.h shr level)
        size = 16*((w+3) div 4)*((h+3) div 4)
      glCompressedTexImage2D(GL_TEXTURE_2D, level.GLint, fmt, w.GLsizei, h.GLsizei,
        0, size.GLsizei, pixels[start].addr)
      start += size
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, (t.levels-1).GLint)
    if t.format == "bc6":
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  else:
    if t.flip:
      # Canvas is top-down. Keep the upstream UVs for all materials.
      let stride = t.w * (if t.format == "r": 1 else: 4)
      var row = newString(stride)
      for y in 0..<t.h div 2:
        let a = y*stride
        let b = (t.h-y-1)*stride
        copyMem(row[0].addr, pixels[a].addr, stride)
        copyMem(pixels[a].addr, pixels[b].addr, stride)
        copyMem(pixels[b].addr, row[0].addr, stride)
    glTexImage2D(GL_TEXTURE_2D, 0, fmt.GLint, t.w.GLsizei, t.h.GLsizei, 0,
      if fmt == GL_R8: GL_RED else: GL_RGBA, GL_UNSIGNED_BYTE, pixels[0].addr)
    glGenerateMipmap(GL_TEXTURE_2D)

proc upload(b: var Batch, s: Station, pack: PackBundle) =
  let m = b.mesh
  glGenVertexArrays(1, b.vao.addr)
  glBindVertexArray(b.vao)
  glGenBuffers(3, b.buffers[0].addr)
  template stream(slot, target, page, size: untyped) =
    block:
      let data = pack.readPages(s, page, size)
      when slot == 1:
        let ix = cast[ptr UncheckedArray[uint32]](data[0].addr)
        for i in 0..<m.elements:
          require(ix[i] < m.vertices.uint32, "index")
      glBindBuffer(target, b.buffers[slot])
      glBufferData(target, data.len.GLsizeiptr, data[0].addr, GL_STATIC_DRAW)
  stream(0, GL_ARRAY_BUFFER, m.vbo, m.vertices*48)
  for slot, count in [3, 3, 2, 4]:
    glEnableVertexAttribArray(slot.GLuint)
    glVertexAttribPointer(slot.GLuint, count.GLint, cGL_FLOAT, GL_FALSE, 48,
      cast[pointer]([0, 12, 24, 32][slot]))
  stream(1, GL_ELEMENT_ARRAY_BUFFER, m.ibo, m.elements*4)
  if m.instances > 1:
    stream(2, GL_ARRAY_BUFFER, m.offsets, m.instances*12)
    glEnableVertexAttribArray(4)
    glVertexAttribPointer(4, 3, cGL_FLOAT, GL_FALSE, 12, nil)
    glVertexAttribDivisor(4, 1)

proc prepare(d: var Drifters, tickets: bool) =
  # Match the source's seeded instance buffers. Per-frame motion is on GPU.
  var state = if tickets: 172446'u32 else: 516'u32
  proc random(): float64 =
    state = state*1664525'u32 + 1013904223'u32
    state.float64 / 4294967296.0
  d.count = if tickets: 216 else: 12000
  var seeds = newSeq[Vec4](d.count)
  if tickets:
    d.program = newProgram(TicketVertex, TicketFragment)
    for i, seed in seeds.mpairs:
      let
        side = if i mod 2 == 1: 1.0 else: -1.0
        x = side*(1.39+1.83*random())
        z = i.float64*0.5-52.5+random()
        height = random()
      seed = vec4(x.float32, z.float32, height.float32, random().float32)
    seeds[0] = vec4(2.38, 9.46, 0.78, 0.95)
  else:
    d.program = newProgram(EmberVertex, EmberFragment)
    for seed in seeds.mitems:
      let
        x = random()*21-10.5
        y = random()
        z = random()*122-59
      seed = vec4(x.float32, y.float32, z.float32, 0)
  glGenVertexArrays(1, d.vao.addr)
  glBindVertexArray(d.vao)
  glGenBuffers(1, d.seeds.addr)
  glBindBuffer(GL_ARRAY_BUFFER, d.seeds)
  glBufferData(GL_ARRAY_BUFFER, (seeds.len*sizeof(Vec4)).GLsizeiptr, seeds[0].addr, GL_STATIC_DRAW)
  glEnableVertexAttribArray(0)
  glVertexAttribPointer(0, 4, cGL_FLOAT, GL_FALSE, 0, nil)
  glVertexAttribDivisor(0, 1)

proc prepare(r: var StationRenderer, s: Station, pack: PackBundle) =
  r.station = s
  var maxSize: GLint
  glGetIntegerv(GL_MAX_TEXTURE_SIZE, maxSize.addr)
  if maxSize < 8192:
    raise newException(NiftyPackError, "The station requires 8192-pixel OpenGL textures")
  r.solid = newProgram(WorldVertex, WorldFragment)
  r.depth = newProgram(WorldVertex, DepthFragment)
  r.sky = newProgram(ScreenVertex, SkyFragment)
  r.film = newProgram(ScreenVertex, FilmFragment)
  r.temporal = newProgram(ScreenVertex, TemporalFragment)
  r.blur = newProgram(ScreenVertex, BlurFragment)
  r.prefilter = newProgram(ScreenVertex, PrefilterFragment)
  r.water = newProgram(ScreenVertex, WaterFragment)
  r.occlusion = newProgram(ScreenVertex, OcclusionFragment)
  r.front = newProgram(ScreenVertex, FrontFragment)
  r.tickets.prepare(true)
  r.embers.prepare(false)
  glGenVertexArrays(1, r.triangle.addr)
  r.textures.setLen(s.model.textures.len)
  glGenTextures(r.textures.len.GLsizei, r.textures[0].addr)
  glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
  for i, t in s.model.textures:
    var bytes = pack.readPages(s, t.page, t.textureBytes())
    uploadTexture(r.textures[i], t, bytes)
    if glGetError() != GL_NO_ERROR:
      raise newException(NiftyPackError, "Failed to upload station texture " & $i & " (" &
          t.format & ")")
  glPixelStorei(GL_UNPACK_ALIGNMENT, 4)
  glGenTextures(2, r.probes[0].addr)
  for i, name in ["daylight.bin", "afterlight.bin"]:
    const probeSize = 192*12*224*8
    let data = pack.readAssetBytes(s.prefix & name, probeSize)
    require(data.len == probeSize, "probe field")
    setupTexture(r.probes[i], GL_LINEAR, false, GL_TEXTURE_3D)
    glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_R, GL_CLAMP_TO_EDGE.GLint)
    glTexImage3D(GL_TEXTURE_3D, 0, GL_RGBA16F.GLint, 192, 12, 224, 0, GL_RGBA, GL_HALF_FLOAT, data[0].addr)
  for layer, models in s.model.scenes:
    for m in models:
      let finish = max(0, ["", "paint", "floor", "edge", "enamel", "groundcover",
        "crown", "pond", "riverGrass"].find(m.finish))
      r.batches[layer].add Batch(mesh: m, finish: finish)
      r.batches[layer][^1].upload(s, pack)

proc loc(p: ShaderProgram, name: string): GLint = p.uniforms.getOrDefault(name, -1)
proc set(p: ShaderProgram, name: string, v: bool) = glUniform1i(p.loc(name), v.GLint)
proc set(p: ShaderProgram, name: string, v: int) = glUniform1i(p.loc(name), v.GLint)
proc set(p: ShaderProgram, name: string, v: float32) = glUniform1f(p.loc(name), v)
proc set(p: ShaderProgram, name: string, v: Vec3) = glUniform3f(p.loc(name), v.x, v.y, v.z)
proc set(p: ShaderProgram, name: string, v: array[3, float32]) =
  glUniform3fv(p.loc(name), 1, v[0].addr)
proc set(p: ShaderProgram, name: string, v: Mat4) =
  glUniformMatrix4fv(p.loc(name), 1, GL_FALSE, cast[ptr GLfloat](v.addr))

proc sampler(p: ShaderProgram, name: string, slot: int, id: GLuint, target = GL_TEXTURE_2D) =
  glActiveTexture((GL_TEXTURE0.uint32+slot.uint32).GLenum)
  glBindSampler(slot.GLuint, 0)
  glBindTexture(target, id)
  p.set(name, slot)

proc surface(r: StationRenderer, key: string): GLuint =
  r.textures[r.station.model.surfaces[key]]

proc layer(r: StationRenderer): int = int(r.mode == Summer)

proc setTransit(r: StationRenderer, p: ShaderProgram) =
  let tr = r.station.transit
  let field = if r.mode == Night: tr.eclipse else: vec4(-1, 0, 0, 0)
  glUniform4f(p.loc("transit"), field.x, field.y, field.z, field.w)
  p.set("motionTime", tr.motion)

proc common(r: StationRenderer, p: ShaderProgram, vp: Mat4, eye: Vec3) =
  glUseProgram(p.handle)
  p.set("vp", vp)
  p.set("invVP", inverse(vp))
  p.set("lightVP", r.lightVP)
  p.set("eye", eye)
  p.set("sun", r.sun)
  p.set("mode", r.mode.ord)
  r.setTransit(p)
  p.set("time", r.station.seconds)
  p.sampler("panorama", 2, r.surface(if r.mode == Summer: "summer" else: "sunrise"))
  p.sampler("sunDepth", 3, r.shadows[r.layer].depth)

proc drift(r: StationRenderer, d: Drifters, vp: Mat4, eye: Vec3, paper: bool) =
  let p = d.program
  glUseProgram(p.handle)
  r.setTransit(p)
  p.set("vp", vp)
  p.set("eye", eye)
  if paper:
    p.sampler("ticket", 0, r.surface("ticket"))
  else:
    glBlendFunc(GL_SRC_ALPHA, GL_ONE)
    glUniform2f(p.loc("viewport"), r.hdr.size.x.float32, r.hdr.size.y.float32)
  glDisable(GL_CULL_FACE)
  glBindVertexArray(d.vao)
  glDrawArraysInstanced(GL_TRIANGLES, 0, if paper: 120 else: 6, d.count)

proc geometry(r: StationRenderer, layer: int, depthOnly, transparent: bool) =
  let p = if depthOnly: r.depth else: r.solid
  for b in r.batches[layer]:
    if not b.visible: continue
    let m = b.mesh
    if m.blend != transparent: continue
    p.set("modelMatrix", b.world)
    if m.twoSided: glDisable(GL_CULL_FACE)
    else: glEnable(GL_CULL_FACE)
    if m.bias != 0:
      glEnable(GL_POLYGON_OFFSET_FILL)
      glPolygonOffset(0, m.bias)
    p.set("cutoff", m.alpha)
    p.set("sway", m.sway or b.finish == 8)
    if m.map >= 0: p.sampler("albedo", 0, r.textures[m.map])
    if not depthOnly:
      p.set("offset", vec3(b.world[3, 0], b.world[3, 1], b.world[3, 2]))
      if m.normal >= 0: p.sampler("normalMap", 1, r.textures[m.normal])
      p.set("strength", if m.normal >= 0: m.strength else: 0'f32)
      p.set("textured", m.map >= 0)
      p.set("tint", m.color)
      p.set("emission", m.emission)
      p.set("opacity", m.opacity)
      p.set("metal", m.metal)
      p.set("roughness", m.roughness)
      p.set("ao", m.ao)
      p.set("emissionMap", m.emissionMap)
      p.set("litWindows", m.lightMap.isSome)
      if m.lightMap.isSome: p.sampler("windowLight", 13, r.textures[m.lightMap.get])
      p.set("hasOrm", m.ormMap.isSome)
      if m.ormMap.isSome: p.sampler("orm", 14, r.textures[m.ormMap.get])
      p.set("packedRoughness", m.packedRoughness)
      p.set("paintGlow", m.paintGlow)
      p.set("organic", m.organic)
      p.set("finish", b.finish)
    glBindVertexArray(b.vao)
    glDrawElementsInstanced(GL_TRIANGLES, m.elements.GLsizei, GL_UNSIGNED_INT, nil,
        m.instances.GLsizei)
    if m.bias != 0: glDisable(GL_POLYGON_OFFSET_FILL)

proc begin(t: Surface) =
  glBindFramebuffer(GL_FRAMEBUFFER, t.fbo)
  glViewport(0, 0, t.size.x, t.size.y)
  glDepthMask(GL_TRUE)
  glEnable(GL_DEPTH_TEST)
  glDepthFunc(GL_LEQUAL)
  glDisable(GL_BLEND)
  glClear(GL_DEPTH_BUFFER_BIT)

proc fullscreen(r: StationRenderer) =
  glDisable(GL_CULL_FACE)
  glBindVertexArray(r.triangle)
  glDrawArrays(GL_TRIANGLES, 0, 3)

proc drawView(r: StationRenderer, target: Surface, layer: int, vp: Mat4,
              eye: Vec3) =
  target.begin()
  r.common(r.solid, vp, eye)
  r.solid.set("nose", r.nose)
  r.solid.sampler("probes", 4, r.probes[layer], GL_TEXTURE_3D)
  let env = r.environments[layer]
  r.solid.sampler("environment", 12, env, GL_TEXTURE_CUBE_MAP)
  r.solid.set("capturing", env == 0)
  for index, key in ["asphalt_02", "scuffs", "erosion", "concrete_moss", "rusty_metal_04",
      "forest_floor", "bank"]:
    r.solid.sampler(["aggregate", "scuffs", "erosion", "moss", "rust", "litter", "bank"][index],
        5+index, r.surface(key))
  let train = layer == 0 and r.nose < 420
  r.geometry(layer, false, false)
  if train: r.geometry(2, false, false)
  let debris = r.mode == Night and r.station.transit.eclipse.x in 0.46'f32..13.69'f32
  if debris: r.drift(r.tickets, vp, eye, true)
  r.common(r.sky, vp, eye)
  r.sky.sampler("eddies", 15, r.surface("eddies"))
  r.fullscreen()
  glUseProgram(r.solid.handle)
  glEnable(GL_BLEND)
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
  glDepthMask(GL_FALSE)
  r.geometry(layer, false, true)
  if train: r.geometry(2, false, true)
  if debris:
    r.drift(r.embers, vp, eye, false)
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
  glDepthMask(GL_TRUE)
  glDisable(GL_BLEND)

proc captureEnvironment(r: var StationRenderer, layer: int) =
  ## Capture all six directions from the original probe position, before
  ## the moving train. The source cube is temporary, the filtered cube stays.
  const
    origin = vec3(2, 1.57, 8.4)
    directions = [vec3(1,0,0), vec3(-1,0,0), vec3(0,1,0), vec3(0,-1,0),
                  vec3(0,0,1), vec3(0,0,-1)]
    up = [vec3(0,-1,0), vec3(0,-1,0), vec3(0,0,1), vec3(0,0,-1),
          vec3(0,-1,0), vec3(0,-1,0)]
  var
    scratch: Surface
    raw, filtered: GLuint
    directionsVP: array[6, Mat4]
  let oldNose = r.nose
  r.nose = 500
  defer:
    r.nose = oldNose
    scratch.destroy()
    glDeleteTextures(1, raw.addr)
  scratch.resize(ivec2(384, 384))
  glGenTextures(1, raw.addr)
  glGenTextures(1, filtered.addr)
  setupTexture(raw, GL_LINEAR_MIPMAP_LINEAR, target = GL_TEXTURE_CUBE_MAP)
  for i, dir in directions:
    let proj = perspective(90'f32, 1, 0.05, 385)
    directionsVP[i] = proj * lookAt(vec3(0), dir, up[i])
    r.drawView(scratch, layer, proj * lookAt(origin, origin+dir, up[i]), origin)
    glActiveTexture(GL_TEXTURE0)
    glBindTexture(GL_TEXTURE_CUBE_MAP, raw)
    glCopyTexImage2D((GL_TEXTURE_CUBE_MAP_POSITIVE_X.uint32 + i.uint32).GLenum, 0,
      GL_RGBA16F, 0, 0, 384, 384, 0)
  glGenerateMipmap(GL_TEXTURE_CUBE_MAP)
  glDisable(GL_DEPTH_TEST)
  glUseProgram(r.prefilter.handle)
  r.prefilter.sampler("environment", 0, raw, GL_TEXTURE_CUBE_MAP)
  glActiveTexture(GL_TEXTURE1)
  setupTexture(filtered, GL_LINEAR_MIPMAP_LINEAR, target = GL_TEXTURE_CUBE_MAP)
  glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MAX_LEVEL, 5)
  for level in 0..5:
    let width = (256 shr level).GLsizei
    glViewport(0, 0, width, width)
    r.prefilter.set("roughness", 1 - sqrt(1 - level.float32 / 5))
    for i, vp in directionsVP:
      r.prefilter.set("invVP", inverse(vp))
      r.fullscreen()
      glCopyTexImage2D((GL_TEXTURE_CUBE_MAP_POSITIVE_X.uint32 + i.uint32).GLenum, level.GLint,
        GL_RGBA16F, 0, 0, width, width, 0)
  r.environments[layer] = filtered

proc selectLighting(r: var StationRenderer, mode: StationMode) =
  let layer = int(mode == Summer)
  r.sun = normalize(if layer == 1: vec3(0.729, 1, 0.534) else: vec3(0.55, 0.245, -0.8))
  let projection = if layer == 1: ortho(-54'f32, 54, -38, 38, 2, 223)
                   else: ortho(-46'f32, 46, -22, 24, 2, 223)
  r.lightVP = projection*lookAt(r.sun*128, vec3(0, 0, 0), vec3(0, 1, 0))
  if r.environments[layer] == 0:
    # The eclipse uses the daylight probe. Cache both shadow maps so that
    # the two live views never have to regenerate them during a crossing.
    r.mode = if layer == 1: Summer else: Sunset
    r.shadows[layer].resize(ivec2(8192, 4096), true)
    r.shadows[layer].begin()
    glUseProgram(r.depth.handle)
    r.depth.set("vp", r.lightVP)
    # Three.js casts the backs of front-sided solids into the shadow map.
    glCullFace(GL_FRONT)
    r.geometry(layer, true, false)
    glCullFace(GL_BACK)
    r.captureEnvironment(layer)
  r.mode = mode

proc renderEra(r: var StationRenderer, mode: StationMode, camera, projection: Mat4,
               eye: Vec3, size: IVec2, output: GLuint, crossing: bool) =
  let s = r.station
  r.selectLighting(mode)
  let layer = r.layer
  if crossing or size != r.hdr.size or r.previousMode != mode:
    r.sample = 0
  const halton = [(0.5, 1/3), (0.25, 2/3), (0.75, 1/9), (0.125, 4/9),
                  (0.625, 7/9), (0.375, 2/9), (0.875, 5/9), (0.0625, 8/9)]
  let
    (jx, jy) = halton[r.sample mod halton.len]
    jitter = if crossing: vec2(0) else: vec2((jx-0.5).float32, (jy-0.5).float32)/size.vec2
    vp = translate(vec3(jitter.x*2, jitter.y*2, 0))*camera
    index = r.sample mod 2
  r.hdr.resize(size)
  r.drawView(r.hdr, layer, vp, eye)
  glDisable(GL_DEPTH_TEST)
  let halfSize = ivec2((size.x+1) div 2, (size.y+1) div 2)
  r.contactShadows.resize(halfSize, withDepth = false, format = GL_RG16F)
  glBindFramebuffer(GL_FRAMEBUFFER, r.contactShadows.fbo)
  glViewport(0, 0, halfSize.x, halfSize.y)
  glUseProgram(r.occlusion.handle)
  glUniform2f(r.occlusion.loc("projScale"), 1/projection[0,0], 1/projection[1,1])
  r.occlusion.sampler("depthMap", 0, r.hdr.depth)
  r.fullscreen()
  glViewport(0, 0, size.x, size.y)
  if layer == 1:
    # Resolve reflections before TAA so subpixel ripples accumulate with the scene.
    r.flooded.resize(size, withDepth = false)
    glBindFramebuffer(GL_FRAMEBUFFER, r.flooded.fbo)
    r.common(r.water, camera, eye)
    r.water.sampler("frame", 0, r.hdr.color)
    r.water.sampler("depthMap", 1, r.hdr.depth)
    r.water.sampler("environment", 4, r.environments[layer], GL_TEXTURE_CUBE_MAP)
    r.water.sampler("erosion", 5, r.surface("erosion"))
    r.water.sampler("waves", 6, r.surface("waves"))
    r.water.sampler("bank", 7, r.surface("bank"))
    r.water.sampler("occlusion", 8, r.contactShadows.color)
    glUniform3fv(r.water.loc("steps"), s.footsteps.len.GLsizei,
      cast[ptr GLfloat](s.footsteps[0].addr))
    r.fullscreen()
  var radiance = if layer == 1: r.flooded.color else: r.hdr.color
  if not crossing:
    # Temporal history is only valid for a single era. During the wave
    # both passes use an identical unjittered projection, as in optics.ts.
    for t in r.history.mitems: t.resize(size, withDepth = false, format = GL_R11F_G11F_B10F)
    glBindFramebuffer(GL_FRAMEBUFFER, r.history[index].fbo)
    let taa = r.temporal
    glUseProgram(taa.handle)
    taa.set("invVP", inverse(vp))
    taa.set("previousVP", r.previousVP)
    taa.set("reset", r.sample == 0)
    glUniform2f(taa.loc("jitter"), jitter.x, jitter.y)
    taa.sampler("frame", 0, radiance)
    taa.sampler("depthMap", 1, r.hdr.depth)
    taa.sampler("history", 2, r.history[1-index].color)
    r.fullscreen()
    r.previousVP = camera
    r.previousMode = r.mode
    inc r.sample
    radiance = r.history[index].color
  var source = Surface(size: size, color: radiance)
  glUseProgram(r.blur.handle)
  for i, t in r.bloom.mpairs:
    t.resize(ivec2(max(1, source.size.x div 2), max(1, source.size.y div 2)),
      withDepth = false, format = GL_R11F_G11F_B10F)
    glBindFramebuffer(GL_FRAMEBUFFER, t.fbo)
    glViewport(0, 0, t.size.x, t.size.y)
    r.blur.sampler("source", 0, source.color)
    r.blur.set("first", i == 0)
    r.fullscreen()
    source = t
  glBindFramebuffer(GL_FRAMEBUFFER, output)
  glViewport(0, 0, size.x, size.y)
  r.common(r.film, camera, eye)
  r.film.set("crossing", crossing)
  r.film.sampler("frame", 0, radiance)
  for i, t in r.bloom:
    r.film.sampler(["blur0", "blur1", "blur2", "blur3", "blur4"][i], 8+i, t.color)
  r.film.sampler("depthMap", 1, r.hdr.depth)
  r.film.sampler("occlusion", 4, r.contactShadows.color)
  r.fullscreen()

proc syncBatches(r: var StationRenderer, commands: openArray[DrawCommand]) =
  ## All passes share this snapshot. Only static layer edits invalidate probes.
  var dirty: array[3, bool]
  r.nose = 500
  for cmd in commands:
    if cmd.kind != DrawBatchCmd: raise newException(ValueError, "Expected station batches")
    let layer = cmd.layer
    template batch: untyped = r.batches[layer][cmd.batch]
    if batch.world != cmd.matrixWorld:
      dirty[layer] = true
      batch.world = cmd.matrixWorld
    batch.submitted = true
    if layer == 2: r.nose = cmd.matrixWorld[3, 2]
  for layer, batches in r.batches.mpairs:
    for b in batches.mitems:
      if b.submitted != b.visible: dirty[layer] = true
      b.visible = b.submitted
      b.submitted = false
    if layer < 2 and dirty[layer] and r.environments[layer] != 0:
      glDeleteTextures(1, r.environments[layer].addr)
      r.environments[layer] = 0
      r.sample = 0

proc drawStation*(r: var StationRenderer, s: Station, pack: PackBundle,
                  lens: CameraState, commands: openArray[DrawCommand], size: IVec2, output: GLuint) =
  if size.x < 1 or size.y < 1: return
  beginSceneDraws()
  defer:
    glBindVertexArray(0)
    glActiveTexture(GL_TEXTURE0)
    glBindFramebuffer(GL_FRAMEBUFFER, output)
    glViewport(0, 0, size.x, size.y)
    endSceneDraws()
  if r.station != s:
    r.close()
    r.prepare(s, pack)
  r.syncBatches(commands)
  let
    (eye, view, projection) = lens.cameraMatrices(size)
    camera = projection * view
  glDisable(GL_SCISSOR_TEST)
  glDisable(GL_STENCIL_TEST)
  let seamless = glIsEnabled(GL_TEXTURE_CUBE_MAP_SEAMLESS)
  glEnable(GL_TEXTURE_CUBE_MAP_SEAMLESS)
  defer:
    if seamless == GL_FALSE: glDisable(GL_TEXTURE_CUBE_MAP_SEAMLESS)
  glCullFace(GL_BACK)
  glFrontFace(GL_CCW)
  let tr = s.transit
  # Prepare the second probe before play so the first keypress doesn't
  # pause while six views and their specular mip levels are rendered.
  if r.environments[1] == 0: r.selectLighting(Summer)
  if not tr.crossing:
    r.renderEra(tr.source, camera, projection, eye, size, output, false)
    return
  # Flooded -> intact runs the same depth field in reverse. The eclipse
  # collapse travels forward into sunset, even though both use one model.
  let reverse = tr.source == Summer
  let progress = tr.elapsed / CrossingSeconds
  for i, mode in [tr.source, tr.destination]:
    r.eras[i].resize(size, withDepth = false)
    r.renderEra(mode, camera, projection, eye, size, r.eras[i].fbo, true)
  glBindFramebuffer(GL_FRAMEBUFFER, output)
  glUseProgram(r.front.handle)
  r.front.sampler("present", 0, r.eras[int(reverse)].color)
  r.front.sampler("ruins", 1, r.eras[int(not reverse)].color)
  r.front.sampler("erosion", 2, r.surface("erosion"))
  r.front.set("time", s.seconds)
  r.front.set("age", if reverse: 1-progress else: progress)
  r.fullscreen()

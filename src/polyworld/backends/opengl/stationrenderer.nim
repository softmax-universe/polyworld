## Native station passes use shaders compiled with the game. The art pack
## supplies only the bounded mesh, texture and probe streams.
import std/[math, options, tables]
import vmath, passapi, niftyprograms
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
  SurfaceId = enum
    txSunrise = "sunrise", txSummer = "summer", txTicket = "ticket", txEddies = "eddies",
    txAsphalt = "asphalt_02", txScuffs = "scuffs", txErosion = "erosion",
    txMoss = "concrete_moss", txRust = "rusty_metal_04", txLitter = "forest_floor",
    txBank = "bank", txWaves = "waves"
  StationRenderer* = object
    shaders: GameShaders
    station: Station
    textures: seq[GLuint]
    probes: array[2, GLuint]
    environments: array[2, GLuint]
    batches: array[3, seq[Batch]]
    surfaces: array[SurfaceId, GLuint]
    solid: StationWorldPass
    sky: StationSkyPass
    depth: StationDepthPass
    film: StationFilmPass
    temporal: StationTemporalPass
    blur: StationBlurPass
    prefilter: StationPrefilterPass
    water: StationWaterPass
    occlusion: StationOcclusionPass
    front: StationCrossingPass
    ticketPass: StationTicketPass
    emberPass: StationEmbersPass
    tickets, embers: Drifters
    triangle: GLuint
    shadows, eras: array[2, Surface]
    hdr, flooded, contactShadows: Surface
    history: array[2, Surface]
    bloom: array[5, Surface]
    previousRendering: StationRendering
    previousVP: Mat4
    mode, previousMode: StationMode
    sample: int
    lightVP: Mat4
    sun: Vec3
    nose: float32

proc active*(r: StationRenderer): bool = r.station != nil

proc linkShaders*(r: var StationRenderer, next: GameShaders) =
  template lightingPrograms(): untyped =
    [r.solid.program, r.depth.program, r.sky.program, r.prefilter.program]
  let lighting = lightingPrograms()
  r.shaders.linkPasses(next, [
    r.solid.slot, r.depth.slot, r.sky.slot, r.film.slot, r.temporal.slot,
    r.blur.slot, r.prefilter.slot, r.water.slot, r.occlusion.slot, r.front.slot,
    r.ticketPass.slot, r.emberPass.slot])
  if lighting != lightingPrograms():
    # selectLighting regenerates both the shadow maps and the filtered probes.
    glDeleteTextures(r.environments.len.GLsizei, r.environments[0].addr)
    r.environments = default(typeof(r.environments))
  r.sample = 0

proc destroy(t: var Surface) =
  glDeleteTextures(1, t.color.addr)
  glDeleteTextures(1, t.depth.addr)
  glDeleteFramebuffers(1, t.fbo.addr)
  t = Surface()

proc close*(r: var StationRenderer) =
  if not r.active: return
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
  glDeleteVertexArrays(1, r.triangle.addr)
  r.hdr.destroy()
  r.flooded.destroy()
  r.contactShadows.destroy()
  for t in r.shadows.mitems: t.destroy()
  for t in r.eras.mitems: t.destroy()
  for t in r.history.mitems: t.destroy()
  for t in r.bloom.mitems: t.destroy()
  for shader in [r.solid.program, r.sky.program, r.depth.program, r.film.program,
                 r.temporal.program, r.blur.program, r.prefilter.program, r.water.program,
                 r.occlusion.program, r.front.program, r.ticketPass.program, r.emberPass.program]:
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
    for i, seed in seeds.mpairs:
      let
        side = if i mod 2 == 1: 1.0 else: -1.0
        x = side*(1.39+1.83*random())
        z = i.float64*0.5-52.5+random()
        height = random()
      seed = vec4(x.float32, z.float32, height.float32, random().float32)
    seeds[0] = vec4(2.38, 9.46, 0.78, 0.95)
  else:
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
  r.linkShaders(pack.shaders)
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
  for id in SurfaceId:
    r.surfaces[id] = r.textures[s.model.surfaces[$id]]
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

proc layer(r: StationRenderer): int = int(r.mode == Summer)

proc setTransit(r: StationRenderer, p: NiftyPass) =
  let tr = r.station.transit
  let field = if r.mode == Night: tr.eclipse else: vec4(-1, 0, 0, 0)
  p.uniforms.transit = field
  p.uniforms.motionTime = tr.motion

proc common(r: StationRenderer, p: NiftyPass, vp: Mat4, eye: Vec3) =
  glUseProgram(p.handle)
  when p isnot StationSkyPass: p.uniforms.vp = vp
  p.uniforms.invVP = inverse(vp)
  p.uniforms.lightVP = r.lightVP
  p.uniforms.eye = eye
  p.uniforms.sun = r.sun
  p.uniforms.mode = r.mode.ord
  r.setTransit(p)
  p.uniforms.time = r.station.seconds
  p.uniforms.panorama = sampler(2, r.surfaces[if r.mode == Summer: txSummer else: txSunrise])
  p.uniforms.sunDepth = sampler(3, r.shadows[r.layer].depth)

proc drift(r: StationRenderer, d: Drifters, p: NiftyPass, vp: Mat4, eye: Vec3) =
  const paper = p is StationTicketPass
  glUseProgram(p.handle)
  r.setTransit(p)
  p.uniforms.vp = vp
  p.uniforms.eye = eye
  when paper:
    p.uniforms.ticket = sampler(0, r.surfaces[txTicket])
  else:
    glBlendFunc(GL_SRC_ALPHA, GL_ONE)
    p.uniforms.viewport = vec2(r.hdr.size.x.float32, r.hdr.size.y.float32)
  glDisable(GL_CULL_FACE)
  glBindVertexArray(d.vao)
  glDrawArraysInstanced(GL_TRIANGLES, 0, if paper: 120 else: 6, d.count)

proc geometry(r: StationRenderer, layer: int, depthOnly: static bool, transparent: bool,
              lines = false) =
  let p = when depthOnly: r.depth else: r.solid
  for b in r.batches[layer]:
    if not b.visible: continue
    let m = b.mesh
    if m.blend != transparent: continue
    p.uniforms.modelMatrix = b.world
    if m.twoSided: glDisable(GL_CULL_FACE)
    else: glEnable(GL_CULL_FACE)
    if m.bias != 0 and not lines:
      glEnable(GL_POLYGON_OFFSET_FILL)
      glPolygonOffset(0, m.bias)
    p.uniforms.cutoff = m.alpha
    p.uniforms.sway = m.sway or b.finish == 8
    if m.map >= 0: p.uniforms.albedo = sampler(0, r.textures[m.map])
    when not depthOnly:
      p.uniforms.offset = vec3(b.world[3, 0], b.world[3, 1], b.world[3, 2])
      if m.normal >= 0: p.uniforms.normalMap = sampler(1, r.textures[m.normal])
      p.uniforms.strength = if m.normal >= 0: m.strength else: 0'f32
      p.uniforms.textured = m.map >= 0
      p.uniforms.tint = vec3(m.color[0], m.color[1], m.color[2])
      p.uniforms.emission = vec3(m.emission[0], m.emission[1], m.emission[2])
      p.uniforms.opacity = m.opacity
      p.uniforms.metal = m.metal
      p.uniforms.roughness = m.roughness
      p.uniforms.ao = m.ao
      p.uniforms.emissionMap = m.emissionMap
      p.uniforms.litWindows = m.lightMap.isSome
      if m.lightMap.isSome: p.uniforms.windowLight = sampler(13, r.textures[m.lightMap.get])
      p.uniforms.hasOrm = m.ormMap.isSome
      if m.ormMap.isSome: p.uniforms.orm = sampler(14, r.textures[m.ormMap.get])
      p.uniforms.packedRoughness = m.packedRoughness
      p.uniforms.paintGlow = m.paintGlow
      p.uniforms.organic = m.organic
      p.uniforms.finish = b.finish
    glBindVertexArray(b.vao)
    glDrawElementsInstanced(GL_TRIANGLES, m.elements.GLsizei, GL_UNSIGNED_INT, nil,
        m.instances.GLsizei)
    if m.bias != 0 and not lines: glDisable(GL_POLYGON_OFFSET_FILL)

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
              eye: Vec3, settings = DefaultStationRendering) =
  # Environment captures always use the default material and lighting.
  target.begin()
  let train = layer == 0 and r.nose < 420
  let wire = settings.view == Wireframe
  if settings.view != FullRender:
    let bg = if settings.view == LightingOnly: vec4(0.24, 0.26, 0.29, 1)
             else: vec4(0.025, 0.045, 0.075, 1)
    glClearBufferfv(GL_COLOR, 0, bg[0].addr)
  if wire:
    # Hide rear edges. Use the same camera, sway and cutouts for both passes.
    glUseProgram(r.depth.handle)
    r.depth.uniforms.vp = vp
    r.depth.uniforms.time = r.station.seconds
    glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE)
    try:
      r.geometry(layer, true, false)
      if train: r.geometry(2, true, false)
    finally:
      glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE)
    glPolygonMode(GL_FRONT_AND_BACK, GL_LINE)
    glEnable(GL_POLYGON_OFFSET_LINE)
    glPolygonOffset(-1, -2)
  defer:
    if wire:
      glDisable(GL_POLYGON_OFFSET_LINE)
      glPolygonMode(GL_FRONT_AND_BACK, GL_FILL)
  r.common(r.solid, vp, eye)
  r.solid.uniforms.shadowsOn = settings.shadows
  r.solid.uniforms.aoOn = settings.ao
  r.solid.uniforms.normalMapsOn = settings.normalMaps
  r.solid.uniforms.lightingOnly = settings.view == LightingOnly
  r.solid.uniforms.showNormals = settings.view == WorldNormals
  r.solid.uniforms.wireframe = wire
  r.solid.uniforms.nose = r.nose
  r.solid.uniforms.probes = sampler(4, r.probes[layer])
  let env = r.environments[layer]
  r.solid.uniforms.environment = sampler(12, env)
  r.solid.uniforms.capturing = env == 0
  r.solid.uniforms.aggregate = sampler(5, r.surfaces[txAsphalt])
  r.solid.uniforms.scuffs = sampler(6, r.surfaces[txScuffs])
  r.solid.uniforms.erosion = sampler(7, r.surfaces[txErosion])
  r.solid.uniforms.moss = sampler(8, r.surfaces[txMoss])
  r.solid.uniforms.rust = sampler(9, r.surfaces[txRust])
  r.solid.uniforms.litter = sampler(10, r.surfaces[txLitter])
  r.solid.uniforms.bank = sampler(11, r.surfaces[txBank])
  r.geometry(layer, false, false, wire)
  if train: r.geometry(2, false, false, wire)
  let debris = settings.view == FullRender and settings.effects and
    r.mode == Night and r.station.transit.eclipse.x in 0.46'f32..13.69'f32
  if settings.view == FullRender:
    if debris: r.drift(r.tickets, r.ticketPass, vp, eye)
    r.common(r.sky, vp, eye)
    r.sky.uniforms.eddies = sampler(15, r.surfaces[txEddies])
    r.fullscreen()
    glUseProgram(r.solid.handle)
  glEnable(GL_BLEND)
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
  glDepthMask(GL_FALSE)
  r.geometry(layer, false, true, wire)
  if train: r.geometry(2, false, true, wire)
  if debris:
    r.drift(r.embers, r.emberPass, vp, eye)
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
  r.prefilter.uniforms.environment = sampler(0, raw)
  glActiveTexture(GL_TEXTURE1)
  setupTexture(filtered, GL_LINEAR_MIPMAP_LINEAR, target = GL_TEXTURE_CUBE_MAP)
  glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MAX_LEVEL, 5)
  for level in 0..5:
    let width = (256 shr level).GLsizei
    glViewport(0, 0, width, width)
    r.prefilter.uniforms.roughness = 1 - sqrt(1 - level.float32 / 5)
    for i, vp in directionsVP:
      r.prefilter.uniforms.invVP = inverse(vp)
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
    r.depth.uniforms.vp = r.lightVP
    r.depth.uniforms.time = 0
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
  let settings = s.rendering
  let raw = settings.view in {WorldNormals, Wireframe}
  let water = layer == 1 and settings.water and settings.view == FullRender
  let effects = settings.effects and settings.view == FullRender
  let temporal = settings.taa and not crossing and not raw
  if not temporal or size != r.hdr.size or r.previousMode != mode or r.previousRendering != settings:
    r.sample = 0
  const halton = [(0.5, 1/3), (0.25, 2/3), (0.75, 1/9), (0.125, 4/9),
                  (0.625, 7/9), (0.375, 2/9), (0.875, 5/9), (0.0625, 8/9)]
  let
    (jx, jy) = halton[r.sample mod halton.len]
    jitter = if not temporal: vec2(0) else: vec2((jx-0.5).float32, (jy-0.5).float32)/size.vec2
    vp = translate(vec3(jitter.x*2, jitter.y*2, 0))*camera
    index = r.sample mod 2
  r.hdr.resize(size)
  r.drawView(r.hdr, layer, vp, eye, settings)
  glDisable(GL_DEPTH_TEST)
  if settings.ao and not raw:
    let halfSize = ivec2((size.x+1) div 2, (size.y+1) div 2)
    r.contactShadows.resize(halfSize, withDepth = false, format = GL_RG16F)
    glBindFramebuffer(GL_FRAMEBUFFER, r.contactShadows.fbo)
    glViewport(0, 0, halfSize.x, halfSize.y)
    glUseProgram(r.occlusion.handle)
    r.occlusion.uniforms.projScale = vec2(1/projection[0,0], 1/projection[1,1])
    r.occlusion.uniforms.depthMap = sampler(0, r.hdr.depth)
    r.fullscreen()
    glViewport(0, 0, size.x, size.y)
  if water:
    # Resolve reflections before TAA so subpixel ripples accumulate with the scene.
    r.flooded.resize(size, withDepth = false)
    glBindFramebuffer(GL_FRAMEBUFFER, r.flooded.fbo)
    r.common(r.water, camera, eye)
    r.water.uniforms.shadowsOn = settings.shadows
    r.water.uniforms.aoOn = settings.ao
    r.water.uniforms.frame = sampler(0, r.hdr.color)
    r.water.uniforms.depthMap = sampler(1, r.hdr.depth)
    r.water.uniforms.environment = sampler(4, r.environments[layer])
    r.water.uniforms.erosion = sampler(5, r.surfaces[txErosion])
    r.water.uniforms.waves = sampler(6, r.surfaces[txWaves])
    r.water.uniforms.bank = sampler(7, r.surfaces[txBank])
    r.water.uniforms.occlusion = sampler(8, r.contactShadows.color)
    r.water.uniforms.steps = s.footsteps
    r.fullscreen()
  var radiance = if water: r.flooded.color else: r.hdr.color
  if temporal:
    # Temporal history is only valid for a single era. During the wave
    # both passes use an identical unjittered projection, as in optics.ts.
    for t in r.history.mitems: t.resize(size, withDepth = false, format = GL_R11F_G11F_B10F)
    glBindFramebuffer(GL_FRAMEBUFFER, r.history[index].fbo)
    let taa = r.temporal
    glUseProgram(taa.handle)
    taa.uniforms.invVP = inverse(vp)
    taa.uniforms.previousVP = r.previousVP
    taa.uniforms.reset = r.sample == 0
    taa.uniforms.jitter = jitter
    taa.uniforms.frame = sampler(0, radiance)
    taa.uniforms.depthMap = sampler(1, r.hdr.depth)
    taa.uniforms.history = sampler(2, r.history[1-index].color)
    r.fullscreen()
    r.previousVP = camera
    r.previousMode = r.mode
    r.previousRendering = settings
    inc r.sample
    radiance = r.history[index].color
  if effects:
    var source = Surface(size: size, color: radiance)
    glUseProgram(r.blur.handle)
    for i, t in r.bloom.mpairs:
      t.resize(ivec2(max(1, source.size.x div 2), max(1, source.size.y div 2)),
        withDepth = false, format = GL_R11F_G11F_B10F)
      glBindFramebuffer(GL_FRAMEBUFFER, t.fbo)
      glViewport(0, 0, t.size.x, t.size.y)
      r.blur.uniforms.source = sampler(0, source.color)
      r.blur.uniforms.first = i == 0
      r.fullscreen()
      source = t
  glBindFramebuffer(GL_FRAMEBUFFER, output)
  glViewport(0, 0, size.x, size.y)
  r.common(r.film, camera, eye)
  r.film.uniforms.crossing = crossing
  r.film.uniforms.waterOn = water
  r.film.uniforms.aoOn = settings.ao
  r.film.uniforms.effectsOn = effects
  r.film.uniforms.shadowsOn = settings.shadows
  r.film.uniforms.rawView = raw
  r.film.uniforms.frame = sampler(0, radiance)
  r.film.uniforms.blur0 = sampler(8, r.bloom[0].color)
  r.film.uniforms.blur1 = sampler(9, r.bloom[1].color)
  r.film.uniforms.blur2 = sampler(10, r.bloom[2].color)
  r.film.uniforms.blur3 = sampler(11, r.bloom[3].color)
  r.film.uniforms.blur4 = sampler(12, r.bloom[4].color)
  r.film.uniforms.depthMap = sampler(1, r.hdr.depth)
  r.film.uniforms.occlusion = sampler(4, r.contactShadows.color)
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
  elif r.shaders != pack.shaders:
    r.linkShaders(pack.shaders)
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
  if not tr.crossing or s.rendering.view != FullRender or not s.rendering.effects:
    # Inspect a single era while the simulation keeps its crossing clock.
    let era = if tr.crossing: tr.destination else: tr.source
    r.renderEra(era, camera, projection, eye, size, output, false)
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
  r.front.uniforms.present = sampler(0, r.eras[int(reverse)].color)
  r.front.uniforms.ruins = sampler(1, r.eras[int(not reverse)].color)
  r.front.uniforms.erosion = sampler(2, r.surfaces[txErosion])
  r.front.uniforms.time = s.seconds
  r.front.uniforms.age = if reverse: 1-progress else: progress
  r.fullscreen()

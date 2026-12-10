## Bounded GPU particle effects shared by Polyworld game renderers.

import
  std/[math, strutils],
  opengl, shady, vmath,
  particleshaders

const
  MaximumParticleEffects = 192
  BuildingFireTail* = 2.2'f
  ParticleUniformNames = [
    "uParticleViewProjection",
    "uParticleCameraRight",
    "uParticleCameraUp",
    "uParticleCameraForward",
    "uParticleTime",
    "uParticleStartTime",
    "uParticleTravelTime",
    "uParticleSeed",
    "uParticleEffectKind",
    "uParticleSmokePass",
    "uParticleOrigin",
    "uParticleTarget",
    "uParticleSight",
    "uParticleSightOrigin",
    "uParticleSightWidth",
    "uParticleClipSight"
  ]
  ParticleVertexSource =
    when defined(emscripten):
      toShader(gameParticleVertex, glsl3WebGL, shaderVertex).replace(
        "precision highp float;",
        "precision highp float;\nprecision highp int;"
      )
    else:
      toShader(gameParticleVertex, glsl4Desktop, shaderVertex)
  ParticleFragmentSource =
    when defined(emscripten):
      toShader(gameParticleFragment, glsl3WebGL, shaderFragment).replace(
        "precision highp float;",
        "precision highp float;\nprecision highp int;"
      )
    else:
      toShader(gameParticleFragment, glsl4Desktop, shaderFragment)

type
  ParticleError* = object of CatchableError

  ParticleUniform = enum
    ViewProjectionUniform,
    CameraRightUniform,
    CameraUpUniform,
    CameraForwardUniform,
    TimeUniform,
    StartTimeUniform,
    TravelTimeUniform,
    SeedUniform,
    EffectKindUniform,
    SmokePassUniform,
    OriginUniform,
    TargetUniform,
    SightUniform,
    SightOriginUniform,
    SightWidthUniform,
    ClipSightUniform

  ParticleProgram = object
    id: GLuint
    locations: array[ParticleUniform, GLint]

  ParticleEffect = object
    kind: ParticleEffectKind
    origin: Vec3
    target: Vec3
    startTime: float32
    travelTime: float32
    endTime: float32
    seed: uint32
    owner: int32
    anchor: int32
      ## What the effect travels with, or 0; see `followParticleAnchors`.

  ParticleFlight* = object
    ## A single frame sampled from an external simulation clock.
    kind*: ParticleEffectKind
    origin*, target*: Vec3
    elapsed*, duration*: float32
    seed*: uint32
    owner*: int32

  ParticleSystem* = object
    program: ParticleProgram
    vertexArray: GLuint
    effects: seq[ParticleEffect]
    time: float32
    buildingTime: float32
    nextSeed: uint32
    sightTexture: GLuint

proc compileParticleStage(
    kind: GLenum,
    source,
    label: string
): GLuint =
  ## Compiles one particle shader stage or raises its full diagnostic.
  result = glCreateShader(kind)
  var sources = allocCStringArray([source])
  defer: deallocCStringArray(sources)
  glShaderSource(result, 1, sources, nil)
  glCompileShader(result)
  var ok: GLint
  glGetShaderiv(result, GL_COMPILE_STATUS, ok.addr)
  if ok != 0:
    return
  var length: GLint
  glGetShaderiv(result, GL_INFO_LOG_LENGTH, length.addr)
  var log = newString(max(length.int, 1))
  glGetShaderInfoLog(result, length, nil, log.cstring)
  glDeleteShader(result)
  let message = label & " failed:\n" & log.strip(chars = {'\0'}) &
    "\nExpanded source:\n" & source
  echo message
  raise newException(ParticleError, message)

proc compileParticleProgram(): ParticleProgram =
  ## Compiles and links the shared semantic particle shader pair.
  let
    vertex = compileParticleStage(
      GL_VERTEX_SHADER,
      ParticleVertexSource,
      "particle vertex shader"
    )
    fragment = compileParticleStage(
      GL_FRAGMENT_SHADER,
      ParticleFragmentSource,
      "particle fragment shader"
    )
  result.id = glCreateProgram()
  glAttachShader(result.id, vertex)
  glAttachShader(result.id, fragment)
  glLinkProgram(result.id)
  glDeleteShader(vertex)
  glDeleteShader(fragment)
  var ok: GLint
  glGetProgramiv(result.id, GL_LINK_STATUS, ok.addr)
  if ok == 0:
    var length: GLint
    glGetProgramiv(result.id, GL_INFO_LOG_LENGTH, length.addr)
    var log = newString(max(length.int, 1))
    glGetProgramInfoLog(result.id, length, nil, log.cstring)
    glDeleteProgram(result.id)
    raise newException(
      ParticleError,
      "particle shaders failed to link:\n" & log.strip(chars = {'\0'})
    )
  for uniform in ParticleUniform:
    result.locations[uniform] = glGetUniformLocation(
      result.id,
      ParticleUniformNames[uniform.ord].cstring
    )

proc initParticleSystem*(): ParticleSystem =
  ## Creates the shared shaders and empty instanced-quad vertex array.
  result.program = compileParticleProgram()
  result.nextSeed = 1
  glGenVertexArrays(1, result.vertexArray.addr)
  var previous: GLint
  glGetIntegerv(GL_TEXTURE_BINDING_2D, previous.addr)
  glGenTextures(1, result.sightTexture.addr)
  glBindTexture(GL_TEXTURE_2D, result.sightTexture)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  # Keep the sampler complete even for callers that don't use sight clipping.
  var white = [255'u8, 255, 255, 255]
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, 1, 1, 0,
    GL_RGBA, GL_UNSIGNED_BYTE, white[0].addr)
  glBindTexture(GL_TEXTURE_2D, previous.GLuint)

proc effectParticleCount(kind: ParticleEffectKind): int =
  ## Returns the bounded instance count for one semantic effect.
  case kind
  of CombatSparks:
    24
  of MagicBolt:
    36
  of MagicBurst, PortalBurst, PoisonBurst:
    32
  of Fireball:
    52
  of FireBurst:
    40
  of ArrowWake:
    24
  of PoisonCapsule:
    24
  of LeafBolt, LeafBurst:
    12
  of HealingAura, ManaAura, PoisonAura:
    48
  of BloomSeed:
    24
  of BloomPetals:
    56
  of RootLeaves:
    36
  of SolarOrb:
    48
  of SolarFlames:
    112
  of MendingAura:
    40
  of BladeFlame:
    24
  of FireWave:
    160
  of HeatEmbers:
    40
  of IceShard:
    28
  of FrostBurst:
    30
  of IceShatter:
    90
  of BlizzardShards:
    48
  of SnowSquall:
    220
  of LightningBolt:
    LightningParticleCount
  of BuildingFire:
    BuildingFlameCount + BuildingEmberCount
  of CatapultImpact:
    72
  of SiegeFireTrail:
    SiegeTrailCount

proc effectLifetime(
    kind: ParticleEffectKind,
    travelTime: float32
): float32 =
  ## Returns how long one effect must remain available for drawing.
  case kind
  of CombatSparks:
    0.9'f32
  of MagicBolt:
    travelTime + 0.7'f32
  of MagicBurst, PortalBurst, PoisonBurst:
    1.25'f32
  of Fireball:
    travelTime + 0.8'f32
  of FireBurst:
    1.0'f32
  of ArrowWake:
    travelTime + 0.35'f32
  of PoisonCapsule:
    travelTime + 0.25'f
  of LeafBolt:
    travelTime
  of LeafBurst:
    0.6'f
  of BloomSeed, SolarOrb:
    travelTime + 0.1'f32
  of BloomPetals, RootLeaves:
    1.8'f32
  of SolarFlames:
    1.65'f32
  of HealingAura, ManaAura, PoisonAura, MendingAura:
    1.75'f32
  of BladeFlame:
    0.5'f32
  of FireWave:
    0.55'f32
  of HeatEmbers:
    1.25'f32
  of IceShard:
    travelTime + 0.6'f32
  of FrostBurst:
    0.9'f32
  of IceShatter:
    1.3'f32
  of BlizzardShards:
    travelTime + 0.4'f32
  of SnowSquall:
    travelTime + 0.1'f32
  of LightningBolt:
    0.45'f32
  of BuildingFire:
    max(travelTime, 0.0'f) + BuildingFireTail
  of CatapultImpact:
    0.55'f
  of SiegeFireTrail:
    travelTime

proc addParticleEffect(
    system: var ParticleSystem,
    kind: ParticleEffectKind,
    origin,
    target: Vec3,
    travelTime,
    delay: float32,
    anchor = 0'i32,
    owner = -1'i32
) =
  ## Adds one effect while keeping the presentation queue bounded.
  if system.effects.len >= MaximumParticleEffects:
    system.effects.delete(0)
  let startTime = system.time + max(delay, 0.0'f32)
  system.effects.add ParticleEffect(
    kind: kind,
    origin: origin,
    target: target,
    startTime: startTime,
    travelTime: max(travelTime, 0.05'f32),
    endTime: startTime + kind.effectLifetime(travelTime),
    seed: system.nextSeed,
    anchor: anchor,
    owner: owner
  )
  inc system.nextSeed

proc emitParticleBurst*(
    system: var ParticleSystem,
    kind: ParticleEffectKind,
    position: Vec3,
    delay = 0.0'f32,
    anchor = 0'i32,
    owner = -1'i32
) =
  ## Emits one burst now or after a short presentation delay. It stays
  ## where it was emitted unless it has an anchor to follow.
  system.addParticleEffect(
    kind,
    position,
    position,
    0.05'f32,
    delay,
    anchor,
    owner
  )

proc emitParticleSpan*(
    system: var ParticleSystem,
    kind: ParticleEffectKind,
    origin,
    target: Vec3,
    delay = 0.0'f32
) =
  ## Emits one effect that spreads between two points without travelling.
  system.addParticleEffect(
    kind,
    origin,
    target,
    0.05'f32,
    delay
  )

proc emitParticleFlight*(
    system: var ParticleSystem,
    kind: ParticleEffectKind,
    origin, target: Vec3,
    travelTime: float32
) =
  ## A travelling visual whose impact is emitted by the simulation event.
  system.addParticleEffect(kind, origin, target,
    max(travelTime, 0.05'f32), 0.0'f32)

proc emitParticleProjectile*(
    system: var ParticleSystem,
    projectile,
    impact: ParticleEffectKind,
    origin,
    target: Vec3,
    travelTime: float32,
    owner = -1'i32
) =
  ## Emits a travelling effect and a matching impact at its destination.
  let duration = max(travelTime, 0.05'f32)
  system.addParticleEffect(
    projectile,
    origin,
    target,
    duration,
    0.0'f32,
    owner = owner
  )
  system.emitParticleBurst(impact, target, duration, owner = owner)

proc followParticleAnchors*(
    system: var ParticleSystem,
    place: proc(anchor: int32, position: var Vec3): bool
) =
  ## Moves every anchored effect to where `place` puts its anchor now, so
  ## it travels with whatever it was emitted on. An anchor `place` no
  ## longer finds leaves its effects where they last were.
  for effect in system.effects.mitems:
    if effect.anchor == 0 or effect.kind == BuildingFire:
      continue
    var position = effect.origin
    if place(effect.anchor, position):
      effect.target += position - effect.origin
      effect.origin = position

proc advanceParticles*(system: var ParticleSystem, delta: float32) =
  ## Advances presentation time and removes every finished effect.
  system.time += max(delta, 0.0'f32)
  var index = system.effects.high
  while index >= 0:
    if system.effects[index].kind != BuildingFire and
      system.effects[index].endTime <= system.time:
        system.effects.delete(index)
    dec index

proc setBuildingFireTime*(system: var ParticleSystem, now: float32) =
  ## Advances building fire on the game clock, clearing stale replay effects.
  let rewound = now < system.buildingTime
  system.buildingTime = now
  var index = system.effects.high
  while index >= 0:
    let effect = system.effects[index]
    if effect.kind == BuildingFire and
      (rewound or effect.endTime <= now):
        system.effects.delete(index)
    dec index

proc refreshBuildingFire*(
    system: var ParticleSystem,
    id: int32,
    origin, size: Vec3,
    remaining: float32,
    owner = -1'i32
) =
  ## Keeps one phased emitter over width, height and depth until grace ends.
  if remaining <= 0:
    return
  let stopTime = system.buildingTime + remaining
  for effect in system.effects.mitems:
    if effect.kind == BuildingFire and effect.anchor == id:
      effect.origin = origin
      effect.target = size
      effect.owner = owner
      effect.travelTime = max(stopTime - effect.startTime, 0.0'f)
      effect.endTime = stopTime + BuildingFireTail
      return
  if system.effects.len >= MaximumParticleEffects:
    system.effects.delete(0)
  system.effects.add ParticleEffect(
    kind: BuildingFire,
    origin: origin,
    target: size,
    startTime: system.buildingTime,
    travelTime: remaining,
    endTime: stopTime + BuildingFireTail,
    seed: system.nextSeed,
    anchor: id,
    owner: owner
  )
  inc system.nextSeed

proc hasBuildingFire*(system: ParticleSystem, id: int32): bool =
  ## Reports whether a building still has active flames or a fading smoke tail.
  for effect in system.effects:
    if effect.kind == BuildingFire and effect.anchor == id:
      return true

proc stopBuildingFire*(
    system: var ParticleSystem,
    id: int32,
    immediate = false
) =
  ## Ends new flames and smoke, or removes a destroyed building's whole effect.
  var index = system.effects.high
  while index >= 0:
    if system.effects[index].kind == BuildingFire and
      system.effects[index].anchor == id:
        if immediate:
          system.effects.delete(index)
        else:
          let stopTime = min(system.buildingTime,
            system.effects[index].startTime + system.effects[index].travelTime)
          system.effects[index].travelTime = max(0.0'f,
            stopTime - system.effects[index].startTime)
          system.effects[index].endTime = stopTime + BuildingFireTail
    dec index

proc clearParticles*(system: var ParticleSystem) =
  ## Removes all active effects without rewinding presentation time.
  system.effects.setLen(0)

proc uploadParticleEffect(
    system: ParticleSystem,
    effect: ParticleEffect,
    viewProjection: var Mat4,
    cameraRight,
    cameraUp,
    cameraForward: Vec3
) =
  ## Uploads one effect and the current camera basis to the shader.
  template location(uniform: ParticleUniform): GLint =
    system.program.locations[uniform]
  glUniformMatrix4fv(
    location(ViewProjectionUniform),
    1,
    GL_FALSE,
    cast[ptr float32](viewProjection.addr)
  )
  glUniform3f(
    location(CameraRightUniform),
    cameraRight.x,
    cameraRight.y,
    cameraRight.z
  )
  glUniform3f(
    location(CameraUpUniform),
    cameraUp.x,
    cameraUp.y,
    cameraUp.z
  )
  glUniform3f(
    location(CameraForwardUniform),
    cameraForward.x,
    cameraForward.y,
    cameraForward.z
  )
  glUniform1f(location(TimeUniform),
    if effect.kind == BuildingFire: system.buildingTime else: system.time)
  glUniform1f(location(StartTimeUniform), effect.startTime)
  glUniform1f(location(TravelTimeUniform), effect.travelTime)
  glUniform1f(
    location(SeedUniform),
    (effect.seed mod 65_521'u32).float32
  )
  glUniform1i(location(EffectKindUniform), effect.kind.ord.GLint)
  glUniform3f(
    location(OriginUniform),
    effect.origin.x,
    effect.origin.y,
    effect.origin.z
  )
  glUniform3f(
    location(TargetUniform),
    effect.target.x,
    effect.target.y,
    effect.target.z
  )

proc particlePathVisible*(
    origin, target: Vec3,
    visibility: openArray[uint8],
    width: int,
    mapOrigin: Vec2,
    padding = 0
): bool =
  ## Hides an effect if any part of its travel path enters unseen tiles.
  if visibility.len == 0:
    return true
  if width <= 0 or visibility.len != width * width:
    return false
  let
    delta = target - origin
    steps = max(1, int(ceil(max(abs(delta.x), abs(delta.z)) * 2)))
  for i in 0 .. steps:
    let
      point = origin + delta * (i.float32 / steps.float32)
      x = int(floor(point.x - mapOrigin.x))
      z = int(floor(point.z - mapOrigin.y))
    if x < 0 or z < 0 or x >= width or z >= width or
      visibility[z * width + x] == 0:
        return false
    if padding > 0:
      for row in z-padding .. z+padding:
        for col in x-padding .. x+padding:
          if col < 0 or row < 0 or col >= width or row >= width or
              visibility[row * width + col] == 0: return false
  true

iterator sampledEffects(system: ParticleSystem,
    flights: openArray[ParticleFlight]): tuple[effect: ParticleEffect, smoke: bool] =
  for effect in system.effects:
    yield (effect, effect.kind == BuildingFire)
  for flight in flights:
    yield (ParticleEffect(kind: flight.kind, origin: flight.origin,
      target: flight.target, startTime: system.time - flight.elapsed,
      travelTime: flight.duration, seed: flight.seed, owner: flight.owner), false)
  # Composite all smoke first, then add the light from every flame and ember.
  for effect in system.effects:
    if effect.kind == BuildingFire:
      yield (effect, false)

proc drawParticles*(
    system: ParticleSystem,
    viewProjection: Mat4,
    cameraRight,
    cameraUp,
    cameraForward: Vec3,
    visibility: openArray[uint8] = [],
    visibilityWidth = 0,
    visibilityOrigin = vec2(0),
    visibilityPadding = 0,
    viewer = -1'i32,
    clipToSight = false,
    flights: openArray[ParticleFlight] = []
) =
  ## Draws every visible active effect with instanced, depth-tested billboards.
  if system.program.id == 0 or (system.effects.len == 0 and flights.len == 0):
    return
  # Opt-in exact fragment clipping preserves the default path policy for other
  # games, without suppressing a whole incoming shot at a sight boundary.
  let clip = clipToSight and visibility.len > 0
  if clip and (visibilityWidth <= 0 or visibility.len != visibilityWidth * visibilityWidth):
    return
  var oldActive, oldTexture, oldAlignment: GLint
  glGetIntegerv(GL_ACTIVE_TEXTURE, oldActive.addr)
  glActiveTexture(GL_TEXTURE0)
  glGetIntegerv(GL_TEXTURE_BINDING_2D, oldTexture.addr)
  glBindTexture(GL_TEXTURE_2D, system.sightTexture)
  if clip:
    glGetIntegerv(GL_UNPACK_ALIGNMENT, oldAlignment.addr)
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_R8.GLint, visibilityWidth.GLsizei,
      visibilityWidth.GLsizei, 0, GL_RED, GL_UNSIGNED_BYTE, visibility[0].unsafeAddr)
    glPixelStorei(GL_UNPACK_ALIGNMENT, oldAlignment)
  var matrix = viewProjection
  glEnable(GL_DEPTH_TEST)
  glDepthMask(GL_FALSE)
  glEnable(GL_BLEND)
  glDisable(GL_CULL_FACE)
  glUseProgram(system.program.id)
  let clipLocation = system.program.locations[ClipSightUniform]
  glUniform1i(system.program.locations[SightUniform], 0)
  glUniform1i(clipLocation, 0)
  if clip:
    glUniform2f(system.program.locations[SightOriginUniform],
      visibilityOrigin.x, visibilityOrigin.y)
    glUniform1f(system.program.locations[SightWidthUniform],
      visibilityWidth.float32)
  glBindVertexArray(system.vertexArray)
  let
    r0 = vec4(viewProjection[0, 0], viewProjection[1, 0], viewProjection[2, 0], viewProjection[3, 0])
    r1 = vec4(viewProjection[0, 1], viewProjection[1, 1], viewProjection[2, 1], viewProjection[3, 1])
    r2 = vec4(viewProjection[0, 2], viewProjection[1, 2], viewProjection[2, 2], viewProjection[3, 2])
    r3 = vec4(viewProjection[0, 3], viewProjection[1, 3], viewProjection[2, 3], viewProjection[3, 3])
    frustum = [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r3 + r2, r3 - r2]
  const ParticleCullMargin = vec3(6.0'f32, 8.0'f32, 6.0'f32)
  for (effect, smoke) in system.sampledEffects(flights):
    let now =
      if effect.kind == BuildingFire: system.buildingTime else: system.time
    if effect.startTime > now:
      continue
    let
      bMin = min(effect.origin, effect.target) - ParticleCullMargin
      bMax = max(effect.origin, effect.target) + ParticleCullMargin
    var visibleInFrustum = true
    for p in frustum:
      let
        px = if p.x >= 0.0'f32: bMax.x else: bMin.x
        py = if p.y >= 0.0'f32: bMax.y else: bMin.y
        pz = if p.z >= 0.0'f32: bMax.z else: bMin.z
      if p.x * px + p.y * py + p.z * pz + p.w < 0.0'f32:
        visibleInFrustum = false
        break
    if not visibleInFrustum:
      continue
    let owned = viewer >= 0 and effect.owner == viewer
    glUniform1i(clipLocation, (clip and not owned).GLint)
    if not clip and not owned:
      if not particlePathVisible(
        effect.origin,
        effect.target,
        visibility,
        visibilityWidth,
        visibilityOrigin,
        visibilityPadding
      ):
        continue
    glUniform1i(system.program.locations[SmokePassUniform], smoke.GLint)
    if smoke or effect.kind in
        {ArrowWake, LeafBolt, LeafBurst, BloomSeed, BloomPetals, RootLeaves,
         IceShard, FrostBurst, IceShatter, BlizzardShards, SnowSquall,
         CatapultImpact, SiegeFireTrail}:
      glBlendFuncSeparate(
        GL_SRC_ALPHA,
        GL_ONE_MINUS_SRC_ALPHA,
        GL_ONE,
        GL_ONE_MINUS_SRC_ALPHA
      )
    else:
      glBlendFuncSeparate(
        GL_SRC_ALPHA,
        GL_ONE,
        GL_ZERO,
        GL_ONE
      )
    system.uploadParticleEffect(
      effect,
      matrix,
      cameraRight,
      cameraUp,
      cameraForward
    )
    glDrawArraysInstanced(
      GL_TRIANGLE_STRIP,
      0,
      4,
      (if smoke: BuildingSmokeCount else: effect.kind.effectParticleCount).GLsizei
    )
  glBindVertexArray(0)
  glUseProgram(0)
  glDepthMask(GL_TRUE)
  glDisable(GL_BLEND)
  glBindTexture(GL_TEXTURE_2D, oldTexture.GLuint)
  glActiveTexture(oldActive.GLenum)

proc closeParticles*(system: var ParticleSystem) =
  ## Releases particle GPU resources and clears presentation state.
  if system.program.id != 0:
    glDeleteProgram(system.program.id)
  if system.vertexArray != 0:
    glDeleteVertexArrays(1, system.vertexArray.addr)
  if system.sightTexture != 0:
    glDeleteTextures(1, system.sightTexture.addr)
  system = ParticleSystem()

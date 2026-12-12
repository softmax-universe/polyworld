## An optional multisampled world target with a single-sample color resolve.
import opengl, vmath
import passapi

type MultisampleTarget* = object
  framebuffer, color, depthStencil: GLuint
  size: IVec2
  requestedSamples, samples: int

proc releaseMultisampleTarget*(target: var MultisampleTarget) =
  ## Releases the attachments while their owning context is current.
  endSceneDraws()
  if target.color != 0:
    glDeleteRenderbuffers(1, target.color.addr)
  if target.depthStencil != 0:
    glDeleteRenderbuffers(1, target.depthStencil.addr)
  if target.framebuffer != 0:
    glDeleteFramebuffers(1, target.framebuffer.addr)
  target = MultisampleTarget()

proc sampleCount*(target: MultisampleTarget): int =
  ## Returns the actual sample count, with zero for direct rendering.
  target.samples

when defined(emscripten):
  proc supportsSampleCount(format: GLenum, samples: int, maxSamples: GLint): bool =
    ## Checks exact counts before GLES rounds a storage request up.
    var supported = newSeq[GLint](maxSamples.int)
    glGetInternalformativ(
      GL_RENDERBUFFER, format, GL_SAMPLES, maxSamples.GLsizei, supported[0].addr
    )
    samples.GLint in supported

proc attachMultisampleBuffer(buffer: var GLuint, attachment, format: GLenum,
    size: IVec2, samples: int): bool =
  glGenRenderbuffers(1, buffer.addr)
  if buffer == 0:
    return false
  glBindRenderbuffer(GL_RENDERBUFFER, buffer)
  glRenderbufferStorageMultisample(
    GL_RENDERBUFFER, samples.GLsizei, format, size.x.GLsizei, size.y.GLsizei
  )
  var actual: GLint
  glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_SAMPLES, actual.addr)
  if actual != samples.GLint:
    while glGetError() != GL_NO_ERROR:
      discard
    return false
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, attachment, GL_RENDERBUFFER, buffer)
  true

proc createMultisampleTarget(target: var MultisampleTarget, size: IVec2,
    requestedSamples: int) =
  if requestedSamples == 0 or size.x <= 0 or size.y <= 0:
    return
  var maxSamples, maxSize, previousRenderbuffer: GLint
  glGetIntegerv(GL_MAX_SAMPLES, maxSamples.addr)
  glGetIntegerv(GL_MAX_RENDERBUFFER_SIZE, maxSize.addr)
  if size.x > maxSize or size.y > maxSize:
    return
  glGetIntegerv(GL_RENDERBUFFER_BINDING, previousRenderbuffer.addr)
  defer: glBindRenderbuffer(GL_RENDERBUFFER, previousRenderbuffer.GLuint)
  for count in countdown(requestedSamples, 2, 2):
    if count > maxSamples.int:
      continue
    when defined(emscripten):
      if not supportsSampleCount(GL_RGBA8, count, maxSamples) or
          not supportsSampleCount(GL_DEPTH24_STENCIL8, count, maxSamples):
        continue
    glGenFramebuffers(1, target.framebuffer.addr)
    if target.framebuffer == 0:
      return
    glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
    if attachMultisampleBuffer(target.color, GL_COLOR_ATTACHMENT0, GL_RGBA8, size, count) and
        attachMultisampleBuffer(target.depthStencil, GL_DEPTH_STENCIL_ATTACHMENT,
          GL_DEPTH24_STENCIL8, size, count) and
        glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE:
      target.samples = count
      return
    target.releaseMultisampleTarget()

proc bindMultisampleTarget*(target: var MultisampleTarget, size: IVec2,
    requestedSamples: int, destination: GLuint) =
  ## Binds the world target or the single-sample destination. The caller sets
  ## the viewport. Caches the choice until the drawable size or request changes.
  doAssert requestedSamples in [0, 2, 4]
  endSceneDraws()
  if target.size != size or target.requestedSamples != requestedSamples:
    target.releaseMultisampleTarget()
    target.createMultisampleTarget(size, requestedSamples)
    target.size = size
    target.requestedSamples = requestedSamples
  let framebuffer =
    if target.framebuffer != 0: target.framebuffer else: destination
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  syncFrameTarget(framebuffer, size)

proc resolveMultisampleTarget*(target: MultisampleTarget, destination: GLuint) =
  ## Resolves color and binds the single-sample destination for the HUD.
  endSceneDraws()
  if target.framebuffer != 0:
    let scissorEnabled = glIsEnabled(GL_SCISSOR_TEST) == GL_TRUE
    if scissorEnabled:
      glDisable(GL_SCISSOR_TEST)
    glBindFramebuffer(GL_READ_FRAMEBUFFER, target.framebuffer)
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, destination)
    let size = target.size
    glBlitFramebuffer(0, 0, size.x, size.y, 0, 0, size.x, size.y,
      GL_COLOR_BUFFER_BIT, GL_NEAREST.GLenum)
    if scissorEnabled:
      glEnable(GL_SCISSOR_TEST)
  glBindFramebuffer(GL_FRAMEBUFFER, destination)
  syncFrameTarget(destination, target.size)

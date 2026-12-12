## Optional multisampled world rendering with a single-sample HUD resolve.

import vmath
import common
from ../../renderer import FramebufferHandle, bindFrameTarget, setMultisampling

type MultisampleTarget* = object
  framebuffer: RenderTarget
  size: IVec2
  requestedSamples, samples: int

proc releaseMultisampleTarget*(target: var MultisampleTarget) =
  ## Releases attachments allocated by this antialiasing target.
  destroy(target.framebuffer)
  target = MultisampleTarget()

proc sampleCount*(target: MultisampleTarget): int =
  ## Returns the actual sample count, with zero for direct rendering.
  target.samples

proc bindMultisampleTarget*(target: var MultisampleTarget, size: IVec2,
    requestedSamples: int, destination: FramebufferHandle) =
  ## Reuses the world target until its drawable size or sample request changes.
  doAssert requestedSamples in [0, 2, 4]
  bindFrameTarget(destination)
  if target.size != size or target.requestedSamples != requestedSamples:
    target.releaseMultisampleTarget()
    if requestedSamples > 0 and size.x > 0 and size.y > 0:
      let samples =
        when defined(useMetal4): supportedSampleCount(requestedSamples)
        else: requestedSamples
      if samples > 1:
        target.framebuffer = newRenderTarget(size.x.int, size.y.int,
          samples = samples, stencil = true)
        if target.framebuffer.samples > 1:
          target.samples = target.framebuffer.samples
        else:
          destroy(target.framebuffer)
          target.framebuffer = nil
    target.size = size
    target.requestedSamples = requestedSamples
  if target.framebuffer != nil:
    bindFrameTarget(target.framebuffer)

proc resolveMultisampleTarget*(target: MultisampleTarget,
    destination: FramebufferHandle) =
  ## Resolves the world color before drawing the HUD into the destination.
  if target.framebuffer != nil:
    bindFrameTarget(target.framebuffer)
    setMultisampling(false)
    bindFrameTarget(destination)
    let resolved = resolveForUi()
    copyTarget(target.framebuffer, resolved, depth = false)
  else:
    bindFrameTarget(destination)

## One easing curve for the binder and screen changes. Screen snapshots stay
## on the GPU, so a transition also includes card faces and native/browser UI.
import shady, vmath
import polyworld/backends/passes/common
import polyworld/backends/shaders/screens

const UiFadeSeconds* = 0.3

proc uiFade*(elapsed: float, duration = UiFadeSeconds): float32 =
  let t = clamp(elapsed / duration, 0.0, 1.0).float32
  t * t * (3 - 2 * t)

type ScreenFade* = object
  screen: string
  size: IVec2
  snapshots: array[2, RenderTarget]
  program: ShaderProgram
  since: float
  active: bool

var
  screenImage: Uniform[Sampler2D]
  opacity: Uniform[float32]

proc screenFadeFragment(uv: Vec2, outputColor: var Vec4) =
  ## Snapshots are opaque; the fade supplies their composition coverage.
  outputColor = vec4(texture(screenImage, uv).rgb * opacity, opacity)

const
  FadeVertex = nativeStage(fullscreenTextureVertex, shaderVertex)
  FadeFragment = nativeStage(screenFadeFragment, shaderFragment)

proc initialize(fade: var ScreenFade) =
  fade.program = newProgram(FadeVertex, FadeFragment)
  fade.program.setUniform("screenTextureYTransform",
    (when PassTopLeftOrigin: vec2(-1, 1) else: vec2(1, 0)))

proc close*(fade: var ScreenFade) =
  for snapshot in fade.snapshots:
    destroy(snapshot)
  destroy(fade.program)
  fade = ScreenFade()

proc capture(fade: var ScreenFade, index: int) =
  ## Resolve the completed scene/UI into reusable GPU-only color storage.
  ensureFrame(fade.size.x, fade.size.y)
  if fade.snapshots[index] == nil:
    fade.snapshots[index] = snapshotTarget(depth = false)
    fade.snapshots[index].color.setPassSampling()
  else:
    copyTarget(gpuRenderer.target, fade.snapshots[index], depth = false)

proc draw(fade: ScreenFade, amount: float32) =
  ## Start a frame when the input-blocking fade is the frame's only pass.
  ensureFrame(fade.size.x, fade.size.y)
  setRenderViewport(fade.size)
  preserveDrawState:
    clearStencilState()
    fade.program.bindTexture("screenImage", fade.snapshots[0].color)
    fade.program.setUniform("opacity", 1.0'f32)
    draw(fade.program, nil, 3, DrawState(blend: Opaque))
    fade.program.bindTexture("screenImage", fade.snapshots[1].color)
    fade.program.setUniform("opacity", amount)
    draw(fade.program, nil, 3, DrawState(blend: PremultipliedAlpha))

proc drawActive*(fade: var ScreenFade, size: IVec2, now: float): bool =
  ## While snapshots blend, do not run the destination's widgets again.
  ## This prevents a held click/key from activating the newly arrived page.
  if not fade.active: return
  if size != fade.size:
    fade.active = false
    fade.screen = ""
    return
  let amount = uiFade(now - fade.since)
  if amount >= 1:
    fade.active = false
    swap(fade.snapshots[0], fade.snapshots[1])
    return
  fade.draw(amount)
  true

proc present*(fade: var ScreenFade, size: IVec2, screen: string, now: float) =
  if size.x <= 0 or size.y <= 0: return
  if fade.program == nil: fade.initialize()
  if fade.screen.len == 0 or size != fade.size:
    fade.size = size
    for snapshot in fade.snapshots.mitems:
      destroy(snapshot)
      snapshot = nil
    fade.screen = screen
    fade.active = false
    fade.capture(0)
  elif fade.screen != screen:
    fade.screen = screen
    fade.since = now
    fade.active = true
    fade.capture(1)
    fade.draw(0)
  else:
    fade.capture(0)

## One easing curve for the binder and screen changes. Screen snapshots stay
## on the GPU, so a transition also includes card faces and native/browser UI.
import opengl, vmath

const UiFadeSeconds* = 0.3

proc uiFade*(elapsed: float, duration = UiFadeSeconds): float32 =
  let t = clamp(elapsed / duration, 0.0, 1.0).float32
  t * t * (3 - 2 * t)

type ScreenFade* = object
  screen: string
  size: IVec2
  textures: array[2, GLuint]
  program, vao: GLuint
  sampler, opacity: GLint
  since: float
  active: bool

proc shader(kind: GLenum, source: string): GLuint =
  result = glCreateShader(kind)
  var source = source.cstring
  glShaderSource(result, 1, cast[cstringArray](source.addr), nil)
  glCompileShader(result)
  var compiled: GLint
  glGetShaderiv(result, GL_COMPILE_STATUS, compiled.addr)
  if compiled == 0:
    glDeleteShader(result)
    raise newException(ValueError, "Cannot compile the screen fade shader")

proc initialize(fade: var ScreenFade) =
  when defined(emscripten):
    const Header = "#version 300 es\nprecision highp float;\n"
  else:
    const Header = "#version 330 core\n"
  let
    vertex = shader(GL_VERTEX_SHADER, Header & """
      out vec2 uv;
      void main() {
        uv = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
        gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
      }
    """)
    fragment = shader(GL_FRAGMENT_SHADER, Header & """
      in vec2 uv;
      uniform sampler2D screenImage;
      uniform float opacity;
      out vec4 color;
      void main() { color = vec4(texture(screenImage, uv).rgb * opacity, opacity); }
    """)
  fade.program = glCreateProgram()
  glAttachShader(fade.program, vertex)
  glAttachShader(fade.program, fragment)
  glLinkProgram(fade.program)
  glDeleteShader(vertex)
  glDeleteShader(fragment)
  var linked: GLint
  glGetProgramiv(fade.program, GL_LINK_STATUS, linked.addr)
  if linked == 0:
    raise newException(ValueError, "Cannot link the screen fade shader")
  fade.sampler = glGetUniformLocation(fade.program, "screenImage")
  fade.opacity = glGetUniformLocation(fade.program, "opacity")
  glGenVertexArrays(1, fade.vao.addr)
  glGenTextures(2, fade.textures[0].addr)

proc close*(fade: var ScreenFade) =
  if fade.program != 0:
    glDeleteProgram(fade.program)
    glDeleteVertexArrays(1, fade.vao.addr)
    glDeleteTextures(2, fade.textures[0].addr)
  fade = ScreenFade()

proc capture(fade: var ScreenFade, index: int) =
  glActiveTexture(GL_TEXTURE0)
  glBindTexture(GL_TEXTURE_2D, fade.textures[index])
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0,
    fade.size.x.GLsizei, fade.size.y.GLsizei)
  glBindTexture(GL_TEXTURE_2D, 0)

proc draw(fade: ScreenFade, amount: float32) =
  glViewport(0, 0, fade.size.x.GLsizei, fade.size.y.GLsizei)
  glDisable(GL_DEPTH_TEST)
  glDisable(GL_STENCIL_TEST)
  glDisable(GL_CULL_FACE)
  glDisable(GL_SCISSOR_TEST)
  glUseProgram(fade.program)
  glBindVertexArray(fade.vao)
  glActiveTexture(GL_TEXTURE0)
  glUniform1i(fade.sampler, 0)
  glDisable(GL_BLEND)
  glBindTexture(GL_TEXTURE_2D, fade.textures[0])
  glUniform1f(fade.opacity, 1)
  glDrawArrays(GL_TRIANGLES, 0, 3)
  glEnable(GL_BLEND)
  glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
  glBindTexture(GL_TEXTURE_2D, fade.textures[1])
  glUniform1f(fade.opacity, amount)
  glDrawArrays(GL_TRIANGLES, 0, 3)
  glBindTexture(GL_TEXTURE_2D, 0)
  glBindVertexArray(0)
  glUseProgram(0)
  glDisable(GL_BLEND)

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
    swap(fade.textures[0], fade.textures[1])
    return
  fade.draw(amount)
  true

proc present*(fade: var ScreenFade, size: IVec2, screen: string, now: float) =
  if size.x <= 0 or size.y <= 0: return
  if fade.program == 0: fade.initialize()
  if fade.screen.len == 0 or size != fade.size:
    fade.size = size
    for texture in fade.textures:
      glBindTexture(GL_TEXTURE_2D, texture)
      glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint,
        size.x.GLsizei, size.y.GLsizei, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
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

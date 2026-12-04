## Draws the Softmax panel in a hidden window with a scripted conversation
## and checks that it takes its own column and leaks no input to the game.
## The panel exists only in builds with a cogent, so run it with `-d:cogent`:
##
##   nim r -d:cogent games/light_vs_dark/tests/test_cogent_panel_render.nim [out.png]

import
  std/[importutils, json, os, strutils, tables],
  opengl, pixie, silky, silky/internal/inputs, silky/richtextboxes, vmath,
  windy/internal,
  polyworld/[chrome, gameviews, lobbies, viewers],
  ../[cogentchat, cogentpanels, homes]

when not defined(cogent):
  quit("Build with -d:cogent: this build has no cogent panel.", 0)

privateAccess(Window)

let
  size = ivec2(2400, 1350)
  screenshot = if paramCount() > 0: paramStr(1) else: ""
  window = newWindow("LvD cogent panel test", size, visible = false)
window.makeContextCurrent()
loadExtensions()
let builder = newHudAtlas(4096)
builder.addDefaultFonts()
builder.addLobbyFonts()
builder.addHomeAssets()
let sk = newSilky(window, builder.atlasImage, builder.atlas)
sk.applyThemePatches()

var framebuffer, texture: GLuint
glGenFramebuffers(1, framebuffer.addr)
glGenTextures(1, texture.addr)
glBindTexture(GL_TEXTURE_2D, texture)
glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x.GLsizei, size.y.GLsizei,
  0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
  GL_TEXTURE_2D, texture, 0)
doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE

proc input(point = vec2(-100), pressed = false, released = false,
    key = ButtonUnknown) =
  ## Sets only the transient events the real widgets consume.
  window.state.perFrame = PerFrame()
  window.state.buttonDown = {}
  window.state.mousePos = point.ivec2
  window.state.mousePrevPos = window.state.mousePos
  if pressed:
    window.state.perFrame.buttonPressed.incl MouseLeft
    window.state.buttonDown.incl MouseLeft
  if released:
    window.state.perFrame.buttonReleased.incl MouseLeft
  if key != ButtonUnknown:
    window.state.perFrame.buttonPressed.incl key

proc frame(point = vec2(-100), pressed = false, released = false,
    key = ButtonUnknown) =
  ## Draws the home menu with the panel, as the menu loop does.
  input(point, pressed, released, key)
  window.updateCogentPanel()
  var focus = 0
  discard sk.drawLvdHome(window, focus, cogentSignedIn())
  sk.mousePos = window.mousePos.vec2 / sk.uiScale
  sk.drawCogentPanel(window)
  sk.endUi()

proc click(point: Vec2) =
  frame(point, pressed = true)
  frame(point, released = true)

scriptCogentChat(@[
  ChatLine(kind: LineYou, text: "can you show me my last league match?"),
  ChatLine(kind: LineCogent, text:
    "Yes. I downloaded it and opened it at 6:40, where you lost the east " &
    "mine: your third worker went to wood instead of gold, so the second " &
    "barracks came a minute late. I changed the opening in the policy to " &
    "hold three workers on gold until the barracks is down."),
  ChatLine(kind: LineNotice,
    text: "Your cogent's policy opener is now version 4."),
  ChatLine(kind: LineYou, text: "ok, also scout earlier")
])

echo "Testing the closed panel"
frame()
doAssert viewInset == 0 and not cogentPanelOpen()
doAssert not window.cogentPanelContains()

echo "Testing that the edge tab opens the panel in its own column"
click(vec2(size.x.float32 - 10, size.y.float32 * 0.5'f))
frame()
doAssert cogentPanelOpen()
doAssert viewInset == int32(420 * window.uiDensity)
doAssert window.viewSize == ivec2(size.x - viewInset, size.y)
doAssert window.size == size

echo "Testing that the pointer over the panel is not over the game"
input(vec2(size.x.float32 - 50, 300))
doAssert window.cogentPanelContains()
input(vec2(200, 300))
doAssert not window.cogentPanelContains()

echo "Testing that the chat field takes the keyboard only when focused"
frame()
doAssert cogentPanelTyping()  # Opening the panel puts the keyboard in it.
click(vec2(200, 300))
frame()
doAssert not cogentPanelTyping()
let fieldPoint = vec2(
  size.x.float32 - viewInset.float32 * 0.6'f,
  size.y.float32 - 60 * window.uiDensity
)
click(fieldPoint)
frame()
doAssert cogentPanelTyping()
click(vec2(200, 300))
frame()
doAssert not cogentPanelTyping()

proc save(path: string) =
  ## Writes the frame that was just drawn.
  if path.len == 0:
    return
  let image = newImage(size.x, size.y)
  glReadPixels(0, 0, size.x.GLsizei, size.y.GLsizei,
    GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
  image.flipVertical()
  createDir(path.parentDir)
  image.writeFile(path)

frame()
save(screenshot)

echo "Testing that the chat field takes several lines and grows with them"
click(fieldPoint)
frame()
let
  field = textBoxStates["cogent-chat"]
  said = cogentTranscript().len
field.typeCharacters("first line\nsecond line\nthird")
frame()
frame()
doAssert field.innerHeight >= field.lineHeight * 3
# Control with Enter is a new line, not a send.
doAssert field.onInput(field, InputEvent(kind: InputKind.KeyDown,
  button: KeyEnter, control: true))
doAssert not field.onInput(field, InputEvent(kind: InputKind.KeyDown,
  button: KeyEnter))
frame()
doAssert field.getText() == "first line\nsecond line\nthird\n"
doAssert field.innerHeight >= field.lineHeight * 4
doAssert cogentTranscript().len == said, "nothing was sent"
frame()
if screenshot.len > 0:
  save(screenshot.changeFileExt("") & "-lines.png")
field.setText("")
frame()

echo "Testing that the conversation can be selected and copied"
let
  logPoint = fieldPoint - vec2(0, 300) * window.uiDensity
  log = richTextBoxStates["cogent-log"]
click(logPoint)
frame()
doAssert log.editor.focused, "a click puts the keyboard in the conversation"
doAssert not cogentPanelTyping(), "reading is not typing"
# Three clicks select the paragraph under the pointer.
click(logPoint)
click(logPoint)
frame()
doAssert log.editor.copyText().len > 0, "a triple click selects text"
log.editor.selectAll()
doAssert "ok, also scout earlier" in log.editor.copyText()
doAssert "You\n" in log.editor.copyText(), "a copy says who spoke"
frame()
if screenshot.len > 0:
  save(screenshot.changeFileExt("") & "-select.png")
click(fieldPoint)
frame()
doAssert not log.editor.focused, "the field takes the keyboard back"

echo "Testing a long Markdown reply: styles, links, and selecting at the end"
var steps = ""
for index in 1 .. 30:
  steps.add "\n\nStep " & $index & " of the plan."
scriptCogentChat(@[
  ChatLine(kind: LineYou, text: "what should I change?"),
  ChatLine(kind: LineCogent, text:
    "## Opening\n\nHold **three** workers on gold, see " &
    "[the replay](https://softmax.com/r/1) and run `cmdMine(i)`.\n\n" &
    "- Scout earlier\n- Wall the ramp\n\n```\nIF obsIdle(i) = 1 THEN\n```" &
    steps)
])
frame()
frame()
frame()
doAssert log.editor.innerHeight > log.editor.boxSize.y, "the reply overflows"
doAssert "## Opening" notin log.getText() and "**" notin log.getText()
doAssert "Hold three workers on gold, see the replay and run cmdMine(i)." in
  log.getText()
var linked, coded, bold = 0
for span in log.spans:
  if span.linkId > 0: inc linked
  if span.font == "Mono": inc coded
  if span.font == "Bold": inc bold
doAssert linked == 1 and coded == 2 and bold == 2, $(linked, coded, bold)
# The conversation rests at its end. A click there is on the text under the
# pointer, not on the end of the document.
let nearEnd = fieldPoint - vec2(0, 200) * window.uiDensity
log.editor.lastClickTime = 0 # The clicks above are not part of this one.
click(nearEnd)
click(nearEnd)
click(nearEnd)
frame()
let picked = log.editor.copyText().strip()
doAssert picked.startsWith("Step ") and picked != "Step 30 of the plan.",
  "picked " & picked
log.editor.scrollPos.y = 0
frame()
frame()
doAssert log.editor.scrollPos.y == 0, "scrolled up, it stays where it is put"
if screenshot.len > 0:
  save(screenshot.changeFileExt("") & "-markdown.png")
click(fieldPoint)
frame()

echo "Testing the plan and a view the cogent shows"
proc tabPoint(index: int): Vec2 =
  ## The middle of one of the panel's tabs, in window pixels.
  vec2(size.x.float32 - viewInset.float32, 0) +
    vec2(16'f + 82 * index.float32 + 38, 78) * window.uiDensity

scriptCogentBoard(
  %*{"version": 1, "title": "Your last match", "body": [
    {"type": "text", "text": "You lost the east mine at 6:40 and never " &
      "took it back.", "tone": "bad"},
    {"type": "stats", "items": [
      {"label": "Gold per minute", "value": "412"},
      {"label": "Army value at 8:00", "value": "1,950"}]},
    {"type": "heading", "text": "Units"},
    {"type": "table", "columns": ["Unit", "Built", "Lost"], "rows": [
      ["Footman", "12", "9"], ["Archer", "6", "1"], ["Knight", "2", "2"]]},
    {"type": "progress", "label": "Policy opener, version 4", "value": 0.6},
    {"type": "code", "text": "IF obsIdle(i) = 1 THEN\n  cmdMine(i, gold)"},
    {"type": "divider"},
    {"type": "button", "label": "Show me 6:40",
      "message": "Open that replay at 6:40."}]},
  %*{"version": 1, "title": "Plan", "body": [
    {"type": "heading", "text": "Now"},
    {"type": "text", "text": "Cogent is using bash"},
    {"type": "divider"},
    {"type": "heading", "text": "Reach the top three of the league"},
    {"type": "text", "text": "Rank 7 now.", "tone": "muted"},
    {"type": "checklist", "items": [
      {"text": "Fix the opening (urgent)", "state": "doing"},
      {"text": "Scout earlier\nWaiting for the next round", "state": "todo"},
      {"text": "Old opener\nLost to rushes.", "state": "failed"},
      {"text": "Read the league's replays", "state": "done"}]}]})
frame()
frame()
if screenshot.len > 0:
  save(screenshot.changeFileExt("") & "-view.png")
# The button says its message for the player and returns to the chat.
let before = cogentTranscript().len
click(tabPoint(1))
frame()
if screenshot.len > 0:
  save(screenshot.changeFileExt("") & "-plan.png")
click(tabPoint(0))
frame()
doAssert cogentTranscript().len == before
scriptCogentBoard(nil, nil)
frame()
click(vec2(200, 300))
frame()

echo "Testing the list of chats: going back to one, and a fresh one"
block:
  let
    corner = vec2(size.x.float32 - viewInset.float32, 0)
    chatsButton = vec2(size.x.float32, 0) +
      vec2(-(16'f + 76 + 8 + 38), 30) * window.uiDensity
    # Signed in but not connected: one line of status is above the list.
    top = 108'f + 24 + 8
    newChat = corner + vec2(210, top + 20) * window.uiDensity
    second = corner + vec2(210, top + 48 + 62 + 28) * window.uiDensity
    lines = cogentTranscript().len
  doAssert lines > 1
  scriptCogentChats(@[
    CogentChat(id: "a", startedAt: "2026-12-04T08:06:52.090Z",
      opening: "ok, also scout earlier", shown: true),
    CogentChat(id: "b", startedAt: "2026-12-03T22:45:57.385Z",
      opening: "can you show me my last league match and tell me where " &
        "the opening went wrong?"),
    CogentChat(id: "c", startedAt: "2026-12-02T00:52:55.731Z")])
  click(chatsButton)
  frame()
  if screenshot.len > 0:
    save(screenshot.changeFileExt("") & "-chats.png")
  doAssert cogentTranscript().len == lines
  click(second)
  frame()
  doAssert cogentChats()[1].shown and not cogentChats()[0].shown,
    "pressing a chat goes back to it"
  doAssert cogentTranscript().len == lines, "and starts no fresh one"
  click(chatsButton)
  frame()
  click(newChat)
  frame()
  doAssert cogentTranscript().len == 1 and
    cogentTranscript()[0].kind == LineNotice, "New chat starts a fresh one"
  scriptCogentChats(@[])
  click(vec2(200, 300))
  frame()

echo "Testing the Softmax menu screen"
proc softmaxScreen(key = ButtonUnknown): bool =
  ## Draws the Softmax screen with the panel, as the menu loop does.
  input(key = key)
  window.updateCogentPanel()
  result = sk.drawSoftmaxScreen(window)
  sk.drawCogentPanel(window)
  sk.endUi()
doAssert softmaxScreen()
save(if paramCount() > 1: paramStr(2) else: "")
doAssert not softmaxScreen(key = KeyEscape)

echo "Testing that input for the panel does not reach the menu"
block:
  click(fieldPoint)
  frame()
  doAssert cogentPanelTyping()
  # Enter sends the chat line. It must not also press the focused button.
  input(key = KeyEnter)
  window.updateCogentPanel()
  doAssert not window.buttonPressed[KeyEnter]
  var focus = 0
  doAssert sk.drawLvdHome(window, focus, true) == LvdStayHome
  sk.drawCogentPanel(window)
  doAssert window.buttonPressed[KeyEnter]
  sk.endUi()
  # A press over the panel is the panel's.
  input(vec2(size.x.float32 - 50, 300), pressed = true)
  window.updateCogentPanel()
  doAssert not window.buttonPressed[MouseLeft]
  discard sk.drawLvdHome(window, focus, true)
  sk.drawCogentPanel(window)
  doAssert window.buttonPressed[MouseLeft]
  sk.endUi()
  click(vec2(200, 300))

echo "Testing that the panel keeps its size when the screen's scale changes"
block:
  var edges: seq[float32]
  for scale in [0.5'f, 1, 2]:
    input()
    window.updateCogentPanel()
    sk.uiScale = scale * window.uiDensity
    sk.beginPixelUi(window)
    let mark = sk.drawer.layers[0].len
    sk.drawCogentPanel(window)
    var left = float32.high
    for index in mark ..< sk.drawer.layers[0].len:
      left = min(left, sk.drawer.layers[0][index].pos.x * sk.uiScale)
    edges.add left
    sk.endUi()
  doAssert abs(edges[0] - edges[1]) < 1 and abs(edges[1] - edges[2]) < 1
  doAssert abs(edges[0] - window.viewSize.x.float32) < 1

echo "Testing that F9 closes the panel and gives the column back"
frame(key = KeyF9)
frame()
doAssert not cogentPanelOpen() and viewInset == 0
doAssert window.viewSize == size

echo "Testing that a signed-out player sees no panel"
signOutOfCogent()
pumpCogent()
frame(key = KeyF9)
doAssert not cogentPanelOpen() and viewInset == 0

glBindFramebuffer(GL_FRAMEBUFFER, 0)
glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
window.close()
echo "The cogent panel test passed"

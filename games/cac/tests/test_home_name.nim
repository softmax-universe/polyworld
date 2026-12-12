## Exercise the real inline name widget and text input without a GL context
## or writes to the user's saved identity.
import std/[importutils, os, tables]
import bumpy, pixie, silky, vmath, windy/internal
import silky/drawers/ogl
import silky/internal/inputs
import ../app, ../homes, ../paths, ../ui/cardfaces

privateAccess(Silky)
privateAccess(Window)

setCurrentDir(polyworldRoot())
initCardAssets(artworkRoot() / "cards")
let
  builder = buildUiAtlas(artworkRoot() / "cards")
  window = Window()
  sk = Silky(window: window, atlas: builder.atlas, drawer: Drawer(),
    inputs: newTextInputs(window), inFrame: true, uiScale: 1)
  chip = rect(400, 35, 270, 56)
  inside = chip.xy + chip.wh * 0.5'f32
var editor: HomeNameEditor
sk.pushLayout(vec2(0), vec2(1000, 800))
sk.pushClipRect(rect(0, 0, 1000, 800))

proc frame(point = vec2(-100), pressed = false, released = false,
    key = ButtonUnknown, name = "Row"): CacHomeAction =
  window.state.perFrame = PerFrame()
  window.state.buttonDown = {}
  sk.mousePos = point
  if pressed:
    window.state.perFrame.buttonPressed.incl MouseLeft
    window.state.buttonDown.incl MouseLeft
  if released:
    window.state.perFrame.buttonReleased.incl MouseLeft
  if key != ButtonUnknown:
    window.state.perFrame.buttonPressed.incl key
    window.onButtonPress(key)
  sk.interactor.endInteractions()
  sk.inputs.beginInputFrame(window)
  for layer in sk.drawer.layers.mitems:
    layer.setLen(0)
  result = sk.drawHomeNameChip(window, chip, name, editor.addr)
  sk.inputs.endInputFrame(window)

doAssert frame() == CacStayHome
doAssert not editor.active
doAssert frame(inside, pressed = true) == CacStayHome
doAssert frame(inside, released = true) == CacEditName
doAssert editor.active and editor.draft == "Row"
doAssert textBoxStates[HomeNameField].focused

let
  originalTheme = sk.theme
  originalStyle = sk.textStyle
  originalPatch = sk.atlas.entries["textbox.9patch"]
window.onTextInput("Moon Archer")
doAssert frame() == CacStayHome
doAssert editor.active and editor.draft == "Moon Archer",
  "Typing must update the inline draft, without opening another screen"
doAssert sk.theme == originalTheme and sk.textStyle == originalStyle
doAssert sk.atlas.entries["textbox.9patch"] == originalPatch,
  "Scoped editing must restore shared textbox styling"
doAssert frame(vec2(120, 200), pressed = true) == CacSaveName
doAssert not editor.active and editor.draft == "Moon Archer"
doAssert not textBoxStates[HomeNameField].focused
doAssert frame(vec2(120, 200), released = true, name = "Moon Archer") == CacStayHome
doAssert frame(name = "Moon Archer") == CacStayHome,
  "A completed edit must not submit again on following frames"

# A single-frame touchscreen tap also starts editing, including the icon.
let icon = chip.xy + vec2(28, 28)
doAssert frame(icon, pressed = true, released = true, name = "Moon Archer") == CacEditName
doAssert editor.active and editor.draft == "Moon Archer"
window.onTextInput("Mage")
discard frame()
doAssert editor.draft == "Mage"
doAssert frame(key = KeyEnter) == CacSaveName
doAssert not editor.active and editor.draft == "Mage"

# Reopening refreshes the value and selection; Escape discards only the draft.
discard frame(inside, pressed = true, released = true, name = "Mage")
window.onTextInput("Changed")
discard frame(name = "Mage")
doAssert editor.draft == "Changed"
doAssert frame(key = KeyEscape, name = "Mage") == CacStayHome
doAssert not editor.active and editor.draft == "Mage"

# Long names scroll inside the same pill instead of covering adjacent buttons.
discard frame(inside, pressed = true, released = true, name = "Mage")
window.onTextInput("A very long player name that still fits within sixty four bytes")
discard frame(name = "Mage")
doAssert editor.active and textBoxStates[HomeNameField].scrollPos.x > 0
discard frame(icon, pressed = true, name = "Mage")
doAssert editor.active, "Clicking the icon or padding must keep editing"
discard frame(key = KeyEscape, name = "Mage")

echo "Inline Home name: click/tap, real typing, outside confirmation, Enter, Escape, re-entry and scoped styling passed."

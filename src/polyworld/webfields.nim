## Text fields a touchscreen can type into. The browser game is one canvas,
## and iPad Safari opens its keyboard only for a tap on a real text box. So
## on a touchscreen, every text field on screen gets a real one laid over
## it: a tap there opens the keyboard, and what is typed edits the field.
## Elsewhere, and in native builds, fields work as they always have.
import std/[tables, times]
import silky, vmath, windy

const
  FieldFocused = 1'i32  ## The real text box has the keyboard.
  FieldChanged = 2'i32  ## Its text changed since the last frame.
  FieldBlurred = 4'i32  ## It lost the keyboard since the last frame.
  MaxFieldBytes = 4096

var popupSeenAt: float64
  ## When a popup that the real text boxes would cover was last drawn.

proc popupOpen*() =
  ## Says a popup is open this frame. The real text boxes step aside
  ## while one is: they lie above the canvas, so they would take its taps.
  popupSeenAt = epochTime()

proc popupCovers(): bool =
  if epochTime() - popupSeenAt < 0.1:
    return true
  for state in dropDownStates.values:
    if state.open:
      return true

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(int, polyworldField, (const char* idText, float x, float y,
      float width, float height, const char* valueText, char* output,
      int outputLength), {
    if (!(navigator.maxTouchPoints > 0)) return 0;
    var fields = Module.polyworldFields;
    if (!fields) {
      fields = Module.polyworldFields = { boxes: {}, frame: 0 };
      // Clear until it has the keyboard, so the game draws the field. While
      // typing, the box shows the text, caret and selection itself. 16 px
      // keeps Safari from zooming in on it.
      var style = document.createElement("style");
      style.textContent = ".polyworld-field { position: fixed; z-index: 2; " +
        "margin: 0; box-sizing: border-box; padding: 0 12px; " +
        "border: 1px solid transparent; border-radius: 4px; " +
        "font: 16px system-ui, sans-serif; background: transparent; " +
        "color: transparent; caret-color: transparent; outline: none; " +
        "touch-action: none; -webkit-tap-highlight-color: transparent; } " +
        ".polyworld-field:focus { background: #10181f; color: #f1e5c9; " +
        "caret-color: #d6b775; border-color: #d6b775; }";
      document.head.appendChild(style);
      // A field the game hasn't drawn for two frames is gone: so is its box.
      var sweep = function () {
        fields.frame++;
        for (var key in fields.boxes) {
          var stale = fields.boxes[key];
          if (stale.box.style.display !== "none" && fields.frame - stale.seen > 2) {
            if (document.activeElement === stale.box) stale.box.blur();
            stale.box.style.display = "none";
          }
        }
        requestAnimationFrame(sweep);
      };
      requestAnimationFrame(sweep);
    }
    var id = UTF8ToString(idText);
    var field = fields.boxes[id];
    if (!field) {
      var made = document.createElement("input");
      made.type = "text";
      made.className = "polyworld-field";
      made.autocomplete = "off";
      made.spellcheck = false;
      made.setAttribute("autocapitalize", "off");
      made.setAttribute("autocorrect", "off");
      made.setAttribute("enterkeyhint", "done");
      made.setAttribute("aria-label", id);
      field = fields.boxes[id] = { box: made, seen: 0, changed: false, focused: false };
      made.addEventListener("input", function () { field.changed = true; });
      // Return is Enter in the game, once the game has the typed text,
      // and puts the keyboard away.
      made.addEventListener("keydown", function (event) {
        if (event.key !== "Enter") return;
        event.preventDefault();
        var enter = function (type) {
          Module.canvas.dispatchEvent(new KeyboardEvent(type,
            { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true }));
        };
        requestAnimationFrame(function () {
          requestAnimationFrame(function () {
            enter("keydown");
            enter("keyup");
            made.blur();
          });
        });
      });
      document.body.appendChild(made);
    }
    var box = field.box;
    field.seen = fields.frame;
    box.style.left = x + "px";
    box.style.top = y + "px";
    box.style.width = width + "px";
    box.style.height = height + "px";
    box.style.display = "block";
    var focused = document.activeElement === box;
    if (!focused && !field.changed) {
      var value = UTF8ToString(valueText);
      if (box.value !== value) box.value = value;
    }
    var flags = focused ? 1 : 0;
    if (field.changed) {
      stringToUTF8(box.value, output, outputLength);
      field.changed = false;
      flags |= 2;
    }
    // Read from focus itself: a page without the window's focus gets no
    // blur events.
    if (field.focused && !focused) flags |= 4;
    field.focused = focused;
    return flags;
  });
  """.}
  proc polyworldField(id: cstring, x, y, width, height: cfloat,
    value: cstring, output: cstring, outputLength: cint): cint
    {.importc, nodecl.}

proc webField*(sk: Silky, window: Window, id: string, value: var string,
    size: Vec2): bool {.discardable.} =
  ## On a touchscreen in a browser, lays a real text box over the field
  ## Silky draws at `sk.at` with `size`, and keeps the two in step: typing
  ## there edits `value`, and the field has focus while the box has the
  ## keyboard. Call it just before that field's sk.textBox. True while the
  ## box has the keyboard.
  when defined(emscripten):
    if popupCovers():
      return
    let
      clip = sk.clipRect
      left = max(sk.at.x, clip.x)
      top = max(sk.at.y, clip.y)
      right = min(sk.at.x + size.x, clip.x + clip.w)
      bottom = min(sk.at.y + size.y, clip.y + clip.h)
    if right <= left or bottom <= top:
      return
    let toPage = sk.uiScale / max(window.contentScale, 0.01'f32)
    var typed = newString(MaxFieldBytes)
    let flags = polyworldField(id.cstring, left * toPage, top * toPage,
      (right - left) * toPage, (bottom - top) * toPage, value.cstring,
      cast[cstring](typed[0].addr), MaxFieldBytes.cint).int32
    result = (flags and FieldFocused) != 0
    if (flags and FieldChanged) != 0:
      typed.setLen(typed.find('\0'))
      value = typed
    if id notin textBoxStates:
      return
    let state = textBoxStates[id]
    if (flags and FieldChanged) != 0:
      state.setText(value)
    if result:
      if not state.focused:
        state.focus(sk, window, id)
    elif (flags and FieldBlurred) != 0:
      state.focused = false

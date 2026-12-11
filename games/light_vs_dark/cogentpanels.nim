## The Softmax side panel and menu screen of Light vs Dark.
##
## The panel is a column of its own at the right edge of the window. The game
## draws beside it, never under it (see `polyworld/gameviews`). It has three
## tabs: Chat, Plan and View.
##
## The panel has one size on every screen. Each screen picks its own UI scale
## to fit its content, so the panel draws at its own scale and never borrows
## the screen's.
##
## Input meant for the panel never reaches the screen beside it. At the start
## of a frame `updateCogentPanel` hides that input, and `drawCogentPanel`
## gives it back before it draws.
##
## The connection and the conversation are `cogentchat`'s. This module only
## draws them. It imports nothing from the match loop, so the HUD and the
## match loop can both import it. The match gives it a context source instead.

import
  std/[importutils, json, strutils, tables, times, unicode],
  bumpy, chroma, pixie, silky, silky/internal/inputs, silky/richtextboxes,
  vmath, windy,
  windy/internal,
  polyworld/[chrome, displays, gameviews, homes, lobbies, menus, screenshots,
    uielements,
    sounds],
  cogentchat, cogentgifs, cogentmarkdown, cogentviews

privateAccess(Window)

const
  PanelWidth = 420.0'f
    ## Width of the open panel, in points.
  MinGameWidth = 640.0'f
    ## The panel never leaves the game narrower than this, in points.
  TabSize = vec2(72, 60)
  Margin = 16.0'f
  HeaderHeight = 108.0'f
  LineHeight = 24.0'f
  BlockGap = 14.0'f
  BlockPad = 10.0'f
  InputHeight = 46.0'f
    ## The chat field with one line of text. It grows with what is typed.
  MaxInputLines = 8
  HintHeight = 26.0'f
  SendWidth = 84.0'f
  BodyFont = "Default"
  TagFont = "Hud"
  ScrollSpeed = 2.0'f
    ## Panel units scrolled per unit of scroll input.
  ScrollLimit = 0.8'f
    ## The most one frame may scroll, as a share of the page's height.
  ChatField = "cogent-chat"
  ChatLog = "cogent-log"
    ## The conversation: a read-only document the player can select from.
  PanelFill = rgbx(18, 22, 30, 255)
  EdgeInk = rgbx(78, 70, 48, 255)
  YouInk = rgbx(170, 175, 181, 255)
  CogentInk = rgbx(96, 184, 244, 255)
  NoticeInk = rgbx(150, 170, 162, 255)
  HintInk = rgbx(120, 126, 136, 255)
  UnreadInk = rgbx(244, 108, 104, 255)
  GoodInk = rgbx(150, 214, 132, 255)
  CodeFill = rgbx(10, 13, 18, 255)
  RuleInk = rgbx(52, 58, 70, 255)
  CodeFont = "Mono"
  HeadingFont = "Bold"
  CodeLine = 22.0'f
  ButtonHeight = 40.0'f
  MaxGifHeight = 360.0'f
    ## A GIF taller than this is drawn smaller.
  MouseButtons = {MouseLeft, MouseRight, MouseMiddle, MouseButton4,
    MouseButton5, DoubleClick, TripleClick, QuadrupleClick}

type
  PanelTab = enum
    TabChat
    TabPlan
    TabView

  PieceKind = enum
    PieceTitle
    PieceHeading
    PieceText
    PieceBullet
    PieceCheck
    PieceStat
    PieceRow
    PieceBar
    PieceCode
    PieceRule
    PieceButton
    PieceGif

  Piece = object
    ## One drawn part of a view, wrapped to the panel's width.
    kind: PieceKind
    lines: seq[string]
    ink: ColorRGBX
    mark, value, message: string
    cells: seq[string]
    header: bool
    amount: float32

  GifTexture = object
    ## The picture a GIF's frames are put in, one at a time.
    gif: ViewGif
    texture: uint32
    shown: int      ## The frame the picture holds, or -1.
    started: float  ## When it began to play.

  HeldInput = object
    ## Input hidden from the screen beside the panel for one frame.
    held: bool
    perFrame: PerFrame
    buttonDown: set[Button]

var
  cogentContext*: proc(): JsonNode
    ## Set by the match loop to describe the match or replay being shown.
  panelOpen: bool
  baseSize, grownSize: IVec2
    ## The window's size before and after it grew for the panel. Both are
    ## zero while the window is not grown.
  resizePending: bool
    ## The window must grow or shrink to match the panel. Resizing redraws a
    ## frame at once, so it waits for the start of the next frame and never
    ## happens inside a draw.
  focusPending: bool
    ## Put the keyboard in the chat field on the next draw.
  held: HeldInput
  updating: bool
    ## True inside `updateCogentPanel`. A window resize draws a frame from
    ## inside it, and that frame must not update the panel again.
  draft: string
  chatText: string
  chatSpans: seq[TextSpan]
  chatBlocks: seq[TextBlock]
    ## The conversation as one document: its text, and the colour and the
    ## frame of each message, in rune offsets into the text.
  chatBuilt: string
    ## What the document was made from: the chat's revision and the activity.
  chatLinks: seq[string]
    ## The web addresses in the conversation. A span's `linkId` is one more
    ## than its address's place here.
  chatPinned = true
    ## The conversation rests at its newest message until the player
    ## scrolls up, and again once they scroll back down.
  chatEnd = -1.0'f
    ## How far the conversation could scroll on the last frame. While it is
    ## pinned and this changes, it is brought to the new end.
  tab: PanelTab
  pieces: seq[Piece]
  gifTextures: Table[string, GifTexture]
  laidOut: string
    ## What `pieces` was made from: the tab, the width and the content.
  pageScroll: float32
    ## How far the plan or the view is scrolled down from its top.

proc restoreCogentPanel*() =
  ## Opens the panel if it was open when the game last ended. Call it once,
  ## after `startCogent`.
  panelOpen = cogentSignedIn() and cogentPanelRemembered() and
    not captureActive()
  resizePending = panelOpen

proc cogentPanelOpen*(): bool =
  ## True while the panel takes its column.
  cogentSignedIn() and panelOpen

proc cogentPanelTyping*(): bool =
  ## True while the chat field has the keyboard. Gameplay keys must not act.
  cogentPanelOpen() and ChatField in textBoxStates and
    textBoxStates[ChatField].focused

proc panelReading(): bool =
  ## True while the conversation has the keyboard, for a selection and
  ## Copy. Nothing is typed, so the window's text input stays off.
  cogentPanelOpen() and ChatLog in richTextBoxStates and
    richTextBoxStates[ChatLog].editor.focused

proc cogentPanelContains*(window: Window): bool =
  ## True while the pointer is over the panel's column.
  viewInset > 0 and window.mousePos.x >= window.viewSize.x

proc panelScale(window: Window): float32 =
  ## Framebuffer pixels per panel unit. It follows the display and the
  ## player's UI scale setting, and nothing else.
  result = window.uiDensity
  if uiScaleMode == CustomUiScale:
    result *= clamp(uiScalePercent, 25, 400).float32 / 100

proc panelPixels(window: Window): int32 =
  ## The width of the open panel in framebuffer pixels.
  # A window too narrow for both keeps most of its width for the game.
  let
    width = window.size.x.float32
    room = max(width - MinGameWidth * window.uiDensity, width * 0.4'f)
  int32(min(PanelWidth * window.panelScale, room))

proc resizable(window: Window): bool =
  ## True when the window's size is the program's to change.
  window.visible and not window.isFullscreen and not window.maximized

proc growWindow(window: Window): bool =
  ## Makes the window wider by the panel width when the display has room, so
  ## the game view keeps its size. Returns false when it only moved the
  ## window and must run again on the next frame.
  result = true
  when declared(getScreens):
    if grownSize != ivec2(0) or not window.resizable:
      return
    # Window positions and screens are in points; window sizes are in pixels.
    let
      density = window.uiDensity
      extra = int32(PanelWidth * window.panelScale)
      wide = (window.size.x + extra).float32 / density
    for screen in getScreens():
      if window.pos.x >= screen.left and window.pos.x < screen.right:
        if wide <= (screen.right - screen.left).float32:
          # Slide left when the wider window would pass the screen's edge.
          # macOS drops a resize that follows a move in the same frame, so
          # the resize waits for the next one.
          let overflow = window.pos.x.float32 + wide - screen.right.float32
          if overflow > 0:
            window.pos = ivec2(
              window.pos.x - int32(overflow + 0.5'f), window.pos.y
            )
            return false
          baseSize = window.size
          grownSize = baseSize + ivec2(extra, 0)
          window.size = grownSize  # Draws a frame before it returns.
        return

proc shrinkWindow(window: Window) =
  ## Gives back the width the panel took. A window the player resized since
  ## keeps the player's size.
  if grownSize == ivec2(0):
    return
  let
    restore = window.resizable and window.size == grownSize
    size = baseSize
  baseSize = ivec2(0)
  grownSize = ivec2(0)
  if restore:
    window.size = size  # Draws a frame before it returns.

proc setCogentPanelOpen*(window: Window, open: bool) =
  ## Opens or closes the panel and remembers the choice.
  if (open and not cogentSignedIn()) or open == panelOpen:
    return
  panelOpen = open
  rememberCogentPanel(open)
  if open:
    focusPending = true
  elif ChatField in textBoxStates:
    textBoxStates[ChatField].focused = false
  resizePending = true

proc releaseInput(window: Window) =
  ## Gives back the input `holdInput` hid.
  if held.held:
    window.state.perFrame = held.perFrame
    window.state.buttonDown = held.buttonDown
    held.held = false

proc holdInput(window: Window) =
  ## Hides this frame's input from the screen beside the panel when the
  ## input is the panel's: keys while the chat field or the conversation
  ## has the keyboard, and
  ## presses and scrolling while the pointer is over the panel. A release
  ## still reaches the screen, so a drag that began there can end.
  let
    typing = cogentPanelTyping() or panelReading()
    over = window.cogentPanelContains()
  if not (typing or over):
    return
  held = HeldInput(
    held: true,
    perFrame: window.state.perFrame,
    buttonDown: window.state.buttonDown
  )
  if typing:
    window.state.perFrame.buttonPressed =
      window.state.perFrame.buttonPressed * MouseButtons
    window.state.perFrame.buttonReleased =
      window.state.perFrame.buttonReleased * MouseButtons
    window.state.buttonDown = window.state.buttonDown * MouseButtons
  if over:
    window.state.perFrame.buttonPressed = {}
    window.state.perFrame.scrollDelta = vec2(0)

proc updateCogentPanel*(window: Window) =
  ## Runs once per frame before the game lays itself out: handles the toggle
  ## key and reserves the panel's column. `pumpCogent` advances the
  ## connection.
  if not cogentAvailable() or updating:
    return
  updating = true
  defer: updating = false
  window.releaseInput()
  if cogentSignedIn() and windy.buttonPressed(window)[KeyF9]:
    window.setCogentPanelOpen(not panelOpen)
    playSound(ClickSound)
  if panelOpen and not cogentSignedIn():
    panelOpen = false
    resizePending = true
  if resizePending:
    resizePending = false
    if not panelOpen:
      window.shrinkWindow()
    elif not captureActive():
      resizePending = not window.growWindow()
  viewCogentChat(cogentPanelOpen() and tab == TabChat)
  viewInset = if cogentPanelOpen(): window.panelPixels() else: 0
  window.holdInput()

proc messageContext(): JsonNode =
  ## What the cogent is told about where the player is.
  if cogentContext != nil:
    result = cogentContext()
  else:
    result = %*{"light_vs_dark": {"in_match": false}}
  result["client"] = %CogentClientId
  if not result.hasKey("screen"):
    result["screen"] = %cogentScreen

proc wrapText(
  sk: Silky, text: string, width: float32, font = "Default"
): seq[string] =
  ## Breaks text into lines that fit the width, at spaces where it can.
  for paragraph in text.splitLines():
    var line = ""
    for word in paragraph.split(' '):
      let candidate = if line.len == 0: word else: line & " " & word
      if sk.getTextSize(font, candidate).x <= width:
        line = candidate
        continue
      if line.len > 0:
        result.add line
      line = ""
      # A word wider than the panel is cut between characters.
      for rune in word.runes:
        if line.len > 0 and
            sk.getTextSize(font, line & $rune).x > width:
          result.add line
          line = ""
        line.add $rune
    result.add line

proc buildChat(activity: string) =
  ## Rebuilds the conversation's document when the messages or the activity
  ## line changed. A reply of the cogent's is read as Markdown.
  let key = $cogentRevision() & ":" & activity
  if key == chatBuilt:
    return
  chatBuilt = key
  chatText.setLen(0)
  chatSpans.setLen(0)
  chatBlocks.setLen(0)
  chatLinks.setLen(0)
  var at = 0
  proc put(text, font: string, ink: ColorRGBX) =
    let count = text.runeLen
    chatSpans.add TextSpan(first: at, last: at + count, font: font, color: ink)
    chatText.add text
    at += count
  proc newLine() =
    chatText.add "\n"
    inc at
  proc notice(text: string) =
    let first = at
    put(text, BodyFont, NoticeInk)
    chatBlocks.add TextBlock(
      first: first, last: at, padding: vec2(0, 2), spacing: BlockGap
    )
  proc part(first, last: int, ink: ColorRGBX): TextBlock =
    ## One block of a message. The bar at its left says whose message it is
    ## and runs on through the gap to the message's next block.
    TextBlock(
      first: first, last: last, padding: vec2(BlockPad, 2), spacing: 6,
      quoteDepth: 1, quoteContinue: 1, quoteIndent: 12, quoteColor: ink,
      quoteThickness: 3
    )
  proc reply(text: string, ink: ColorRGBX) =
    ## Adds a reply's Markdown as styled text, one block for each of its.
    let
      doc = parseMarkdown(text)
      base = at
    var styled = 0
    proc plain(last: int) =
      if last > styled:
        chatSpans.add TextSpan(
          first: base + styled, last: base + last, font: BodyFont,
          color: MenuInk
        )
    for mark in doc.marks:
      plain(mark.first)
      var span = TextSpan(
        first: base + mark.first, last: base + mark.last, color: MenuInk,
        font:
          if mark.code: CodeFont
          elif mark.bold: HeadingFont
          else: BodyFont
      )
      if mark.code:
        span.background = CodeFill
      if mark.link.webAddress:
        chatLinks.add mark.link
        span.linkId = chatLinks.len
        span.color = CogentInk
      chatSpans.add span
      styled = mark.last
    plain(doc.text.runeLen)
    chatText.add doc.text
    at += doc.text.runeLen
    for each in doc.blocks:
      var piece = part(base + each.first, base + each.last, ink)
      case each.kind
      of BlockHeading:
        piece.font = HeadingFont
      of BlockCode:
        piece.font = CodeFont
      of BlockQuote:
        piece.quoteDepth = 2
      of BlockItem:
        piece.padding.x += 14 * each.depth.float32
      of BlockRule:
        piece.ruleColor = RuleInk
        piece.ruleThickness = 1
      of BlockText:
        discard
      chatBlocks.add piece
  for line in cogentTranscript():
    if at > 0:
      newLine()
    if line.kind == LineNotice:
      notice(line.text)
      continue
    let
      you = line.kind == LineYou
      ink = if you: YouInk else: CogentInk
      first = at
    put(if you: "You" else: "Cogent", TagFont, ink)
    chatBlocks.add part(first, at, ink)
    newLine()
    if you:
      let said = at
      put(line.text, BodyFont, MenuInk)
      chatBlocks.add part(said, at, ink)
    else:
      reply(line.text, ink)
    # The message's last block ends its bar and leaves the gap below it.
    chatBlocks[^1].spacing = BlockGap
    chatBlocks[^1].quoteContinue = 0
  if activity.len > 0:
    if at > 0:
      newLine()
    notice(activity & " ...")

proc drawMessages(sk: Silky, window: Window, area: Rect) =
  ## Draws the conversation, resting at the newest message. It is one
  ## read-only document, so the player can select across messages and copy,
  ## and press a link to open it in the browser.
  let activity = cogentActivity()
  if cogentTranscript().len == 0 and cogentConnected() and activity.len == 0:
    var y = area.y + 8
    for text in sk.wrapText(
      "Ask your cogent to write a policy for a bot seat, or to fetch and " &
      "show you replays. It is told the screen you are on.",
      area.w - 2 * Margin, BodyFont
    ):
      discard sk.drawText(BodyFont, text, vec2(area.x + Margin, y), HintInk)
      y += LineHeight
    return
  buildChat(activity)
  sk.at = vec2(area.x + Margin, area.y)
  sk.richTextBox(
    window, ChatLog, chatText, area.w - 2 * Margin, area.h,
    wrapWords = true, spans = chatSpans, blocks = chatBlocks
  )
  let
    state = richTextBoxStates[ChatLog]
    editor = state.editor
    ending = max(editor.innerHeight - editor.boxSize.y, 0)
  # The widget finds what a click is on from where it is scrolled to, so it
  # is only ever scrolled to a real place, after it has measured the text.
  if chatPinned and ending != chatEnd:
    editor.scrollPos.y = ending
  else:
    chatPinned = editor.scrollPos.y >= ending - 2
  chatEnd = ending
  if state.activatedSpan >= 0:
    let link = state.spans[state.activatedSpan].linkId
    if link in 1 .. chatLinks.len:
      playSound(ClickSound)
      openUrl(chatLinks[link - 1])
  if not chatPinned:
    sk.drawRect(
      vec2(area.x + Margin + 2, area.y + area.h - 26),
      vec2(area.w - 2 * Margin - 14, 24), PanelFill
    )
    discard sk.drawText(
      TagFont, "Scroll down for newer messages",
      vec2(area.x + Margin + 8, area.y + area.h - 22), HintInk
    )

proc wrapCode(sk: Silky, text: string, width: float32): seq[string] =
  ## Breaks fixed-width text between characters, keeping its indentation.
  for source in text.splitLines():
    var line = ""
    for rune in source.runes:
      if line.len > 0 and sk.getTextSize(CodeFont, line & $rune).x > width:
        result.add line
        line = ""
      line.add $rune
    result.add line

proc toneInk(tone: string): ColorRGBX =
  case tone
  of "muted": HintInk
  of "good": GoodInk
  of "bad": UnreadInk
  else: MenuInk

proc layOut(sk: Silky, view: JsonNode, width: float32): seq[Piece] =
  ## Turns a view into the pieces the panel draws, wrapped to `width`.
  if view{"title"}.getStr.len > 0:
    result.add Piece(kind: PieceTitle,
      lines: @[sk.fittedLabel(view["title"].getStr, width, "LobbyHeading")])
  for node in view{"body"}:
    case node{"type"}.getStr
    of "heading":
      result.add Piece(kind: PieceHeading,
        lines: sk.wrapText(node{"text"}.getStr, width, HeadingFont))
    of "text":
      result.add Piece(kind: PieceText, ink: toneInk(node{"tone"}.getStr),
        lines: sk.wrapText(node{"text"}.getStr, width, BodyFont))
    of "list":
      for item in node{"items"}:
        result.add Piece(kind: PieceBullet, mark: "-", ink: MenuInk,
          lines: sk.wrapText(item.getStr, width - 20, BodyFont))
    of "checklist":
      for item in node{"items"}:
        let state = item{"state"}.getStr("todo")
        result.add Piece(kind: PieceCheck, mark: state,
          ink: if state == "done": HintInk else: MenuInk,
          lines: sk.wrapText(item{"text"}.getStr, width - 28, BodyFont))
    of "stats":
      for item in node{"items"}:
        result.add Piece(kind: PieceStat,
          lines: @[sk.fittedLabel(item{"label"}.getStr, width * 0.6'f,
            BodyFont)],
          value: sk.fittedLabel(item{"value"}.getStr, width * 0.38'f,
            HeadingFont))
    of "table":
      let columns = node{"columns"}.len
      if columns == 0:
        continue
      # The first column holds the names, so it is the widest.
      let
        first = if columns == 1: width else: width * 0.4'f
        other = if columns == 1: 0'f else: (width - first) / (columns - 1).float32
      proc row(cells: JsonNode, header: bool): Piece =
        result = Piece(kind: PieceRow, header: header, amount: first)
        for index, cell in cells.getElems:
          result.cells.add sk.fittedLabel(cell.getStr,
            (if index == 0: first else: other) - 8,
            if header: TagFont else: BodyFont)
      result.add row(node["columns"], true)
      for cells in node{"rows"}:
        result.add row(cells, false)
    of "progress":
      result.add Piece(kind: PieceBar,
        lines: @[sk.fittedLabel(node{"label"}.getStr, width, BodyFont)],
        amount: clamp(node{"value"}.getFloat, 0, 1).float32)
    of "code":
      result.add Piece(kind: PieceCode,
        lines: sk.wrapCode(node{"text"}.getStr, width - 20))
    of "divider":
      result.add Piece(kind: PieceRule)
    of "gif":
      # `message` is the GIF's key and `amount` the width it may take.
      result.add Piece(kind: PieceGif, message: node.gifKey, amount: width,
        lines: sk.wrapText(node{"caption"}.getStr, width, BodyFont))
    of "button":
      result.add Piece(kind: PieceButton, message: node{"message"}.getStr,
        lines: @[sk.fittedLabel(node{"label"}.getStr, width - 24, BodyFont)])
    else:
      discard

proc gifSize(piece: Piece): Vec2 =
  ## The size a GIF is drawn at: its own, or smaller to fit the panel.
  let gif = viewGif(piece.message)
  if gif == nil or gif.state != GifReady:
    return vec2(piece.amount, 0)
  let scale = min(1'f, min(piece.amount / gif.width.float32,
    MaxGifHeight / gif.height.float32))
  vec2(gif.width.float32, gif.height.float32) * scale

proc gifNote(sk: Silky, piece: Piece): seq[string] =
  ## What stands in a GIF's place while it is not there to play.
  let gif = viewGif(piece.message)
  if gif == nil or gif.state == GifLoading:
    @["Loading the GIF ..."]
  elif gif.state == GifFailed:
    sk.wrapText(gif.problem, piece.amount - 20, BodyFont)
  else:
    @[]

proc height(sk: Silky, piece: Piece): float32 =
  ## The height a piece takes, with the gap below it.
  let text = piece.lines.len.float32 * LineHeight
  case piece.kind
  of PieceTitle: 44
  of PieceHeading: text + 6
  of PieceText: text + 10
  of PieceBullet, PieceCheck: text + 4
  of PieceStat, PieceRow: LineHeight + 4
  of PieceBar: LineHeight + 22
  of PieceCode: piece.lines.len.float32 * CodeLine + 26
  of PieceRule: 18
  of PieceButton: ButtonHeight + 10
  of PieceGif:
    let note = sk.gifNote(piece)
    (if note.len > 0: note.len.float32 * LineHeight + 16
      else: piece.gifSize.y) + text + 12

proc drawCheck(sk: Silky, at: Vec2, state: string) =
  ## Draws the mark of one checklist item.
  let ink =
    case state
    of "done": GoodInk
    of "failed": UnreadInk
    of "doing": CogentInk
    else: HintInk
  sk.drawRect(at, vec2(14, 14), ink)
  if state in ["todo", "doing"]:
    sk.drawRect(at + vec2(2, 2), vec2(10, 10), PanelFill)
  if state == "doing":
    sk.drawRect(at + vec2(4, 4), vec2(6, 6), ink)

proc drawGif(sk: Silky, piece: Piece, at: Vec2) =
  ## Draws the frame of a GIF whose turn it is, or what stands in its place.
  let
    gif = viewGif(piece.message)
    note = sk.gifNote(piece)
  if note.len > 0:
    sk.drawRect(at, vec2(piece.amount, note.len.float32 * LineHeight + 16),
      CodeFill)
    for index, text in note:
      discard sk.drawText(BodyFont, text,
        vec2(at.x + 10, at.y + 8 + index.float32 * LineHeight),
        if gif != nil and gif.state == GifFailed: UnreadInk else: HintInk)
    return
  let now = epochTime()
  if piece.message notin gifTextures or
      gifTextures[piece.message].gif != gif:
    if piece.message in gifTextures:
      sk.deleteTexture(gifTextures[piece.message].texture)
    gifTextures[piece.message] = GifTexture(gif: gif, shown: -1,
      started: now, texture: sk.allocateTexture(gif.width, gif.height))
  let frame = gif.frameAt(now - gifTextures[piece.message].started)
  if gifTextures[piece.message].shown != frame:
    gifTextures[piece.message].shown = frame
    sk.uploadTextureRows(gifTextures[piece.message].texture,
      gif.frames[frame], 0, gif.height)
  let size = piece.gifSize
  # A GIF may be clear in places, and the panel behind it is not one colour.
  sk.drawRect(at, size, CodeFill)
  sk.drawTexture(gifTextures[piece.message].texture, at, size,
    vec2(gif.width.float32, gif.height.float32))

proc dropGifTextures(sk: Silky) =
  ## Frees the pictures of GIFs that are no longer in the view on show.
  var gone: seq[string]
  for key, held in gifTextures:
    if viewGif(key) != held.gif:
      gone.add key
  for key in gone:
    sk.deleteTexture(gifTextures[key].texture)
    gifTextures.del key

proc drawPage(
  sk: Silky, window: Window, area: Rect, view: JsonNode, key: string
): string =
  ## Draws a view, scrolled from its top, and returns the message of a
  ## button the player pressed in it, or "".
  let
    mouse = window.mousePos.vec2 / sk.uiScale
    width = area.w - 2 * Margin
    left = area.x + Margin
    made = key & ":" & $width
  if laidOut != made:
    if laidOut.split(':')[0] != key.split(':')[0]:
      pageScroll = 0
    laidOut = made
    pieces = sk.layOut(view, width)
  sk.dropGifTextures()
  var contentHeight = 0.0'f
  for piece in pieces:
    contentHeight += sk.height(piece)
  if area.overlaps(mouse) and window.scrollDelta.y != 0:
    let limit = area.h * ScrollLimit
    pageScroll -= clamp(window.scrollDelta.y * ScrollSpeed, -limit, limit)
  pageScroll = clamp(pageScroll, 0, max(contentHeight - area.h, 0))

  sk.pushRawClipRect(area)
  var y = area.y - pageScroll
  for piece in pieces:
    let height = sk.height(piece)
    if y + height >= area.y and y <= area.y + area.h:
      case piece.kind
      of PieceTitle:
        discard sk.drawText("LobbyHeading", piece.lines[0], vec2(left, y),
          sk.theme.defaultTextColor)
      of PieceHeading:
        for index, text in piece.lines:
          discard sk.drawText(HeadingFont, text,
            vec2(left, y + index.float32 * LineHeight), CogentInk)
      of PieceText:
        for index, text in piece.lines:
          discard sk.drawText(BodyFont, text,
            vec2(left, y + index.float32 * LineHeight), piece.ink)
      of PieceBullet, PieceCheck:
        let inset = if piece.kind == PieceCheck: 28'f else: 20'f
        if piece.kind == PieceCheck:
          sk.drawCheck(vec2(left + 2, y + 5), piece.mark)
        else:
          sk.drawRect(vec2(left + 4, y + 10), vec2(6, 6), HintInk)
        for index, text in piece.lines:
          discard sk.drawText(BodyFont, text,
            vec2(left + inset, y + index.float32 * LineHeight),
            # The line under an item says what it waits for or how it went.
            if index == 0: piece.ink else: HintInk)
      of PieceStat:
        discard sk.drawText(BodyFont, piece.lines[0], vec2(left, y), HintInk)
        discard sk.drawText(HeadingFont, piece.value,
          vec2(left + width - sk.getTextSize(HeadingFont, piece.value).x, y),
          MenuInk)
      of PieceRow:
        if piece.header:
          sk.drawRect(vec2(left, y + LineHeight), vec2(width, 1), RuleInk)
        var x = left
        for index, cell in piece.cells:
          discard sk.drawText(
            if piece.header: TagFont else: BodyFont, cell,
            vec2(x, y + (if piece.header: 4 else: 0)),
            if piece.header: HintInk else: MenuInk)
          x += (if index == 0: piece.amount
            else: (width - piece.amount) / max(piece.cells.len - 1, 1).float32)
      of PieceBar:
        discard sk.drawText(BodyFont, piece.lines[0], vec2(left, y), MenuInk)
        sk.drawRect(vec2(left, y + LineHeight + 4), vec2(width, 8), RuleInk)
        sk.drawRect(vec2(left, y + LineHeight + 4),
          vec2(width * piece.amount, 8), CogentInk)
      of PieceCode:
        sk.drawRect(vec2(left, y), vec2(width, height - 10), CodeFill)
        for index, text in piece.lines:
          discard sk.drawText(CodeFont, text,
            vec2(left + 10, y + 8 + index.float32 * CodeLine), MenuInk)
      of PieceRule:
        sk.drawRect(vec2(left, y + 6), vec2(width, 1), RuleInk)
      of PieceGif:
        sk.drawGif(piece, vec2(left, y))
        for index, text in piece.lines:
          discard sk.drawText(BodyFont, text,
            vec2(left, y + height - 12 - (piece.lines.len - index).float32 *
              LineHeight + 4), HintInk)
      of PieceButton:
        # Pressed only where it is wholly in view, not through the clip.
        let whole = y >= area.y and y + ButtonHeight <= area.y + area.h
        if sk.lobbyButton(piece.lines[0], vec2(left, y), width,
            enabled = whole and cogentSignedIn(), height = ButtonHeight):
          result = piece.message
    y += height
  sk.popClipRect()

proc send(text: string) =
  ## Sends the draft and returns the list to the newest message.
  if text.strip().len == 0:
    return
  sayToCogent(text, messageContext())
  draft = ""
  textBoxStates[ChatField].setText("")
  chatPinned = true
  chatEnd = -1

proc composerHeight(): float32 =
  ## The chat field's height for what is typed in it: one line, and one more
  ## for each further line up to `MaxInputLines`. Past that the field scrolls.
  result = InputHeight
  if ChatField in textBoxStates:
    let
      field = textBoxStates[ChatField]
      extra = field.innerHeight - field.lineHeight
    if field.lineHeight > 0:
      result += clamp(extra, 0, field.lineHeight * (MaxInputLines - 1))

proc drawComposer(sk: Silky, window: Window, area: Rect) =
  ## Draws the text field, the send button and the hint under them.
  let
    inputHeight = area.h - HintHeight
    # A message typed while the connection is down is kept and sent later.
    ready = cogentSignedIn()
    fieldWidth = area.w - 2 * Margin - SendWidth - 8
    fieldAt = vec2(area.x + Margin, area.y)
  sk.at = fieldAt
  sk.textBox(
    window, ChatField, draft, fieldWidth, inputHeight,
    wrapWords = true, singleLine = false, enabled = ready,
    submitOnEnter = true
  )
  let field = textBoxStates[ChatField]
  if field.onInput == nil:
    # The field itself takes Shift+Enter as a new line. Control and Command
    # do the same here, where it would send.
    field.onInput = proc(state: TextBoxState, event: InputEvent): bool =
      result = event.kind == InputKind.KeyDown and
        event.button == KeyEnter and (event.control or event.super)
      if result:
        state.typeCharacter(Rune(10))
  if focusPending:
    focusPending = false
    field.focused = ready
  if draft.len == 0 and not field.focused:
    discard sk.drawText(
      BodyFont, "Message your cogent",
      fieldAt + vec2(12, 10), HintInk
    )
  let submitted = field.submitted
  if sk.lobbyButton(
    "Send", vec2(fieldAt.x + fieldWidth + 8,
      area.y + inputHeight - InputHeight), SendWidth,
    enabled = ready and draft.strip().len > 0, height = InputHeight
  ) or submitted:
    send(draft)
  if field.focused and windy.buttonPressed(window)[KeyEscape]:
    field.focused = false
  discard sk.drawText(
    TagFont,
    if field.focused: "Enter sends  -  Shift+Enter new line  -  Esc game"
    else: "F9 hides this panel  -  /help lists commands",
    vec2(area.x + Margin, area.y + inputHeight + 6), HintInk
  )

proc drawOpenPanel(sk: Silky, window: Window, full: Vec2) =
  ## Draws the open panel in panel units.
  let
    width = viewInset.float32 / sk.uiScale
    origin = vec2(full.x - width, 0)
  sk.drawRect(origin, vec2(width, full.y), PanelFill)
  sk.drawRect(origin, vec2(2, full.y), EdgeInk)
  sk.drawLabel("Softmax", origin + vec2(Margin, 12), vec2(width - 110, 40),
    sk.theme.defaultTextColor, "LobbyHeading")
  if sk.lobbyButton("Hide", origin + vec2(width - Margin - 76, 12), 76,
      height = 36):
    window.setCogentPanelOpen(false)
    playSound(ClickSound)
    return
  # A view the cogent shows is brought to the front once, when it arrives.
  let shown = cogentView()
  if takeCogentViewNews():
    tab = TabView
    pageScroll = 0
  elif shown == nil and tab == TabView:
    tab = TabChat
  var tabAt = origin + vec2(Margin, 60)
  for each in TabChat .. TabView:
    let label =
      case each
      of TabChat: "Chat"
      of TabPlan: "Plan"
      else: "View"
    if sk.lobbyButton(label, tabAt, 76, selected = tab == each, height = 36,
        enabled = each != TabView or shown != nil):
      tab = each
      playSound(ClickSound)
    if each == TabChat and tab != TabChat and cogentUnread():
      sk.drawRect(tabAt + vec2(62, 4), vec2(8, 8), UnreadInk)
    tabAt.x += 82
  let ready = cogentConnected()
  discard sk.drawText(
    TagFont, if ready: "Connected" else: "Not connected",
    vec2(tabAt.x + 8, origin.y + 70),
    if ready: CogentInk else: HintInk
  )
  var top = HeaderHeight
  if not ready:
    for text in sk.wrapText(cogentStatus(), width - 2 * Margin, BodyFont):
      discard sk.drawText(
        BodyFont, text, origin + vec2(Margin, top), MenuAccent
      )
      top += LineHeight
    top += 8
  let
    inputHeight = composerHeight()
    composerTop = full.y - inputHeight - HintHeight - Margin
  let body = rect(origin.x, top, width, composerTop - top - Margin)
  case tab
  of TabChat:
    sk.drawMessages(window, body)
  of TabPlan:
    discard sk.drawPage(window, body, cogentPlan(),
      "plan:" & $cogentBoardRevision() & cogentActivity())
  of TabView:
    let pressed = sk.drawPage(window, body, shown,
      "view:" & $cogentBoardRevision())
    if pressed.len > 0:
      # A button says its message for the player, in the conversation.
      send(pressed)
      tab = TabChat
  sk.drawComposer(
    window, rect(origin.x, composerTop, width, inputHeight + HintHeight)
  )

proc drawEdgeTab(sk: Silky, window: Window, full: Vec2) =
  ## Draws the tab that opens the closed panel.
  let
    mouse = window.mousePos.vec2 / sk.uiScale
    at = vec2(full.x - TabSize.x, (full.y - TabSize.y) * 0.5'f)
    hovered = rect(at, TabSize).overlaps(mouse)
  sk.draw9Patch(
    if hovered: "button.hover.9patch" else: "button.9patch",
    sk.theme.buttonPatch, at, TabSize
  )
  sk.drawLabel("Chat", at + vec2(0, 6), vec2(TabSize.x, 28),
    sk.theme.defaultTextColor, "Bold", CenterAlign)
  sk.drawLabel("F9", at + vec2(0, 32), vec2(TabSize.x, 20), HintInk, TagFont,
    CenterAlign)
  if cogentUnread():
    sk.drawRect(at + vec2(6, 6), vec2(10, 10), UnreadInk)
  if hovered and windy.buttonReleased(window)[MouseLeft]:
    window.setCogentPanelOpen(true)
    playSound(ClickSound)

proc drawCogentPanel*(sk: Silky, window: Window) =
  ## Draws the edge tab, or the open panel in its column. Call this last in
  ## a UI pass, so the panel is above everything the screen drew.
  if not cogentAvailable():
    return
  # The panel is the player's side of the conversation: none of it is
  # listed for the cogent to press.
  hideUi(1)
  defer: hideUi(-1)
  window.releaseInput()
  if not cogentSignedIn() or captureActive() and not panelOpen:
    return
  # Draw in panel units, then convert what was drawn to the pass's units.
  # Silky applies one scale to a whole pass when the pass ends.
  let
    passScale = sk.uiScale
    passMouse = sk.mousePos
    passStyle = sk.textStyle
    scale = window.panelScale
    full = window.size.vec2 / scale
  var marks: array[2, int]
  for layer in 0 ..< marks.len:
    marks[layer] = sk.drawer.layers[layer].len
  sk.uiScale = scale
  sk.mousePos = window.mousePos.vec2 / scale
  sk.textStyle = BodyFont
  sk.pushRawClipRect(rect(vec2(0), full))
  if panelOpen and viewInset > 0:
    sk.drawOpenPanel(window, full)
  elif not panelOpen:
    sk.drawEdgeTab(window, full)
  sk.popClipRect()
  sk.uiScale = passScale
  sk.mousePos = passMouse
  sk.textStyle = passStyle
  let ratio = scale / passScale
  for layer in 0 ..< marks.len:
    for index in marks[layer] ..< sk.drawer.layers[layer].len:
      sk.drawer.layers[layer][index].pos *= ratio
      sk.drawer.layers[layer][index].clipPos *= ratio
      sk.drawer.layers[layer][index].clipSize *= ratio

proc drawSoftmaxScreen*(sk: Silky, window: Window): bool =
  ## Draws the Softmax menu screen: sign in, sign out and the cogent's
  ## status. Returns false when the player leaves the screen.
  result = true
  # Signing in and out is the player's: not listed for the cogent.
  hideUi(1)
  defer: hideUi(-1)
  sk.textStyle = "Default"
  discard sk.beginSettings(window)
  sk.drawHomeBackground(window)
  let
    view = window.viewSize.vec2 / sk.uiScale
    size = vec2(620, 330)
    at = (view - size) * 0.5'f
    inner = size.x - 48
  sk.drawRect(vec2(0), view, rgbx(0, 0, 0, 110))
  sk.lobbyPanel(at, size)
  sk.drawLabel("Softmax", at + vec2(24, 20), vec2(inner, 40),
    sk.theme.defaultTextColor, "H1")
  var y = 76.0'f
  if cogentAccountName().len > 0:
    sk.menuLabel("Signed in as " & cogentAccountName(), at + vec2(24, y),
      inner)
    y += 30
  for text in sk.wrapText(cogentStatus(), inner):
    sk.menuLabel(text, at + vec2(24, y), inner, MenuAccent)
    y += 26
  let row = at.y + size.y - 68
  if cogentSigningIn():
    sk.menuLabel(
      "If the browser did not open, copy the sign-in address.",
      at + vec2(24, y + 8), inner, MenuMuted
    )
    if sk.lobbyButton("Copy address", vec2(at.x + 24, row), 200):
      setClipboardString(cogentSignInUrl())
    if sk.lobbyButton("Cancel sign-in", vec2(at.x + 236, row), 200):
      cancelCogentSignIn()
  elif not cogentSignedIn():
    sk.menuLabel(
      "Your cogent writes Light vs Dark policies and improves them.",
      at + vec2(24, y + 8), inner, MenuMuted
    )
    if sk.lobbyButton("Connect with Softmax", vec2(at.x + 24, row), 300):
      startCogentSignIn()
  else:
    if sk.lobbyButton(
      if panelOpen: "Close chat" else: "Open chat", vec2(at.x + 24, row), 200
    ):
      window.setCogentPanelOpen(not panelOpen)
    if sk.lobbyButton("Sign out", vec2(at.x + 236, row), 160):
      window.setCogentPanelOpen(false)
      signOutOfCogent()
      draft = ""
  if sk.lobbyButton("Back", vec2(at.x + size.x - 164, row), 140) or
      (windy.buttonPressed(window)[KeyEscape] and not cogentPanelTyping()):
    result = false

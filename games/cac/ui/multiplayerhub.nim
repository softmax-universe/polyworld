## Deck-first multiplayer navigation and the illustrated Join / Host hub.
## Networking stays in frontend.nim; this screen emits user intentions.
import std/[math, os, strutils, uri]
import bumpy, pixie, silky, vmath, windy
import polyworld/[renderer, rooms, sounds]
import ../app, ../paths, ../scene/cardrenderer,
  amethyst, carousel, frontendassets, singleplayer, multiplayerchrome

export multiplayerchrome

type
  MultiplayerPage* = enum
    MultiplayerHub, MultiplayerRooms
  MultiplayerUi* = object
    page*: MultiplayerPage
    invite*, search*, server*: string
    connectionOpen*: bool
    roomScroll: FrameState
  MultiplayerActionKind* = enum
    MultiplayerStay, MultiplayerBack, MultiplayerBrowse, MultiplayerRefresh,
    MultiplayerJoinInvite, MultiplayerJoinListing, MultiplayerCreate,
    MultiplayerConnect, MultiplayerDisconnect
  MultiplayerAction* = object
    kind*: MultiplayerActionKind
    room*: string
    watch*: bool
  MultiplayerLayout* = object
    gear*, join*, host*, back*, create*, message*: Rect
    browse*, inviteLabel*, inviteField*, inviteJoin*: Rect
    roomLabel*, roomField*, visibilityLabel*, visibility*: Rect

var laneTextures: array[5, uint32]

proc inviteRoomCode*(value: string): string =
  ## Accepts the same room codes and share links that the lobby copies.
  result = value.strip()
  if result.contains('?'):
    result = ""
    try:
      let parsed = parseUri(value.strip())
      for key, code in decodeQuery(parsed.query):
        if key == "room": result = code.strip()
    except ValueError:
      return ""
  if result.len > 64: return ""
  for ch in result:
    if ch <= ' ' or ch == '\x7f': return ""

proc matchingRooms*(listings: openArray[RoomListing], search: string): seq[RoomListing] =
  let query = search.strip().toLowerAscii()
  for room in listings:
    if query in room.name.toLowerAscii(): result.add room

proc watchOnly*(room: RoomListing): bool =
  room.phase != rooms.Lobby or room.occupied >= room.seats

proc multiplayerLayout*(view: Vec2): MultiplayerLayout =
  let footer = view.y - 150
  result.back = navigationLayout(view).back
  result.message = rect(90, footer - 64, view.x - 180, 44)
  result.gear = multiplayerGearRect(view)
  if view.x >= 1800 and view.x >= view.y * 1.1'f32:
    let
      width = (view.x - 210) * 0.5'f32
      height = min(footer - 450, width * 0.82'f32)
    result.join = rect(70, 360, width, height)
    result.host = rect(140 + width, 360, width, height)
  else:
    let height = (footer - 580) * 0.5'f32
    result.join = rect(70, 470, view.x - 140, height)
    result.host = rect(70, 505 + height, view.x - 140, height)
  # Both cards use the same two rows, with all actions inside their card.
  let
    join = rect(result.join.x + 54, result.join.y + result.join.h - 242,
      result.join.w - 108, 208)
    host = rect(result.host.x + 54, result.host.y + result.host.h - 242,
      result.host.w - 108, 208)
    unit = min(1'f32, min(join.w, host.w) / 1000)
    gap = 20 * unit
    inviteLabelWidth = 250 * unit
    joinWidth = 200 * unit
    hostLabelWidth = 230 * unit
    createWidth = 340 * unit
  result.browse = rect(join.x + join.w * 0.08'f32, join.y - 4,
    join.w * 0.84'f32, 100)
  result.inviteLabel = rect(join.x, join.y + 124, inviteLabelWidth, 76)
  result.inviteField = rect(join.x + inviteLabelWidth + gap, join.y + 124,
    join.w - inviteLabelWidth - joinWidth - 2 * gap, 76)
  result.inviteJoin = rect(join.x + join.w - joinWidth, join.y + 116, joinWidth, 92)
  result.roomLabel = rect(host.x, host.y + 8, hostLabelWidth, 76)
  result.roomField = rect(host.x + hostLabelWidth + gap, host.y + 8,
    host.w - hostLabelWidth - gap, 76)
  result.visibilityLabel = rect(host.x, host.y + 124, hostLabelWidth, 76)
  result.visibility = rect(host.x + hostLabelWidth + gap, host.y + 120,
    host.w - hostLabelWidth - createWidth - 2 * gap, 84)
  result.create = rect(host.x + host.w - createWidth, host.y + 116, createWidth, 92)

proc drawMultiplayerField*(sk: Silky, window: Window, id: string, value: var string,
    area: Rect, placeholder = "", enabled = true) =
  sk.drawPill(area, rgbx(14, 13, 25, 220))
  sk.roundedStroke(area, area.h * 0.5'f32, 2,
    amethystTint(AmethystEdge, if enabled: 0.8'f32 else: 0.4'f32))
  if enabled:
    sk.amethystNameField(window, id, value,
      rect(area.xy + vec2(24, 0), area.wh - vec2(48, 0)), "AmethystInput")
  else:
    sk.drawAmethystLabel(value, rect(area.xy + vec2(24, 0), area.wh - vec2(48, 0)),
      font = "AmethystInput", align = LeftAlign)
  if value.len == 0:
    sk.drawAmethystLabel(placeholder,
      rect(area.xy + vec2(26, 0), area.wh - vec2(52, 0)),
      font = "AmethystInput", align = LeftAlign, color = AmethystMuted,
      opacity = 0.75)

proc drawMultiplayerArt*(sk: Silky, index: int, area: Rect,
    radius = 0'f32, gallery = false, banner = false) =
  const Files = ["multiplayer-join.png", "multiplayer-host.png", "lobby-archer.png",
    "lobby-warrior.png", "lobby-mage.png"]
  let size = if index < 2: vec2(1000, 667) else: vec2(600, 900)
  if laneTextures[index] == 0:
    let image = readImage(menuArtworkRoot() / Files[index]).resize(size.x.int, size.y.int)
    laneTextures[index] = sk.allocateUiTexture(image.width, image.height)
    sk.uploadUiTextureRows(laneTextures[index], image, 0, image.height)
  let scale = max(area.w / size.x, area.h / size.y)
  sk.pushClipRect(area)
  let overflow = area.wh - size * scale
  let
    origin = area.xy + vec2(overflow.x * 0.5'f32,
      overflow.y * (if banner and index >= 2: (if index == 4: 0.32'f32 else: 0.22'f32)
        elif index == 1: 0.15'f32 else: 0.5'f32))
    layer = sk.drawer.currentLayer
    first = sk.drawer.layers[layer].len
  if radius > 0:
    proc uv(point: Vec2): Vec2 = (point - origin) / scale
    proc piece(part: Rect) =
      sk.drawQuad(part.xy, part.wh, uv(part.xy), part.wh / scale,
        rgbx(255, 255, 255, 255))
    piece(rect(area.x + radius, area.y, area.w - radius * 2, radius))
    piece(rect(area.x + radius, area.y + area.h - radius, area.w - radius * 2, radius))
    for row in 0 ..< 10:
      let columns = if banner: 12 else: 1
      for column in 0 ..< columns:
        piece(rect(area.x + area.w * column.float32 / columns.float32,
          area.y + radius + (area.h - radius * 2) * row.float32 / 10,
          area.w / columns.float32, (area.h - radius * 2) / 10))
    for corner in 0 ..< 4:
      let pivot = case corner
        of 0: area.xy + vec2(radius, radius)
        of 1: area.xy + vec2(area.w - radius, radius)
        of 2: area.xy + vec2(area.w - radius, area.h - radius)
        else: area.xy + vec2(radius, area.h - radius)
      let start = PI.float32 + corner.float32 * PI.float32 * 0.5'f32
      for segment in 0 ..< 16:
        let
          a = start + segment.float32 * PI.float32 / 32
          b = start + (segment + 1).float32 * PI.float32 / 32
          one = pivot + vec2(cos(a), sin(a)) * radius
          two = pivot + vec2(cos(b), sin(b)) * radius
        sk.drawTriangle([pivot, one, two], [uv(pivot), uv(one), uv(two)],
          [rgbx(255, 255, 255, 255), rgbx(255, 255, 255, 255), rgbx(255, 255, 255, 255)])
    for i in first ..< sk.drawer.layers[layer].len:
      sk.drawer.layers[layer][i].texture = laneTextures[index]
  else:
    sk.drawTexture(laneTextures[index], origin, size * scale, size)
  if banner:
    for i in first ..< sk.drawer.layers[layer].len:
      let
        x = (sk.drawer.layers[layer][i].pos.x - area.x) / area.w
        t = clamp((x - 0.62'f32) / 0.38'f32, 0, 1)
        fade = t * t * (3 - 2 * t)
        alpha = uint8(255 * (1 - fade))
      # Silky composites premultiplied color; fade RGB with alpha as well.
      sk.drawer.layers[layer][i].color = rgbx(alpha, alpha, alpha, alpha)
    sk.popClipRect()
    return
  if gallery:
    for i in first ..< sk.drawer.layers[layer].len:
      let
        y = (sk.drawer.layers[layer][i].pos.y - area.y) / area.h
        t = clamp((y - 0.25'f32) / 0.57'f32, 0, 1)
        shade = uint8(255 * (1 - t * t * (3 - 2 * t) * 0.94'f32))
      sk.drawer.layers[layer][i].color = rgbx(shade, shade, shade, 255)
    sk.popClipRect()
    return
  # Keep the whole painting visible, with soft shade behind the overlaid UI.
  proc shade(part: Rect, top, bottom: float32) =
    let
      layer = sk.drawer.currentLayer
      first = sk.drawer.layers[layer].len
    sk.drawRect(part.xy, part.wh, rgbx(255, 255, 255, 255))
    for i in first ..< sk.drawer.layers[layer].len:
      let
        y = sk.drawer.layers[layer][i].pos.y
        amount = top + (bottom - top) * clamp((y - part.y) / part.h, 0, 1)
      sk.drawer.layers[layer][i].color = rgbx(uint8(7 * amount), uint8(8 * amount),
        uint8(19 * amount), uint8(255 * amount))
  shade(rect(area.xy, vec2(area.w, area.h * 0.32'f32)), 0.72, 0)
  shade(rect(area.x, area.y + area.h * 0.45'f32, area.w, area.h * 0.55'f32), 0, 0.76)
  sk.popClipRect()

proc drawLane(sk: Silky, area: Rect, title: string, index: int) =
  sk.drawMultiplayerArt(index, area)
  sk.drawAmethystHintPanel(area, faceAlpha = 0.06)
  sk.drawAmethystLabel(title, rect(area.x + 90, area.y + 12, area.w - 180, 82),
    font = "AmethystTitle", textScale = 1.18)
  let ruleWidth = max(0'f32, (area.w - 650) * 0.5'f32)
  for x in [area.x + 42, area.x + area.w - ruleWidth - 42]:
    sk.drawRect(vec2(x, area.y + 54), vec2(ruleWidth, 1.5),
      amethystTint(AmethystEdge, 0.65))

proc drawMultiplayer*(app: App, state: var MultiplayerUi,
    roomName: var string, publicRoom: var bool, connected, connecting: bool,
    listings: openArray[RoomListing], message = ""): MultiplayerAction =
  let
    sk = app.sk
    window = app.window
    view = app.beginSinglePlayer("Multiplayer")
    layout = multiplayerLayout(view)
    enabled = not state.connectionOpen
  sk.drawMultiplayerStatus(view, connected, connecting)
  if sk.drawMultiplayerGear(window, view, enabled):
    state.connectionOpen = true
    sk.resetInteractions()
  if state.page == MultiplayerRooms:
    let
      area = rect(layout.join.x, layout.join.y,
        view.x - layout.join.x * 2, layout.host.y + layout.host.h - layout.join.y)
      width = area.w - 100
    sk.drawAmethystHintPanel(area, faceAlpha = 0.78)
    sk.drawAmethystLabel("Public rooms", rect(area.x + 50, area.y + 20, width, 90),
      font = "AmethystTitle", textScale = 1.15, align = LeftAlign)
    sk.drawMultiplayerField(window, "multiplayerSearch", state.search,
      rect(area.x + 50, area.y + 130, width - 330, 76), "Search rooms", enabled)
    if sk.amethystButton(window, rect(area.x + area.w - 330, area.y + 122, 280, 92),
        if connected: "Refresh" else: "Connect", kind = AmethystSecondary, enabled = enabled):
      result.kind = if connected: MultiplayerRefresh else: MultiplayerConnect
    let rows = rect(area.x + 50, area.y + 250, width, area.h - 290)
    let matches = matchingRooms(listings, state.search)
    if state.roomScroll == nil: state.roomScroll = FrameState()
    if enabled: sk.scrollFrame(window, state.roomScroll, rows,
      vec2(rows.w, matches.len.float32 * 138))
    sk.pushClipRect(rows)
    for index, room in matches:
      let row = rect(rows.xy + vec2(0, index.float32 * 138) - state.roomScroll.scrollPos,
        vec2(rows.w - 18, 118))
      sk.drawPill(row, rgbx(18, 16, 31, 225))
      sk.roundedStroke(row, 24, 1.5, amethystTint(AmethystEdge, 0.5))
      sk.drawAmethystLabel(room.name, rect(row.xy + vec2(32, 8), vec2(row.w - 500, 58)),
        textScale = 0.96, align = LeftAlign)
      let watching = room.watchOnly
      sk.drawAmethystLabel($room.occupied & " / " & $room.seats & " players" &
        "  ·  " & (if room.phase != rooms.Lobby: $room.phase elif watching: "Full" else: "Open"),
        rect(row.xy + vec2(32, 65), vec2(row.w - 380, 38)),
        font = "AmethystHelper", color = AmethystMuted, align = LeftAlign)
      if sk.amethystButton(window, rect(row.x + row.w - 300, row.y + 13, 270, 92),
          if watching: "Watch" else: "Join", enabled = enabled and connected):
        result = MultiplayerAction(kind: MultiplayerJoinListing, room: room.id, watch: watching)
    sk.popClipRect()
    if matches.len == 0:
      sk.drawAmethystLabel(if not connected: "Connect to browse public rooms."
        elif state.search.strip.len > 0: "No rooms match your search."
        else: "No public rooms yet. Host a room to begin.",
        rect(rows.x + 30, rows.y + 100, rows.w - 60, 90),
        font = "AmethystInput", color = AmethystMuted)
  else:
    sk.drawLane(layout.join, "Join a room", 0)
    sk.drawLane(layout.host, "Host a room", 1)
    let unit = min(1'f32, (layout.host.w - 108) / 1000)
    if sk.amethystButton(window, layout.browse, "Browse public rooms",
        kind = AmethystDefault, enabled = enabled):
      result.kind = MultiplayerBrowse
    sk.drawAmethystLabel("Join by invite", layout.inviteLabel,
      textScale = 0.78 * unit, align = LeftAlign)
    sk.drawMultiplayerField(window, "multiplayerInvite", state.invite,
      layout.inviteField, "Invite link or room code", enabled)
    if sk.amethystButton(window, layout.inviteJoin, "Join", textScale = 0.86 * unit,
        scale = AmethystArtScale * unit,
        enabled = enabled and connected and state.invite.inviteRoomCode.len > 0):
      result.kind = MultiplayerJoinInvite
    sk.drawAmethystLabel("Room name", layout.roomLabel,
      textScale = 0.78 * unit, align = LeftAlign)
    sk.drawMultiplayerField(window, "multiplayerRoomName", roomName,
      layout.roomField, "My table", enabled)
    sk.drawAmethystLabel("Visibility", layout.visibilityLabel,
      textScale = 0.78 * unit, align = LeftAlign)
    let segment = layout.visibility
    sk.drawPill(segment, rgbx(14, 13, 25, 220))
    sk.roundedStroke(segment, 42, 2, amethystTint(AmethystEdge, 0.8))
    for index, label in ["Public", "Private"]:
      let
        button = rect(segment.x + index.float32 * segment.w * 0.5'f32,
          segment.y, segment.w * 0.5'f32, segment.h)
        hit = sk.interact(button, enabled)
        selected = publicRoom == (index == 0)
      if selected:
        sk.paintAmethystButton(button, label, hit, kind = AmethystDefault,
          textScale = 0.78 * unit, scale = AmethystArtScale * 0.88'f32 * unit)
      else:
        sk.drawAmethystLabel(label, button, textScale = 0.78 * unit,
          color = if hit in {Hovered, Released}: AmethystIvory else: AmethystMuted)
      if hit.isReleased(window):
        publicRoom = index == 0
        playSound(ClickSound)
    if sk.amethystButton(window, layout.create, "+ Create room", kind = AmethystDefault,
        textScale = 0.82 * unit, scale = AmethystArtScale * unit,
        enabled = enabled and connected and roomName.validName and roomName.strip.len in 1 .. 96):
      result.kind = MultiplayerCreate
  sk.drawRect(vec2(layout.back.x + layout.back.w + 70, layout.back.y + 46),
    vec2(max(0'f32, view.x - layout.back.x - layout.back.w - 160), 1.5),
    amethystTint(AmethystEdge, 0.55))
  if sk.drawNavigationBack(window, enabled) or (enabled and window.buttonPressed[KeyEscape]):
    result.kind = MultiplayerBack
  if message.len > 0 or not connected:
    sk.drawAmethystLabel(if message.len > 0: message
      elif connecting: "Connecting to the room server..."
      else: "Open connection settings to connect to a room server.",
      layout.message, font = "AmethystHelper",
      color = if message.len > 0: AmethystCopper else: AmethystMuted)
  # Navigation is above all panel art and field chrome.
  let step = sk.drawFlowBreadcrumb(window, vec2(view.x * 0.5'f32, 218),
    MultiplayerSteps, 0, enabled, clickableThrough = 0)
  discard step
  if state.connectionOpen:
    sk.drawRect(vec2(0), view, rgbx(2, 3, 10, 200))
    let panel = rect((view - vec2(1080, 560)) * 0.5'f32, vec2(1080, 560))
    sk.drawAmethystHintPanel(panel, faceAlpha = 0.95)
    sk.drawAmethystLabel("Connection", rect(panel.xy + vec2(50, 25), vec2(980, 90)),
      font = "AmethystTitle", textScale = 1.15)
    sk.drawAmethystLabel("Room server", rect(panel.xy + vec2(60, 142), vec2(960, 54)),
      textScale = 0.88, align = LeftAlign)
    sk.drawMultiplayerField(window, "multiplayerServer", state.server,
      rect(panel.xy + vec2(60, 215), vec2(960, 76)), "ws://host:port/ws")
    sk.drawAmethystLabel(if connected: "Connected to the room server."
      elif message.len > 0: message elif connecting: "Connecting..."
      else: "Choose a server to host and join rooms.",
      rect(panel.xy + vec2(60, 320), vec2(960, 64)),
      font = "AmethystHelper", color = AmethystMuted)
    if sk.amethystButton(window, rect(panel.xy + vec2(60, 430), vec2(270, 92)),
        "Close", kind = AmethystSecondary) or window.buttonPressed[KeyEscape]:
      state.connectionOpen = false
      sk.resetInteractions()
    if connected and sk.amethystButton(window,
        rect(panel.xy + vec2(365, 430), vec2(300, 92)), "Disconnect", kind = AmethystSecondary, textScale = 0.78):
      result.kind = MultiplayerDisconnect
    if sk.amethystButton(window, rect(panel.xy + vec2(700, 430), vec2(320, 92)),
        if connected: "Reconnect" else: "Connect", kind = AmethystDefault,
        enabled = state.server.strip.len > 0 and not connecting):
      result.kind = MultiplayerConnect
  sk.endUiWithFaces()

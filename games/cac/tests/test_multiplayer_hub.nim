## Invite handling, room discovery semantics and responsive hub bounds.
import std/strutils
import bumpy, vmath
import polyworld/[chrome, rooms]
import ../ui/[multiplayerhub, singleplayer, uiscale]

proc inside(area: Rect, view: Vec2): bool =
  area.w > 0 and area.h > 0 and area.x >= 0 and area.y >= 0 and
    area.x + area.w <= view.x + 0.01 and area.y + area.h <= view.y + 0.01

doAssert inviteRoomCode("  room-123  ") == "room-123"
doAssert inviteRoomCode("https://example.test/cac.html?room=a%2Db&mute=1") == "a-b"
doAssert inviteRoomCode("https://example.test/cac.html?mute=1") == ""
doAssert inviteRoomCode("?room=%20hello%20") == "hello"
doAssert inviteRoomCode(" ") == ""
doAssert inviteRoomCode("room with spaces") == ""
doAssert inviteRoomCode("a".repeat(65)) == ""

let listings = @[
  RoomListing(id: "one", name: "Moonlit table", phase: Lobby, occupied: 1, seats: 2),
  RoomListing(id: "two", name: "A full table", phase: Lobby, occupied: 2, seats: 2),
  RoomListing(id: "three", name: "Moonlit battle", phase: Playing, occupied: 1, seats: 2)]
doAssert not listings[0].watchOnly
doAssert listings[1].watchOnly and listings[2].watchOnly
doAssert matchingRooms(listings, "  MOONLIT ").len == 2
doAssert matchingRooms(listings, "full")[0].id == "two"
doAssert matchingRooms(listings, "missing").len == 0
doAssert matchingRooms(listings, "").len == 3
for phase in [Playing, Waiting, Ended, Desynced]:
  doAssert RoomListing(phase: phase, seats: 6, occupied: 1).watchOnly

for zoom in [0, 100, 200, 400]:
  uiScaleMode = if zoom == 0: AutoUiScale else: CustomUiScale
  uiScalePercent = max(25, zoom)
  for density in [1'f32, 2]:
    for points in [vec2(800, 600), vec2(600, 1000), vec2(900, 1100), vec2(1280, 720),
        vec2(1920, 1080), vec2(2560, 1440)]:
      let
        pixels = points * density
        canvas = if pixels.x < pixels.y * 1.1'f32: vec2(1200, 1500)
          else: vec2(2400, 1500)
        minimum = singlePlayerCanvas(pixels)
        scale = min(cacUiScale(pixels, canvas, density),
          min(pixels.x / minimum.x, pixels.y / minimum.y))
        view = pixels / scale
        layout = multiplayerLayout(view)
      for area in [layout.gear, layout.join,
          layout.host, layout.back, layout.create, layout.message, layout.browse,
          layout.inviteLabel, layout.inviteField, layout.inviteJoin,
          layout.roomLabel, layout.roomField, layout.visibilityLabel, layout.visibility]:
        doAssert area.inside(view), $area & " outside " & $view
      if view.x >= 1800 and view.x >= view.y * 1.1'f32:
        doAssert layout.join.x + layout.join.w < layout.host.x
      else:
        doAssert layout.join.y + layout.join.h < layout.host.y
      doAssert layout.gear == multiplayerGearRect(view)
      doAssert layout.gear.y == 27
      doAssert layout.join.h == layout.host.h
      doAssert layout.create.y >= layout.host.y
      doAssert layout.create.y + layout.create.h <= layout.host.y + layout.host.h
      doAssert layout.visibility.x + layout.visibility.w < layout.create.x
      doAssert layout.visibility.y + layout.visibility.h / 2 ==
        layout.create.y + layout.create.h / 2
      doAssert layout.inviteLabel.x + layout.inviteLabel.w < layout.inviteField.x
      doAssert layout.inviteField.x + layout.inviteField.w < layout.inviteJoin.x
      doAssert layout.inviteLabel.y + layout.inviteLabel.h / 2 ==
        layout.inviteField.y + layout.inviteField.h / 2
      doAssert layout.inviteField.y + layout.inviteField.h / 2 ==
        layout.inviteJoin.y + layout.inviteJoin.h / 2
      doAssert layout.host.y + layout.host.h < layout.message.y
      doAssert layout.message.y + layout.message.h < layout.back.y

echo "Multiplayer invite parsing, discovery, watch guards and responsive layouts passed"

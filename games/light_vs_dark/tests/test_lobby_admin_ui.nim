import std/strutils
import bumpy, vmath, polyworld/[rooms, roomclients]
import ../participantcontext

let frontend = readFile("games/light_vs_dark/frontend.nim")
let lobbies = readFile("games/light_vs_dark/lobbies.nim")
doAssert "Participants" notin frontend and "PARTICIPANTS" notin frontend
doAssert "selectedSeat == -2" notin frontend
proc indentation(line: string): int = line.len - line.strip(leading = true, trailing = false).len
proc guarded(text, marker, guard: string): bool =
  let lines = text.splitLines()
  for i, line in lines:
    if marker in line:
      var level = indentation(line)
      for j in countdown(i - 1, 0):
        if lines[j].strip.len == 0: continue
        if indentation(lines[j]) < level:
          if guard in lines[j]: return true
          level = indentation(lines[j])
      return false
for marker in ["sk.lobbyButton(if step == 2: \"Add 2 players\"",
    "sk.lobbyButton(if step == 2: \"Remove 2 slots\"",
    "sk.lobbyButton(\"Fill \" & $emptyCount", "sk.lobbyButton(\"Shuffle players\""]:
  doAssert frontend.guarded(marker, "if owner:"), marker
doAssert "Shuffle mine" notin frontend
doAssert "The host manages all slots" in frontend
doAssert "Apply Settings" notin frontend
doAssert frontend.guarded("if sk.lobbyButton(\"Start Game\", layout.primary,", "if owner:")
doAssert "not roster.dirty and not roster.pending" in frontend
doAssert "showControls = owner" in frontend
doAssert "if showControls:" in lobbies
doAssert "participantMenu.openSeat(client, i, sk.mousePos, canChangeTeam)" in frontend
doAssert "sk.lobbyButton(\"Change team\", item.xy, item.w," in frontend
doAssert "rosterCardHit(layout, card, scroll, sk.mousePos)" in frontend
doAssert "i = card.seat" in frontend
doAssert "leftPressed = window.buttonPressed[MouseLeft]" in frontend
doAssert "leftReleased = window.buttonReleased[MouseLeft]" in frontend
doAssert "contextDismissGuard = contextBlocked and window.buttonDown[MouseLeft]" in frontend
doAssert frontend.find("sk.popClipRect()", frontend.find("of SingleMenu, LobbyMenu:")) < frontend.find("if participantMenu.isOpen:")

let view = vec2(600, 400)
var menu: ParticipantContext
menu.openSeat(nil, 0, vec2(40), changeTeam = true)
doAssert menu.isOpen and menu.teamSeat == 0 and menu.target == 0
menu.update(nil, vec2(0), view, escape = true)
doAssert not menu.isOpen

let host = RoomClient(participant: 1, connected: true, welcomed: true,
  snapshot: RoomMessage(kind: RoomState, room: "room", participant: 1,
    participants: @[Participant(id: 1), Participant(id: 2)],
    seats: @[Seat(owner: 1, kind: HumanSeat), Seat(owner: 2, kind: HumanSeat)]))
menu.openSeat(host, 1, view, changeTeam = true)
doAssert menu.isOpen and menu.teamSeat == 1 and menu.target == 2
let
  teamItem = menu.teamItemRect(view)
  kickItem = menu.itemRect(view)
  teamPoint = teamItem.xy + teamItem.wh / 2
  kickPoint = kickItem.xy + kickItem.wh / 2
doAssert teamItem.y + teamItem.h < kickItem.y
menu.update(host, teamPoint, view, leftPressed = true)
menu.update(host, kickPoint, view, leftReleased = true)
doAssert host.outgoing.len == 0
menu.update(host, kickPoint, view, leftPressed = true)
menu.update(host, kickPoint, view, leftReleased = true)
doAssert not menu.isOpen and host.outgoing.len == 1
doAssert decode(host.outgoing[0]).kind == KickParticipant

echo "LvD host controls and removed modal route guards passed"

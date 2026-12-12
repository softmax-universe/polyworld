## Menu pause ownership and Escape routing, without a window or GL context.
import std/importutils
include ../ui/matchmenu

privateAccess(Window)
privateAccess(NetworkMatch)

let testApp = App(window: Window())
var menu: MatchMenu

proc escape(cancelingAction = false) =
  testApp.window.state.perFrame.buttonPressed = {KeyEscape}
  menu.handleEscape(testApp, cancelingAction)
  testApp.window.state.perFrame.buttonPressed = {}

doAssert not menu.battlePaused
escape(cancelingAction = true)
doAssert not menu.visible, "Target cancellation must consume Escape first"
escape()
doAssert menu.visible and menu.battlePaused
menu.page = MenuSettings
escape()
doAssert menu.page == MenuBattle and menu.battlePaused,
  "Backing out of Settings must keep the battle paused"
escape()
doAssert not menu.visible and not menu.battlePaused
menu.open(testApp)
doAssert menu.visible and menu.battlePaused,
  "The on-screen MENU action must also pause the battle"
menu.resume(testApp)
doAssert not menu.visible and not menu.battlePaused
menu.paused = true
menu.open(testApp)
escape()
doAssert not menu.battlePaused, "Closing the menu resumes a paused launch"

let client = RoomClient(connected: true, match: 7,
  snapshot: RoomMessage(phase: Playing))
testApp.network = NetworkMatch(client: client)
menu.open(testApp)
doAssert client.outgoing.len == 1
let pause = decode(client.outgoing[0])
doAssert pause.kind == PauseMatch and pause.flag and pause.match == 7
menu.open(testApp)
doAssert client.outgoing.len == 1, "Opening an existing menu must not re-pause"
escape()
doAssert client.outgoing.len == 2
let unpause = decode(client.outgoing[1])
doAssert unpause.kind == PauseMatch and not unpause.flag

client.outgoing.setLen(0)
client.snapshot.flag = true
menu.open(testApp)
escape()
doAssert client.outgoing.len == 0,
  "A menu must not release another participant's existing pause"
client.snapshot.flag = false
testApp.network.spectator = true
menu.open(testApp)
escape()
doAssert client.outgoing.len == 0, "Spectators must not send pause requests"
echo "Battle menu pause and Escape routing checks passed"

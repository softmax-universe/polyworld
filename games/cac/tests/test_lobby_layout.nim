import std/options
import bumpy, vmath
import polyworld/rooms
import ../core/[core, decks]
import ../net/multiplayer
import ../ui/[multiplayerlobby, multiplayerhub, singleplayer]

doAssert MultiplayerSteps == ["Find a room", "Lobby"]
for view in [vec2(2100, 1450), vec2(2666, 1500), vec2(2400, 1800),
    vec2(1200, 2400), vec2(1963, 2400)]:
  let gear = multiplayerGearRect(view)
  doAssert gear == multiplayerLayout(view).gear
  doAssert gear.x + gear.w == view.x - 34 and gear.y == 27
  for count in 2 .. 7:
    for host in [false, true]:
      let layout = lobbyLayout(view, count, host)
      doAssert layout.cards.len == count
      doAssert layout.gallery.w > 0 and layout.gallery.h > 0
      doAssert layout.deckList.w > 0 and layout.deckList.h > 100
      doAssert not layout.players.overlaps(layout.deck)
      doAssert not layout.slots.overlaps(layout.fill)
      doAssert layout.content.x == layout.gallery.w
      doAssert layout.content.y >= layout.gallery.h
      for index, row in layout.cards:
        doAssert row.w > row.h * 3
        doAssert row.x == layout.gallery.x
        doAssert row.y >= layout.gallery.y
        doAssert row.x + row.w <= layout.gallery.x + layout.content.x + 0.1
        doAssert row.y + row.h <= layout.gallery.y + layout.content.y + 0.1
        for other in index + 1 ..< layout.cards.len:
          doAssert not row.overlaps(layout.cards[other])
      for area in [layout.room, layout.players, layout.deck, layout.gallery,
          layout.deckList, layout.choose, layout.leave, layout.ready, layout.fill]:
        doAssert area.w > 0 and area.h > 0
        doAssert area.x >= 0 and area.y >= 0
        doAssert area.x + area.w <= view.x and area.y + area.h <= view.y
      doAssert not layout.ready.overlaps(layout.leave)
      if host: doAssert not layout.ready.overlaps(layout.start)

# The sidebar follows the committed human deck and preserves custom counts.
var snapshot = RoomMessage(kind: RoomState,
  seats: @[rooms.Seat(owner: 1, kind: HumanSeat, name: "Human")])
doAssert snapshot.lobbyDeck(1).isNone
doAssert snapshot.lobbyDeck(2).isNone
snapshot.seats[0].name = humanSeatName(DeckChoice(heroClass: Warrior))
doAssert snapshot.lobbyDeck(1).get == starterDeck(Warrior)
var custom = starterDeck(Mage)
custom.name = "My list"
custom.face = "Bear"
custom.cards[0].copies -= 1
custom.cards.add DeckCard(name: "Bear", copies: 1)
snapshot.seats[0].name = humanSeatName(custom.choice)
let shown = snapshot.lobbyDeck(1, custom.name, custom.face).get
doAssert shown.name == custom.name and shown.heroClass == Mage
doAssert shown.lines == custom.lines
doAssert shown.faceCard == custom.faceCard

# Resize requests can be drawn before the relay acknowledges or rejects them.
# In particular, shrinking 5 -> 4 must still render the old fifth seat safely.
for confirmedCount in MinBattlePlayers .. MaxBattlePlayers:
  let published = defaultBattleSetup(confirmedCount)
  let confirmed = RoomMessage(kind: RoomState,
    payload: published.encodeBattleSetup,
    seats: newSeq[rooms.Seat](confirmedCount))
  for requestedCount in MinBattlePlayers .. MaxBattlePlayers:
    var draft = parseBattleSetup(confirmed.payload)
    draft.resizeSetup(requestedCount)
    let pending = confirmed.lobbyBattleSetup()
    doAssert pending.classes.len == confirmed.seats.len
    for slot in 0 ..< confirmed.seats.len:
      doAssert pending.classes[slot] == published.classes[slot]
    # A rejection retains the original snapshot; an acknowledgement replaces
    # both payload and seats together, including newly added class defaults.
    let acknowledged = RoomMessage(kind: RoomState,
      payload: draft.encodeBattleSetup,
      seats: newSeq[rooms.Seat](requestedCount))
    let updated = acknowledged.lobbyBattleSetup()
    doAssert updated.classes == draft.classes
    doAssert confirmed.lobbyBattleSetup().classes == published.classes

block:
  var malformed = RoomMessage(kind: RoomState,
    payload: defaultBattleSetup(4).encodeBattleSetup,
    seats: newSeq[rooms.Seat](5))
  var rejected = false
  try: discard malformed.lobbyBattleSetup()
  except BattleSetupError: rejected = true
  doAssert rejected, "A mismatched room must report a catchable settings error"

echo "Lobby layout, deck metadata and pending/confirmed seat resizes from 2 through 7 passed"

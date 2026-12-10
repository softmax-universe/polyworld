## A cogent's policy on a human's seat in a networked match: it runs only
## where the room allows it, its orders travel as the player's own do, both
## peers stay in step, and every player is told while it steers.
import std/[json, options, strutils]
import networkfixtures
import ../[cogentpilot, controls, humancommunication, mappings, replays, sim]

const
  # Sends every idle worker to the nearest mine, counts its turns, and
  # takes what it is told from its inbox.
  Miner = """
message$ = pullMailbox$()
if message$ <> "" then stance$ = message$
turns = turns + 1
index = 0
while index < obsCount
  if obsKind(index) = 2 and obsOwner(index) = selfPlayer then
    if obsSub(index) = 0 and obsIdle(index) = 1 then
      mine = nearestMine(obsX(index), obsY(index))
      if mine <> 0 then
        taken = harvest(obsId(index), mine, 0)
        sent = sent + 1
      end if
    end if
  end if
  index = index + 1
wend
"""
  MinerTwo = Miner & "second = second + 1\n"

proc play(fixture: NetworkFixture, ticks: int, seat = 0): seq[string] =
  ## Runs the relay and both peers, steering the first peer's seat as the
  ## client does every frame. Returns what the first player was told.
  for frame in 0 ..< ticks:
    fixture.now += 1.0 / TickRate.float64
    fixture.relay.advance(fixture.now)
    fixture.exchange()
    result.add fixture.sessions[0].game.steer(seat)
    for session in fixture.sessions:
      discard session.pump(16)
    fixture.exchange()

proc policyActions(game: Game, player: int32): seq[int32] =
  for action in game.recorder.data.actions:
    if action.kind == ActionPolicy and action.playerId == player:
      result.add action.first

proc harvests(game: Game, player: int32): int =
  for action in game.recorder.data.actions:
    if action.kind == ActionHarvest and action.playerId == player:
      inc result

proc inStep(fixture: NetworkFixture) =
  let
    a = fixture.sessions[0].game
    b = fixture.sessions[1].game
  doAssert a.world.tick == b.world.tick and a.world.tick > 0
  doAssert a.stateHash() == b.stateHash(), "the peers' worlds differ"
  doAssert a.recorder.data.actions == b.recorder.data.actions
  doAssert a.recorder.data.hashes == b.recorder.data.hashes

proc told(lines: seq[string], part: string): bool =
  for line in lines:
    if part in line: return true

block allowed:
  resetPilot()
  clearPlayerCommands()
  let fixture = newFixture(2, cogentPolicies = true)
  fixture.begin()
  let
    mine = fixture.sessions[0].game
    theirs = fixture.sessions[1].game
  doAssert mine.networked and mine.cogentPolicies and theirs.cogentPolicies
  doAssert not mine.policySteers(0)

  # The marker survives the wire and a saved replay.
  let marker = ReplayAction(kind: ActionPolicy, playerId: 0,
    entityId: NoEntity, first: 1)
  doAssert decodeSubmission(marker.encodeSubmission()) == marker

  setPilot("miner", Miner, 1)
  doAssert fixture.play(TickRate * 4).told("is steering your units")
  doAssert mine.brains[0] != nil and theirs.brains[0] == nil,
    "the policy runs on its owner's machine only"
  doAssert mine.brains[1] == nil
  fixture.inStep()
  doAssert pilotStatus().state == "running"
  doAssert pilotStatus().decisions.get > 0

  # Its orders went through the relay and both peers applied them.
  doAssert mine.harvests(0) > 0 and theirs.harvests(0) == mine.harvests(0)
  doAssert mine.harvests(1) == 0

  # Both players are told, once, and can read it from the tape.
  doAssert mine.policyActions(0) == @[1'i32]
  doAssert theirs.policyActions(0) == @[1'i32]
  doAssert theirs.policySteers(0) and not theirs.policySteers(1)
  var feed: HumanCommunication
  feed.syncChatFeed(theirs)
  var announced = 0
  for line in feed.feed:
    if "cogent policy is steering" in line.text: inc announced
  doAssert announced == 1

  # A roster update leaves the policy on its seat.
  fixture.sessions[0].syncControllers()
  doAssert mine.brains[0] != nil

  # Steering text and a new version work as they do in a local match.
  doAssert tellPilot("defend") == ""
  discard fixture.play(TickRate)
  doAssert pilotState(@["stance$"])["globals"]["stance$"].getStr == "defend"
  let turns = pilotState(@["turns"])["globals"]["turns"].getInt
  doAssert turns > 0
  setPilot("miner", MinerTwo, 2)
  doAssert fixture.play(TickRate).told("took over where version 1 left off")
  let state = pilotState(@["turns", "second", "stance$"])["globals"]
  doAssert state["turns"].getInt > turns and state["second"].getInt > 0
  doAssert state["stance$"].getStr == "defend"
  doAssert mine.policyActions(0) == @[1'i32], "still steering: nothing new to tell"
  fixture.inStep()

  # Switched off, the other player is told it stopped; on, that it is back.
  discard switchPilot(false)
  discard fixture.play(TickRate * 2)
  doAssert mine.brains[0] == nil
  doAssert theirs.policyActions(0) == @[1'i32, 0'i32]
  doAssert not theirs.policySteers(0)
  discard switchPilot(true)
  discard fixture.play(TickRate * 2)
  doAssert theirs.policyActions(0) == @[1'i32, 0'i32, 1'i32]
  doAssert theirs.policySteers(0)
  fixture.inStep()

  # A saved replay keeps the markers and plays back to the same world.
  let data = decodeReplay(encodeReplay(theirs.recorder.data))
  doAssert data.actions.policySteers(0, uint32(theirs.world.tick))
  doAssert not data.actions.policySteers(0, 0)

block notAllowed:
  resetPilot()
  clearPlayerCommands()
  let fixture = newFixture(2)
  fixture.begin()
  let
    mine = fixture.sessions[0].game
    theirs = fixture.sessions[1].game
  doAssert mine.networked and not mine.cogentPolicies
  setPilot("miner", Miner, 1)
  doAssert fixture.play(TickRate * 3).told("does not allow cogent policies")
  doAssert mine.brains[0] == nil and pilotStatus().state == "held"
  doAssert mine.harvests(0) == 0 and mine.policyActions(0).len == 0

  # A client that sends the marker anyway is not shown as steering.
  mine.submissions.add ReplayAction(kind: ActionPolicy, playerId: 0,
    entityId: NoEntity, first: 1)
  discard fixture.play(TickRate * 2)
  doAssert theirs.policyActions(0).len == 0 and not theirs.policySteers(0)
  fixture.inStep()

resetPilot()
echo "PASS cogent policy network: a policy steers its player's seat where " &
  "the room allows it, both peers stay in step, and every player is told"

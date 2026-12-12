## A player's cogent: their own Softmax agent in its hosted workspace, reached
## over AIDE 2 with the Softmax SDK's Nim client (`softmax_aide`).
##
## The host loop drives Windy's network I/O. Each frame this module processes
## pending AIDE messages and turns the chat into lines to show. A game
## registers its own sensors and actuators on `link`. Everything on the wire
## is the SDK's: the registration, the chat's history and retries, the
## subscriptions, reconnecting.
##
## It is presentation only: nothing here reads or writes a simulation, a room
## or a replay. The caller may bring the credential (`softmaxaccounts` signs
## in); without one it is the one `softmax login` saved.
##
## Built only with `-d:cogent`, which adds the SDK's Nim client to the path.

import std/[json, strutils, times]
import softmax_aide

const NeedsAide2 = "Polyworld needs the AIDE 2 Nim client with " &
  "AideLink.processPending. Update aide-sdk/nim/src. See docs/cogents.md."
when not declared(AideProtocol): {.error: NeedsAide2.}
elif AideProtocol != "2": {.error: NeedsAide2.}
elif not compiles(default(AideLink).processPending()): {.error: NeedsAide2.}

export softmax_aide

type
  CogentLineKind* = enum
    CogentSays   ## Something the cogent said or asked.
    PlayerSaid   ## Something the player said in the thread that was not
                 ## typed here now: before the game started, or elsewhere.
    CogentNotice ## Something this client says about the connection.
  CogentLine* = object
    kind*: CogentLineKind
    text*: string
    old*: bool ## Said before this run of the game, so it is not news.
  Cogent* = ref object
    link*: AideLink ## Where a game registers its sensors and actuators.
    lines: seq[CogentLine]
    typed: seq[string] ## Said here, and not back yet as a message of the
                       ## thread.
    since: string ## When this run connected, as the thread stamps messages.
    told, failed: string ## What was last said about the connection, and
                         ## about the cogent's work.

const Recent = 20 ## How many of the thread's newest messages are shown when
                  ## the game joins it, unless the game says.

proc connectCogent*(app: AideApp, guide: string,
    coworld = AideCoworld(), credential: AideCredential = nil,
    recent = Recent): Cogent =
  ## Starts connecting `app` to the cogent of the account `softmax login`
  ## signed in. `guide` tells the cogent what the app is and how to use what
  ## it registers. `coworld` is the coworld the app is a client of: the cogent
  ## keeps what it learns and builds for a coworld apart. `credential` is
  ## asked before every connection; without one it is what `softmax login`
  ## saved.
  ##
  ## The `recent` newest messages of the thread the cogent puts the app in
  ## are shown first, the player's own among them.
  Cogent(link: openAide(app, coworld, guide, credential, recent = recent),
    since: now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'"))

proc notice*(cogent: Cogent, text: string) =
  ## Adds a line of the game's own to what is shown.
  cogent.lines.add CogentLine(kind: CogentNotice, text: text)

proc status*(cogent: Cogent): string =
  ## Where the connection is, in words for the player.
  if cogent == nil: "No cogent." else: cogent.link.status

proc connected*(cogent: Cogent): bool =
  ## The cogent knows this app: a message typed now reaches it now.
  cogent != nil and cogent.link.connection.ready

proc close*(cogent: Cogent) =
  if cogent != nil:
    cogent.link.close()

proc takeLines*(cogent: Cogent): seq[CogentLine] =
  ## What there is to show since the last call, oldest first.
  if cogent == nil:
    return
  result = move cogent.lines
  cogent.lines = @[]

proc pump*(cogent: Cogent) =
  ## Processes queued protocol work and collects chat events for this frame.
  if cogent == nil:
    return
  let link = cogent.link
  link.processPending()
  for event in link.take():
    case event.kind
    of AideMessageAdded:
      let
        text = event.message.text.strip()
        mine = event.message.role != "cogent"
        typed = if mine: cogent.typed.find(text) else: -1
      if typed >= 0:
        # What the player typed here is on screen already.
        cogent.typed.delete(typed)
      elif text.len > 0:
        # Timestamps of one form and zone compare as text.
        cogent.lines.add CogentLine(
          kind: if mine: PlayerSaid else: CogentSays, text: text,
          old: event.message.at < cogent.since)
    of AideChatChanged:
      if link.chat.error.message != cogent.failed:
        cogent.failed = link.chat.error.message
        if cogent.failed.len > 0:
          cogent.notice("Your cogent could not finish that: " & cogent.failed)
    of AideSendFailed:
      let typed = cogent.typed.find(event.pending.text.strip())
      if typed >= 0:
        cogent.typed.delete(typed)
      cogent.notice("Your cogent did not take that: " & event.error.message)
    of AideConnectionChanged:
      # Told once each: that it is connected, and what keeps it from being.
      let state = link.connection
      if (state.ready or state.error.kind.len > 0 or
          state.workspace in ["paused", "gone"]) and link.status != cogent.told:
        cogent.told = link.status
        cogent.notice(link.status)
    of AideFault:
      discard

proc say*(cogent: Cogent, text: string, context: JsonNode = nil) =
  ## Sends one message from the player. If the cogent's last message asked,
  ## this is the answer. A message typed while the connection is down is
  ## kept and sent when it is back. `context` says what the player has in
  ## front of them now; what the cogent needs to follow, the game registers
  ## as sensors.
  if cogent != nil and text.strip().len > 0:
    cogent.typed.add text.strip()
    discard cogent.link.send(text, context)

proc working*(cogent: Cogent): bool =
  ## The cogent is working on a message.
  cogent != nil and cogent.link.chat.busy

proc activity*(cogent: Cogent): string =
  ## A short phrase for what the cogent is doing, or "".
  if cogent != nil:
    result = cogent.link.chat.activity

proc stop*(cogent: Cogent): bool =
  ## Asks the cogent to stop what it is working on. False when it is idle.
  if not cogent.working or not cogent.connected:
    return false
  cogent.link.cancel()
  true

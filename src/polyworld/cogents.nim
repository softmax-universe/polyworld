## A player's cogent: their own Softmax agent in its hosted workspace, reached
## over AIDE with the Softmax SDK's Nim client (`softmax_aide`).
##
## Like `connections`, a cogent is opened once and pumped every frame. It is
## presentation only: nothing here reads or writes a simulation, a room or a
## replay. The caller brings the credential (`softmaxaccounts` signs in);
## without one it is the one `softmax login` saved.
##
## Built only with `-d:cogent`, which adds the SDK's Nim client to the path.

import std/[algorithm, json, monotimes, strutils, tables]
import softmax_aide

export AideScope

const
  HistoryPage = 50
  StartingRetrySeconds = 2.0
  CallRetrySeconds = 40.0 ## Past the link's own timeout for one call.
  SlowestReopenSeconds = 60.0
  ListedSessions = 20 ## The most past conversations read for the player.
  OpeningPage = 8 ## Records read to find how a conversation began.

type
  CogentLineKind* = enum
    CogentSays   ## Something the cogent said or asked.
    CogentNotice ## Something this client says about the connection.
    PlayerSaid   ## Something the player said in an earlier run of the game.
    CogentSaid   ## Something the cogent said in an earlier run of the game.
  CogentLine* = object
    kind*: CogentLineKind
    text*: string
  Unsent = object
    id, text: string
    context: JsonNode
    inFlight: bool
  Question = object
    id: string
    scope: JsonNode
  CogentPolicy* = object
    ## A policy the cogent wrote and submitted to this client: code for the
    ## game to run on the cogent's behalf, under a name the cogent chose.
    name*, text*: string
    version*: int ## 1 when created, one more with each update.
  CogentSession* = object
    ## A conversation the workspace keeps, for the player to go back to.
    id*: string
    startedAt*: string ## When it began, as the workspace's UTC timestamp.
    opening*: string   ## The player's first message in it, or "".
  Cogent* = ref object
    link: AideLink
    clientId, guide: string
    scope: AideScope
    policies: seq[CogentPolicy]
    deploy*: proc(policy: CogentPolicy): string
      ## The game's: puts a submitted policy to work and returns "", or
      ## returns why it cannot, which the cogent is told so it can fix it.
      ## While this is nil the client takes no policies.
    act*: proc(data: JsonNode): JsonNode
      ## The game's: applies one `surface.act` object to the client and
      ## returns the object to answer with, which says what happened. It
      ## returns nil for an object it does not understand. While this is nil
      ## the client takes no actions.
    openId, opening, sessionId: string
    adopt: string
      ## The session of an earlier conversation the player went back to. It
      ## is used as it is, in place of opening one by `openId`.
    sessions: seq[CogentSession]
    sessionsRead: string ## The read of the workspace's sessions, if out.
    openings: Table[string, string]
      ## The reads of how conversations began, each with its session.
    sessionsRevision*: int ## One more with each change to `sessions`.
    surfaceId: string
      ## The open id of the surface session: the one the cogent's policies
      ## send `surface.act` to and are given `surface.event` in. A hosted
      ## workspace carries neither through the user's chat session.
    lastSequence: int
    restoring: string ## The read of the conversation as it was left, if out.
    restored: bool    ## That read was answered, so only news is read now.
    mine: seq[string] ## The ids of the messages the player sent in this run.
    unsent: seq[Unsent]
    question: Question
    resendAt: float
    reopenAt: float ## When to ask for the session again after a refusal.
    reopenDelay: float ## Doubles with each refusal, so a lasting one is not hammered.
    lines: seq[CogentLine]
    working*: bool ## The cogent has a message of ours it has not finished.
    activity*: string ## The tool the cogent is using now, in words, or "".
    approval*: string ## What the cogent waits for the player to allow, or "".
    approvalId: string
    active: seq[string] ## The requests the cogent is still working on.
    announced, toldSignedOut: bool
    components: string
      ## The guide to the components this client draws a view from, or "".
    checkView*: proc(view: JsonNode): string
      ## The game's: returns "" for a view it can draw, or what is wrong
      ## with it, which the view's writer is told so it can write it again.
    view*: JsonNode
      ## The view the cogent last showed in this conversation, or nil.
    goals*, tasks*: seq[JsonNode]
      ## Every goal and task the workspace listed, as the contract's Goal
      ## and Task records, newest first. `plan` picks this game's.
    viewNews*: bool
      ## The cogent has shown a view since this was last set to false. A
      ## view read back when the conversation opens is not news.
    boardRevision*: int
      ## One more with each change to `view`, `goals` or `tasks`.
    listing: array[2, string] ## The reads of the goals and of the tasks.
    viewing: string           ## The read of the current view.

proc clock(): float =
  float(getMonoTime().ticks) / 1_000_000_000

proc notice(cogent: Cogent, text: string) =
  cogent.lines.add CogentLine(kind: CogentNotice, text: text)

proc connectCogent*(clientId, guide: string,
    token = softmaxCredential(), server = softmaxServer(),
    workspaceId = "", scope = AideScope(),
    openId = newRequestId(), components = "", adopt = ""): Cogent =
  ## Starts connecting to the cogent of the account `token` belongs to.
  ## `clientId` names this frontend to the cogent, and `guide` tells it what
  ## the frontend is, what it shows and what it sends. The account's
  ## workspace is looked up unless `workspaceId` names it. `scope` is the
  ## coworld the conversation is about: the cogent keeps what it learns and
  ## builds for a coworld apart, and submits policies only within one.
  ## `openId` names the conversation: the same one opens the same session.
  ## `adopt` is the session of an earlier conversation to continue instead,
  ## as `sessions` lists it.
  ## `components` is the guide to what this frontend can draw in a view: with
  ## one, the cogent can show views here (`view`, `checkView`).
  Cogent(link: openAide(token, server, workspaceId), clientId: clientId,
    guide: guide, openId: openId, surfaceId: newRequestId(), scope: scope,
    components: components, adopt: adopt)

proc policies*(cogent: Cogent): seq[CogentPolicy] =
  ## Every policy the cogent has submitted, oldest first.
  if cogent != nil:
    result = cogent.policies

proc hold*(cogent: Cogent, policies: seq[CogentPolicy]) =
  ## Starts with policies the client kept from an earlier run, so the cogent
  ## finds what it submitted still held.
  cogent.policies = policies

proc status*(cogent: Cogent): string =
  ## Where the connection is, in words for the player.
  if cogent == nil:
    return "No cogent."
  if cogent.link.bound and cogent.sessionId.len == 0:
    return "Starting a conversation with your cogent."
  cogent.link.status

proc connected*(cogent: Cogent): bool =
  ## A message typed now can be sent now.
  cogent != nil and cogent.link.bound and cogent.sessionId.len > 0

proc close*(cogent: Cogent) =
  if cogent != nil:
    cogent.link.close()

proc takeLines*(cogent: Cogent): seq[CogentLine] =
  ## What there is to show since the last call, oldest first.
  if cogent == nil:
    return
  result = move cogent.lines
  cogent.lines = @[]

proc contentText(content: JsonNode): string =
  ## The text of a message's content, which is a string or a list of parts.
  if content == nil:
    return
  case content.kind
  of JString:
    result = content.getStr
  of JArray:
    for part in content:
      if part{"type"}.getStr == "text":
        if result.len > 0:
          result.add "\n"
        result.add part{"text"}.getStr
  else:
    discard
  result = result.strip()

proc showRecord(cogent: Cogent, record: JsonNode, earlier = false) =
  ## Adds one message record to what is shown, once. AIDE's bookkeeping
  ## records and tool results are not for the player. The player's own
  ## messages are on screen already, except the ones from an `earlier` run.
  let sequence = record{"sequence"}.getInt
  if sequence <= cogent.lastSequence:
    return
  cogent.lastSequence = sequence
  if record{"kind"}.getStr("message") != "message":
    return
  let
    role = record{"message", "role"}.getStr
    text = contentText(record{"message", "content"})
  if text.len == 0:
    return
  if role == "assistant":
    cogent.lines.add CogentLine(
      kind: if earlier: CogentSaid else: CogentSays, text: text)
  elif role == "user" and earlier and
      record{"request_id"}.getStr notin cogent.mine:
    cogent.lines.add CogentLine(kind: PlayerSaid, text: text)

proc showEarlier(cogent: Cogent, items: JsonNode) =
  ## Shows the conversation as an earlier run left it: the newest page of
  ## its history, which arrives newest first.
  var records = items.getElems
  records.sort(proc(a, b: JsonNode): int =
    cmp(a{"sequence"}.getInt, b{"sequence"}.getInt))
  for record in records:
    cogent.showRecord(record, earlier = true)

proc catchUp(cogent: Cogent) =
  ## Reads whatever the history holds past what is shown. Notifications are
  ## only hints, so this is what makes the transcript right.
  if not cogent.connected or cogent.restoring.len > 0:
    return
  if not cogent.restored:
    # The same open id as an earlier run opens the same session, so there
    # may be a conversation to show. A new session answers with nothing.
    cogent.restoring = cogent.link.chatHistory(cogent.sessionId, HistoryPage)
  else:
    discard cogent.link.chatHistory(cogent.sessionId, HistoryPage,
      afterSequence = cogent.lastSequence)

proc sendUnsent(cogent: Cogent) =
  ## Sends what the workspace has not accepted yet, each under its first id:
  ## AIDE answers a repeat with the original result, so nothing arrives twice.
  if not cogent.connected:
    return
  for message in cogent.unsent.mitems:
    if not message.inFlight:
      message.inFlight = true
      discard cogent.link.chatSend(cogent.sessionId, message.text,
        message.context, message.id)

proc settle(cogent: Cogent, id: string): bool =
  ## Forgets the message `id`: it was accepted or can never be.
  for index, message in cogent.unsent:
    if message.id == id:
      cogent.unsent.delete(index)
      return true

proc refused(cogent: Cogent, event: AideEvent) =
  case event.name
  of "chat.send":
    if event.error.kind in ["closed", "timeout", "starting", "unavailable"]:
      # The outcome is unknown or it was not delivered. Send it again.
      for message in cogent.unsent.mitems:
        if message.id == event.id:
          message.inFlight = false
      let wait = max(StartingRetrySeconds,
        event.error.retryAfterMs.float / 1000)
      cogent.resendAt = clock() + wait
      if event.error.kind == "starting":
        cogent.notice("Your cogent is waking up. Your message will be sent.")
    elif cogent.settle(event.id):
      cogent.working = cogent.unsent.len > 0
      cogent.notice("Your cogent did not take that: " & event.error.message)
  of "session.open":
    if event.error.kind != "closed" and cogent.sessionId.len == 0:
      # The connection is still bound and nothing else asks again, so
      # without this the client stays unable to send or show a message. A
      # workspace whose backend is reconnecting refuses for a moment.
      if cogent.reopenAt == 0 and event.error.kind != "timeout":
        cogent.notice("Could not start a conversation with your cogent: " &
          event.error.message & ". Trying again.")
      cogent.reopenDelay =
        if cogent.reopenDelay == 0: StartingRetrySeconds
        else: min(cogent.reopenDelay * 2, SlowestReopenSeconds)
      cogent.reopenAt = clock() + max(cogent.reopenDelay,
        event.error.retryAfterMs.float / 1000)
  of "chat.history":
    if event.id == cogent.restoring:
      # Asked again by the next thing that reads the history.
      cogent.restoring = ""
  of "clarification.response":
    cogent.notice("Your answer did not reach your cogent: " &
      event.error.message)
  else:
    discard

const BoardResources = ["goals", "tasks"]

proc register(cogent: Cogent) =
  ## Tells a backend that has just connected what this frontend is and what
  ## it can draw. It holds neither for a new connection.
  discard cogent.link.registerClientGuide(cogent.guide)
  if cogent.components.len > 0:
    discard cogent.link.call("surface.event", %*{"data": {
      "kind": "component_catalog", "surface_id": cogent.clientId,
      "guide": cogent.components}})

proc readBoard(cogent: Cogent) =
  ## Reads the plan of the coworld and the conversation's view. The read is
  ## also what makes the workspace send their later changes here.
  if cogent.sessionId.len == 0:
    return
  # Read whole. A goal or task belongs to a game, which the workspace names
  # by an id of its own, not by the upload a scope names, so a read
  # filtered by this client's scope would select nothing.
  for index, resource in BoardResources:
    cogent.listing[index] = cogent.link.call("state.list", %*{
      "resource": resource, "limit": 100})
  if cogent.components.len > 0:
    cogent.viewing = cogent.link.call("surface.event", %*{
      "scope": cogent.scope.toJson,
      "data": {"kind": "current_view", "session_id": cogent.sessionId}})

proc boardChanged(cogent: Cogent, data: JsonNode) =
  ## Applies one pushed change to a goal or a task: a whole record that
  ## replaces the one held, or the id of one that is gone.
  let index = BoardResources.find(data{"resource"}.getStr)
  if index < 0:
    return
  let
    item = data{"item"}
    id = if item != nil: item{"id"}.getStr else: data{"id"}.getStr
  var kept: seq[JsonNode]
  var replaced = false
  for held in (if index == 0: cogent.goals else: cogent.tasks):
    if held{"id"}.getStr != id:
      kept.add held
    elif data{"change"}.getStr == "upsert":
      # An older record that arrives late does not undo a newer one.
      kept.add (if item{"revision"}.getInt >= held{"revision"}.getInt: item
        else: held)
      replaced = true
  if data{"change"}.getStr == "upsert" and not replaced and item != nil:
    kept.add item
  if index == 0: cogent.goals = kept else: cogent.tasks = kept
  inc cogent.boardRevision

proc plan*(cogent: Cogent): tuple[goals, tasks: seq[JsonNode]] =
  ## The goals and tasks of the game this conversation is about. The game is
  ## the one whose plan holds something this conversation worked on, so the
  ## plan shows what the cogent does for the game from any conversation.
  ## Before this conversation has touched a plan, there is none to show.
  var game = ""
  for item in cogent.goals & cogent.tasks:
    for session in item{"session_ids"}.getElems:
      if session.getStr == cogent.sessionId and game.len == 0:
        game = item{"scope_id"}.getStr
  if game.len == 0:
    return
  for goal in cogent.goals:
    if goal{"scope_id"}.getStr == game:
      result.goals.add goal
  for task in cogent.tasks:
    if task{"scope_id"}.getStr == game:
      result.tasks.add task

proc showView(cogent: Cogent, event: AideEvent) =
  ## Takes a view the cogent asks this client to draw, or refuses it with
  ## what is wrong, which its writer is given to write it once more.
  let
    data = event.data{"data"}
    view = data{"view"}
    problem =
      if cogent.checkView == nil: "This client draws no views."
      elif data{"session_id"}.getStr != cogent.sessionId:
        "This client is not showing that conversation."
      else: cogent.checkView(view)
  if problem.len > 0:
    cogent.link.refuse(event.id, "unsupported", problem)
    return
  cogent.view = view
  cogent.viewNews = true
  inc cogent.boardRevision
  cogent.link.reply(event.id, %*{"data": {"shown": true}})

proc sessionChanged(cogent: Cogent, session: JsonNode) =
  ## Reads what the session's record says the cogent is working on and
  ## waiting for. The record is authoritative; notifications only hint.
  if session{"id"}.getStr != cogent.sessionId:
    return
  cogent.active.setLen(0)
  for id in session{"active_request_ids"}:
    cogent.active.add id.getStr
  cogent.approval = ""
  cogent.approvalId = ""
  for pending in session{"pending"}:
    if pending{"kind"}.getStr == "approval":
      cogent.approvalId = pending{"request_id"}.getStr
      cogent.approval = pending{"prompt"}.getStr
      let command = pending{"command"}.getStr
      if command.len > 0:
        cogent.approval.add " [" & command & "]"
      break

proc notified(cogent: Cogent, event: AideEvent) =
  let session = event.data{"session_id"}.getStr
  if session.len > 0 and session != cogent.sessionId:
    return
  case event.name
  of "state.changed":
    cogent.boardChanged(event.data)
    if event.data{"resource"}.getStr == "sessions" and
        event.data{"change"}.getStr == "upsert":
      cogent.sessionChanged(event.data{"item"})
  of "chat.message":
    let sequence = event.data{"sequence"}.getInt
    if sequence == cogent.lastSequence + 1:
      cogent.showRecord(event.data)
    elif sequence > cogent.lastSequence:
      cogent.catchUp()
  of "chat.finished":
    cogent.working = cogent.unsent.len > 0
    cogent.activity = ""
    if event.data{"status"}.getStr in ["failed", "interrupted"]:
      cogent.notice("Your cogent could not finish that: " &
        event.data{"error", "message"}.getStr("it stopped early."))
  of "chat.event":
    case event.data{"event", "kind"}.getStr
    of "finished":
      cogent.working = cogent.unsent.len > 0
      cogent.activity = ""
    of "tool.started":
      cogent.activity = "using " & event.data{"event", "name"}.getStr
    of "tool.completed", "text.interim":
      cogent.activity = ""
    else:
      discard
  of "aide.presence":
    # A backend that has just connected holds no guide for this connection.
    if event.data{"present"}.getBool:
      cogent.register()
      cogent.catchUp()
      cogent.readBoard()
  else:
    discard

proc held(cogent: Cogent, name: string): int =
  ## Where the policy `name` is held, or -1.
  for index, policy in cogent.policies:
    if policy.name == name:
      return index
  -1

proc submitted(cogent: Cogent, event: AideEvent) =
  ## Takes `policy.create`, `policy.update` and `policy.list`: this client
  ## holds the cogent's policies under their names and puts each to work.
  if cogent.deploy == nil:
    cogent.link.refuse(event.id, "unsupported", "This client takes no policies.")
    return
  if event.name == "policy.list":
    var items = newJArray()
    for policy in cogent.policies:
      items.add %*{"name": policy.name, "version": policy.version}
    cogent.link.reply(event.id, %*{"items": items})
    return
  let
    name = event.data{"name"}.getStr
    index = cogent.held(name)
  var policy = CogentPolicy(name: name, version: 1,
    text: event.data{"blob", "text"}.getStr)
  if event.name == "policy.create" and index >= 0:
    cogent.link.refuse(event.id, "conflict",
      "This client already holds a policy named " & name &
        ". Update it instead.")
    return
  if event.name == "policy.update":
    if index < 0:
      cogent.link.refuse(event.id, "not_found",
        "This client holds no policy named " & name & ". Create it first.")
      return
    policy.version = cogent.policies[index].version + 1
  let problem = cogent.deploy(policy)
  if problem.len > 0:
    # Not held: the cogent is told why, and what it holds is unchanged.
    cogent.link.reject(event.id, problem)
    cogent.notice("Your cogent sent a policy this game cannot run. It has " &
      "been told why: " & problem)
    return
  if index >= 0:
    cogent.policies[index] = policy
  else:
    cogent.policies.add policy
  cogent.link.reply(event.id, %*{"name": name, "version": policy.version})
  cogent.notice("Your cogent's policy " & name & " is now version " &
    $policy.version & ".")

proc opened(cogent: Cogent, sessionId: string) =
  ## Starts work in the conversation's session, once the connection has it.
  cogent.sessionId = sessionId
  if not cogent.announced:
    cogent.announced = true
    cogent.notice("Connected to your cogent.")
  cogent.catchUp()
  discard cogent.link.stateGet("sessions", cogent.sessionId)
  cogent.sendUnsent()
  # Opening it makes this connection a follower of it, so an action
  # reaches here. The same id returns the same session on a reconnect.
  discard cogent.link.call("session.open", %*{
    "scope": cogent.scope.toJson, "source": "surface",
    "client": {"id": cogent.clientId, "kind": "game"}}, cogent.surfaceId)
  cogent.readBoard()

proc sessions*(cogent: Cogent): seq[CogentSession] =
  ## The conversations `readSessions` found, newest first.
  if cogent != nil:
    result = cogent.sessions

proc sessionId*(cogent: Cogent): string =
  ## The session of the conversation shown, or "" before there is one.
  if cogent != nil:
    result = cogent.sessionId

proc readSessions*(cogent: Cogent) =
  ## Asks the workspace for the player's conversations about this coworld.
  ## `sessions` has them once it answers.
  if cogent != nil and cogent.link.bound:
    cogent.sessionsRead = cogent.link.stateList("sessions", cogent.scope)

proc listSessions*(cogent: Cogent, items: JsonNode) =
  ## Takes the workspace's list of sessions, and reads how each new one
  ## began. The surface sessions and the ones the cogent delegated work in
  ## are not conversations with the player.
  var listed: seq[CogentSession]
  for item in items:
    if item{"source"}.getStr("user") != "user" or
        item{"parent_session_id"}.getStr.len > 0 or
        listed.len == ListedSessions:
      continue
    var session = CogentSession(
      id: item{"id"}.getStr, startedAt: item{"started_at"}.getStr)
    for known in cogent.sessions:
      if known.id == session.id:
        session.opening = known.opening
    listed.add session
  listed.sort(proc(a, b: CogentSession): int = cmp(b.startedAt, a.startedAt))
  cogent.sessions = listed
  inc cogent.sessionsRevision
  cogent.openings.clear()
  for session in listed:
    if session.opening.len == 0 and cogent.link.bound:
      cogent.openings[cogent.link.chatHistory(session.id, OpeningPage,
        afterSequence = 0)] = session.id

proc showOpening*(cogent: Cogent, sessionId: string, items: JsonNode) =
  ## Keeps the player's first message of a listed conversation.
  for record in items:
    let text = contentText(record{"message", "content"})
    if record{"message", "role"}.getStr == "user" and text.len > 0:
      for session in cogent.sessions.mitems:
        if session.id == sessionId:
          session.opening = text
          inc cogent.sessionsRevision
      return

proc handle*(cogent: Cogent, event: AideEvent) =
  ## Applies one event from the link. `pump` calls it; tests call it directly.
  case event.kind
  of AideBound:
    cogent.register()
    if cogent.adopt.len > 0:
      cogent.opened(cogent.adopt)
    else:
      # The same id returns the same session, so a reconnect keeps the chat.
      cogent.opening = cogent.link.sessionOpen(cogent.openId, cogent.scope,
        cogent.clientId, "game")
  of AideLost:
    cogent.sessionId = ""
    cogent.restoring = ""
    cogent.sessionsRead = ""
    cogent.openings.clear()
    cogent.reopenAt = 0 # The next connection asks by itself.
    cogent.reopenDelay = 0
    for message in cogent.unsent.mitems:
      message.inFlight = false
  of AideResult:
    if event.id == cogent.opening:
      cogent.opened(event.data{"session", "id"}.getStr)
    elif event.id == cogent.sessionsRead:
      cogent.sessionsRead = ""
      cogent.listSessions(event.data{"items"})
    elif event.id in cogent.openings:
      var sessionId: string
      discard cogent.openings.pop(event.id, sessionId)
      cogent.showOpening(sessionId, event.data{"items"})
    elif event.id in cogent.listing:
      let items = event.data{"items"}.getElems
      if event.id == cogent.listing[0]: cogent.goals = items
      else: cogent.tasks = items
      inc cogent.boardRevision
    elif event.id == cogent.viewing:
      let current = event.data{"data", "current"}
      if current != nil and current.kind == JObject and
          cogent.checkView != nil and
          cogent.checkView(current{"view"}).len == 0:
        cogent.view = current["view"]
        inc cogent.boardRevision
    elif cogent.restoring.len > 0 and event.id == cogent.restoring:
      cogent.restoring = ""
      cogent.restored = true
      cogent.showEarlier(event.data{"items"})
      cogent.catchUp()
    elif event.name == "chat.history":
      for record in event.data{"items"}:
        cogent.showRecord(record)
    elif event.name == "state.get":
      cogent.sessionChanged(event.data{"item"})
    elif event.name == "chat.send":
      discard cogent.settle(event.id)
  of AideRefusal:
    cogent.refused(event)
  of AideNotification:
    cogent.notified(event)
  of AideRequest:
    if event.name == "clarification.request":
      # Taken now, answered by the player's next message.
      cogent.link.reply(event.id, %*{"accepted": true})
      cogent.question = Question(id: event.id, scope: event.data{"scope"})
      cogent.lines.add CogentLine(kind: CogentSays,
        text: event.data{"prompt"}.getStr)
    elif event.name in ["policy.create", "policy.update", "policy.list"]:
      cogent.submitted(event)
    elif event.name == "surface.act" and
        event.data{"data", "kind"}.getStr == "display_view":
      cogent.showView(event)
    elif event.name == "surface.act" and cogent.act != nil:
      # Applied to this connection only: AIDE never replays one.
      let answer = cogent.act(event.data{"data"})
      if answer == nil:
        cogent.link.refuse(event.id, "unsupported",
          "This client does not know that action.")
      else:
        cogent.link.reply(event.id, %*{"data": answer})
    else:
      cogent.link.refuse(event.id, "unsupported",
        "This client doesn't support " & event.name & ".")

proc pump*(cogent: Cogent) =
  ## Moves the connection along. Call it every frame; it never waits.
  if cogent == nil:
    return
  cogent.link.pump()
  for event in cogent.link.take():
    cogent.handle(event)
  if cogent.link.signedOut and not cogent.toldSignedOut:
    cogent.toldSignedOut = true
    cogent.notice(cogent.link.status)
  if cogent.resendAt > 0 and clock() >= cogent.resendAt:
    cogent.resendAt = 0
    cogent.sendUnsent()
  if cogent.reopenAt > 0 and clock() >= cogent.reopenAt:
    if cogent.sessionId.len > 0:
      cogent.reopenAt = 0
      cogent.reopenDelay = 0
    elif cogent.link.bound:
      # Kept nonzero until a session opens, so a refusal is told once.
      cogent.reopenAt = clock() + CallRetrySeconds
      cogent.opening = cogent.link.sessionOpen(cogent.openId, cogent.scope,
        cogent.clientId, "game")

proc say*(cogent: Cogent, text: string, context = newJObject()) =
  ## Sends one message from the player, or answers the question the cogent
  ## last asked. A message typed while the connection is down is kept and
  ## sent when it is back.
  if cogent == nil or text.strip().len == 0:
    return
  if cogent.question.id.len > 0 and cogent.connected:
    discard cogent.link.clarificationResponse(cogent.question.id, text,
      cogent.question.scope)
    cogent.question = Question()
    return
  cogent.unsent.add Unsent(id: newRequestId(), text: text, context: context)
  cogent.mine.add cogent.unsent[^1].id
  cogent.working = true
  cogent.sendUnsent()

proc report*(cogent: Cogent, data: JsonNode) =
  ## Tells the cogent that the client's own state changed, as one
  ## `surface.event` object. Sent only while connected: an observation of a
  ## connection the cogent cannot reach is of no use to it later.
  if cogent.connected:
    discard cogent.link.surfaceEvent(cogent.scope, data)

proc answerApproval*(cogent: Cogent, allow: bool): bool =
  ## Allows once, or denies, what the cogent waits for. False when it waits
  ## for nothing.
  if cogent == nil or cogent.approvalId.len == 0 or not cogent.connected:
    return false
  discard cogent.link.approve(cogent.sessionId, cogent.approvalId, allow)
  cogent.approval = ""
  cogent.approvalId = ""
  true

proc stop*(cogent: Cogent): bool =
  ## Asks the cogent to stop what it is working on. False when it is idle.
  if cogent == nil or cogent.active.len == 0 or not cogent.connected:
    return false
  for id in cogent.active:
    discard cogent.link.chatCancel(cogent.sessionId, id)
  true

## The player's cogent in Light vs Dark: the Softmax account, the connection,
## the conversation the side panel shows, and what the cogent may do here.
## It is a side channel: what is typed to the cogent and what it answers
## never enters the simulation, the room or the replay, and no other player
## sees it.
##
## The cogent can play: it submits a policy, a BASIC program like the game's
## own bots, and `cogentpilot` runs it on the player's seat. It can also
## fetch and show replays: see `cogentreplays`. The panel also shows its
## plan and a view it writes from this client's components: see
## `cogentviews`.
##
## The connection exists only in builds made with `-d:cogent`. In any other
## build these procs do nothing, so their callers need no conditions.

import std/[json, strutils]
import sim, cogentpilot, cogentviews

const
  CogentClientId* = "polyworld-lvd"
  MaxLines = 400
  Help = "/policy on and /policy off switch your cogent's policy. " &
    "/stop stops the cogent. /approve and /deny answer a request from it. " &
    "/new starts a fresh conversation. /opponents lists the league's " &
    "policies and /download with a number fetches one to play against."

type
  ChatLineKind* = enum
    LineYou
    LineCogent
    LineNotice

  ChatLine* = object
    kind*: ChatLineKind
    text*: string

  CogentChat* = object
    ## One of the player's conversations with the cogent.
    id*: string
    startedAt*: string ## When it began, as a UTC timestamp.
    opening*: string   ## The player's first message in it, or "".
    shown*: bool       ## It is the one the panel shows.

var
  transcript: seq[ChatLine]
  scriptedChats: seq[CogentChat]
  revision: int
  unread: bool
  viewing: bool
  scriptedView, scriptedPlan: JsonNode
    ## For tests that draw the panel with no connection.
  scriptedBoard: int
  scriptedNews: bool

proc addLine(kind: ChatLineKind, text: string, old = false) =
  ## Appends a line to the conversation and keeps it bounded. An `old` line
  ## is from an earlier run, so it is not news to the player.
  let clean = text.strip()
  if clean.len == 0:
    return
  transcript.add ChatLine(kind: kind, text: clean)
  if transcript.len > MaxLines:
    transcript = transcript[transcript.len - MaxLines .. ^1]
  if kind == LineCogent and not viewing and not old:
    unread = true
  inc revision

proc cogentTranscript*(): lent seq[ChatLine] =
  ## The conversation, oldest first.
  transcript

proc cogentRevision*(): int =
  ## Grows when the conversation changes, so a panel knows to re-measure.
  revision

proc cogentUnread*(): bool =
  ## The cogent said something the player has not seen.
  unread

proc viewCogentChat*(visible: bool) =
  ## The panel says whether the player can see the conversation.
  viewing = visible
  if visible:
    unread = false

when defined(cogent):
  import windy, jsony
  import polyworld/[cogents, softmaxaccounts]
  import cogentopponents, cogentreplays

  const
    AppName = "Polyworld LvD"
    PoliciesFile = "cogent_policies.json"
    # The Light vs Dark coworld on Softmax, by one upload of it, and its
    # league. The cogent knows the game behind the upload, so a later upload
    # continues what it learned; name a newer one here when there is reason.
    Coworld = "cow_df328753-1c28-4c60-a0ce-de4f490f0dd0"
    League = "league_c2fa3bf9-72bd-4b46-89a5-f88261136449"
    Guide = staticRead("cogentguide.md")
    Components = staticRead("cogentcomponents.md")

  type Saved = object
    off: bool
    policies: seq[CogentPolicy]

  var
    account: SoftmaxAccount
    cogent: Cogent
    held: seq[CogentPolicy]
      ## The policies kept while there is no connection to hold them.
    notices: seq[string]
    offline: bool
      ## The account and the conversation are scripted: connect to nothing.

  proc policies(): seq[CogentPolicy] =
    if cogent != nil: cogent.policies else: held

  proc save() =
    ## Keeps what the cogent submitted, and the player's switch, for the
    ## next run of the game.
    try:
      setConfig(AppName, PoliciesFile,
        Saved(off: pilotOff(), policies: policies()).toJson())
    except CatchableError:
      discard

  proc deploy(policy: CogentPolicy): string =
    ## Puts a submitted policy to work, or says why it cannot be.
    result = checkPolicy(policy.text)
    if result.len == 0:
      setPilot(policy.name, policy.text, policy.version)

  proc disconnect() =
    if cogent != nil:
      held = cogent.policies
      cogent.close()
      cogent = nil

  proc connect() =
    ## Opens the connection for the signed-in account, in place of any other.
    disconnect()
    if offline or not account.signedIn or not account.hasCogent:
      return
    cogent = connectCogent(CogentClientId, Guide, token = account.token,
      scope = AideScope(coworld: Coworld, league: League),
      openId = account.conversation, components = Components,
      adopt = account.session)
    cogent.checkView = checkView
    cogent.deploy = proc(policy: CogentPolicy): string =
      result = deploy(policy)
      if result.len == 0:
        # Held from here on: the store has it once this returns.
        notices.add ""
    cogent.act = proc(data: JsonNode): JsonNode =
      result = actOnReplays(data)
      if result == nil:
        result = actOnOpponents(data)
    cogent.hold(held)

proc cogentAvailable*(): bool =
  ## True in a build that can connect to a cogent.
  defined(cogent)

proc startCogent*(live = true) =
  ## Loads the account and the kept policies, and connects when a credential
  ## is there. `live = false` (capture runs) loads nothing and never connects.
  when defined(cogent):
    if account != nil:
      return
    account = newSoftmaxAccount(AppName, live)
    account.openBrowser = proc(url: string) = openUrl(url)
    offline = not live
    if not live:
      return
    var saved: Saved
    try:
      saved = getConfig(AppName, PoliciesFile).fromJson(Saved)
    except CatchableError:
      saved = Saved()
    # A policy from an earlier version of the game may no longer compile.
    for policy in saved.policies:
      if deploy(policy).len == 0:
        held.add policy
    if saved.off:
      discard switchPilot(false)
    startReplayLibrary(softmaxEndpoints().api)
    startOpponentLibrary(softmaxEndpoints().api, League)

proc scriptCogentChat*(lines: seq[ChatLine]) =
  ## For tests that draw the panel: a signed-in account that touches no disk
  ## and no network, with `lines` as its conversation.
  when defined(cogent):
    startCogent(live = false)
    account.accept("scripted-credential")
    discard account.takeChange()
    transcript = lines
    inc revision

proc pumpCogent*() =
  ## Moves the sign-in, the connection and replay downloads along. Called
  ## every frame, in menus and in matches.
  when defined(cogent):
    if account == nil:
      return
    account.pump()
    if account.takeChange():
      transcript.setLen(0)
      inc revision
      unread = false
      connect()
    cogent.pump()
    pumpReplays(account.token, account.player)
    pumpOpponents(account.token)
    for notice in takeOpponentNotices():
      addLine(LineNotice, notice)
    if cogent != nil:
      for line in cogent.takeLines():
        addLine(
          case line.kind
          of CogentSays, CogentSaid: LineCogent
          of PlayerSaid: LineYou
          of CogentNotice: LineNotice,
          line.text, old = line.kind in {CogentSaid, PlayerSaid})
    # An event that happens while the cogent is not connected is dropped.
    for event in takeReplayEvents():
      if cogent != nil:
        cogent.report(event)
    var changed = false
    for notice in notices:
      if notice.len == 0:
        changed = true
      else:
        addLine(LineNotice, notice)
    notices.setLen(0)
    if changed:
      save()

proc closeCogent*() =
  when defined(cogent):
    disconnect()

# The account, for the Softmax screen.

proc cogentSignedIn*(): bool =
  ## True when there is a credential to connect with.
  when defined(cogent):
    account != nil and account.signedIn

proc cogentSigningIn*(): bool =
  ## True while the browser sign-in is under way.
  when defined(cogent):
    account != nil and account.phase == AccountSigningIn

proc cogentAccountName*(): string =
  ## Who is signed in, once Softmax has said.
  when defined(cogent):
    if account != nil:
      result = account.name

proc startCogentSignIn*() =
  when defined(cogent):
    account.startSignIn()

proc cancelCogentSignIn*() =
  when defined(cogent):
    account.cancelSignIn()

proc cogentSignInUrl*(): string =
  ## The sign-in page, for a player whose browser did not open.
  when defined(cogent):
    result = account.signInUrl

proc signOutOfCogent*() =
  when defined(cogent):
    account.signOut()

proc cogentPanelRemembered*(): bool =
  ## True when the panel was open at the end of the last run.
  when defined(cogent):
    account != nil and account.store.panelOpen

proc rememberCogentPanel*(open: bool) =
  when defined(cogent):
    account.rememberPanel(open)

# The connection, for the panel.

proc cogentBoardRevision*(): int =
  ## Grows when the cogent's plan or its view changes.
  result = scriptedBoard
  when defined(cogent):
    if cogent != nil:
      result += cogent.boardRevision

proc cogentView*(): JsonNode =
  ## The view the cogent last showed in this conversation, or nil.
  result = scriptedView
  when defined(cogent):
    if cogent != nil and cogent.view != nil:
      result = cogent.view

proc takeCogentViewNews*(): bool =
  ## True once after the cogent shows a new view, so the panel can bring it
  ## to the front.
  result = scriptedNews
  scriptedNews = false
  when defined(cogent):
    if cogent != nil and cogent.viewNews:
      cogent.viewNews = false
      result = true

proc scriptCogentBoard*(view, plan: JsonNode) =
  ## For tests that draw the panel: the view and the plan to show.
  scriptedView = view
  scriptedPlan = plan
  scriptedNews = view != nil
  inc scriptedBoard

proc cogentConnected*(): bool =
  ## A message typed now can be sent now.
  when defined(cogent):
    cogent.connected

proc cogentStatus*(): string =
  ## Where the sign-in and the connection are, in words for the player.
  when defined(cogent):
    if account == nil:
      "No cogent."
    elif cogent == nil:
      account.status
    else:
      cogent.status
  else:
    "This build has no cogent. Build with -d:cogent."

proc cogentActivity*(): string =
  ## What the cogent is doing or waiting for, or "" when it is idle.
  when defined(cogent):
    if cogent == nil:
      return
    if cogent.approval.len > 0:
      "Cogent asks: " & cogent.approval & " (/approve or /deny)"
    elif cogent.working and cogent.activity.len > 0:
      "Cogent is " & cogent.activity
    elif cogent.working:
      "Cogent is working"
    else:
      ""

proc switchCogentPolicy*(on: bool): string =
  ## The player's `/policy on` and `/policy off`. Returns what to tell them.
  when defined(cogent):
    result = switchPilot(on)
    save()

proc newCogentChat*() =
  ## Leaves the conversation for a fresh one: the player's `/new` and the
  ## panel's button. The cogent keeps the old one, but the game no longer
  ## shows it.
  when defined(cogent):
    if account == nil or not account.signedIn:
      return
    transcript.setLen(0)
    account.newConversation()
    connect()
    addLine(LineNotice, "Started a fresh conversation.")

proc findCogentChats*() =
  ## Asks the cogent for the player's conversations about this game.
  ## `cogentChats` has them once it answers.
  when defined(cogent):
    cogent.readSessions()

proc cogentChats*(): seq[CogentChat] =
  ## The player's conversations with the cogent, newest first.
  if scriptedChats.len > 0:
    return scriptedChats
  when defined(cogent):
    for session in cogent.sessions:
      result.add CogentChat(id: session.id, startedAt: session.startedAt,
        opening: session.opening, shown: session.id == cogent.sessionId)

proc scriptCogentChats*(chats: seq[CogentChat]) =
  ## For tests that draw the panel: the conversations to list.
  scriptedChats = chats

proc openCogentChat*(id: string) =
  ## Goes back to one of `cogentChats`. Its messages are read back as they
  ## are after a restart.
  if scriptedChats.len > 0:
    for chat in scriptedChats.mitems:
      chat.shown = chat.id == id
    return
  when defined(cogent):
    if account == nil or not account.signedIn or
        (cogent != nil and cogent.sessionId == id):
      return
    transcript.setLen(0)
    inc revision
    account.continueConversation(id)
    connect()

proc sayToCogent*(text: string, context: JsonNode) =
  ## Sends what the player typed in the panel, or runs it as a command.
  when defined(cogent):
    let typed = text.strip()
    if typed.len == 0:
      return
    let words = strutils.splitWhitespace(typed.toLowerAscii())
    if words[0] == "/opponents" and account.signedIn:
      findOpponents()
      addLine(LineNotice, "Asking Softmax who is in the league.")
      return
    if words[0] == "/download" and account.signedIn:
      var number = 0
      try:
        number = words[^1].parseInt
      except ValueError:
        discard
      addLine(LineNotice, downloadListed(number))
      return
    if cogent == nil:
      # Signed out, or the account's cogent is still being found or made.
      addLine(LineNotice, account.status)
      return
    if typed.startsWith("/"):
      case typed.toLowerAscii()
      of "/help":
        addLine(LineNotice, Help)
      of "/policy on", "/policy off":
        addLine(LineNotice, switchCogentPolicy(typed.endsWith("on")))
      of "/stop":
        addLine(LineNotice,
          if cogent.stop(): "Asked your cogent to stop."
          else: "Your cogent is not working on anything.")
      of "/approve", "/deny":
        addLine(LineNotice,
          if not cogent.answerApproval(typed.toLowerAscii() == "/approve"):
            "Your cogent is not waiting for an answer."
          elif typed.toLowerAscii() == "/approve": "Allowed once."
          else: "Denied.")
      of "/new":
        newCogentChat()
      else:
        addLine(LineNotice, "Unknown command. " & Help)
      return
    addLine(LineYou, typed)
    cogent.say(typed, context)
    if not cogent.connected:
      addLine(LineNotice,
        cogent.status & " Your message will be sent when it connects.")

proc steerWithCogent*(game: Game, seat: int) =
  ## Keeps the cogent's policy running for the player's seat. Called every
  ## frame of a match.
  when defined(cogent):
    notices.add steer(game, seat)

proc cogentPolicyStatus*(): JsonNode =
  ## How the cogent's policy is doing, for the context of a message to it.
  pilotStatus()

proc cogentPlan*(): JsonNode =
  ## The cogent's goals and tasks for this game, and what it is doing now,
  ## as a view the panel draws.
  if scriptedPlan != nil:
    return scriptedPlan
  when defined(cogent):
    if cogent != nil:
      let plan = cogent.plan
      return planView(plan.goals, plan.tasks, cogentActivity())
  planView(@[], @[], "")

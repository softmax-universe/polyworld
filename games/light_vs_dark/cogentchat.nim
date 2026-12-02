## The player's cogent beside a Light vs Dark match. It is a side channel:
## what is typed to the cogent and what it answers never enters the
## simulation, the room or the replay, and no other player sees it.
##
## The cogent can also play: it submits a policy, a BASIC program like the
## game's own bots, and `cogentpilot` runs it on the player's seat.
##
## The connection exists only in builds made with `-d:cogent`. In any other
## build these procs do nothing, so their callers need no conditions.

import std/[json, strutils]
import sim, cogentpilot

when defined(cogent):
  import windy, jsony
  import polyworld/cogents

  const
    ClientId = "polyworld-lvd"
    AppName = "Polyworld LvD"
    PoliciesFile = "cogent_policies.json"
    # The Light vs Dark coworld on Softmax, by one upload of it, and its
    # league. The cogent knows the game behind the upload, so a later upload
    # continues what it learned; name a newer one here when there is reason.
    Coworld = "cow_df328753-1c28-4c60-a0ce-de4f490f0dd0"
    League = "league_c2fa3bf9-72bd-4b46-89a5-f88261136449"
    Guide = """
This client is polyworld-lvd: Light vs Dark, a real-time strategy game on the Polyworld engine, which your user is playing signed in to their Softmax account. It is the game of this coworld, running on the user's own machine.

## How the user talks to you here
During a match the user opens the game chat with Enter and types `/cogent <message>`. Each message is typed by the user. It is a side channel: other players and the game's bots never see it, and it is not recorded in the replay.

## What the client does with your messages
- It shows the text of each message you send in the user's own chat feed, tagged `Cogent`. Only the user sees it.
- The feed is narrow and shows the last five lines, so answer in one or two short sentences of plain text. Markdown, links and images are not rendered.
- It shows a reply when it is complete, not while it is written.
- A question you put to the user is shown to them, and their next `/cogent` message is its answer.
- It cannot show a view, act on a page or answer an approval: it refuses those requests as unsupported.

## Playing: this client takes a policy
You command the user's units by submitting a policy to this client (`policy_create`, then `policy_update` for a new version; `policy_list` shows what it holds). Nothing else moves a unit: a message cannot.
- A policy is one file of BASIC source, the same language and host functions as this coworld's players. Start from the coworld's `players/base.bas`, whose first comment block lists every value, query and command, and read the coworld's guide and `docs/scripting.md`.
- The client compiles it when you submit it. Source that does not compile is rejected with the compiler's message, which has the line and column, and what the client held before stays in force.
- The policy you submitted last is the one that runs. It commands the user's own player, in the match under way and in each later one, from the next frame on. The client keeps it across restarts of the game.
- It runs from its first line on every simulation tick, 24 a second, with a budget of 300,000 instructions and 400,000 work units a tick. Globals and arrays persist between ticks. Exceeding the budget, or any runtime error, stops the policy for the rest of the match, until you submit an update.
- You share the seat with the user, who is playing with the mouse at the same time. An order from the policy replaces a unit's current orders, the user's included. So command idle units (`obsIdle(i) = 1`) unless the user asks for more, and do what the user asked for rather than playing the whole game for them.
- The user can switch your policy off and on with `/cogent off` and `/cogent on`.
- It runs in local matches. In a networked match the client holds it but does not run it.

## What the client sends you
With each message, a context: `client`, and `light_vs_dark` with `in_match` and, in a match, `tick`, `seat` (the user's player index), `player` (their name), `players` (every player's name by index), `networked`, and `policy`: its `name`, `version` and `state` (`none`, `held`, `running`, `off` or `stopped`), the `error` that stopped it, how much of its budget the last tick used (`last_instructions`, `last_work`), and the last lines it printed with `PRINT` (`prints`). That is how you see what your policy is doing: nothing else reports it. The client sends nothing by itself and never writes a message for the user.
"""

  type Saved = object
    off: bool
    policies: seq[CogentPolicy]

  var
    cogent: Cogent
    notices: seq[string]

  proc save() =
    ## Keeps what the cogent submitted, and the player's switch, for the
    ## next run of the game.
    try:
      setConfig(AppName, PoliciesFile,
        Saved(off: pilotOff(), policies: cogent.policies).toJson())
    except CatchableError:
      discard

  proc deploy(policy: CogentPolicy): string =
    ## Puts a submitted policy to work, or says why it cannot be.
    result = checkPolicy(policy.text)
    if result.len == 0:
      setPilot(policy.name, policy.text, policy.version)

proc startCogent*() =
  ## Starts connecting with the credential `softmax login` saved.
  when defined(cogent):
    if cogent != nil:
      return
    cogent = connectCogent(ClientId, Guide,
      scope = AideScope(coworld: Coworld, league: League))
    cogent.deploy = proc(policy: CogentPolicy): string =
      result = deploy(policy)
      if result.len == 0:
        # Held from here on: the store has it once this returns.
        notices.add ""
    var saved: Saved
    try:
      saved = getConfig(AppName, PoliciesFile).fromJson(Saved)
    except CatchableError:
      saved = Saved()
    # A policy from an earlier version of the game may no longer compile.
    var kept: seq[CogentPolicy]
    for policy in saved.policies:
      if deploy(policy).len == 0:
        kept.add policy
    cogent.hold(kept)
    if saved.off:
      discard switchPilot(false)

proc pumpCogent*() =
  ## Moves the connection along. Called every frame, in menus and in matches.
  when defined(cogent):
    cogent.pump()

proc closeCogent*() =
  when defined(cogent):
    cogent.close()
    cogent = nil

proc sayToCogent*(text: string, context: JsonNode): string =
  ## Sends the player's message. Returns what to tell them when it cannot be
  ## delivered right now, or "".
  when defined(cogent):
    if cogent == nil:
      return "Not connected to a cogent."
    cogent.say(text, context)
    if not cogent.connected:
      return cogent.status & " Your message will be sent when it connects."
  else:
    "This build has no cogent. Build with -d:cogent."

proc steerWithCogent*(game: Game, seat: int) =
  ## Keeps the cogent's policy running for the player's seat. Called every
  ## frame of a match.
  when defined(cogent):
    notices.add steer(game, seat)

proc switchCogentPolicy*(on: bool): string =
  ## The player's `/cogent on` and `/cogent off`. Returns what to tell them.
  when defined(cogent):
    result = switchPilot(on)
    if cogent != nil:
      save()
  else:
    "This build has no cogent. Build with -d:cogent."

proc cogentPolicyStatus*(): JsonNode =
  ## How the cogent's policy is doing, for the context of a message to it.
  pilotStatus()

proc wrapped(text: string, width = 58, most = 8): seq[string] =
  ## Breaks a reply into feed lines: the feed shows one fitted line each.
  for paragraph in text.splitLines():
    var line = ""
    for word in strutils.splitWhitespace(paragraph):
      if line.len > 0 and line.len + 1 + word.len > width:
        result.add line
        line = ""
      if line.len > 0:
        line.add ' '
      line.add word
    if line.len > 0:
      result.add line
  if result.len > most:
    result.setLen(most)
    result[^1].add " ..."

proc takeCogentLines*(): seq[string] =
  ## What the cogent said, and what there is to say about the connection and
  ## its policy, since the last call, already broken into feed lines.
  when defined(cogent):
    for line in cogent.takeLines():
      result.add wrapped(line.text)
    var changed = false
    for notice in notices:
      if notice.len == 0:
        changed = true
      else:
        result.add wrapped(notice)
    notices.setLen(0)
    if changed and cogent != nil:
      save()

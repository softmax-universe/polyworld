## The player's cogent beside a Light vs Dark match. It is a side channel:
## what is typed to the cogent and what it answers never enters the
## simulation, the room or the replay, and no other player sees it.
##
## The connection exists only in builds made with `-d:cogent`. In any other
## build these procs do nothing, so their callers need no conditions.

import std/[json, strutils]

when defined(cogent):
  import polyworld/cogents

  const
    ClientId = "polyworld-lvd"
    Guide = """
This client is polyworld-lvd: Light vs Dark, a real-time strategy game on the Polyworld engine, which your user is playing signed in to their Softmax account.

## How the user talks to you here
During a match the user opens the game chat with Enter and types `/cogent <message>`. Each message is typed by the user. It is a side channel: other players and the game's bots never see it, and it is not recorded in the replay.

## What the client does with your messages
- It shows the text of each message you send in the user's own chat feed, tagged `Cogent`. Only the user sees it.
- The feed is narrow and shows the last five lines, so answer in one or two short sentences of plain text. Markdown, links and images are not rendered.
- It shows a reply when it is complete, not while it is written.
- A question you put to the user is shown to them, and their next `/cogent` message is its answer.
- It cannot take a policy, show a view, act on a page or answer an approval: it refuses those requests as unsupported.

## What the client sends you
With each message, a context: `client`, and `light_vs_dark` with `in_match` and, in a match, `tick`, `seat` (the user's player index), `player` (their name), `players` (every player's name by index) and `networked`. The client sends nothing by itself and never writes a message for the user.
"""

  var cogent: Cogent

proc startCogent*() =
  ## Starts connecting with the credential `softmax login` saved.
  when defined(cogent):
    if cogent == nil:
      cogent = connectCogent(ClientId, Guide)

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

proc wrapped(text: string, width = 58, most = 8): seq[string] =
  ## Breaks a reply into feed lines: the feed shows one fitted line each.
  for paragraph in text.splitLines():
    var line = ""
    for word in paragraph.splitWhitespace():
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
  ## What the cogent said, and what there is to say about the connection,
  ## since the last call, already broken into feed lines.
  when defined(cogent):
    for line in cogent.takeLines():
      result.add wrapped(line.text)

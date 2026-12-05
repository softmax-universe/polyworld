## A line typed to the player's cogent stays out of the match: no mailbox,
## no feed line of its own, nothing for the room or the replay.
import std/unicode
import polyworld/mailboxes
import ../[humancommunication, cogentchat, multiplayer, presets, sim]

var config = defaultConfig(2)
config.maxTicks = 100
config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
let game = newLocalMatch(config, ["", ""])
var state: HumanCommunication

proc typed(text: string) =
  ## Opens the prompt, types `text` and presses Enter.
  doAssert state.chatEnter(game, 0)
  for rune in text.runes:
    doAssert state.chatRune(rune)
  doAssert state.chatEnter(game, 0)

proc delivered(): int =
  for inbox in game.inboxes:
    result += inbox.count

typed("/cogent what should I build first?")
doAssert state.asides == @["what should I build first?"]
doAssert not state.typing and state.draft.len == 0
doAssert state.feed.len == 0 and delivered() == 0,
  "a cogent aside never becomes match chat"

# The command alone opens nothing and sends nothing.
typed("/cogent")
typed("  /cogent   ")
doAssert state.asides.len == 1 and delivered() == 0

# Ordinary chat, and words that only begin like the command, still go out.
typed("hello all")
typed("/cogentish plan")
doAssert state.asides.len == 1
doAssert state.feed.len == 2 and state.feed[1].text == "/cogentish plan"
doAssert delivered() > 0

# What the cogent says is shown to this player only.
let before = delivered()
state.addLocalLine("Cogent", "Farms first.")
doAssert state.feed[^1].localNotice and state.feed[^1].name == "Cogent"
doAssert delivered() == before

var aside: string
doAssert cogentAside("/cogent  attack now ", aside) and aside == "attack now"
doAssert not cogentAside("say /cogent hi", aside)

# A build without -d:cogent says so instead of dropping the message, and its
# frame hook leaves the match alone.
when not defined(cogent):
  doAssert sayToCogent("hi") == "This build has no cogent. Build with -d:cogent."
  doAssert switchCogentPolicy(true) ==
    "This build has no cogent. Build with -d:cogent."
  doAssert takeCogentLines().len == 0
  startCogent()
  pumpCogent()
  pumpCogent(game, 0)
  doAssert game.brains[0] == nil
  closeCogent()

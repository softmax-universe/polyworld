## League opponents: what each action answers, how a download walks from a
## listing to a file in the opponents folder, and what the player and the
## cogent are told. No window and no network.
import std/[json, os, strutils, tempfiles]
import ../[cogentopponents, cogentreplays]
when defined(cogent):
  import polyworld/softmaxaccounts

proc act(data: JsonNode): JsonNode =
  result = actOnOpponents(data)
  doAssert result != nil, "the action is one of this client's: " & $data

proc kinds(events: seq[JsonNode]): seq[string] =
  for event in events:
    result.add event["kind"].getStr

opponentFolder = createTempDir("lvd-opponents-", "")
try:
  doAssert actOnOpponents(%*{"kind": "replay.list"}) == nil
  doAssert actOnOpponents(%*{"kind": "opponent.unknown"}) == nil
  doAssert act(%*{"kind": "opponent.list"})["total"].getInt == 0
  doAssert listOpponents().len == 0

  when defined(cogent):
    const
      Mine = "11111111-1111-4111-8111-111111111111"
      Theirs = "22222222-2222-4222-8222-222222222222"
      Broken = "33333333-3333-4333-8333-333333333333"
      Base = staticRead("../players/base.bas")
    doAssert not act(%*{"kind": "opponent.find"})["ok"].getBool, "not started"
    startOpponentLibrary("", "league_test")
    proc last(): HttpStart = opponentRequests()[^1]
    proc answer(tag: string, status: int, body = "{}") =
      settleOpponent(HttpReply(tag: tag, status: status, body: body))

    # The league's entrants, for the cogent.
    doAssert act(%*{"kind": "opponent.find", "tag": "f"})["ok"].getBool
    pumpOpponents("credential")
    doAssert last().route.startsWith(
      "/v2/league-policy-memberships?league_id=league_test&active_only=true")
    answer("find:c:f", 200, $(%*[
      {"is_champion": true,
        "policy_version": {"id": Mine, "version": 3, "label": "rusher:v3",
          "policy": {"id": "p1", "name": "rusher"}},
        "player": {"id": "ply_1", "name": "Ada", "owner_name": "Ada L."}},
      {"is_champion": false,
        "policy_version": {"id": Theirs, "version": 1, "label": "turtle:v1",
          "policy": {"id": "p2", "name": "turtle"}},
        "player": {"id": "ply_2", "name": "Bo", "owner_name": nil}},
      {"policy_version": {"id": "../etc"}}]))
    var events = takeReplayEvents()
    doAssert events.kinds == @["opponent.found"]
    doAssert events[0]["tag"].getStr == "f" and events[0]["ok"].getBool
    doAssert events[0]["entrants"].len == 2
    doAssert events[0]["entrants"][0] == %*{"policy_version": Mine,
      "policy": "rusher", "version": 3, "label": "rusher:v3", "player": "Ada",
      "owner": "Ada L.", "champion": true, "downloaded": false}
    doAssert takeOpponentNotices().len == 0, "the player did not ask"

    # Bad requests are refused at once.
    doAssert not act(%*{"kind": "opponent.download"})["ok"].getBool
    doAssert not act(%*{"kind": "opponent.download",
      "policy_versions": ["../etc"]})["ok"].getBool

    # The account's own policy: a link from Softmax, then the file.
    let queued = act(%*{"kind": "opponent.download", "tag": "d",
      "policy_versions": [Mine, Theirs]})
    doAssert queued["queued"].len == 2
    pumpOpponents("credential")
    doAssert opponentRequests()[^2].route == "/v2/policy-files/" & Mine & "/download"
    doAssert last().route == "/v2/policy-files/" & Theirs & "/download"
    answer("link:" & Mine, 200, $(%*{"download_url": "https://files.example/a"}))
    doAssert last().route == "https://files.example/a"
    answer("file:" & Mine, 200, Base)
    events = takeReplayEvents()
    doAssert events.kinds == @["opponent.downloaded"]
    doAssert events[0]["ok"].getBool and events[0]["tag"].getStr == "d"
    doAssert events[0]["opponent"]["name"].getStr == "Ada: rusher v3"
    doAssert events[0]["opponent"]["playable"].getBool

    # Someone else's: refused to the owner route, asked again as staff, and
    # refused there too for an account that is not staff.
    answer("link:" & Theirs, 404)
    doAssert last().route == "/v2/policy-files/download?policy_ref=" & Theirs
    answer("staff:" & Theirs, 403)
    events = takeReplayEvents()
    doAssert events.kinds == @["opponent.downloaded", "opponent.downloads_finished"]
    doAssert not events[0]["ok"].getBool
    doAssert "only its own" in events[0]["error"].getStr
    doAssert events[1]["downloaded"].getInt == 1 and events[1]["failed"].getInt == 1

    # What is there is listed, offered to the menu, and not fetched twice.
    let listing = act(%*{"kind": "opponent.list"})
    doAssert listing["total"].getInt == 1
    doAssert listing["opponents"][0]["policy_version"].getStr == Mine
    doAssert listOpponents()[0].title == "Ada: rusher v3"
    doAssert listOpponents()[0].opponentSource == Base
    let again = act(%*{"kind": "opponent.download", "policy_versions": [Mine]})
    doAssert again["queued"].len == 0 and again["already_downloaded"].len == 1

    # A policy this build cannot run is kept and says why. One the client
    # never saw listed is named by asking Softmax.
    let revision = opponentRevision()
    discard act(%*{"kind": "opponent.download", "policy_versions": [Broken]})
    pumpOpponents("credential")
    doAssert last().route == "/stats/policy-versions/" & Broken
    answer("name:" & Broken, 200, $(%*{"name": "oops", "version": 2,
      "user": {"name": "Cy"}}))
    answer("link:" & Broken, 403)
    answer("staff:" & Broken, 200, $(%*{"download_url": "https://files.example/b"}))
    answer("file:" & Broken, 200, "PRINT 1 +\n")
    events = takeReplayEvents()
    doAssert events[0]["opponent"]["name"].getStr == "Cy: oops v2"
    doAssert not events[0]["opponent"]["playable"].getBool
    doAssert events[0]["opponent"]["problem"].getStr.len > 0
    doAssert opponentRevision() > revision

    # The player's own commands are answered in the panel.
    doAssert "/opponents" in downloadListed(9)
    findOpponents()
    pumpOpponents("credential")
    answer("find:p:", 200, $(%*[
      {"policy_version": {"id": Theirs, "version": 1,
        "policy": {"name": "turtle"}}, "player": {"name": "Bo"}}]))
    let notices = takeOpponentNotices()
    doAssert notices.len == 1 and "1. Bo: turtle v1" in notices[0]
    doAssert downloadListed(1) == "Downloading Bo: turtle v1."
    pumpOpponents("credential")
    answer("link:" & Theirs, 200, $(%*{"download_url": "https://files.example/c"}))
    answer("file:" & Theirs, 200, Base)
    doAssert "Downloaded Bo: turtle v1" in takeOpponentNotices()[0]
    discard takeReplayEvents()
  else:
    doAssert not act(%*{"kind": "opponent.find"})["ok"].getBool
    doAssert not act(%*{"kind": "opponent.download",
      "policy_versions": ["x"]})["ok"].getBool
finally:
  removeDir(opponentFolder)
  opponentFolder = ""
echo "PASS cogent opponents: listing, downloads and the player's commands"

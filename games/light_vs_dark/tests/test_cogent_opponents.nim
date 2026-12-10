## League opponents: what each action answers, how a download walks from a
## listing to a file in the opponents folder, and what the player and the
## cogent are told. And the policies the player's own cogent sends, which
## are stored in that folder beside them. No window and no network.
import std/[json, options, os, strutils, tempfiles]
import ../[cogentopponents, cogentreplays]
when defined(cogent):
  import polyworld/softmaxaccounts

proc act(data: JsonNode): JsonNode =
  result = actOnOpponents(data)
  doAssert result != nil, "the action is one of this client's: " & $data

proc kinds(events: seq[JsonNode]): seq[string] =
  for event in events:
    result.add event["kind"].getStr

proc refused(kind, name, source: string): bool =
  ## True when the cogent's policy is refused as `kind`.
  try:
    discard storeCogentPolicy(name, source)
  except PolicyProblem as problem:
    result = problem.kind == kind
    if not result:
      echo "refused as ", problem.kind, ": ", problem.msg

const
  Counter = "ticks = ticks + 1\n"
  Runaway = "while 1 = 1\nwend\n"
  Uuid = "11111111-1111-4111-8111-111111111111"

opponentFolder = createTempDir("lvd-opponents-", "")
try:
  doAssert actOnOpponents(%*{"kind": "replay_library"}) == nil
  doAssert actOnOpponents(%*{"kind": "opponent_unknown"}) == nil
  doAssert act(%*{"kind": "opponents"})["total"].getInt == 0
  doAssert listOpponents().len == 0

  # Source that does not compile is refused with where it went wrong.
  let problem = checkPolicy("index = \nwhile wend (")
  doAssert "line 1" in problem, problem
  doAssert checkPolicy("") == "The policy is empty."
  doAssert checkPolicy(Counter) == ""
  # A function the game does not have compiles, as an array read, and fails
  # only when it runs: the trial match finds it.
  let unknown = checkPolicy("mine = nearestGoldVein(12)\n")
  doAssert "stopped on tick 1 of a trial match" in unknown and
    "returned array" in unknown, unknown
  # The two checks are apart, because the cogent is told which one failed.
  doAssert compileProblem("index = \nwhile wend (") == problem
  doAssert compileProblem(Runaway) == "" and
    trialProblem(Runaway) == checkPolicy(Runaway) and
    "trial match" in trialProblem(Runaway)

  # A policy the cogent sends is stored where the setup of a match reads
  # its bot policies, under the name the player picks it by.
  var revision = opponentRevision()
  let first = storeCogentPolicy("rush", Counter)
  doAssert first.version == 1 and first.cogent
  doAssert first.title == "Cogent: rush v1"
  doAssert opponentRevision() > revision, "the menu reads the folder again"
  doAssert listOpponents().len == 1 and listOpponents()[0] == first
  doAssert listOpponents()[0].opponentSource == Counter
  doAssert listOpponents()[0].problem.len == 0, "the menu offers it"
  # A new version replaces it: one entry for each name.
  let second = storeCogentPolicy("rush", Counter & "fresh = 1\n")
  doAssert second.version == 2 and second.id == first.id
  doAssert listOpponents().len == 1
  doAssert listOpponents()[0].title == "Cogent: rush v2"
  doAssert cogentPolicy("rush").get.opponentSource == Counter & "fresh = 1\n"
  doAssert cogentPolicy("Rush").isNone
  # It is known again by its source, which is all a match is started with.
  doAssert cogentPolicyOf(Counter & "fresh = 1\n").get == second
  doAssert cogentPolicyOf(Counter).isNone, "the version before is gone"

  # One this build cannot run is refused, and what was stored stays.
  revision = opponentRevision()
  doAssert refused("invalid", "rush", "index = \nwhile wend (")
  doAssert refused("failed", "rush", "mine = nearestGoldVein(12)\n")
  doAssert refused("failed", "rush", Runaway)
  doAssert refused("invalid", "rush", "")
  # A room takes a seat's name from the policy's, so it is printable text.
  for name in ["", " ", "a\nb", "\x00", 'x'.repeat(65)]:
    doAssert refused("invalid", name, Counter), name
  doAssert refused("invalid", "", Counter)
  doAssert refused("invalid", 'x'.repeat(65), Counter)
  doAssert refused("invalid", "fresh", "index = \nwhile wend (")
  doAssert opponentRevision() == revision
  doAssert cogentPolicies() == @[second]
  doAssert cogentPolicy("rush").get.opponentSource == Counter & "fresh = 1\n"

  # A name is the cogent's to choose, and none of them leaves the folder or
  # shares a file with another: each file is named by the name's bytes.
  let names = ["../../escaped", "a/b\\c", "..", ".", "Rush", "rush ",
    "na\xc3\xafve \xe2\x98\x83", "con", 'x'.repeat(64), Uuid]
  for name in names:
    doAssert storeCogentPolicy(name, "note$ = \"" & $name.len & "\"\n" &
      Counter).version == 1, name
  doAssert cogentPolicies().len == names.len + 1
  for name in names:
    doAssert cogentPolicy(name).get.policy == name
  var files = 0
  for path in walkDirRec(opponentFolder):
    inc files
    doAssert path.parentDir == opponentFolder, path
    let file = path.extractFilename
    doAssert file.startsWith("cogent-") and
      file.allCharsInSet(Letters + Digits + {'-', '.'}), file
  doAssert files == 2 * (names.len + 1)
  doAssert not fileExists(opponentFolder.parentDir.parentDir / "escaped.bas")
  # A file that says it is the cogent's, under a name its own is not made
  # from, is not listed.
  writeFile(opponentFolder / "cogent-00.bas", Counter)
  writeFile(opponentFolder / "cogent-00.json", $(%*{"policy": "rush",
    "version": 9, "player": "Cogent"}))
  doAssert cogentPolicies().len == names.len + 1
  doAssert cogentPolicy("rush").get.version == 2

  # They are no league opponents: the opponents sensor lists none of them.
  doAssert act(%*{"kind": "opponents"}) ==
    %*{"ok": true, "opponents": [], "total": 0}

  # A patch replaces the one place each `old` occurs, in order.
  doAssert patched("a = 1\nb = 2\n", %*[{"old": "a = 1", "new": "a = 5"},
    {"old": "= 2", "new": "= a"}]) == "a = 5\nb = a\n"
  for edits in [%*[], %*{"old": "a", "new": "b"}, %*[{"old": "", "new": "b"}],
      %*[{"old": "a"}], %*[{"old": "nope", "new": ""}],
      %*[{"old": "=", "new": "<"}]]:
    doAssertRaises(ValueError):
      discard patched("a = 1\nb = 2\n", edits)

  when defined(cogent):
    const
      Mine = Uuid
      Theirs = "22222222-2222-4222-8222-222222222222"
      Broken = "33333333-3333-4333-8333-333333333333"
      Base = staticRead("../players/base.bas")
    doAssert not act(%*{"kind": "opponent_find"})["ok"].getBool, "not started"
    startOpponentLibrary("", "league_test")
    proc last(): HttpStart = opponentRequests()[^1]
    proc answer(tag: string, status: int, body = "{}") =
      settleOpponent(HttpReply(tag: tag, status: status, body: body))

    # The league's entrants, for the cogent.
    doAssert act(%*{"kind": "opponent_find", "tag": "f"})["ok"].getBool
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
    doAssert events.kinds == @["opponent_found"]
    doAssert events[0]["tag"].getStr == "f" and events[0]["ok"].getBool
    doAssert events[0]["entrants"].len == 2
    doAssert events[0]["entrants"][0] == %*{"policy_version": Mine,
      "policy": "rusher", "version": 3, "label": "rusher:v3", "player": "Ada",
      "owner": "Ada L.", "champion": true, "downloaded": false}
    doAssert takeOpponentNotices().len == 0, "the player did not ask"

    # Bad requests are refused at once.
    doAssert not act(%*{"kind": "opponent_download"})["ok"].getBool
    doAssert not act(%*{"kind": "opponent_download",
      "policy_versions": ["../etc"]})["ok"].getBool
    # A download cannot be aimed at a policy the cogent stored.
    doAssert not act(%*{"kind": "opponent_download", "force": true,
      "policy_versions": [cogentPolicy("rush").get.id]})["ok"].getBool

    # The account's own policy: a link from Softmax, then the file.
    let queued = act(%*{"kind": "opponent_download", "tag": "d",
      "policy_versions": [Mine, Theirs]})
    doAssert queued["queued"].len == 2
    pumpOpponents("credential")
    doAssert opponentRequests()[^2].route == "/v2/policy-files/" & Mine & "/download"
    doAssert last().route == "/v2/policy-files/" & Theirs & "/download"
    answer("link:" & Mine, 200, $(%*{"download_url": "https://files.example/a"}))
    doAssert last().route == "https://files.example/a"
    answer("file:" & Mine, 200, Base)
    events = takeReplayEvents()
    doAssert events.kinds == @["opponent_downloaded"]
    doAssert events[0]["ok"].getBool and events[0]["tag"].getStr == "d"
    doAssert events[0]["opponent"]["name"].getStr == "Ada: rusher v3"
    doAssert events[0]["opponent"]["playable"].getBool

    # Someone else's: refused to the owner route, asked again as staff, and
    # refused there too for an account that is not staff.
    answer("link:" & Theirs, 404)
    doAssert last().route == "/v2/policy-files/download?policy_ref=" & Theirs
    answer("staff:" & Theirs, 403)
    events = takeReplayEvents()
    doAssert events.kinds == @["opponent_downloaded", "opponent_downloads_finished"]
    doAssert not events[0]["ok"].getBool
    doAssert "only its own" in events[0]["error"].getStr
    doAssert events[1]["downloaded"].getInt == 1 and events[1]["failed"].getInt == 1

    # What is there is listed, offered to the menu, and not fetched twice.
    let listing = act(%*{"kind": "opponents"})
    doAssert listing["total"].getInt == 1
    doAssert listing["opponents"][0]["policy_version"].getStr == Mine
    doAssert listOpponents()[0].title == "Ada: rusher v3"
    doAssert listOpponents()[0].opponentSource == Base
    # The cogent's policy named as that policy version is another file.
    doAssert not listOpponents()[0].cogent
    doAssert cogentPolicy(Mine).get.opponentSource != Base
    doAssert cogentPolicies().len == names.len + 1
    let again = act(%*{"kind": "opponent_download", "policy_versions": [Mine]})
    doAssert again["queued"].len == 0 and again["already_downloaded"].len == 1

    # A policy this build cannot run is kept and says why. One the client
    # never saw listed is named by asking Softmax.
    revision = opponentRevision()
    discard act(%*{"kind": "opponent_download", "policy_versions": [Broken]})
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
    doAssert not act(%*{"kind": "opponent_find"})["ok"].getBool
    doAssert not act(%*{"kind": "opponent_download",
      "policy_versions": ["x"]})["ok"].getBool
finally:
  removeDir(opponentFolder)
  opponentFolder = ""
echo "PASS cogent opponents: the cogent's stored policies, listing, downloads and the player's commands"

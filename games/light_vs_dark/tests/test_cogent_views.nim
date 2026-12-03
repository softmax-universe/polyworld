## The views the Softmax panel draws: what `checkView` takes and refuses,
## and the plan built from the cogent's goals and tasks. No window.
import std/[json, strutils]
import ../cogentviews

let good = %*{"version": 1, "title": "Last match", "body": [
  {"type": "heading", "text": "What went wrong"},
  {"type": "text", "text": "You lost the east mine at 6:40.", "tone": "bad"},
  {"type": "list", "items": ["Scout earlier", "Wall the ramp"]},
  {"type": "checklist", "items": [{"text": "Opening", "state": "done"},
    {"text": "Second barracks"}]},
  {"type": "stats", "items": [{"label": "Gold per minute", "value": "412"}]},
  {"type": "table", "columns": ["Unit", "Built", "Lost"],
    "rows": [["Footman", "12", "9"], ["Archer", "6", "1"]]},
  {"type": "progress", "label": "Second barracks", "value": 0.6},
  {"type": "code", "text": "IF obsIdle(i) = 1 THEN cmdMine(i)"},
  {"type": "divider"},
  {"type": "button", "label": "Show me", "message": "Open that replay."}
]}
doAssert checkView(good) == "", checkView(good)

proc refused(body: JsonNode, word: string) =
  let problem = checkView(%*{"version": 1, "body": body})
  doAssert word in problem, problem

# The writer is told which node is wrong and why, so it can write it again.
doAssert "version" in checkView(%*{"body": []})
doAssert "body" in checkView(%*{"version": 1, "body": []})
refused(%*[{"type": "chart"}], "no component of type \"chart\"")
refused(%*[{"type": "heading", "text": "ok"}, {"type": "text"}], "Node 2")
refused(%*[{"type": "text", "text": "x", "tone": "loud"}], "tone")
refused(%*[{"type": "progress", "label": "x", "value": 60}], "0 to 1")
refused(%*[{"type": "table", "columns": ["a", "b"], "rows": [["1"]]}],
  "each column")
refused(%*[{"type": "table", "columns": ["a"], "rows": [[1]]}], "text")
refused(%*[{"type": "table", "columns": ["a", "b", "c", "d", "e"],
  "rows": [["1", "2", "3", "4", "5"]]}], "more than 4")
refused(%*[{"type": "button", "label": "Go"}], "message")
refused(%*[{"type": "checklist", "items": [{"text": "x", "state": "soon"}]}],
  "state")

# The plan is a view of the same components, so the same drawer shows it.
let plan = planView(
  @[%*{"id": "g1", "title": "Win the league", "status": "active",
      "description": "Reach the top three.", "end_state": "Rank 3 or better.",
      "summary": "Rank 7 now."},
    %*{"id": "g2", "title": "Learn the map", "status": "completed"},
    %*{"id": "g3", "title": "Dropped idea", "status": "abandoned"}],
  @[%*{"id": "t1", "goal_id": "g1", "title": "Fix the opening",
      "status": "in_progress", "priority": "high"},
    %*{"id": "t2", "goal_id": "g1", "title": "Scout earlier",
      "status": "pending", "waiting_on": "the next round"},
    %*{"id": "t3", "goal_id": "g1", "title": "Old try", "status": "completed",
      "outcome": "failed", "summary": "Lost to rushes."},
    %*{"id": "t4", "goal_id": nil, "title": "Tidy notes",
      "status": "completed", "outcome": "succeeded"},
    %*{"id": "t5", "goal_id": "g1", "title": "Gone", "status": "abandoned"}],
  "Cogent is using bash")
doAssert checkView(plan) == "", checkView(plan)
let drawn = $plan
doAssert "Cogent is using bash" in drawn
doAssert "Fix the opening (urgent)" in drawn
doAssert "Waiting for the next round" in drawn
doAssert "Lost to rushes." in drawn and "\"state\":\"failed\"" in drawn
doAssert "Other work" in drawn and "Tidy notes" in drawn
doAssert "Learn the map (reached)" in drawn
doAssert "Dropped idea" notin drawn and "Gone" notin drawn

let empty = planView(@[], @[], "")
doAssert checkView(empty) == "" and "no plan" in $empty
echo "PASS cogent views: components, refusals and the plan"

## The documents the Softmax panel draws beside the chat: a view the cogent
## writes from this client's components, and the cogent's to-do list, which
## is built here as a view of the same components so one drawer shows both.
##
## A view is `{"version": 1, "title": "...", "body": [nodes]}`. Each node is
## an object whose `type` names a component. `cogentcomponents.md` is the
## guide the cogent's view writer is given, and `checkView` holds a view to
## it. This module draws nothing: `cogentpanels` does.

import std/[json, strutils]

const
  MaxNodes* = 80
  MaxText = 4000
  MaxItems = 40
  MaxColumns* = 4
  MaxRows = 40
  MaxGifs* = 4
  MaxGifData = 1_400_000
    ## Characters of base64. A view travels in one frame of at most 1 MiB, so
    ## a GIF given as data is about 700 KiB at the most.
  MaxAddress = 2000
  Tones* = ["normal", "muted", "good", "bad"]
  ItemStates* = ["todo", "doing", "done", "failed"]

proc text(node: JsonNode, key: string, problem: var string,
    needed = true, limit = MaxText): string =
  ## Reads one text field of a node, noting what is wrong with it.
  let value = node{key}
  if value == nil or value.kind == JNull:
    if needed and problem.len == 0:
      problem = "`" & key & "` is missing"
    return
  if value.kind != JString:
    if problem.len == 0:
      problem = "`" & key & "` must be text"
    return
  result = value.getStr
  if result.len > limit and problem.len == 0:
    problem = "`" & key & "` is longer than " & $limit & " characters"
  if needed and result.strip().len == 0 and problem.len == 0:
    problem = "`" & key & "` is empty"

proc items(node: JsonNode, key: string, problem: var string,
    limit = MaxItems): seq[JsonNode] =
  ## Reads one list field of a node, noting what is wrong with it.
  let value = node{key}
  if value == nil or value.kind != JArray or value.len == 0:
    if problem.len == 0:
      problem = "`" & key & "` must be a list with at least one entry"
    return
  if value.len > limit and problem.len == 0:
    problem = "`" & key & "` has more than " & $limit & " entries"
  value.getElems

proc checkNode(node: JsonNode): string =
  ## What is wrong with one node, or "".
  if node == nil or node.kind != JObject:
    return "it is not an object"
  let kind = node{"type"}.getStr
  case kind
  of "heading", "code":
    discard node.text("text", result)
  of "text":
    discard node.text("text", result)
    let tone = node.text("tone", result, needed = false)
    if result.len == 0 and tone.len > 0 and tone notin Tones:
      result = "`tone` must be one of " & Tones.join(", ")
  of "list":
    for item in node.items("items", result):
      if item.kind != JString and result.len == 0:
        result = "each entry of `items` must be text"
  of "checklist":
    for item in node.items("items", result):
      if item.kind != JObject:
        if result.len == 0:
          result = "each entry of `items` must be an object"
        continue
      discard item.text("text", result)
      let state = item.text("state", result, needed = false)
      if result.len == 0 and state.len > 0 and state notin ItemStates:
        result = "an item's `state` must be one of " & ItemStates.join(", ")
  of "stats":
    for item in node.items("items", result):
      if item.kind != JObject:
        if result.len == 0:
          result = "each entry of `items` must be an object"
        continue
      discard item.text("label", result, limit = 60)
      discard item.text("value", result, limit = 60)
  of "table":
    let columns = node.items("columns", result, MaxColumns)
    for column in columns:
      if column.kind != JString and result.len == 0:
        result = "each entry of `columns` must be text"
    for row in node.items("rows", result, MaxRows):
      if result.len == 0 and
          (row.kind != JArray or row.len != columns.len):
        result = "each row must be a list with one entry for each column"
      if row.kind == JArray:
        for cell in row:
          if cell.kind != JString and result.len == 0:
            result = "each cell must be text: write a number as text"
  of "progress":
    discard node.text("label", result, limit = 80)
    let value = node{"value"}
    if result.len == 0 and (value == nil or value.kind notin {JInt, JFloat} or
        value.getFloat < 0 or value.getFloat > 1):
      result = "`value` must be a number from 0 to 1"
  of "button":
    discard node.text("label", result, limit = 40)
    discard node.text("message", result, limit = 500)
  of "gif":
    let
      url = node.text("url", result, needed = false, limit = MaxAddress)
      data = node.text("data", result, needed = false, limit = MaxGifData)
    discard node.text("caption", result, needed = false, limit = 200)
    if result.len == 0:
      if (url.len > 0) == (data.len > 0):
        result = "give `url` or `data`, and not both"
      elif url.len > 0 and (not url.startsWith("https://") or
          url.contains(Whitespace)):
        result = "`url` must be an https address"
  of "divider":
    discard
  else:
    result = "this client has no component of type " & escapeJson(kind)

proc checkView*(view: JsonNode): string =
  ## Returns "" for a view this client can draw, or what is wrong with it,
  ## worded for the view's writer.
  if view == nil or view.kind != JObject or view{"version"}.getInt != 1:
    return "A view is one object with \"version\": 1."
  let title = view{"title"}
  if title != nil and title.kind notin {JString, JNull}:
    return "`title` must be text."
  let body = view{"body"}
  if body == nil or body.kind != JArray or body.len == 0:
    return "`body` must be a list with at least one node."
  if body.len > MaxNodes:
    return "`body` has more than " & $MaxNodes & " nodes."
  var gifs = 0
  for index, node in body.getElems:
    let problem = checkNode(node)
    if problem.len > 0:
      return "Node " & $(index + 1) & " of `body`: " & problem & "."
    if node{"type"}.getStr == "gif":
      inc gifs
  if gifs > MaxGifs:
    return "A view shows at most " & $MaxGifs & " GIFs."

proc heading(body: JsonNode, text: string) =
  body.add %*{"type": "heading", "text": text}

proc muted(body: JsonNode, text: string) =
  if text.strip().len > 0:
    body.add %*{"type": "text", "text": text, "tone": "muted"}

proc checklist(todos: seq[JsonNode]): JsonNode =
  ## The to-dos as a checklist, each with its note under it.
  var entries = newJArray()
  for todo in todos:
    var text = todo{"text"}.getStr
    if todo{"note"}.getStr.len > 0:
      text.add "\n" & todo["note"].getStr
    entries.add %*{"text": text, "state": todo{"state"}.getStr("todo")}
  %*{"type": "checklist", "items": entries}

proc planView*(todos: JsonNode, activity: string): JsonNode =
  ## The cogent's to-do list as a view: what it is doing now, what is left,
  ## then what is finished. `todos` is the list as `cogenttodos` gives it.
  var doing, open, closed: seq[JsonNode]
  for todo in todos{"todos"}:
    case todo{"state"}.getStr
    of "doing": doing.add todo
    of "done", "failed": closed.add todo
    else: open.add todo
  var body = newJArray()
  body.heading "Now"
  if activity.len > 0:
    body.add %*{"type": "text", "text": activity}
  if doing.len > 0:
    body.add checklist(doing)
  elif activity.len == 0:
    body.muted "Your cogent is not working on anything right now."
  if open.len > 0:
    body.add %*{"type": "divider"}
    body.heading "To do"
    body.add checklist(open)
  if closed.len > 0:
    body.add %*{"type": "divider"}
    body.heading "Finished"
    body.add checklist(closed)
  if doing.len + open.len + closed.len == 0:
    body.muted "It has no to-do list for this game yet. Ask it for " &
      "something that takes more than one step and its to-dos appear here."
  %*{"version": 1, "title": "Plan", "body": body}

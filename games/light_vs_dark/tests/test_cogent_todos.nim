## The cogent's to-do list: what each change takes, refuses and returns,
## and that the list is the same one after a restart. No window, no network.
import std/[json, strutils]
import ../cogenttodos

proc refused(change: proc(args: JsonNode): JsonNode, args: JsonNode,
    kind, word: string) =
  try:
    discard change(args)
    doAssert false, "taken: " & $args
  except TodoError as problem:
    doAssert problem.kind == kind and word in problem.msg, problem.msg

loadTodos("")
doAssert todosJson() == %*{"todos": []}

# A new to-do gets the next id, and the state `todo` unless one is given.
let first = createTodo(%*{"text": " Fix the opening "})
doAssert first == %*{"id": 1, "text": "Fix the opening", "state": "todo"}
doAssert createTodo(%*{"text": "Scout earlier", "state": "doing",
  "note": "from 2:00"})["id"].getInt == 2
refused(createTodo, %*{}, "invalid", "`text` is missing")
refused(createTodo, %*{"text": "  "}, "invalid", "empty")
refused(createTodo, %*{"text": "x", "state": "soon"}, "invalid", "state")
refused(createTodo, %*{"text": 'x'.repeat(501)}, "invalid", "longer")

# A change keeps what it does not name.
let changed = updateTodo(%*{"id": 1, "note": "Waiting for a match"})
doAssert changed["text"].getStr == "Fix the opening"
doAssert changed["state"].getStr == "todo"
doAssert changed["note"].getStr == "Waiting for a match"
doAssert updateTodo(%*{"id": 1, "state": "doing", "note": ""}) ==
  %*{"id": 1, "text": "Fix the opening", "state": "doing"}
refused(updateTodo, %*{"id": 9, "text": "x"}, "not_found", "no to-do 9")
refused(updateTodo, %*{"id": "1"}, "invalid", "`id`")
refused(updateTodo, %*{"id": 1, "text": ""}, "invalid", "empty")

doAssert finishTodo(%*{"id": 2})["state"].getStr == "done"
refused(finishTodo, %*{"id": 9}, "not_found", "no to-do 9")

# The list is kept, and a removed id is not given out again.
let before = todosRevision()
doAssert removeTodo(%*{"id": 2}) == %*{}
doAssert todosRevision() > before
refused(removeTodo, %*{"id": 2}, "not_found", "no to-do 2")
let kept = keptTodos()
loadTodos(kept)
doAssert todosJson() == %*{"todos": [
  {"id": 1, "text": "Fix the opening", "state": "doing"}]}
doAssert createTodo(%*{"text": "Next"})["id"].getInt == 3

# The list has a most, and text that is no list is the empty one.
loadTodos("")
for index in 1 .. MaxTodos:
  discard createTodo(%*{"text": "Item " & $index})
refused(createTodo, %*{"text": "One more"}, "invalid", "Remove some")
loadTodos("not json")
doAssert todosJson()["todos"].len == 0
echo "PASS cogent to-dos: create, change, finish, remove and keep"

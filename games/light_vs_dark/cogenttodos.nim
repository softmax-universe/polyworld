## The cogent's to-do list for this game, which the Softmax panel shows under
## its Plan tab. The game holds the list: the cogent adds to it, changes it
## and marks it done with the actuators `cogentchat` registers, and reads it
## back with a sensor. Nothing here knows about the connection, and nothing
## is drawn here: `cogentviews.planView` turns the list into a view.

import std/[json, strutils]

const
  MaxTodos* = 100
  MaxTodoText = 500
  TodoStates* = ["todo", "doing", "done", "failed"]

type
  Todo* = object
    id*: int
    text*: string
    state*: string ## One of `TodoStates`.
    note*: string  ## What it waits for, or how it went. May be "".

  TodoError* = object of CatchableError
    ## Why a change was refused. `msg` is for the cogent to read.
    kind*: string ## `invalid` or `not_found`, as AIDE names them.

  Kept = object
    next: int
    todos: seq[Todo]

var
  todos: seq[Todo] ## In the order they were made.
  nextId = 1
  revision: int

proc refuse(kind, problem: string) {.noreturn.} =
  var error = newException(TodoError, problem)
  error.kind = kind
  raise error

proc text(args: JsonNode, key: string, needed: bool): string =
  ## Reads one text argument, or refuses the change.
  let value = args{key}
  if value == nil or value.kind == JNull:
    if needed:
      refuse("invalid", "`" & key & "` is missing.")
    return
  if value.kind != JString:
    refuse("invalid", "`" & key & "` must be text.")
  result = value.getStr.strip()
  if result.len > MaxTodoText:
    refuse("invalid", "`" & key & "` is longer than " & $MaxTodoText &
      " characters.")
  if needed and result.len == 0:
    refuse("invalid", "`" & key & "` is empty.")

proc state(args: JsonNode, default: string): string =
  result = args.text("state", needed = false)
  if result.len == 0:
    result = default
  if result notin TodoStates:
    refuse("invalid", "`state` must be one of " & TodoStates.join(", ") & ".")

proc find(args: JsonNode): int =
  ## Where the to-do an argument names is, or refuses the change.
  let id = args{"id"}
  if id == nil or id.kind != JInt:
    refuse("invalid", "`id` must be the number of a to-do, as `todos` " &
      "gives it.")
  for index, todo in todos:
    if todo.id == id.getInt:
      return index
  refuse("not_found", "There is no to-do " & $id.getInt & ".")

proc toJson(todo: Todo): JsonNode =
  result = %*{"id": todo.id, "text": todo.text, "state": todo.state}
  if todo.note.len > 0:
    result["note"] = %todo.note

proc todosJson*(): JsonNode =
  ## The whole list, oldest first, as the cogent reads it.
  let listed = newJArray()
  for todo in todos:
    listed.add todo.toJson()
  %*{"todos": listed}

proc todosRevision*(): int =
  ## Grows with each change to the list.
  revision

proc createTodo*(args: JsonNode): JsonNode =
  ## Adds a to-do at the end of the list and returns it.
  if todos.len >= MaxTodos:
    refuse("invalid", "The list holds " & $MaxTodos & " to-dos, the most " &
      "it can. Remove some first.")
  let todo = Todo(id: nextId, text: args.text("text", needed = true),
    state: args.state("todo"), note: args.text("note", needed = false))
  inc nextId
  todos.add todo
  inc revision
  todo.toJson()

proc updateTodo*(args: JsonNode): JsonNode =
  ## Changes the text, the state or the note of one to-do and returns it.
  ## What the arguments leave out stays as it is.
  let index = args.find()
  var todo = todos[index]
  if args{"text"} != nil:
    todo.text = args.text("text", needed = true)
  todo.state = args.state(todo.state)
  if args{"note"} != nil:
    todo.note = args.text("note", needed = false)
  todos[index] = todo
  inc revision
  todo.toJson()

proc finishTodo*(args: JsonNode): JsonNode =
  ## Marks one to-do done and returns it.
  let index = args.find()
  todos[index].state = "done"
  inc revision
  todos[index].toJson()

proc removeTodo*(args: JsonNode): JsonNode =
  ## Takes one to-do off the list.
  todos.delete(args.find())
  inc revision
  %*{}

proc keptTodos*(): string =
  ## The list as the game keeps it between runs.
  $(%*Kept(next: nextId, todos: todos))

proc loadTodos*(kept: string) =
  ## Starts with the list an earlier run kept. Text that is not one is the
  ## empty list.
  todos.setLen(0)
  nextId = 1
  inc revision
  try:
    let saved = parseJson(kept).to(Kept)
    for todo in saved.todos:
      if todo.state in TodoStates and todos.len < MaxTodos:
        todos.add todo
        nextId = max(nextId, todo.id + 1)
    nextId = max(nextId, saved.next)
  except CatchableError:
    discard

## Shared policy capabilities; game builders add only their game-specific API.
import std/[json, strutils, unicode]
import bassy, annotations, mailboxes
when defined(coworld):
  import coworld

proc initPolicyHost*(slot = -1): Host =
  ## Schema hosts omit the seat. Hosts without an output destination stay usable.
  result = initHost()
  when defined(coworld):
    result.addAnnotationFunctions(playerAnnotations(slot))
  else:
    result.addAnnotationFunctions()

proc pullMailboxString*(runtime: var Runtime, inbox: Mailbox): Value =
  ## Copy before popping so a BASIC string limit leaves the message unread.
  if inbox.count == 0:
    result = runtime.putString("")
  else:
    result = runtime.putString(inbox.messages[inbox.first])
  discard inbox.pop()

## State by name
##
## A BASIC policy keeps what it knows in global scalars and arrays, and the
## VM lists and reads them by name, which is how a host shows what a policy
## knows. Replacing a running policy without losing them is bassy's `carryState`.
## See docs/cogents.md.

proc asText*(bytes: string): string =
  ## A BASIC string is bytes. One that is not UTF-8 reads with a `?` for
  ## each byte outside ASCII, so a reading is always text.
  result = bytes
  if validateUtf8(bytes) >= 0:
    for letter in result.mitems:
      if letter >= '\x80':
        letter = '?'

proc readGlobals*(runtime: Runtime, names: seq[string] = @[],
    most = 64, mostInAll = 4096): JsonNode =
  ## What the program holds in `runtime`: `globals`, its scalars by
  ## name, and `arrays`, each array's first `most` elements by name. An
  ## integer reads as an integer, a fixed-point number as a number and a
  ## string, under its name with the `$`, as a string. One that
  ## is not UTF-8 reads as `asText` gives it.
  ##
  ## With `names`, only those, and the ones the program does not have are
  ## listed in `unknown`. An array cut short is listed in `cut` with its
  ## full length. Past `mostInAll` values the rest of the names are listed
  ## in `omitted`, to be asked for by name.
  proc number(value: Value): JsonNode =
    if value.kind == FixedValue: %value.asFixed.toFloat64
    else: %value.asInt
  let
    globals = newJObject()
    arrays = newJObject()
    cut = newJObject()
    unknown = newJArray()
    omitted = newJArray()
  var
    wanted: seq[string]
    count = 0
  if names.len > 0:
    for name in names:
      if name.toLowerAscii notin wanted:
        wanted.add name.toLowerAscii
  else:
    for name in runtime.program.globalNames:
      wanted.add name.toLowerAscii
    for name in runtime.program.arrayNames:
      if name.toLowerAscii notin wanted:
        wanted.add name.toLowerAscii
  for name in wanted:
    let text = name.endsWith("$")
    var found = false
    try:
      let value =
        if text: %runtime.getStringGlobal(name).asText
        else: number(runtime.getGlobalValue(name))
      found = true
      if count < mostInAll:
        globals[name] = value
        inc count
      else:
        omitted.add %name
    except BasicError:
      discard # Not a scalar.
    try:
      let
        length = int(runtime.arrayLength(name))
        shown = min(length, max(most, 0))
        items = newJArray()
      if count + shown > mostInAll:
        found = true
        omitted.add %name
        continue
      if text:
        for index in 0 ..< shown:
          items.add %runtime.getStringArray(name, int32(index)).asText
      else:
        let view = runtime.arrayView(name)
        for index in 0 ..< shown:
          items.add number(view[index])
      found = true
      arrays[name] = items
      count += shown
      if shown < length:
        cut[name] = %length
    except BasicError:
      discard # Not an array.
    if not found and names.len > 0:
      unknown.add %name
  result = %*{"globals": globals, "arrays": arrays}
  if cut.len > 0:
    result["cut"] = cut
  if omitted.len > 0:
    result["omitted"] = omitted
  if unknown.len > 0:
    result["unknown"] = unknown

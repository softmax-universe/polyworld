## Non-LLM games expose exactly the same optional policy capabilities.
import std/json
import bassy
import polyworld/policyhosts
import ../games/heartleaf/bots as heartleafBots
import ../games/cac/core/bots as cacBots

for host in [heartleafBots.buildVillagerHost(0), cacBots.botSchema()]:
  let program = compile("""
status = ANNOTATE(123, "intent", "test", "{}")
message$ = ANNOTATE_ERROR$()
after = 42
""", host)
  var runtime = initRuntime(program, host)
  discard runtime.run()
  doAssert runtime.getGlobal("status") == 1
  doAssert runtime.getGlobal("after") == 42
  doAssert runtime.getString(runtime.getGlobalValue("message$")) ==
    "No annotation destination"
echo "Heartleaf and CaC expose the shared annotation API without an LLM client"

block:
  # What a program holds is read back the same for every game's host.
  let
    host = heartleafBots.buildVillagerHost(0)
    program = compile("""
dim memo(4)
memo(2) = 5
Ticks = 3
ratio = 0.5
note$ = "first"
odd$ = chr$(255)
""", host)
  var runtime = initRuntime(program, host)
  discard runtime.run()
  let all = readGlobals(runtime)
  doAssert all["globals"] == %*{"ticks": 3, "ratio": 0.5, "note$": "first",
    "odd$": "?"}, $all
  doAssert all["arrays"] == %*{"memo": [0, 0, 5, 0, 0]}, $all
  doAssert not all.hasKey("cut") and not all.hasKey("omitted")
  let some = readGlobals(runtime, @["TICKS", "memo", "nope"], most = 3)
  doAssert some["globals"] == %*{"ticks": 3}, $some
  doAssert some["arrays"] == %*{"memo": [0, 0, 5]}, $some
  doAssert some["cut"] == %*{"memo": 5} and some["unknown"] == %*["nope"]
  doAssert readGlobals(runtime, mostInAll = 4)["omitted"] == %*["memo"]
echo "readGlobals reads scalars, arrays and strings back within its limits"

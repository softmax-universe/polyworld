## Wall-clock invariants for the 30 ms clock, independent of rendering.
import polyworld/[cli, configs, metrics, rooms]
import ../[content, game, presets, replays]

static:
  doAssert SharedTickRate == 24
  doAssert TickMilliseconds == 30
  doAssert ticks(3) == 100
  doAssert ticks(1200) == 40000
  doAssert millisecondsToTicks(90) == 3

for seconds in 1 .. 1200:
  let count = ticks(seconds)
  doAssert count * TickMilliseconds >= seconds * 1000
  doAssert count * TickMilliseconds - seconds * 1000 < TickMilliseconds
  doAssert remainingSeconds(count) == seconds
  doAssert wholeSeconds(count) == seconds

for rate in [1'i32, 4, 7, 100]:
  var restored = 0'i32
  for tick in 0'i32 ..< 100_000:
    restored += rateDelta(rate, tick)
  doAssert restored == rate * 3000

let defaults = GotaConfig()
doAssert defaults.maxTicks == 40000
doAssert defaults.spawnIntervalTicks == ticks(30)
let snake = parseConfig("{\"max_ticks\":100,\"spawn_interval_ticks\":50}")
doAssert snake.maxTicks == 100 and snake.spawnIntervalTicks == 50
let options = parseGameOptions(@["--seconds", "3"])
doAssert options.maximumTicks == 100 and options.seconds == 3
let minutes = parseGameOptions(@["--minutes", "20"])
doAssert minutes.maximumTicks == 40000
let wave = parseGameOptions(@["--spawn-interval", "0.1"])
doAssert wave.spawnIntervalTicks == 4
let raw = parseGameOptions(@["--ticks", "100"])
doAssert raw.maximumTicks == 100 and raw.seconds == 3

# Existing tuning keeps its speed in tiles/second to within integer rounding.
let speed = VanguardKnight.heroMovePerTick(1).float64 * TickRate
let oldSpeed = 295.0 * 60000 / 128
doAssert abs(speed - oldSpeed) < TickRate
let period = VanguardKnight.heroAttackTicks.float64 * 0.03
doAssert abs(period - 1.7) <= 0.03

# Rational rates survive the room wire format and affect immutable setup hashes.
let room = RoomMessage(kind: CreateRoom, tickRate: 100,
  tickRateDenominator: 3, number: 10, name: "GotA Reborn")
doAssert decode(room.encode()) == room
var other = room
other.tickRateDenominator = 1
doAssert room.setupHash != other.setupHash

# Telemetry uses elapsed seconds, rather than mistaking the numerator for Hz.
let telemetry = newMetrics(1, 100, 3)
for tick in 1'i32 .. 100:
  telemetry.command(0, tick)
  telemetry.finishTick(tick)
doAssert telemetry.read(0, 100, final = true).values[ApmMetric] == 2000

echo "Exact 30 ms clock, duration conversion, tuning, room wire, and telemetry passed"

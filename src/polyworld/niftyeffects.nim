## Bounded presentation events submitted by scene scripts in world millimeters.
import nifty/scripting, vmath, particleshaders

type
  EffectOp* = enum
    BurstOp, SpanOp, FlightOp, MarkOp, ClearOp
  EffectRequest* = object
    op*: EffectOp
    kind*: ParticleEffectKind
    origin*, target*: Vec3
    duration*: float32
    attack*: bool
  EffectQueue* = ref object
    requests*: seq[EffectRequest]

proc point(args: openArray[int64], index: int): Vec3 =
  for i in index .. index + 2:
    if args[i] notin -1_000_000'i64 .. 1_000_000'i64:
      raise newException(ValueError, "Particle coordinate exceeds world bounds")
  vec3(args[index].float32, args[index+1].float32, args[index+2].float32) / 1000'f

proc particleKind(id: int64): ParticleEffectKind =
  if id < 0 or id > high(ParticleEffectKind).ord or id == BuildingFire.ord:
    raise newException(ValueError, "Expected a one-shot particle effect")
  ParticleEffectKind(id)

proc submit(q: EffectQueue, event: EffectRequest): int64 =
  if q.requests.len >= 128: raise newException(ValueError, "Per-frame effect limit reached")
  q.requests.add event

proc installEffects*(q: EffectQueue, host: var Host) =
  var api = "import host\nconst MoveMark = 0\nconst AttackMark = 1\n"
  for kind in ParticleEffectKind:
    if kind != BuildingFire:
      api.add "const " & $kind & " = " & $kind.ord & "\n"
  host.addModule("polyworld_particles", api)
  host.addFunction("emitParticleBurst", 4, proc(a: openArray[int64]): int64 =
    q.submit EffectRequest(op: BurstOp, kind: particleKind(a[0]), origin: point(a, 1)))
  host.addFunction("emitParticleSpan", 7, proc(a: openArray[int64]): int64 =
    q.submit EffectRequest(op: SpanOp, kind: particleKind(a[0]), origin: point(a, 1), target: point(a, 4)))
  host.addFunction("emitParticleFlight", 8, proc(a: openArray[int64]): int64 =
    if a[7] notin 1'i64 .. 60_000'i64: raise newException(ValueError, "Invalid particle flight duration")
    q.submit EffectRequest(op: FlightOp, kind: particleKind(a[0]), origin: point(a, 1),
      target: point(a, 4), duration: a[7].float32 / 1000'f))
  host.addFunction("emitClickMark", 4, proc(a: openArray[int64]): int64 =
    if a[0] notin 0'i64 .. 1'i64: raise newException(ValueError, "Unknown click mark")
    q.submit EffectRequest(op: MarkOp, attack: a[0] == 1, origin: point(a, 1)))
  host.addFunction("clearEffects", 0, proc(a: openArray[int64]): int64 =
    q.requests.setLen(0)
    q.submit EffectRequest(op: ClearOp))

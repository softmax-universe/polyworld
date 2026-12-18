import { createHash } from "node:crypto"
import type {
  ArtifactChunkManifest, ArtifactUploadMeta, TraceEvent, TracesClient,
} from "@softmax-universe/traces-sdk"

const appId = "polyworld-native"
const games = {
  light_vs_dark: "lvd",
  gods_of_the_arena: "gota",
  awm: "cac",
} as const
const roles = new Set(["human", "basic", "bot", "aide", "external"])
const MiB = 1024 * 1024
export const maxBytes = 64 * MiB + 65536

export function digest(bytes: Uint8Array) {
  return createHash("sha256").update(bytes).digest("hex")
}

type Recording = {
  game: keyof typeof games
  version: number
  format: number
  mode: "local" | "relay"
  started: number
  ended: number
  completed: boolean
  seats: string[]
  counts: number[]
  ticks: number
  finalHash: string
  actions: number
  seed: number
  activity: [number, number, number, number, number][]
  samples: [number, number, number, number][]
}

function integer(n: unknown, min: number, max: number): n is number {
  return Number.isSafeInteger(n) && Number(n) >= min && Number(n) <= max
}

// Only these fields can become events. The binary is unverified client
// evidence. Never decode a game payload in the credentialed process.
export function parseRecording(bytes: Buffer): { meta: Recording, tape: Buffer } {
  const end = bytes.subarray(0, 65536).indexOf(10)
  if (end < 1) throw Error("Missing manifest")
  const m = JSON.parse(bytes.toString("utf8", 0, end))
  if (m?.v !== 1 || typeof m.game !== "string" || !Object.hasOwn(games, m.game) ||
      !integer(m.version, 1, 65535) || !integer(m.format, 1, 65535) ||
      typeof m.nonce !== "string" || !/^[a-f0-9]{32}$/.test(m.nonce) ||
      !["local", "relay"].includes(m.mode) || typeof m.completed !== "boolean" ||
      !integer(m.started, 1, Date.now() + 86400000) ||
      !integer(m.ended, m.started, Date.now() + 86400000) ||
      !integer(m.ticks, 1, 100000000) || !integer(m.seed, -2147483648, 2147483647) ||
      !integer(m.actions, 0, 10000000) ||
      typeof m.finalHash !== "string" || !/^[A-F0-9]{16}$/.test(m.finalHash) ||
      !Array.isArray(m.seats) || !integer(m.seats.length, 1, 64) ||
      !m.seats.every((s: string) => roles.has(s)) ||
      !Array.isArray(m.counts) || m.counts.length !== m.seats.length ||
      !m.counts.every((n: unknown) => integer(n, 0, m.actions)) ||
      m.counts.reduce((sum: number, n: number) => sum + n, 0) > m.actions ||
      !Array.isArray(m.samples) || m.samples.length > 129) {
    throw Error("Invalid recording")
  }
  if (!Array.isArray(m.activity) || m.activity.length > m.seats.length) throw Error("Invalid activity")
  const observed = new Set<number>()
  for (const row of m.activity) {
    if (!Array.isArray(row) || row.length !== 5 || !integer(row[0], 0, m.seats.length - 1) ||
        observed.has(row[0]) || !["aide", "external"].includes(m.seats[row[0]]) ||
        !row.every(n => integer(n, 0, 2147483647)) || row[3] + row[4] > row[2]) {
      throw Error("Invalid controller counts")
    }
    observed.add(row[0])
  }
  let previous = -1
  let tick = 0
  for (const sample of m.samples) {
    if (!Array.isArray(sample) || sample.length !== 4 ||
        !integer(sample[0], previous + 1, m.actions - 1) ||
        !integer(sample[1], tick, m.ticks) || !integer(sample[2], 0, m.seats.length - 1) ||
        !integer(sample[3], 1, 255)) throw Error("Invalid action")
    previous = sample[0]
    tick = sample[1]
  }
  const tape = bytes.subarray(end + 1)
  const payload = 21 + m.game.length
  if (tape.length > 64 * MiB || tape.length < payload + 4 + 8 * m.ticks ||
      tape.toString("utf8", 0, 15) !== "POLYWORLDREPLAY" ||
      tape.readUInt16LE(15) !== 2 || tape.readUInt16LE(17) !== m.version ||
      tape.readUInt16LE(19) !== m.game.length || tape.toString("utf8", 21, payload) !== m.game ||
      tape.readUInt16LE(payload) !== m.format || tape.readUInt16LE(payload + 2) !== m.version) {
    throw Error("Incompatible replay header")
  }
  return { meta: m, tape }
}

function eventsFor(traceId: string, m: Recording): TraceEvent[] {
  const events: TraceEvent[] = []
  const version = String(m.version)
  function add(body: TraceEvent["body"], tick: number, seat?: number, ordinal?: number) {
    const seq = events.length
    const event: TraceEvent = {
      schemaVersion: 2, appId, traceId, sessionId: traceId, eventId: traceId + "-" + seq,
      source: "game", generation: 1, seq, worldLabel: m.game,
      actorKind: "system", actorId: "polyworld", worldTick: tick,
      tsMs: tick === 0 ? m.started : m.ended, body,
    }
    if (seat !== undefined) {
      event.actorId = traceId + "-seat-" + seat
      event.participant = { seat, membershipId: event.actorId, generation: 1 }
      if (m.seats[seat] === "human") event.actorKind = "human"
    }
    if (ordinal !== undefined) event.actionId = traceId + "-action-" + ordinal
    events.push(event)
  }
  const humans = m.seats.filter(s => s === "human").length
  add({
    type: "episode_start", environmentVersion: version,
    dataOrigin: humans === 0 ? "autonomous_agent" :
      humans === m.seats.length ? "human_only" : "human_ai_coplay",
    environment: {
      name: m.game, version, seatCount: m.seats.length,
      metadata: { provenance: "unverified-client", mode: m.mode, seed: m.seed, tapeVersion: m.format },
    },
  }, 0)
  m.seats.forEach((controller, seat) => {
    add({ type: "world_event", eventType: "seat.initial", data: { controller } }, 0, seat)
  })
  for (const [ordinal, tick, seat, kind] of m.samples) {
    add({ type: "world_event", eventType: "action.recorded", tick,
      data: { ordinal, kind } }, tick, seat, ordinal)
  }
  for (const [seat, observations, orders, retries, queued] of m.activity) {
    add({ type: "world_event", eventType: "controller.summary", tick: m.ticks,
      data: { observations, orders, retries, queued, rejected: orders - retries - queued } }, m.ticks, seat)
  }
  add({
    type: "world_event", eventType: "recording.summary", tick: m.ticks, stateHash: m.finalHash,
    data: { actions: m.actions, perSeat: m.counts, sampled: m.samples.length },
  }, m.ticks)
  add({
    type: "episode_end", outcome: m.completed ? "completed" : "terminated",
    finalMetrics: { totalTicks: m.ticks, durationMs: m.ended - m.started },
  }, m.ticks)
  return events
}

async function uploadTape(client: TracesClient, meta: ArtifactUploadMeta, tape: Buffer) {
  const chunkSize = 16 * MiB
  if (tape.length <= 25 * MiB) return client.uploadArtifactRaw(meta, tape)

  const manifest: ArtifactChunkManifest = {
    totalBytes: tape.length, logicalSha256Hex: digest(tape), chunks: [], chunkEncoding: "identity",
  }
  for (let start = 0; start < tape.length; start += chunkSize) {
    const index = manifest.chunks.length
    const key = "chunk-" + index
    const receipt = await client.uploadArtifactRaw({
      ...meta, name: key, artifactRole: "chunk", idempotencyKey: key,
    }, tape.subarray(start, start + chunkSize))
    manifest.chunks.push({
      index, offsetBytes: start, byteSize: receipt.byteSize,
      artifactId: receipt.artifactId, sha256Hex: receipt.sha256Hex,
    })
  }
  return client.uploadArtifactRaw({
    ...meta, name: meta.name + ".json", contentType: "application/json", chunkManifest: manifest,
  }, Buffer.from(JSON.stringify(manifest)))
}

async function ingest(client: TracesClient, events: TraceEvent[]) {
  const result = await client.ingest(events)
  if (result.accepted + result.deduplicated !== events.length) {
    throw Error("Incomplete event receipt")
  }
}

export async function publish(client: TracesClient, hash: string, recording: ReturnType<typeof parseRecording>) {
  const { meta, tape } = recording
  const traceId = "pw-" + hash
  const game = games[meta.game]
  const events = eventsFor(traceId, meta)
  const terminal = events.pop()!
  await ingest(client, events)
  await uploadTape(client, {
    appId, traceId, sessionId: traceId, createdAtMs: meta.ended,
    name: game + ".replay", artifactRole: "canonical_tape", producerId: appId,
    schemaId: "polyworld." + game + ".replay.v" + meta.format,
    contentType: "application/octet-stream", idempotencyKey: "replay",
  }, tape)
  await ingest(client, [terminal])
}

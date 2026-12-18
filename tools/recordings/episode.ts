import { Buffer } from "node:buffer"
import { createHash } from "node:crypto"
import type {
  ArtifactChunkManifest, ArtifactUploadMeta, TraceEvent, TracesClient,
} from "@softmax-universe/traces-sdk"

export const appId = "polyworld-native"
const games = {
  light_vs_dark: "lvd",
  gods_of_the_arena: "gota",
  awm: "cac",
} as const
const roles = new Set(["human", "basic", "bot", "aide", "external"])
const MiB = 1024 * 1024
const chunkSize = 4 * MiB
const headerSize = 65536
export const maxBytes = 64 * MiB + headerSize
export const prefixBytes = headerSize + 256

export function digest(bytes: Uint8Array) {
  return createHash("sha256").update(bytes).digest("hex")
}

type Recording = {
  nonce: string
  game: keyof typeof games
  version: number
  format: number
  mode: "local" | "relay"
  platform?: "windows" | "macos" | "linux" | "browser" | "other"
  runtime?: "desktop" | "headless" | "browser" | "agent"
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

type ReadRange = (start: number, end: number) => Promise<Buffer>
type Tape = { length: number, read: ReadRange }

// The caller binds the digest to an immutable envelope. The reader takes
// absolute offsets, with the end excluded. Only decode its fixed tape header.
export function parseRecordingPrefix(bytes: Buffer, totalBytes: number, read: ReadRange): {
  meta: Recording, tape: Tape
} {
  if (!integer(totalBytes, bytes.length, maxBytes)) throw Error("Invalid envelope size")
  const end = bytes.subarray(0, headerSize).indexOf(10)
  if (end < 1) throw Error("Missing manifest")
  const m = JSON.parse(bytes.toString("utf8", 0, end))
  if (m?.v !== 1 || typeof m.game !== "string" || !Object.hasOwn(games, m.game) ||
      !integer(m.version, 1, 65535) || !integer(m.format, 1, 65535) ||
      typeof m.nonce !== "string" || !/^[a-f0-9]{32}$/.test(m.nonce) ||
      !["local", "relay"].includes(m.mode) || typeof m.completed !== "boolean" ||
      (m.platform !== undefined && !["windows", "macos", "linux", "browser", "other"].includes(m.platform)) ||
      (m.runtime !== undefined && !["desktop", "headless", "browser", "agent"].includes(m.runtime)) ||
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
  const sampled = m.counts.map(() => 0)
  let previous = -1
  let tick = 0
  for (const sample of m.samples) {
    if (!Array.isArray(sample) || sample.length !== 4 ||
        !integer(sample[0], previous + 1, m.actions - 1) ||
        !integer(sample[1], tick, m.ticks) || !integer(sample[2], 0, m.seats.length - 1) ||
        !integer(sample[3], 1, 255)) throw Error("Invalid action")
    if (++sampled[sample[2]] > m.counts[sample[2]]) throw Error("Invalid sample count")
    previous = sample[0]
    tick = sample[1]
  }
  const offset = end + 1
  const tape = bytes.subarray(offset)
  const length = totalBytes - offset
  const payload = 21 + m.game.length
  if (length > 64 * MiB || length < payload + 4 + 8 * m.ticks || tape.length < payload + 4 ||
      tape.toString("utf8", 0, 15) !== "POLYWORLDREPLAY" ||
      tape.readUInt16LE(15) !== 2 || tape.readUInt16LE(17) !== m.version ||
      tape.readUInt16LE(19) !== m.game.length || tape.toString("utf8", 21, payload) !== m.game ||
      tape.readUInt16LE(payload) !== m.format || tape.readUInt16LE(payload + 2) !== m.version) {
    throw Error("Incompatible replay header")
  }
  return {
    meta: m,
    tape: {
      length,
      async read(start, end) {
        const part = await read(offset + start, offset + end)
        if (part.length !== end - start) throw Error("Incomplete tape range")
        return part
      },
    },
  }
}

export function recordingFacts(m: Recording) {
  const humans = m.seats.filter(s => s === "human").length
  const dataOrigin = humans === 0 ? "autonomous_agent" :
    humans === m.seats.length ? "human_only" : "human_ai_coplay"
  return {
    game: m.game, version: m.version, platform: m.platform, runtime: m.runtime, mode: m.mode,
    completed: m.completed, ticks: m.ticks, actions: m.actions, seats: m.seats.length,
    dataOrigin, provenance: "unverified-client",
  } as const
}

function eventsFor(traceId: string, m: Recording): TraceEvent[] {
  const events: TraceEvent[] = []
  const version = String(m.version)
  function add(body: TraceEvent["body"], tick: number, seat?: number, ordinal?: number) {
    const seq = events.length + 1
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
  const { dataOrigin, provenance } = recordingFacts(m)
  add({
    type: "episode_start", environmentVersion: version,
    dataOrigin,
    environment: {
      name: m.game, version, seatCount: m.seats.length,
      metadata: {
        provenance, anonymous: true, mode: m.mode, clientMatchId: m.nonce,
        platform: m.platform, runtime: m.runtime, seed: m.seed, tapeVersion: m.format,
      },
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

type Block = { sha256: string, byteSize: number, eventCount: number }
type ArtifactRef = { artifactId: string, sha256: string }
type RecordingReceipt = {
  appId: string
  traceId: string
  digest: string
  revision: number
  eventCount: number
  artifacts: ArtifactRef[]
}

function isDigest(value: unknown): value is string {
  return typeof value === "string" && /^[a-f0-9]{64}$/.test(value)
}

function isArtifactId(value: unknown): value is string {
  return typeof value === "string" && /^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(value)
}

// The bounded seats and samples fit in one block, including episode_end.
// Its digest covers the NDJSON after Traces stamps the publisher identity.
async function stageEvents(client: TracesClient, events: TraceEvent[]): Promise<Block> {
  const response = await client.transport.sendRaw("PUT", "/v1/recordings/blocks", {
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ events }), timeoutMs: 20000,
  })
  const { sha256, byteSize, eventCount } = await response.json() as Block
  if (!isDigest(sha256) || !integer(byteSize, 1, 3 * MiB) || eventCount !== events.length) {
    throw Error("Invalid recording block receipt")
  }
  return { sha256, byteSize, eventCount }
}

async function stageTape(client: TracesClient, meta: ArtifactUploadMeta, tape: Tape) {
  const staged = new Map<string, string>()
  async function stage(upload: ArtifactUploadMeta, bytes: Buffer) {
    // The SDK checks trace, name, byte size and SHA-256 against the upload.
    const receipt = await client.uploadArtifactRaw(upload, bytes, { timeoutMs: 20000 })
    const { artifactId } = receipt
    if (receipt.appId !== meta.appId || receipt.sessionId !== meta.sessionId ||
        !isArtifactId(artifactId) || staged.has(artifactId)) {
      throw Error("Invalid staged artifact receipt")
    }
    staged.set(artifactId, receipt.sha256Hex)
    return receipt
  }

  if (tape.length <= chunkSize) {
    await stage(meta, await tape.read(0, tape.length))
    return staged
  }

  const hash = createHash("sha256")
  const chunks: ArtifactChunkManifest["chunks"] = []
  for (let start = 0; start < tape.length; start += chunkSize) {
    const part = await tape.read(start, Math.min(start + chunkSize, tape.length))
    hash.update(part)
    const index = chunks.length
    const key = "chunk-" + index
    const { byteSize, artifactId, sha256Hex } = await stage({
      ...meta, name: key, artifactRole: "chunk", idempotencyKey: key,
    }, part)
    chunks.push({ index, offsetBytes: start, byteSize, artifactId, sha256Hex })
  }

  const manifest: ArtifactChunkManifest = {
    totalBytes: tape.length, logicalSha256Hex: hash.digest("hex"), chunks, chunkEncoding: "identity",
  }
  await stage({
    ...meta, name: meta.name + ".json", contentType: "application/json", chunkManifest: manifest,
  }, Buffer.from(JSON.stringify(manifest)))
  return staged
}

export async function publish(
  client: TracesClient, hash: string, recording: ReturnType<typeof parseRecordingPrefix>,
  phase: (step: "events" | "tape" | "commit") => void,
) {
  if (!isDigest(hash)) throw Error("Invalid envelope digest")
  const { meta, tape } = recording
  const traceId = "rec_" + hash
  const game = games[meta.game]
  phase("events")
  const block = await stageEvents(client, eventsFor(traceId, meta))
  phase("tape")
  const staged = await stageTape(client, {
    appId, traceId, sessionId: traceId, createdAtMs: meta.ended,
    name: game + ".replay", artifactRole: "canonical_tape", producerId: appId,
    schemaId: "polyworld." + game + ".replay.v" + meta.format,
    contentType: "application/octet-stream", idempotencyKey: "replay",
  }, tape)

  // Only a durable revision can acknowledge the client. A retry can see
  // additional evidence published since the initial commit.
  phase("commit")
  return commit(client, traceId, staged, block)
}

export async function commit(client: TracesClient, traceId: string, staged: Map<string, string>, block?: Block) {
  const receipt = await client.transport.requestJson<RecordingReceipt>("POST", "/v1/recordings", {
    appId, traceId, blocks: block ? [block] : [], artifactIds: [...staged.keys()],
  })
  if (receipt.appId !== appId || receipt.traceId !== traceId ||
      (block && receipt.eventCount !== block.eventCount) ||
      !integer(receipt.revision, 1, Number.MAX_SAFE_INTEGER) || !isDigest(receipt.digest) ||
      !Array.isArray(receipt.artifacts)) {
    throw Error("Invalid recording receipt")
  }
  const published = new Map<string, string>()
  for (const { artifactId, sha256 } of receipt.artifacts) {
    if (!isArtifactId(artifactId) || !isDigest(sha256) || published.has(artifactId)) {
      throw Error("Invalid published artifact receipt")
    }
    published.set(artifactId, sha256)
  }
  for (const [id, sha256] of staged) {
    if (published.get(id) !== sha256) throw Error("Incomplete recording receipt")
  }
  return { revision: receipt.revision, digest: receipt.digest }
}

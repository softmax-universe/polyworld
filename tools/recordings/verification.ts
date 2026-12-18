import { Buffer } from "node:buffer"
import type { TracesClient } from "@softmax-universe/traces-sdk"
import { appId, commit, digest, parseRecordingPrefix, prefixBytes, recordingFacts } from "./episode"
import replay from "./replay.wasm"

// The producer has already committed the tape. The queue holds small envelopes
// directly and references the receiver's private staging object for larger ones.
export type Verification = { hash: string, bytes: Uint8Array } | { hash: string, key: string, size: number }
const maxReplayBytes = 8 * 1024 * 1024

type Runner = {
  memory: WebAssembly.Memory
  _initialize(): void
  NimMain(): void
  prepare(size: number): number
  verify(format: number): number
}

type Facts = {
  finalHash: string, ticks: number, seed: number, actions: number, perSeat: number[],
  finished: boolean, timedOut: boolean, winners: number[],
}

type Result = { status: "passed" | "mismatch", facts: Facts } |
  { status: "failed" | "unsupported" | "limited" | "inconclusive" }

function simulate(tape: Buffer, format: number): Result {
  // A fresh instance per match, with no access to host time, files or sockets.
  const unavailable = () => 8 // WASI EBADF
  const runner = new WebAssembly.Instance(replay, {
    env: { emscripten_notify_memory_growth() {} },
    wasi_snapshot_preview1: {
      proc_exit() { throw new Error("Simulation stopped") },
      clock_time_get: unavailable, fd_write: unavailable, fd_close: unavailable, fd_seek: unavailable,
    },
  }).exports as unknown as Runner
  runner._initialize()
  runner.NimMain()
  const input = runner.prepare(tape.length)
  new Uint8Array(runner.memory.buffer, input, tape.length).set(tape)
  const output = runner.verify(format)
  const bytes = Buffer.from(runner.memory.buffer, output).subarray(0, 2048)
  const end = bytes.indexOf(0)
  if (end < 0) return { status: "inconclusive" }
  const result = bytes.toString("utf8", 0, end)
  if (result === "failed" || result === "unsupported") return { status: result }
  const facts = JSON.parse(result)
  return { status: "passed", facts }
}

export async function verify(client: TracesClient, staging: R2Bucket, job: Verification) {
  let bytes: Buffer
  if ("key" in job) {
    const length = job.size > maxReplayBytes ? prefixBytes : job.size
    const object = await staging.get(job.key, { range: { offset: 0, length } })
    if (!object || object.checksums.toJSON().sha256 !== job.hash) throw Error("Missing replay")
    bytes = Buffer.from(await object.arrayBuffer())
  } else {
    bytes = Buffer.from(job.bytes)
  }
  const size = "size" in job ? job.size : bytes.length
  if (size === bytes.length && digest(bytes) !== job.hash) throw Error("Mismatched replay")
  const { meta, tape } = parseRecordingPrefix(bytes, size, async (start, end) => bytes.subarray(start, end))
  let result: Result
  if (size > maxReplayBytes) {
    result = { status: "limited" }
  } else {
    const data = await tape.read(0, tape.length)
    try {
      result = simulate(data, meta.format)
    } catch {
      result = { status: "inconclusive" }
    }
    if (result.status === "passed") {
      const f = result.facts
      if (f.finalHash !== meta.finalHash || f.ticks !== meta.ticks || f.seed !== meta.seed ||
          f.actions !== meta.actions || f.perSeat.length !== meta.counts.length ||
          f.perSeat.some((count, seat) => count !== meta.counts[seat])) result.status = "mismatch"
    }
  }
  const traceId = "rec_" + job.hash
  const report = Buffer.from(JSON.stringify({ ...result, reported: recordingFacts(meta) }))
  const evidence = await client.uploadArtifactRaw({
    appId, traceId, sessionId: traceId, createdAtMs: meta.ended, producerId: appId,
    name: "verification.json", contentType: "application/json", artifactRole: "other",
    schemaId: "polyworld.verification.v1", idempotencyKey: "verification-v1",
  }, report)
  if (evidence.appId !== appId || evidence.sessionId !== traceId) throw Error("Invalid verification receipt")
  const receipt = await commit(client, traceId, new Map([[evidence.artifactId, evidence.sha256Hex]]))
  return { ...receipt, status: result.status, game: meta.game, version: meta.version }
}

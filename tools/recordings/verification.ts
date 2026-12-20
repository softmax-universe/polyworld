import { Buffer } from "node:buffer"
import type { TracesClient } from "@softmax-universe/traces-sdk"
import { appId, commit, digest, parseRecordingPrefix, prefixBytes, recordingFacts } from "./episode"
import replay from "./replay.wasm"
import lvd163 from "./lvd163.wasm"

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

type Metadata = ReturnType<typeof parseRecordingPrefix>["meta"]

function simulate(tape: Buffer, meta: Metadata): Result {
  const engine = meta.game === "light_vs_dark" && meta.version === 163 ? lvd163 : replay
  // A fresh instance per match, with no access to host time, files or sockets.
  const unavailable = () => 8 // WASI EBADF
  const runner = new WebAssembly.Instance(engine, {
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
  const output = runner.verify(meta.format)
  const bytes = Buffer.from(runner.memory.buffer, output).subarray(0, 2048)
  const end = bytes.indexOf(0)
  if (end < 0) return { status: "inconclusive" }
  const result = bytes.toString("utf8", 0, end)
  if (result === "failed" || result === "unsupported") return { status: result }
  const facts = JSON.parse(result)
  return { status: "passed", facts }
}

async function readRecording(staging: R2Bucket, job: Verification) {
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
  return parseRecordingPrefix(bytes, size, async (start, end) => bytes.subarray(start, end))
}

type Report = Result & { reported: ReturnType<typeof recordingFacts> }
type Publication = { traceId: string, createdAtMs: number, report: Report }
type Phase = "resume" | "read" | "checkpoint" | "simulate" | "upload" | "commit"

export async function verify(
  client: TracesClient, staging: R2Bucket, message: Message<Verification>,
  phase: (step: Phase) => void,
) {
  const job = message.body
  const traceId = "rec_" + job.hash
  const key = "uploads/checks/" + message.id
  const fallback = key + ".interrupted"
  let saved: Publication | undefined
  if (message.attempts > 1) {
    phase("resume")
    const object = await staging.get(key) ?? await staging.get(fallback)
    if (object) {
      saved = await object.json<Publication>()
      if (saved.traceId !== traceId) throw Error("Mismatched verification checkpoint")
    }
  }

  if (!saved) {
    phase("read")
    const { meta, tape } = await readRecording(staging, job)
    const reported = recordingFacts(meta)
    const checkpoint = async (result: Result, destination = key) => {
      phase("checkpoint")
      const value = { traceId, createdAtMs: meta.ended, report: { ...result, reported } }
      await staging.put(destination, JSON.stringify(value))
      return value
    }
    if ("size" in job && job.size > maxReplayBytes) {
      saved = await checkpoint({ status: "limited" })
    } else {
      // A hard sandbox exit skips catch and finally. Before repeating a
      // simulation, leave an honest fallback for the next delivery.
      if (message.attempts > 1) await checkpoint({ status: "inconclusive" }, fallback)
      phase("simulate")
      console.log({ event: "recording.verification.simulating", traceId, ...reported,
        attempt: message.attempts, format: meta.format, tapeBytes: tape.length })
      const data = await tape.read(0, tape.length)
      saved = await checkpoint(evaluate(data, meta))
    }
  }

  // Publish the same bytes on an ambiguous upload or commit retry.
  const { report, createdAtMs } = saved
  phase("upload")
  const evidence = await client.uploadArtifactRaw({
    appId, traceId, sessionId: traceId, createdAtMs, producerId: appId,
    name: "verification.json", contentType: "application/json", artifactRole: "other",
    schemaId: "polyworld.verification.v1", idempotencyKey: "verification-v1",
  }, Buffer.from(JSON.stringify(report)))
  if (evidence.appId !== appId || evidence.sessionId !== traceId) throw Error("Invalid verification receipt")
  phase("commit")
  const receipt = await commit(client, traceId, new Map([[evidence.artifactId, evidence.sha256Hex]]))
  const cleanupKeys = [key]
  if (message.attempts > 1) cleanupKeys.push(fallback)
  if ("key" in job) cleanupKeys.push(job.key)
  return { ...receipt, status: report.status, game: report.reported.game,
    version: report.reported.version, cleanupKeys }
}

function evaluate(data: Buffer, meta: Metadata): Result {
  let result: Result
  try {
    result = simulate(data, meta)
  } catch {
    return { status: "inconclusive" }
  }
  if (result.status === "passed") {
    const f = result.facts
    if (f.finalHash !== meta.finalHash || f.ticks !== meta.ticks || f.seed !== meta.seed ||
        f.actions !== meta.actions || f.perSeat.length !== meta.counts.length ||
        f.perSeat.some((count, seat) => count !== meta.counts[seat])) result.status = "mismatch"
  }
  return result
}

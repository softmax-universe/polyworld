import { Buffer } from "node:buffer"
import { createServiceTokenProviderFromEnv } from "@softmax-universe/identity/service"
import { createTracesClient, TracesApiError, type TracesClient } from "@softmax-universe/traces-sdk"
import { Admission } from "./admission"
import { digest, maxBytes, parseRecordingPrefix, prefixBytes, publish, recordingFacts } from "./episode"
import { verify, type Verification } from "./verification"

export { Admission }

type Env = {
  ADMISSION: DurableObjectNamespace<Admission>
  CLIENT_LIMIT: RateLimit
  STAGING: R2Bucket
  REPLAYS: Queue<Verification>
  TRACES_SERVICE_CLIENT_ID: string
  TRACES_SERVICE_KEY_ID: string
  TRACES_SERVICE_PRIVATE_JWK?: string
  TRACES_DEV_PORT?: string
  TRACES_DEV_TOKEN?: string
}

function connect(env: Env) {
  const port = env.TRACES_DEV_PORT
  if (port && env.TRACES_SERVICE_PRIVATE_JWK) throw Error("Conflicting Traces bindings")
  const local = port !== undefined
  const baseUrl = local ? "http://127.0.0.1:" + Number(port) : "https://traces.softmax.com"
  const token = local ? env.TRACES_DEV_TOKEN ?? "local" : createServiceTokenProviderFromEnv({
    env: {
      TRACES_SERVICE_CLIENT_ID: env.TRACES_SERVICE_CLIENT_ID,
      TRACES_SERVICE_KEY_ID: env.TRACES_SERVICE_KEY_ID,
      TRACES_SERVICE_PRIVATE_JWK: env.TRACES_SERVICE_PRIVATE_JWK,
    },
    prefix: "TRACES_SERVICE", defaultIssuer: "https://identity.softmax.com",
    defaultResource: baseUrl, defaultScopes: ["traces:ingest"],
  })
  if (!token) throw Error("Missing Traces service identity")
  return createTracesClient({ baseUrl, token, compression: "none", maxRetries: 0, timeoutMs: 30000 })
}

const clients = new WeakMap<Env, TracesClient>()
const inlineBytes = 96 * 1024

function traces(env: Env) {
  let client = clients.get(env)
  if (!client) clients.set(env, client = connect(env))
  return client
}

type Operation = Partial<ReturnType<typeof recordingFacts>> & {
  phase: string
  traceId?: string
  revision?: number
  digest?: string
  limit?: string
}

function allowed(origin: string) {
  return origin === "https://polyworld.gg" || origin === "https://games.polyworld.gg" ||
    /^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/.test(origin)
}

const reject = (status: number) => new Response(null, { status })
const receipt = (body: string) => new Response(body)

// Small envelopes stay in memory. Bind large uploads to a unique temporary
// object, checking their SHA-256 before any bytes reach the Traces namespace.
async function receive(req: Request, env: Env, hash: string, size: number, key: string, op: Operation) {
  op.phase = "validate"
  let prefix: Buffer
  let read: (start: number, end: number) => Promise<Buffer>
  if (size <= inlineBytes) {
    const bytes = Buffer.from(await req.arrayBuffer())
    if (size !== bytes.length || digest(bytes) !== hash) return reject(400)
    prefix = bytes
    read = async (start, end) => bytes.subarray(start, end)
  } else {
    op.phase = "stage"
    const staged = await env.STAGING.put(key, req.body, { sha256: hash })
    if (staged.size !== size || staged.checksums.toJSON().sha256 !== hash) return reject(400)
    read = async (start, end) => {
      const part = await env.STAGING.get(key, { range: { offset: start, length: end - start } })
      if (!part || part.version !== staged.version) throw Error("Lost staging object")
      return Buffer.from(await part.arrayBuffer())
    }
    prefix = await read(0, prefixBytes)
  }
  op.traceId = "rec_" + hash
  op.phase = "parse"
  let recording
  try {
    recording = parseRecordingPrefix(prefix, size, read)
  } catch {
    return reject(422)
  }
  Object.assign(op, recordingFacts(recording.meta))
  op.phase = "connect"
  const { revision, digest: manifest } = await publish(traces(env), hash, recording, phase => {
    op.phase = phase
  })
  op.revision = revision
  op.digest = manifest
  op.phase = "enqueue"
  const job = size <= inlineBytes ? { hash, bytes: prefix } : { hash, key, size }
  await env.REPLAYS.send(job, { contentType: "v8" })
  op.phase = "committed"
  return receipt(hash)
}

// Bound live buffers in this isolate independently of the global quotas.
let active = 0
let largeActive = false

async function handle(req: Request, env: Env, op: Operation) {
  function busy(limit: string) {
    op.limit = limit
    const response = reject(429)
    response.headers.set("Retry-After", limit === "daily_bytes" ? "3600" : "60")
    return response
  }
  if (req.method === "OPTIONS") return reject(204)
  if (req.method !== "POST" && req.method !== "PUT") return reject(405)
  if (req.headers.get("content-type") !== "application/octet-stream") return reject(415)
  const size = Number(req.headers.get("content-length"))
  if (!Number.isSafeInteger(size) || size <= 0 || !req.body) return reject(411)
  if (size > (req.method === "POST" ? 80 : maxBytes)) return reject(413)
  const key = req.headers.get("CF-Connecting-IP") ?? "local"
  if (!(await env.CLIENT_LIMIT.limit({ key })).success) return busy("client")
  op.phase = "admit"
  const admission = env.ADMISSION.getByName("polyworld")
  if (req.method === "POST") {
    const match = /^([a-f0-9]{64}) ([1-9][0-9]{1,7})$/.exec(await req.text())
    if (!match || Number(match[2]) > maxBytes) return reject(400)
    const ticket = await admission.grant(match[1], Number(match[2]))
    return ticket.token ? receipt(ticket.token) : busy(ticket.limit!)
  }

  const token = req.headers.get("authorization")?.match(/^Bearer ([0-9a-f]{64})$/)?.[1]
  if (!token) return reject(401)
  const large = size > inlineBytes
  if (active >= 6 || (large && largeActive)) return busy("capacity")
  active++
  if (large) largeActive = true
  try {
    const ticket = await admission.consume(token, size)
    if (ticket.limit) return busy(ticket.limit)
    if (!ticket.hash) return reject(ticket.status)
    const key = "uploads/" + crypto.randomUUID()
    try {
      return await receive(req, env, ticket.hash, size, key, op)
    } finally {
      // After enqueue, the consumer owns the staged input until it commits.
      if (large && op.phase !== "committed") await cleanup(env, key)
    }
  } finally {
    active--
    if (large) largeActive = false
  }
}

async function cleanup(env: Env, key: string | string[]) {
  await env.STAGING.delete(key).catch(() => console.warn({ event: "staging.cleanup_failed" }))
}

export default {
  async queue(batch, env) {
    for (const message of batch.messages) {
      const job = message.body
      const start = Date.now()
      const log = {
        traceId: "rec_" + job.hash, attempt: message.attempts,
        bytes: "size" in job ? job.size : job.bytes.length,
        backlog: batch.metadata?.metrics?.backlogCount, waitMs: start - message.timestamp.getTime(),
      }
      console.log({ event: "recording.verification.started", ...log })
      let phase = "connect"
      try {
        const { cleanupKeys, ...result } = await verify(traces(env), env.STAGING, message, step => {
          phase = step
        })
        console.log({ event: "recording.verification", ...log, ...result, ms: Date.now() - start })
        message.ack()
        await cleanup(env, cleanupKeys)
      } catch (error) {
        const api = error instanceof TracesApiError ? error : undefined
        console.error({ event: "recording.verification", ...log, phase, status: "error",
          code: api?.code ?? "unavailable", requestId: api?.requestId, ms: Date.now() - start })
        message.retry()
      }
    }
  },
  async fetch(req, env, ctx) {
    const url = new URL(req.url)
    if (url.pathname !== "/next/recordings" || url.search) return reject(404)
    const origin = req.headers.get("origin")
    if (origin !== null && !allowed(origin)) return reject(403)
    const op: Operation = { phase: "request" }
    const start = Date.now()
    // A short command or closed tab may disappear after sending the body.
    // Let the same publish finish without ever acknowledging it early.
    const pending = handle(req, env, op).catch(error => {
      const api = error instanceof TracesApiError ? error : undefined
      // A transport failure can contain a URL, credentials or an upstream
      // response. Record only known error categories and the request ID.
      const code = api?.code ?? (error instanceof Error && error.name === "TimeoutError"
        ? "timeout" : "unavailable")
      console.error({ event: "recording.error", ...op, status: api?.status, code,
        requestId: api?.requestId })
      return reject(api && [400, 409, 413, 422].includes(api.status) ? 422 : 503)
    })
    if (req.method === "PUT") ctx.waitUntil(pending.then(() => {}))
    const response = await pending
    if (req.method === "PUT" || response.status >= 400) {
      console.log({
        event: "recording.request", ...op, method: req.method, status: response.status,
        bytes: Number(req.headers.get("content-length")), ms: Date.now() - start,
      })
    }
    response.headers.set("Cache-Control", "no-store")
    response.headers.set("Vary", "Origin")
    if (origin) {
      response.headers.set("Access-Control-Allow-Origin", origin)
      response.headers.set("Access-Control-Allow-Methods", "POST, PUT")
      response.headers.set("Access-Control-Allow-Headers", "Authorization, Content-Type")
      response.headers.set("Access-Control-Max-Age", "600")
    }
    return response
  },
} satisfies ExportedHandler<Env, Verification>

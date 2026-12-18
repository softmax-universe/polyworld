import { randomBytes } from "node:crypto"
import { createServiceTokenProviderFromEnv } from "@softmax-universe/identity/service"
import { createTracesClient, TracesApiError } from "@softmax-universe/traces-sdk"
import { digest, maxBytes, parseRecording, publish } from "./episode"

const localPort = process.env.TRACES_DEV_PORT
const baseUrl = localPort ? "http://127.0.0.1:" + Number(localPort) : "https://traces.softmax.com"
const token = localPort ? "local" : createServiceTokenProviderFromEnv({
  env: process.env, prefix: "TRACES_SERVICE", defaultIssuer: "https://identity.softmax.com",
  defaultResource: baseUrl, defaultScopes: ["traces:ingest"],
})
if (!token) throw Error("Missing Traces service identity")
const client = createTracesClient({ baseUrl, token, maxRetries: 0, timeoutMs: 8000 })
const tickets = new Map<string, { hash: string, size: number, expires: number }>()
const transfers = new Map<string, Promise<void>>()
const reject = (status: number) => new Response(null, { status })
const receipt = (body: string) => new Response(body, { headers: { "Cache-Control": "no-store" } })

// A proxy must also limit each client. Bound total new admissions here
// even when several clients share an address or flood the grant route.
let windowStart = Date.now()
let remainingGrants = 120
let remainingBytes = 256 * 1024 * 1024

function refreshBudget(now: number) {
  if (now - windowStart >= 60000) {
    windowStart = now
    remainingGrants = 120
    remainingBytes = 256 * 1024 * 1024
  }
}

async function grant(req: Request) {
  if (Number(req.headers.get("content-length")) > 80) return reject(413)
  const match = /^([a-f0-9]{64}) ([1-9][0-9]{1,7})$/.exec(await req.text())
  if (!match || Number(match[2]) > maxBytes) return reject(400)
  const now = Date.now()
  for (const [key, value] of tickets) if (value.expires < now) tickets.delete(key)
  refreshBudget(now)
  if (!remainingGrants || Number(match[2]) > remainingBytes) return reject(429)
  remainingGrants--
  const ticket = randomBytes(32).toString("hex")
  tickets.set(ticket, { hash: match[1], size: Number(match[2]), expires: now + 60000 })
  return receipt(ticket)
}

async function receive(req: Request) {
  const key = req.headers.get("authorization")?.match(/^Bearer ([0-9a-f]{64})$/)?.[1]
  if (!key) return reject(401)
  const ticket = tickets.get(key)
  tickets.delete(key)
  if (!ticket || ticket.expires < Date.now()) return reject(401)
  if (ticket.size !== Number(req.headers.get("content-length"))) return reject(400)
  // Clients can exit between grant and upload. Charge only actual transfers.
  refreshBudget(Date.now())
  if (ticket.size > remainingBytes) return reject(429)
  remainingBytes -= ticket.size
  const bytes = Buffer.from(await req.arrayBuffer())
  if (bytes.length !== ticket.size || digest(bytes) !== ticket.hash) return reject(400)
  let recording
  try {
    recording = parseRecording(bytes)
  } catch {
    return reject(422)
  }
  const { hash } = ticket
  try {
    let pending = transfers.get(hash)
    if (!pending) {
      pending = publish(client, hash, recording).finally(() => transfers.delete(hash))
      transfers.set(hash, pending)
    }
    await pending
    return receipt(hash)
  } catch (error) {
    const api = error instanceof TracesApiError ? error : undefined
    console.error("Recording failed", "pw-" + hash, api ? [api.status, api.code, api.requestId] : "transport")
    // A bad recording must not stall delivery of unrelated matches.
    if (api && [400, 409, 413, 422].includes(api.status)) return reject(422)
    return reject(503)
  }
}

// Dedicated loopback listener behind the TLS proxy. Keep anonymous writes
// out of the room relay's event loop and away from hosted game identities.
let active = 0
Bun.serve({
  hostname: localPort ? "127.0.0.1" : (process.env.BIND ?? "127.0.0.1"),
  port: Number(process.env.PORT ?? 8091),
  maxRequestBodySize: maxBytes,
  idleTimeout: 30,
  async fetch(req) {
    if (new URL(req.url).pathname !== "/next/recordings") return reject(404)
    if (req.headers.get("content-type") !== "application/octet-stream") return reject(415)
    if (!req.headers.has("content-length")) return reject(411)
    if (req.method === "POST") return grant(req)
    if (req.method !== "PUT") return reject(405)
    if (active >= 4) return reject(429)
    active++
    try {
      return await receive(req)
    } finally {
      active--
    }
  },
})

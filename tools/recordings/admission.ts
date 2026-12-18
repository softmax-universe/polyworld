import { DurableObject } from "cloudflare:workers"
import { randomBytes } from "node:crypto"

const minute = 60_000
const MiB = 1024 * 1024

type Usage = { minute: number, day: number, grants: number, bytes: number, daily: number }

// Only tiny grant operations visit this object. Their synchronous storage
// mutations run in one turn, even when POST and PUT hit different edges.
export class Admission extends DurableObject<{ DAILY_MIB: string }> {
  constructor(ctx: DurableObjectState, env: { DAILY_MIB: string }) {
    super(ctx, env)
    ctx.storage.sql.exec(`CREATE TABLE IF NOT EXISTS tickets (
      token TEXT PRIMARY KEY, digest TEXT NOT NULL, size INTEGER NOT NULL, expires INTEGER NOT NULL
    )`)
  }

  private usage(now: number) {
    const period = Math.floor(now / minute)
    const day = Math.floor(now / 86400000)
    const previous = this.ctx.storage.kv.get<Usage>("usage")
    if (previous?.minute === period) return previous
    return { minute: period, day, grants: 0, bytes: 0, daily: previous?.day === day ? previous.daily : 0 }
  }

  private limit(usage: Usage, size: number) {
    if (usage.bytes + size > 256 * MiB) return "minute_bytes"
    if (usage.daily + size > Number(this.env.DAILY_MIB) * MiB) return "daily_bytes"
  }

  grant(digest: string, size: number) {
    const now = Date.now()
    const usage = this.usage(now)
    const limit = usage.grants >= 120 ? "minute_grants" : this.limit(usage, size)
    if (limit) return { limit }
    const token = randomBytes(32).toString("hex")
    const { kv, sql } = this.ctx.storage
    sql.exec("DELETE FROM tickets WHERE expires <= ?", now)
    sql.exec("INSERT INTO tickets VALUES (?, ?, ?, ?)", token, digest, size, now + minute)
    usage.grants++
    kv.put("usage", usage)
    return { token }
  }

  consume(token: string, size: number) {
    const { kv, sql } = this.ctx.storage
    const [ticket] = sql.exec<{ digest: string, size: number, expires: number }>(
      "DELETE FROM tickets WHERE token = ? RETURNING digest, size, expires", token,
    )
    const now = Date.now()
    if (!ticket || ticket.expires <= now) return { status: 401 }
    if (ticket.size !== size) return { status: 400 }
    // A client may quit between grant and transfer. Only charge actual PUTs.
    const usage = this.usage(now)
    const limit = this.limit(usage, size)
    if (limit) return { status: 429, limit }
    usage.bytes += size
    usage.daily += size
    kv.put("usage", usage)
    return { status: 200, hash: ticket.digest }
  }
}

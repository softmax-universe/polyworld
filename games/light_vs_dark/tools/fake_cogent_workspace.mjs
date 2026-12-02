// A scripted stand-in for Softmax and a cogent's workspace, for driving the
// real game end to end on one machine. It serves the account, workspace and
// replay routes over HTTP and plays the cogent on the AIDE socket: it sends
// the surface.act requests of docs/cogent-replays.md in turn and prints each
// answer and every surface.event the game sends back, one JSON line each.
// It exits 0 when the whole script ran and 1 after two minutes without.
//
//   node games/light_vs_dark/tools/fake_cogent_workspace.mjs \
//     <a replay file this build can play> <aide-sdk>/node_modules/ws
//
// See "Checks" in docs/cogent-replays.md for how to start the game against it.
import http from 'node:http'
import zlib from 'node:zlib'
import fs from 'node:fs'
import { randomUUID } from 'node:crypto'
import { createRequire } from 'node:module'

const [replayPath, wsPath] = process.argv.slice(2)
const { WebSocketServer } = createRequire(import.meta.url)(wsPath)
const replay = fs.readFileSync(replayPath)
const log = (...parts) => console.log(JSON.stringify(parts))

const server = http.createServer((request, response) => {
  const path = request.url.split('?')[0]
  const json = (body) => {
    response.writeHead(200, { 'Content-Type': 'application/json' })
    response.end(JSON.stringify(body))
  }
  log('http', request.method, request.url,
    request.headers.authorization ? 'bearer' : 'no-credential')
  if (path === '/api/observatory/whoami') {
    json({ subject_type: 'user', user_email: 'player@example.com' })
  } else if (path === '/api/observatory/v2/hermes') {
    json({ provisioning_id: '58bda2da-38b3-4d5e-9f3a-0c1d2e3f4a5b',
      player_id: 'ply_1', status: 'ready' })
  } else if (path === '/api/observatory/v2/rounds/round_demo/episode-requests') {
    json({ entries: [
      { id: 'ereq_round_a', replay_url: 's3://bucket/jobs/a/replay.replay' },
      { id: 'ereq_no_replay', replay_url: null },
      { id: 'ereq_missing', replay_url: 's3://bucket/jobs/b/replay.replay' },
    ], next_cursor: null })
  } else if (path.endsWith('/ereq_demo/artifacts/replay')) {
    // As the public bucket stores it: gzip under a plain name.
    response.writeHead(200, { 'Content-Type': 'application/octet-stream' })
    response.end(zlib.gzipSync(replay))
  } else if (path.endsWith('/ereq_round_a/artifacts/replay')) {
    response.writeHead(200, { 'Content-Type': 'application/octet-stream' })
    response.end(replay)
  } else {
    response.writeHead(404)
    response.end('{}')
  }
})

const sockets = new WebSocketServer({ server })
sockets.on('connection', (socket) => {
  let bound = false
  const waiting = new Map()
  const act = (data) => new Promise((resolve) => {
    const id = randomUUID()
    waiting.set(id, resolve)
    socket.send(JSON.stringify({ jsonrpc: '2.0', id, method: 'surface.act',
      params: { scope: { scope: 'workspace', coworld: null, league: null },
        data } }))
  }).then((answer) => { log('act', data, '->', answer); return answer })
  const events = []
  const seen = (kind, tag) => new Promise((resolve) => {
    const check = () => {
      const index = events.findIndex((event) => event.kind === kind &&
        (tag === undefined || event.tag === tag))
      if (index < 0) return false
      resolve(events.splice(index, 1)[0])
      return true
    }
    if (!check()) {
      const timer = setInterval(() => { if (check()) clearInterval(timer) }, 20)
    }
  })

  async function script() {
    await act({ kind: 'replay.status' })
    await act({ kind: 'replay.control', playing: false })
    await act({ kind: 'replay.download', episodes: ['ereq_demo'],
      round: 'round_demo', tag: 'dl' })
    await seen('replay.downloads_finished')
    await act({ kind: 'replay.list' })
    await act({ kind: 'replay.open', episode: 'ereq_demo', tick: 240,
      paused: true, tag: 'open' })
    await seen('replay.opened', 'open')
    await act({ kind: 'replay.control', seconds: 40, speed: 4, playing: true,
      tag: 'seek' })
    await seen('replay.seek_finished', 'seek')
    await act({ kind: 'replay.camera', x: 20, y: 20, zoom: 30, view: 1,
      unit: 999999, tag: 'cam' })
    await seen('replay.camera_moved', 'cam')
    await act({ kind: 'replay.control', step_seconds: -15, playing: false,
      speed: 1, tag: 'rewind' })
    await seen('replay.seek_finished', 'rewind')
    await act({ kind: 'replay.status' })
    // A second replay replaces the first.
    await act({ kind: 'replay.open', episode: 'ereq_round_a', tag: 'second' })
    await seen('replay.closed')
    await seen('replay.opened', 'second')
    await act({ kind: 'replay.control', tick: 999999, speed: 16,
      playing: true, tag: 'end' })
    await seen('replay.ended')
    await act({ kind: 'replay.close', tag: 'bye' })
    await seen('replay.closed', 'bye')
    await act({ kind: 'replay.status' })
    log('script', 'done')
    process.exit(0)
  }

  socket.on('message', (raw) => {
    const frame = JSON.parse(raw.toString())
    if (!bound) {
      bound = true
      log('auth', frame.auth ? 'credential in first frame' : 'none')
      socket.send(JSON.stringify({ binding: { max_message_bytes: 1048576 } }))
      return
    }
    if (frame.method === undefined) {
      const resolve = waiting.get(frame.id)
      waiting.delete(frame.id)
      if (resolve) resolve(frame.result ?? frame.error)
      return
    }
    const reply = (result) => socket.send(JSON.stringify(
      { jsonrpc: '2.0', id: frame.id, result }))
    switch (frame.method) {
      case 'surface.event':
        if (frame.params.data.kind === 'client_guide') {
          log('guide', frame.params.data.guide.length, 'characters')
          reply({ data: { registered: true } })
        } else {
          log('event', frame.params.data)
          events.push(frame.params.data)
          reply({ data: {} })
        }
        break
      case 'session.open':
        reply({ session: { id: 'sess-1' } })
        setTimeout(script, 1500)
        break
      case 'chat.history':
        reply({ items: [], next_cursor: null })
        break
      case 'state.get':
        reply({ item: { id: 'sess-1', active_request_ids: [], pending: [] } })
        break
      default:
        log('unexpected', frame.method)
        reply({})
    }
  })
})

server.listen(0, '127.0.0.1', () => log('port', server.address().port))
setTimeout(() => { log('script', 'timed out'); process.exit(1) }, 120000)

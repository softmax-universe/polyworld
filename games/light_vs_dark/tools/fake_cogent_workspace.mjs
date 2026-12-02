// A scripted stand-in for Softmax and a cogent's workspace, for driving the
// real game end to end on one machine. It serves the account, workspace and
// replay routes over HTTP and plays the cogent on the AIDE socket: it sends
// the surface.act requests of docs/cogent-replays.md and
// docs/cogent-opponents.md in turn and prints each answer and every
// surface.event the game sends back, one JSON line each. The account starts
// with no cogent, so the game has to make one, and the session it opens has
// an earlier conversation to show. It exits 0 when the whole script ran and
// 1 after two minutes without.
//
//   node games/light_vs_dark/tools/fake_cogent_workspace.mjs \
//     <a replay file this build can play> <aide-sdk>/node_modules/ws \
//     <a policy this build can run, such as players/base.bas>
//
// See "Checks" in docs/cogent-replays.md for how to start the game against it.
import http from 'node:http'
import zlib from 'node:zlib'
import fs from 'node:fs'
import { randomUUID } from 'node:crypto'
import { createRequire } from 'node:module'

const [replayPath, wsPath, policyPath] = process.argv.slice(2)
const { WebSocketServer } = createRequire(import.meta.url)(wsPath)
const replay = fs.readFileSync(replayPath)
const policy = fs.readFileSync(policyPath)
const workspace = { provisioning_id: '58bda2da-38b3-4d5e-9f3a-0c1d2e3f4a5b',
  player_id: 'ply_1', status: 'ready' }
const mine = '11111111-1111-4111-8111-111111111111'
const theirs = '22222222-2222-4222-8222-222222222222'
let hasCogent = false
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
    json(hasCogent ? workspace : null)
  } else if (path === '/api/observatory/players') {
    json([{ id: 'ply_0', disabled_at: '2026-01-01T00:00:00Z' },
      { id: 'ply_1', is_default: true }])
  } else if (path === '/api/observatory/v2/cogents') {
    json({ cogent_id: 'ply_1', name: 'Player' })
  } else if (path === '/api/observatory/v2/cogents/ply_1/hermes') {
    hasCogent = request.method === 'PUT'
    json(workspace)
  } else if (path === '/api/observatory/v2/league-policy-memberships') {
    json([
      { is_champion: true, player: { name: 'Ada', owner_name: 'Ada L.' },
        policy_version: { id: mine, version: 3, label: 'rusher:v3',
          policy: { name: 'rusher' } } },
      { is_champion: false, player: { name: 'Bo', owner_name: null },
        policy_version: { id: theirs, version: 1, label: 'turtle:v1',
          policy: { name: 'turtle' } } },
    ])
  } else if (path === `/api/observatory/v2/policy-files/${mine}/download` ||
      (path === '/api/observatory/v2/policy-files/download' &&
        request.headers['x-use-elevated-privileges'] === 'true')) {
    // The owner's route for the account's own policy, the staff route for
    // anyone's. The link is fetched with no credential, like a signed one.
    json({ download_url: `http://${request.headers.host}/files/policy` })
  } else if (path === '/files/policy') {
    response.writeHead(request.headers.authorization ? 400 : 200)
    response.end(policy)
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
    // League opponents: the account's own policy and someone else's.
    await act({ kind: 'opponent.find', tag: 'find' })
    await seen('opponent.found', 'find')
    await act({ kind: 'opponent.download', policy_versions: [mine, theirs],
      tag: 'get' })
    await seen('opponent.downloads_finished')
    await act({ kind: 'opponent.list' })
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
        log('session.open', frame.id)
        reply({ session: { id: 'sess-1' } })
        setTimeout(script, 1500)
        break
      case 'chat.history': {
        // Without a cursor: the conversation an earlier run left, newest
        // first. With one: nothing new.
        log('history', frame.params.after_sequence ?? 'newest page')
        const said = (sequence, role, text, request_id) => ({ sequence,
          kind: 'message', request_id, message: { role,
            content: [{ type: 'text', text }] } })
        reply({ items: frame.params.after_sequence === undefined ? [
          said(4, 'assistant', 'Open with two workers on gold.', 'r2'),
          said(3, 'user', 'What should I build first?', 'r2'),
          said(2, 'assistant', 'Hello again.', 'r1'),
          said(1, 'user', 'Hello', 'r1')] : [], next_cursor: null })
        break
      }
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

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
import { createHash, randomUUID } from 'node:crypto'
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
// The cogent's artifact storage, by SHA-256: what was declared and the bytes.
const artifacts = new Map()
const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex')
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
  } else if (path.includes('/v2/cogents/ply_1/artifacts') ||
      path.startsWith('/storage/')) {
    const chunks = []
    request.on('data', (chunk) => chunks.push(chunk))
    request.on('end', () => storage(request, path, Buffer.concat(chunks), json,
      (status) => { response.writeHead(status); response.end('{}') }))
  } else {
    response.writeHead(404)
    response.end('{}')
  }
})

// The artifact routes as Softmax has them: small bytes inline, larger ones
// put to a storage link and then finished.
function storage(request, path, body, json, refuse) {
  const id = path.split('/').filter((part) => /^[0-9a-f]{64}$/.test(part))[0]
  const held = artifacts.get(id)
  const answer = (artifact, upload) => json({ sha256: artifact.sha256,
    kind: artifact.kind, size_bytes: artifact.size_bytes,
    stored: artifact.stored, upload })
  if (path.startsWith('/storage/')) {
    // A storage link carries no credential and needs its checksum header.
    if (!held || request.headers.authorization ||
        request.headers['x-amz-checksum-sha256'] !== held.checksum) {
      return refuse(403)
    }
    held.bytes = body
    return json({})
  }
  if (!request.headers.authorization) return refuse(401)
  if (request.method === 'POST' && path.endsWith('/artifacts')) {
    const declared = JSON.parse(body.toString())
    const artifact = { sha256: declared.sha256, kind: declared.kind,
      size_bytes: declared.size_bytes, stored: false,
      checksum: Buffer.from(declared.sha256, 'hex').toString('base64') }
    if (declared.content_base64 !== undefined) {
      artifact.bytes = Buffer.from(declared.content_base64, 'base64')
      if (artifact.bytes.length > 262144 ||
          artifact.bytes.length !== declared.size_bytes ||
          sha256(artifact.bytes) !== declared.sha256) return refuse(422)
      artifact.stored = true
    }
    artifacts.set(artifact.sha256, artifact)
    log('artifact', 'declared', artifact.kind, artifact.size_bytes,
      artifact.stored ? 'inline' : 'to storage')
    return answer(artifact, artifact.stored ? null : {
      url: `http://127.0.0.1:${server.address().port}/storage/${artifact.sha256}`,
      headers: { 'x-amz-checksum-sha256': artifact.checksum },
      expires_at: '2099-01-01T00:00:00Z' })
  }
  if (!held) return refuse(404)
  if (request.method === 'POST' && path.endsWith('/finish')) {
    if (!held.bytes || held.bytes.length !== held.size_bytes ||
        sha256(held.bytes) !== held.sha256) return refuse(409)
    held.stored = true
    log('artifact', 'finished', held.sha256)
    return answer(held, null)
  }
  if (!held.stored) return refuse(404)
  // What the cogent reads back.
  json({ sha256: held.sha256, kind: held.kind, size_bytes: held.size_bytes,
    content_base64: held.bytes.toString('base64'), url: null })
}

const sockets = new WebSocketServer({ server })
sockets.on('connection', (socket) => {
  let bound = false
  let surface = false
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
    // Every replay in the library is uploaded to the cogent's storage, then
    // read back the way the cogent would and compared with what was named.
    const library = await act({ kind: 'replay.list' })
    const upload = await act({ kind: 'replay.upload', tag: 'up',
      names: library.data.replays.map((entry) => entry.name) })
    await seen('replay.uploads_finished')
    for (const entry of upload.data.queued) {
      const read = await fetch(entry.fetch,
        { headers: { Authorization: 'Bearer cogent' } }).then((r) => r.json())
      const bytes = Buffer.from(read.content_base64, 'base64')
      log('artifact', 'read back', entry.name, bytes.length,
        sha256(bytes) === entry.sha256 && bytes.length === entry.bytes
          ? 'matches' : 'DIFFERS')
    }
    await act({ kind: 'replay.upload', name: 'no-such-replay' })
    // A view: one the client cannot draw is refused with the reason, and
    // one it can is shown.
    const view = (body) => ({ kind: 'display_view', session_id: 'sess-1',
      revision: 1, view: { version: 1, title: 'Last match', body } })
    await act(view([{ type: 'chart', points: [1, 2] }]))
    await act(view([{ type: 'text', text: 'You lost the east mine.' },
      { type: 'button', label: 'Show me', message: 'Open that replay.' }]))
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
        } else if (frame.params.data.kind === 'component_catalog') {
          log('components', frame.params.data.surface_id,
            frame.params.data.guide.length, 'characters')
          reply({ data: { registered: true } })
        } else if (frame.params.data.kind === 'current_view') {
          log('current_view', frame.params.data.session_id)
          reply({ data: { current: null } })
        } else if (!surface) {
          // As the hosted workspace does: an event belongs to a surface
          // session, and the user's chat session is not one.
          log('event refused', frame.params.data.kind)
          socket.send(JSON.stringify({ jsonrpc: '2.0', id: frame.id,
            error: { code: -32000, message: 'No surface session has this ' +
              'scope. Open one first.', data: { kind: 'not_found' } } }))
        } else {
          log('event', frame.params.data)
          events.push(frame.params.data)
          reply({ data: {} })
        }
        break
      case 'session.open':
        log('session.open', frame.params.source ?? 'user', frame.id)
        if (frame.params.source === 'surface') {
          // A policy's `aide act` reaches only a connection that follows a
          // surface session, so the script waits for this one.
          reply({ session: { id: 'surf-1', source: 'surface' } })
          if (!surface) setTimeout(script, 1500)
          surface = true
        } else {
          reply({ session: { id: 'sess-1' } })
        }
        break
      case 'state.list': {
        // The board, selected as the hosted workspace selects it: an item
        // belongs to a game, which is not the upload a scope names.
        log('state.list', frame.params.resource, frame.params.scope
          ? 'by scope' : frame.params.session_id ? 'by session' : 'whole')
        const board = { goals: [{ id: 'lvd:A-1', scope_id: 'lvd',
          session_ids: ['sess-1'], title: 'Reach the top three',
          status: 'active', summary: 'Rank 7 now.', revision: 1 }],
        tasks: [{ id: 'lvd:T-1', scope_id: 'lvd', goal_id: 'lvd:A-1',
          session_ids: ['a-website-chat'], revision: 1,
          title: 'Fix the opening', status: 'in_progress' }] }
        const { scope, scope_id, session_id } = frame.params
        const items = (board[frame.params.resource] ?? []).filter((item) =>
          (session_id === undefined || item.session_ids.includes(session_id)) &&
          (scope_id === undefined || item.scope_id === scope_id) &&
          (!scope || item.scope_id === (scope.coworld ?? 'general')))
        log('state.list', frame.params.resource, items.length, 'items')
        reply({ resource: frame.params.resource, epoch: 'e1', revision: 1,
          next_cursor: null, items })
        break
      }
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

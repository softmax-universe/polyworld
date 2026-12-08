// A scripted stand-in for Softmax and a cogent's workspace, for driving the
// real game end to end on one machine. It serves the account, workspace and
// replay routes over HTTP, and plays the cogent with the AIDE 2 test peer of
// the Softmax SDK (`tests/system/cogent-peer.mjs`): it uses the actuators
// and sensors of docs/cogent-replays.md and docs/cogent-opponents.md in
// turn, a view and the to-do list, and prints each answer and every event
// the game sends back, one JSON line each. The account starts with no
// cogent, so the game has to make one, and the thread has an earlier
// conversation to show. It exits 0 when the whole script ran and 1 when a
// step failed or two minutes passed.
//
//   node games/light_vs_dark/tools/fake_cogent_workspace.mjs \
//     <a replay file this build can play> <an aide-sdk checkout with npm ci> \
//     <a policy this build can run, such as players/base.bas>
//
// See "Checks" in docs/cogent-replays.md for how to start the game against it.
import http from 'node:http'
import net from 'node:net'
import zlib from 'node:zlib'
import fs from 'node:fs'
import { createHash } from 'node:crypto'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const [replayPath, sdkPath, policyPath] = process.argv.slice(2)
const { startCogentPeer } = await import(pathToFileURL(
  join(resolve(sdkPath), 'tests/system/cogent-peer.mjs')).href)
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
// Downloads, seeks and uploads take longer than the peer waits by default.
const patient = { timeoutMs: 60000 }

// The relay and the cogent. The thread has a past, which the game shows.
const peer = await startCogentPeer(patient)
peer.say('Hello again.')
peer.say('Open with two workers on gold.')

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

// Softmax serves the socket on the API's own address, so the game's upgrade
// arrives here and is handed to the peer as it came.
server.on('upgrade', (request, socket, head) => {
  log('socket', request.url)
  const relay = net.connect(peer.port, '127.0.0.1', () => {
    const lines = [`${request.method} ${request.url} HTTP/1.1`]
    for (let index = 0; index < request.rawHeaders.length; index += 2) {
      lines.push(`${request.rawHeaders[index]}: ${request.rawHeaders[index + 1]}`)
    }
    relay.write(lines.join('\r\n') + '\r\n\r\n')
    relay.write(head)
    relay.pipe(socket).pipe(relay)
  })
  const drop = () => { relay.destroy(); socket.destroy() }
  relay.on('error', drop)
  socket.on('error', drop)
})

const done = new Set()
/** The next event of `kind` (and `tag`) the game pushed, each handed out once. */
const seen = (kind, tag) => peer.until(() => {
  for (const { frame } of peer.senses('client_events')) {
    for (const [index, event] of frame.params.events.entries()) {
      const id = `${frame.params.seq}:${index}`
      if (!done.has(id) && event.kind === kind &&
          (tag === undefined || event.tag === tag)) {
        done.add(id)
        log('event', event)
        return event
      }
    }
  }
}, { ...patient, what: `the event ${kind}` })
const answered = (what, args, answer) => {
  log(what, args ?? {}, '->', answer.error ?? answer.result)
  return answer
}
/** Uses an actuator. The answer is its result, or the error it refused with. */
const act = async (actuator, args) =>
  answered(actuator, args, await peer.act(actuator, args, patient))
const pull = async (sensor, args) =>
  answered(sensor, args, await peer.pull(sensor, args, patient))

async function script() {
  const { frame } = await peer.hello(patient)
  log('hello', frame.params.app.id, frame.params.guide.length, 'characters',
    frame.params.actuators.length, 'actuators', frame.params.sensors.length,
    'sensors')
  await peer.subscribe('client_events', undefined, patient)
  // A replay opens from the home menu, so wait for the player to be there.
  await peer.until(async () =>
    (await peer.pull('playback')).result?.value.screen === 'menu',
    { ...patient, what: 'the home menu' })
  await pull('playback')
  await act('replay_control', { playing: false })
  await act('replay_download', { episodes: ['ereq_demo'], round: 'round_demo',
    tag: 'dl' })
  await seen('replay_downloads_finished')
  await pull('replay_library')
  await act('replay_open', { episode: 'ereq_demo', tick: 240, paused: true,
    tag: 'open' })
  await seen('replay_opened', 'open')
  await act('replay_control', { seconds: 40, speed: 4, playing: true,
    tag: 'seek' })
  await seen('replay_seek_finished', 'seek')
  await act('replay_camera', { x: 20, y: 20, zoom: 30, view: 1, unit: 999999,
    tag: 'cam' })
  await seen('replay_camera_moved', 'cam')
  await act('replay_control', { step_seconds: -15, playing: false, speed: 1,
    tag: 'rewind' })
  await seen('replay_seek_finished', 'rewind')
  await pull('playback')
  // A second replay replaces the first.
  await act('replay_open', { episode: 'ereq_round_a', tag: 'second' })
  await seen('replay_closed')
  await seen('replay_opened', 'second')
  await act('replay_control', { tick: 999999, speed: 16, playing: true,
    tag: 'end' })
  await seen('replay_ended')
  await act('replay_close', { tag: 'bye' })
  await seen('replay_closed', 'bye')
  await pull('playback')
  // Every replay in the library is uploaded to the cogent's storage, then
  // read back the way the cogent would and compared with what was named.
  const library = await pull('replay_library')
  const upload = await act('replay_upload', { tag: 'up',
    names: library.result.value.replays.map((entry) => entry.name) })
  await seen('replay_uploads_finished')
  for (const entry of upload.result.result.queued) {
    const read = await fetch(entry.fetch,
      { headers: { Authorization: 'Bearer cogent' } }).then((r) => r.json())
    const bytes = Buffer.from(read.content_base64, 'base64')
    log('artifact', 'read back', entry.name, bytes.length,
      sha256(bytes) === entry.sha256 && bytes.length === entry.bytes
        ? 'matches' : 'DIFFERS')
  }
  await act('replay_upload', { name: 'no-such-replay' })
  // A view: one the client cannot draw is refused with the reason, and
  // one it can is shown.
  const view = (body) => ({ version: 1, title: 'Last match', body })
  await act('display_view', view([{ type: 'chart', points: [1, 2] }]))
  await act('display_view', view([
    { type: 'text', text: 'You lost the east mine.' },
    { type: 'button', label: 'Show me', message: 'Open that replay.' }]))
  // The to-do list the Plan tab shows.
  const todo = await act('todo_create', { text: 'Fix the opening' })
  await act('todo_create', { text: 'Scout earlier', state: 'doing',
    note: 'From 2:00' })
  await act('todo_done', { id: todo.result.result.id })
  await pull('todos')
  // League opponents: the account's own policy and someone else's.
  await act('opponent_find', { tag: 'find' })
  await seen('opponent_found', 'find')
  await pull('league_entrants')
  await act('opponent_download', { policy_versions: [mine, theirs],
    tag: 'get' })
  await seen('opponent_downloads_finished')
  await pull('opponents')
}

server.listen(0, '127.0.0.1', () => log('port', server.address().port))
setTimeout(() => { log('script', 'timed out'); process.exit(1) }, 120000)
try {
  await script()
  log('script', 'done')
  process.exit(0)
} catch (error) {
  log('script', 'failed', error.message)
  process.exit(1)
}

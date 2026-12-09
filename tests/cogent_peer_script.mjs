/**
 * The cogent's side of `test_cogents.nim`: the AIDE 2 test peer of the Softmax SDK (`tests/system/cogent-peer.mjs`
 * in the checkout AIDE_SDK names), driven as a module against Light vs Dark's own registration. It prints
 * `{"port":n}` once the peer listens and one report line, `{ ok, steps }`, when it has ended.
 *
 * The test plays the person and the game. It is cued through the chat: it says "Hello" once connected, answers
 * the cogent's question, switches the policy off and on when told to, and leaves the match when told to. No
 * frame loop reports what is on screen in it, so `playback` says the screen is `other` throughout.
 */
import { join } from 'node:path'
import { setTimeout as sleep } from 'node:timers/promises'
import { pathToFileURL } from 'node:url'
import { isDeepStrictEqual } from 'node:util'

const { startCogentPeer } = await import(pathToFileURL(join(process.env.AIDE_SDK, 'tests/system/cogent-peer.mjs')).href)
const peer = await startCogentPeer()
// The thread has a past, which a game that has just started shows first.
peer.say('Earlier.')
console.log(JSON.stringify({ port: peer.port }))

const miner = `
index = 0
while index < obsCount
  if obsKind(index) = 2 and obsOwner(index) = selfPlayer then
    if obsSub(index) = 0 and obsIdle(index) = 1 then
      mine = nearestMine(obsX(index), obsY(index))
      if mine <> 0 then
        taken = harvest(obsId(index), mine, 0)
      end if
    end if
  end if
  index = index + 1
wend
print worldTick
`
// Passes the 48 ticks of its trial, and breaks its budget in a longer match.
const late = 'if worldTick > 60 then\n  while 1 = 1\n  wend\nend if\n'

const show = value => JSON.stringify(value)
const check = (condition, message) => {
  if (!condition) throw new Error(message)
}
const expectResult = (answer, result, what) =>
  check(isDeepStrictEqual(answer.result, result), `${what} answered ${show(answer.error ?? answer.result)}, not ${show(result)}`)
const expectKind = (answer, kind, what) =>
  check(answer.error?.data?.code === kind && answer.error.code === -32000, `${what} answered ${show(answer.error ?? answer.result)}, not the error ${kind}`)
const submit = (name, source) => peer.act('submit_policy', { name, source })
/** Pulls `sensor` until its value is what `expected` says. */
const reads = async (sensor, expected, what) => {
  let last
  try {
    return await peer.until(async () => {
      last = await peer.pull(sensor)
      return last.result && expected(last.result.value) && last.result.value
    }, { what })
  } catch (error) {
    throw new Error(`${error.message} ${sensor} last answered ${show(last?.error ?? last?.result)}`)
  }
}

const steps = {
  async hello() {
    const { app, coworld, guide, sensors, actuators } = (await peer.hello()).frame.params
    check(app.id === 'polyworld-lvd' && app.kind === 'game', `app is ${show(app)}`)
    check(coworld?.id?.startsWith('cow_') && coworld.league?.startsWith('league_'), `coworld is ${show(coworld)}`)
    for (const word of ['submit_policy', 'policy_status', 'policies', 'match', 'local matches only', '/cogent', 'todo_create', 'display_view', 'client_events',
      'replay_open', 'replay_library', 'opponent_download'])
      check(guide.includes(word), `the guide does not mention ${word}`)
    for (const word of ['policy_create', 'policy_update', 'policy_list', 'surface.act', 'surface.event', 'replay.open', '/approve'])
      check(!guide.includes(word), `the guide still mentions ${word}`)
    const parts = sensor => ({ subscribe: sensor.subscribe ?? null, pull: Boolean(sensor.pull) })
    check(isDeepStrictEqual(Object.fromEntries(sensors.map(sensor => [sensor.name, parts(sensor)])), {
      policies: { subscribe: null, pull: true },
      match: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      policy_status: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      replay_library: { subscribe: null, pull: true },
      replay_log: { subscribe: null, pull: true },
      opponents: { subscribe: null, pull: true },
      league_entrants: { subscribe: null, pull: true },
      playback: { subscribe: { reports: 'state', min_interval_ms: 1000 }, pull: true },
      client_events: { subscribe: { reports: 'events', min_interval_ms: 250 }, pull: false },
      todos: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      view_gifs: { subscribe: null, pull: true },
    }), `the sensors are ${show(sensors.map(sensor => [sensor.name, parts(sensor)]))}`)
    // The player's own switch is not the cogent's to use, and what only reads is a sensor.
    const names = actuators.map(actuator => actuator.name).sort()
    check(isDeepStrictEqual(names, ['display_view', 'opponent_download', 'opponent_find', 'replay_camera', 'replay_close', 'replay_control', 'replay_download',
      'replay_open', 'replay_upload', 'submit_policy', 'todo_create', 'todo_done', 'todo_remove', 'todo_update']), `the actuators are ${show(names)}`)
    const named = name => actuators.find(actuator => actuator.name === name)
    check(isDeepStrictEqual(named('submit_policy').args.required, ['name', 'source']) && named('submit_policy').result.properties.version, 'submit_policy has no schemas')
    // The cogent's view writer reads the guide to the components from the actuator's description, and the view's shape from its arguments.
    check(named('display_view').description.includes('"type": "checklist"') && named('display_view').args.properties.body.maxItems === 80, 'display_view does not carry the component guide')
    for (const item of [...sensors, ...actuators]) check(item.description.length > 0, `${item.name} has no description`)
    for (const actuator of actuators) check(actuator.args?.type === 'object', `the actuator ${actuator.name} has no arguments schema`)
    for (const name of ['policies', 'match', 'policy_status', 'playback', 'todos', 'client_events'])
      check(sensors.find(sensor => sensor.name === name).value, `the sensor ${name} has no value schema`)
    // The game reads the thread's newest messages: all of a thread this short.
    const history = await peer.waitFor(frame => frame.method === 'chat.history', { what: 'chat.history after the hello' })
    check(history.frame.params.after_seq === 0, `chat.history asked after_seq ${history.frame.params.after_seq}`)
  },
  async chat() {
    const hello = await peer.waitFor(frame => frame.method === 'chat.send', { what: 'the person\'s message' })
    check(isDeepStrictEqual(hello.frame.params, { text: 'Hello', context: { screen: 'match' } }), `chat.send carried ${show(hello.frame.params)}, not the message and its context`)
    peer.say('Which league?', { asks: true })
    const answer = await peer.waitFor(frame => frame.method === 'chat.send', { what: 'the answer' })
    check(isDeepStrictEqual(answer.frame.params, { text: 'The autumn league.' }), `the answer was ${show(answer.frame.params)}`)
    peer.say('Good luck.')
    check(isDeepStrictEqual(peer.thread.messages.map(message => message.text), ['Earlier.', 'Hello', 'Which league?', 'The autumn league.', 'Good luck.']),
      `the thread is ${show(peer.thread.messages.map(message => message.text))}`)
  },
  async match_subscription() {
    // Faster than the game pushes: it keeps its own interval.
    expectResult(await peer.subscribe('match', 100), { interval_ms: 250 }, 'subscribe match')
    const first = (await peer.sense('match')).frame.params
    check(first.seq === 1 && first.value.in_match === true && first.value.networked === false, `the first push was ${show(first)}`)
    check(first.value.seat === 0 && first.value.players.length === 2 && first.value.player === first.value.players[0], `the first push was ${show(first)}`)
    const second = (await peer.sense('match')).frame.params
    check(second.seq === 2 && second.value.tick > first.value.tick, `the match went from tick ${first.value.tick} to ${show(second)}`)
    const pulled = (await peer.pull('match')).result.value
    check(pulled.in_match === true && pulled.tick >= second.value.tick && isDeepStrictEqual(pulled.players, first.value.players), `pull match answered ${show(pulled)}`)
  },
  async nothing_submitted() {
    expectResult(await peer.pull('policy_status'), { value: { state: 'none' } }, 'pull policy_status')
    expectResult(await peer.pull('policies'), { value: { policies: [] } }, 'pull policies')
  },
  async bad_policies() {
    const broken = await submit('miner', 'index = \nwhile wend (')
    expectKind(broken, 'invalid', 'a policy that does not compile')
    check(broken.error.message.includes('line 1'), `the compiler's message was ${show(broken.error.message)}`)
    const unknown = await submit('miner', 'mine = nearestGoldVein(12)\n')
    expectKind(unknown, 'failed', 'a policy the trial stops')
    check(unknown.error.message.includes('trial match'), `the trial's message was ${show(unknown.error.message)}`)
    expectKind(await submit('miner', ''), 'invalid', 'an empty policy')
    expectKind(await peer.act('submit_policy', { source: miner }), 'invalid', 'a policy without a name')
    // What the game held, nothing, is unchanged.
    expectResult(await peer.pull('policies'), { value: { policies: [] } }, 'pull policies')
    expectResult(await peer.pull('policy_status'), { value: { state: 'none' } }, 'pull policy_status')
  },
  async good_policy() {
    expectResult(await submit('miner', miner), { result: { name: 'miner', version: 1 } }, 'submit miner')
    const running = await reads('policy_status', value => value.state === 'running' && value.decisions > 0 && value.prints?.length > 0, 'the policy to run')
    check(running.name === 'miner' && running.version === 1 && running.last_instructions > 0 && !('error' in running), `policy_status is ${show(running)}`)
    // The same name again replaces it; another name is another policy, and the last one submitted runs.
    const second = miner + '\nmarker = 1\n'
    expectResult(await submit('miner', second), { result: { name: 'miner', version: 2 } }, 'submit miner again')
    expectResult(await peer.pull('policies'), { value: { policies: [{ name: 'miner', version: 2, active: true }] } }, 'pull policies')
    expectResult(await peer.pull('policies', { name: 'miner' }), { value: { name: 'miner', version: 2, active: true, source: second } }, 'pull policies by name')
    expectKind(await peer.pull('policies', { name: 'nope' }), 'not_found', 'pull of a policy the game does not hold')
    expectResult(await submit('scout', miner), { result: { name: 'scout', version: 1 } }, 'submit scout')
    expectResult(await peer.pull('policies'), { value: { policies: [{ name: 'miner', version: 2, active: false }, { name: 'scout', version: 1, active: true }] } }, 'pull policies')
    await reads('policy_status', value => value.name === 'scout' && value.state === 'running', 'the newer policy to run')
  },
  async player_switch() {
    // The switch is the player's, typed in the game. The cogent sees its effect.
    peer.say('Switch it off.')
    await reads('policy_status', value => value.state === 'off' && value.name === 'scout', 'the policy to be switched off')
    peer.say('Switch it on.')
    await reads('policy_status', value => value.state === 'running', 'the policy to be switched on')
  },
  async policy_stops() {
    expectResult(await peer.subscribe('policy_status', 250), { interval_ms: 250 }, 'subscribe policy_status')
    expectResult(await submit('late', late), { result: { name: 'late', version: 1 } }, 'submit late')
    // The cogent learns that its policy stopped from the sensor, without a message from the person.
    const stopped = await peer.waitFor(frame => frame.method === 'sense' && frame.params.sensor === 'policy_status' && frame.params.value.state === 'stopped',
      { what: 'a push of policy_status that says the policy stopped' })
    const { value } = stopped.frame.params
    check(value.name === 'late' && value.version === 1 && value.error.includes('limit'), `the push was ${show(value)}`)
  },
  async todo_list() {
    expectResult(await peer.pull('todos'), { value: { todos: [] } }, 'pull todos')
    expectResult(await peer.subscribe('todos'), { interval_ms: 250 }, 'subscribe todos')
    check(isDeepStrictEqual((await peer.sense('todos')).frame.params.value, { todos: [] }), 'the first push of todos was not the empty list')
    expectResult(await peer.act('todo_create', { text: 'Fix the opening' }), { result: { id: 1, text: 'Fix the opening', state: 'todo' } }, 'todo_create')
    expectResult(await peer.act('todo_create', { text: 'Scout earlier', state: 'doing', note: 'From 2:00' }),
      { result: { id: 2, text: 'Scout earlier', state: 'doing', note: 'From 2:00' } }, 'todo_create with a state and a note')
    expectKind(await peer.act('todo_create', {}), 'invalid', 'a to-do without text')
    expectKind(await peer.act('todo_create', { text: 'x', state: 'soon' }), 'invalid', 'a to-do in an unknown state')
    expectResult(await peer.act('todo_update', { id: 1, note: 'Waiting for a match' }),
      { result: { id: 1, text: 'Fix the opening', state: 'todo', note: 'Waiting for a match' } }, 'todo_update')
    expectKind(await peer.act('todo_update', { id: 9, text: 'x' }), 'not_found', 'a change to a to-do that is not there')
    expectResult(await peer.act('todo_done', { id: 2 }), { result: { id: 2, text: 'Scout earlier', state: 'done', note: 'From 2:00' } }, 'todo_done')
    expectResult(await peer.act('todo_remove', { id: 1 }), { result: {} }, 'todo_remove')
    expectKind(await peer.act('todo_remove', { id: 1 }), 'not_found', 'a second removal')
    const list = { todos: [{ id: 2, text: 'Scout earlier', state: 'done', note: 'From 2:00' }] }
    expectResult(await peer.pull('todos'), { value: list }, 'pull todos')
    // The cogent's other parts learn of a change from the sensor.
    await peer.waitFor(frame => frame.method === 'sense' && frame.params.sensor === 'todos' && isDeepStrictEqual(frame.params.value, list),
      { what: 'a push of todos with the list as it is' })
  },
  async view() {
    const view = { version: 1, title: 'Last match', body: [{ type: 'heading', text: 'What went wrong' }, { type: 'progress', label: 'Second barracks', value: 0.6 }] }
    expectResult(await peer.act('display_view', view), { result: { shown: true } }, 'display_view')
    // A view that breaks the guide is refused with what is wrong, for its writer to write it again.
    const refused = await peer.act('display_view', { version: 1, body: [{ type: 'chart' }] })
    expectKind(refused, 'invalid', 'a view with an unknown component')
    check(refused.error.message.includes('Node 1') && refused.error.message.includes('chart'), `the refusal said ${show(refused.error.message)}`)
    // A GIF sent as data is decoded before the answer, and the cogent reads back how it is doing.
    const gif = 'R0lGODlhEAAQAPEAAMgoKCg8yPDw8AAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAFAAAACwAAAAAEAAQAAACJoQhKYfKug58TlYzLUyU64hdjReSI3gyHZqVrNim3xrX8G3auVgAACH5BAAeAAAALAAAAAAQABAAAAImjCMph8q6DnxOVjMtTJTriF2NF5IjeDIdmpWs2KbfGtfwbdq5WAAAOw=='
    expectResult(await peer.act('display_view', { version: 1, title: 'Last match', body: [{ type: 'gif', data: gif, caption: 'The fight' }] }), { result: { shown: true } }, 'a view with a GIF')
    expectResult(await peer.pull('view_gifs'), { value: { gifs: [{ source: 'data', state: 'ready', width: 16, height: 16, frames: 2, seconds: 0.5 }] } }, 'pull view_gifs')
    const unread = await peer.act('display_view', { version: 1, body: [{ type: 'gif', data: 'bm90IGEgZ2lm' }] })
    expectKind(unread, 'invalid', 'a view with data that is no GIF')
    check(unread.error.message.includes('Node 1'), `the refusal said ${show(unread.error.message)}`)
  },
  async replays() {
    expectResult(await peer.pull('playback'), { value: { screen: 'other' } }, 'pull playback')
    const library = await peer.pull('replay_library')
    check(isDeepStrictEqual(library.result?.value, { replays: [], total: 0 }), `pull replay_library answered ${show(library.error ?? library.result)}`)
    expectResult(await peer.pull('opponents'), { value: { opponents: [], total: 0 } }, 'pull opponents')
    // Each refusal has the kind that says whose doing it is.
    expectKind(await peer.pull('replay_log', { name: 'nothing' }), 'not_found', 'the log of a replay that is not there')
    expectKind(await peer.act('replay_open', {}), 'invalid', 'replay_open without a name')
    const open = await peer.act('replay_open', { name: 'nothing' })
    expectKind(open, 'forbidden', 'replay_open away from the home menu')
    check(open.error.message.includes('home menu'), `the refusal said ${show(open.error.message)}`)
    expectKind(await peer.act('replay_control', { playing: false }), 'failed', 'replay_control with no replay on screen')
    expectKind(await peer.act('replay_download', { episodes: ['not an id'] }), 'invalid', 'replay_download of something that is no episode id')
  },
  async events() {
    expectResult(await peer.subscribe('client_events'), { interval_ms: 250 }, 'subscribe client_events')
    // The stand-in relay has no Softmax behind it, so the listing fails, and says so in its event.
    const before = await peer.pull('league_entrants')
    check(before.result?.value.league?.startsWith('league_') && !('found' in before.result.value), `pull league_entrants answered ${show(before.error ?? before.result)}`)
    const found = await peer.act('opponent_find', { tag: 'who' })
    check(found.result?.result?.league?.startsWith('league_'), `opponent_find answered ${show(found.error ?? found.result)}`)
    const push = (await peer.sense('client_events')).frame.params
    const event = push.events[0]
    check(push.seq === 1 && push.dropped === 0 && push.events.length === 1, `the push was ${show(push)}`)
    check(event.kind === 'opponent_found' && event.tag === 'who' && event.ok === false && event.playback.screen === 'other', `the event was ${show(event)}`)
    // An agent that follows no events reads the same listing back.
    const read = (await peer.pull('league_entrants')).result?.value.found
    check(read?.tag === 'who' && read.ok === false && read.error === event.error, `pull league_entrants answered ${show(read)}`)
  },
  async match_over() {
    const from = peer.mark()
    peer.say('Leave the match.')
    const left = await peer.waitFor(frame => frame.method === 'sense' && frame.params.sensor === 'match' && frame.params.value.in_match === false,
      { from, what: 'a push of match that says no match is on' })
    check(isDeepStrictEqual(left.frame.params.value, { in_match: false }), `the push was ${show(left.frame.params.value)}`)
    expectResult(await peer.pull('match'), { value: { in_match: false } }, 'pull match')
    // Nothing runs with no match on, and why the policy stopped can still be read.
    const after = await reads('policy_status', value => !('decisions' in value), 'the policy to be out of the match')
    check(after.state === 'stopped' && after.error.includes('limit'), `policy_status is ${show(after)}`)
    await sleep(100)
  },
}

const report = { ok: true, steps: [] }
for (const [name, run] of Object.entries(steps)) {
  try {
    await run()
    report.steps.push({ name, ok: true })
  } catch (error) {
    report.ok = false
    report.steps.push({ name, ok: false, error: error.message })
  }
}
report.effects = peer.state.effects
report.tokens = peer.connections.map(connection => connection.token)
report.paths = peer.connections.map(connection => connection.path)
await peer.close()
process.stdout.write(JSON.stringify(report) + '\n', () => process.exit(report.ok ? 0 : 1))

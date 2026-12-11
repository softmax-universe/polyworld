/**
 * The cogent's side of `test_cogents.nim`: the AIDE 2 test peer of the Softmax SDK (`tests/system/cogent-peer.mjs`
 * in the checkout AIDE_SDK names), driven as a module against Light vs Dark's own registration. It prints
 * `{"port":n}` once the peer listens and one report line, `{ ok, steps }`, when it has ended.
 *
 * The test plays the person and the game. It is cued through the chat: it says "Hello" once connected, answers
 * the cogent's question, starts a match with a stored policy on its bot seat when told to, and leaves the match
 * when told to. No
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
// Told its quota through its inbox, it counts its ticks.
const knobs = miner + `if quota = 0 then quota = 5
message$ = pullMailbox$()
while message$ <> ""
  if mailboxId() = mailboxSelf() and left$(message$, 6) = "quota " then quota = asc(mid$(message$, 7, 1)) - 48
  message$ = pullMailbox$()
wend
ticks = ticks + 1
`
// For a bot seat: told its quota as knobs is, it counts its ticks and says so twice a second.
const rival = `if quota = 0 then quota = 5
message$ = pullMailbox$()
while message$ <> ""
  if mailboxId() = mailboxSelf() and left$(message$, 6) = "quota " then quota = asc(mid$(message$, 7, 1)) - 48
  message$ = pullMailbox$()
wend
ticks = ticks + 1
beat = beat + 1
if beat = 12 then
  print "rival "; ticks
  beat = 0
end if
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
const policies = async () => (await peer.pull('policies')).result.value.policies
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
    for (const word of ['submit_policy', 'policies', 'match', 'Bot policy', 'Cogent: <name> v<version>', 'bot_seats', 'steer_policy', 'policy_state', 'todo_create',
      'display_view', 'client_events', 'replay_open', 'replay_library', 'opponent_download'])
      check(guide.includes(word), `the guide does not mention ${word}`)
    // Nothing of the policy that ran on the user's own seat is left for the cogent to read.
    const gone = ['policy_create', 'policy_update', 'policy_list', 'surface.act', 'surface.event', 'replay.open', '/approve', 'policy_status', '/policy', '/cogent',
      'replay_log', 'policy_log', 'ANNOTATE', 'on the user\'s own seat', 'local matches only']
    for (const word of gone) check(!guide.includes(word), `the guide still mentions ${word}`)
    const parts = sensor => ({ subscribe: sensor.subscribe ?? null, pull: Boolean(sensor.pull) })
    check(isDeepStrictEqual(Object.fromEntries(sensors.map(sensor => [sensor.name, parts(sensor)])), {
      policies: { subscribe: null, pull: true },
      match: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      policy_state: { subscribe: null, pull: true },
      policy_prints: { subscribe: { reports: 'events', min_interval_ms: 250 }, pull: false },
      bot_seats: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      bot_seat_states: { subscribe: { reports: 'state', min_interval_ms: 1000 }, pull: false },
      bot_view: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      bot_map: { subscribe: null, pull: true },
      screen: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      ui: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      replay_library: { subscribe: null, pull: true },
      opponents: { subscribe: null, pull: true },
      league_entrants: { subscribe: null, pull: true },
      playback: { subscribe: { reports: 'state', min_interval_ms: 1000 }, pull: true },
      client_events: { subscribe: { reports: 'events', min_interval_ms: 250 }, pull: false },
      todos: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      view_gifs: { subscribe: null, pull: true },
    }), `the sensors are ${show(sensors.map(sensor => [sensor.name, parts(sensor)]))}`)
    // What only reads is a sensor.
    const names = actuators.map(actuator => actuator.name).sort()
    check(isDeepStrictEqual(names, ['display_view', 'opponent_download', 'opponent_find', 'replay_camera', 'replay_close', 'replay_control', 'replay_download',
      'replay_open', 'replay_upload', 'steer_policy', 'submit_policy', 'todo_create', 'todo_done', 'todo_remove', 'todo_update', 'ui_press', 'ui_set',
      'watch_seat']), `the actuators are ${show(names)}`)
    const named = name => actuators.find(actuator => actuator.name === name)
    check(isDeepStrictEqual(named('submit_policy').args.required, ['name']) && named('submit_policy').args.properties.edits && named('submit_policy').result.properties.seats, 'submit_policy has no schemas')
    check(isDeepStrictEqual(named('steer_policy').args.required, ['seat', 'text']), 'steer_policy does not need a seat')
    check(isDeepStrictEqual(sensors.find(sensor => sensor.name === 'policy_state').pull.args.required, ['seat']), 'policy_state does not need a seat')
    for (const item of [...sensors, ...actuators])
      for (const word of gone) check(!JSON.stringify(item).includes(word), `${item.name} still mentions ${word}`)
    // The cogent's view writer reads the guide to the components from the actuator's description, and the view's shape from its arguments.
    check(named('display_view').description.includes('"type": "checklist"') && named('display_view').args.properties.body.maxItems === 80, 'display_view does not carry the component guide')
    for (const item of [...sensors, ...actuators]) check(item.description.length > 0, `${item.name} has no description`)
    for (const actuator of actuators) check(actuator.args?.type === 'object', `the actuator ${actuator.name} has no arguments schema`)
    for (const name of ['policies', 'match', 'policy_state', 'policy_prints', 'bot_seats', 'playback', 'todos', 'client_events'])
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
    expectResult(await peer.pull('policies'), { value: { policies: [] } }, 'pull policies')
    // The match has one bot, on seat 1, and this client runs it. It is no policy of the cogent's. The user's seat is not a bot seat.
    const listed = (await peer.pull('bot_seats')).result.value.seats
    check(listed.length === 1 && listed[0].seat === 1 && listed[0].state === 'running' && listed[0].unread === 0 && listed[0].player.length > 0 && !('name' in listed[0]),
      `bot_seats is ${show(listed)}`)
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
    expectKind(await submit('x'.repeat(65), miner), 'invalid', 'a policy with too long a name')
    // What was stored, nothing, is unchanged.
    expectResult(await peer.pull('policies'), { value: { policies: [] } }, 'pull policies')
  },
  async good_policy() {
    // A policy is stored for the user to pick. No seat runs it, so none changes.
    expectResult(await submit('miner', miner), { result: { name: 'miner', version: 1, seats: [] } }, 'submit miner')
    // The same name again replaces it; another name is another policy.
    const second = miner + '\nmarker = 1\n'
    expectResult(await submit('miner', second), { result: { name: 'miner', version: 2, seats: [] } }, 'submit miner again')
    expectResult(await peer.pull('policies'), { value: { policies: [{ name: 'miner', version: 2 }] } }, 'pull policies')
    expectResult(await peer.pull('policies', { name: 'miner' }), { value: { name: 'miner', version: 2, source: second } }, 'pull policies by name')
    expectKind(await peer.pull('policies', { name: 'nope' }), 'not_found', 'pull of a policy that is not stored')
    expectResult(await submit('knobs', knobs), { result: { name: 'knobs', version: 1, seats: [] } }, 'submit knobs')
    check(isDeepStrictEqual(await policies(), [{ name: 'knobs', version: 1 }, { name: 'miner', version: 2 }]), `policies is ${show(await policies())}`)
    // A refused one leaves what is stored.
    expectKind(await submit('miner', 'index = \nwhile wend ('), 'invalid', 'a new version that does not compile')
    expectResult(await peer.pull('policies', { name: 'miner' }), { value: { name: 'miner', version: 2, source: second } }, 'pull policies by name')
    // The bot of the match is not one of them, and plays on.
    const seats = (await peer.pull('bot_seats')).result.value.seats
    check(seats.length === 1 && !('name' in seats[0]) && seats[0].state === 'running', `bot_seats is ${show(seats)}`)
  },
  async bot_seats() {
    const listed = (await peer.pull('bot_seats')).result.value.seats
    const original = (await peer.pull('policy_state', { seat: 1 })).result.value
    check(original.seat === 1 && original.globals.beat > 0 && original.decisions > 0 && !('name' in original), `policy_state of seat 1 is ${show(original)}`)
    // A program is reached by its seat, and by nothing else.
    expectKind(await peer.act('steer_policy', { text: 'quota 7' }), 'invalid', 'text for no seat')
    expectKind(await peer.pull('policy_state'), 'invalid', 'the state of no seat')
    expectKind(await peer.act('steer_policy', { seat: 1, text: '' }), 'invalid', 'steer with no text')
    expectKind(await peer.pull('policy_state', { seat: 1, names: 'quota' }), 'invalid', 'names that are not a list')
    // A seat this client runs no bot on is refused, and so is a program the game cannot run. Nothing is stored, and the bot plays on.
    expectKind(await peer.act('submit_policy', { name: 'rival', seat: 0, source: rival }), 'forbidden', 'a program for the user\'s seat')
    expectKind(await peer.act('steer_policy', { seat: 0, text: 'quota 7' }), 'forbidden', 'text for the user\'s seat')
    expectKind(await peer.pull('policy_state', { seat: 0 }), 'forbidden', 'the state of the user\'s seat')
    expectKind(await peer.pull('policy_state', { seat: 9 }), 'not_found', 'the state of a seat the match does not have')
    expectKind(await peer.act('steer_policy', { seat: 'one', text: 'quota 7' }), 'invalid', 'a seat that is no index')
    expectKind(await peer.act('submit_policy', { name: 'rival', seat: 1, source: 'index = \nwhile wend (' }), 'invalid', 'a program that does not compile')
    expectKind(await peer.act('submit_policy', { name: 'rival', seat: 1, edits: [{ old: 'a', new: 'b' }] }), 'not_found', 'edits to a policy that is not stored')
    check((await policies()).every(policy => policy.name !== 'rival'), `policies is ${show(await policies())}`)
    // Followed: a new program on the seat is pushed, with no pull.
    expectResult(await peer.subscribe('bot_seats', 250), { interval_ms: 250 }, 'subscribe bot_seats')
    const first = (await peer.sense('bot_seats')).frame.params
    check(first.seq === 1 && isDeepStrictEqual(first.value.seats, listed), `the first push was ${show(first)}`)
    const from = peer.mark()
    expectResult(await peer.act('submit_policy', { name: 'rival', seat: 1, source: rival }), { result: { name: 'rival', version: 1, seats: [1] } }, 'put rival on seat 1')
    const changed = await peer.waitFor(frame => frame.method === 'sense' && frame.params.sensor === 'bot_seats' && frame.params.value.seats[0]?.name === 'rival',
      { from, what: 'a push of bot_seats with the new program' })
    check(changed.frame.params.value.seats[0].version === 1 && changed.frame.params.value.seats[0].state === 'running', `the push was ${show(changed.frame.params.value)}`)
    // It is stored like any policy of the cogent's, for the user to pick in a later match.
    expectResult(await peer.pull('policies', { name: 'rival' }), { value: { name: 'rival', version: 1, source: rival } }, 'pull rival')
    // Told by seat, and read back by seat.
    const state = async () => (await peer.pull('policy_state', { seat: 1, names: ['quota', 'Ticks', 'nope'] })).result.value
    expectResult(await peer.act('steer_policy', { seat: 1, text: 'quota 7' }), { result: { seat: 1, unread: 1 } }, 'tell seat 1')
    const told = await peer.until(async () => {
      const value = await state()
      return value.globals.quota === 7 && value
    }, { what: 'the program of seat 1 to read what it was told' })
    check(told.name === 'rival' && told.version === 1 && told.seat === 1 && told.globals.ticks > 0 && isDeepStrictEqual(told.unknown, ['nope']) && isDeepStrictEqual(told.arrays, {}),
      `policy_state of seat 1 is ${show(told)}`)
    // Its prints and its globals are pushed too.
    const printing = peer.mark()
    expectResult(await peer.subscribe('policy_prints', 250), { interval_ms: 250 }, 'subscribe policy_prints')
    const push = await peer.waitFor(frame => frame.method === 'sense' && frame.params.sensor === 'policy_prints', { from: printing, what: 'a push of what the bot printed' })
    check(push.frame.params.events.every(line => line.seat === 1 && line.tick > 0 && line.text.startsWith('rival ')), `the push was ${show(push.frame.params)}`)
    expectResult(await peer.subscribe('bot_seat_states', 100), { interval_ms: 1000 }, 'subscribe bot_seat_states')
    const states = (await peer.sense('bot_seat_states')).frame.params.value.seats
    check(states.length === 1 && states[0].seat === 1 && states[0].name === 'rival' && states[0].globals.quota === 7 && states[0].tick > 0, `bot_seat_states pushed ${show(states)}`)
    const later = (await peer.sense('bot_seat_states')).frame.params.value.seats
    check(later[0].globals.ticks > states[0].globals.ticks, `bot_seat_states then pushed ${show(later)}`)
    // A patch is a submission. With no seat named it reaches the seat that runs the policy, and goes on from the count and from what the program was told.
    expectResult(await peer.act('submit_policy', { name: 'rival', edits: [{ old: 'ticks = ticks + 1', new: 'ticks = ticks + 1000' }] }),
      { result: { name: 'rival', version: 2, seats: [1] } }, 'patch rival')
    const patched = await peer.until(async () => {
      const value = await state()
      return value.version === 2 && value.globals.ticks > 1000 && value
    }, { what: 'the patched program to run' })
    check(patched.globals.quota === 7 && patched.globals.ticks % 1000 >= told.globals.ticks, `the state did not carry over: ${show(patched)}`)
    expectResult(await peer.pull('policies', { name: 'rival' }), { value: { name: 'rival', version: 2, source: rival.replace('ticks + 1', 'ticks + 1000') } }, 'pull the patched source')
    // A patch is refused like a source, and for not landing in one place. What is stored, and what plays, stay.
    expectKind(await peer.act('submit_policy', { name: 'rival', edits: [{ old: 'no such line', new: '' }] }), 'invalid', 'an edit that matches nothing')
    expectKind(await peer.act('submit_policy', { name: 'rival', edits: [{ old: 'quota', new: 'q' }] }), 'invalid', 'an edit that matches twice')
    expectKind(await peer.act('submit_policy', { name: 'rival', source: rival, edits: [{ old: 'beat = 0', new: '' }] }), 'invalid', 'a source with edits')
    check((await state()).version === 2, 'a refused patch changed the seat')
    // A policy no seat runs is stored and reaches none.
    expectResult(await submit('miner', miner), { result: { name: 'miner', version: 3, seats: [] } }, 'submit miner a third time')
    for (const sensor of ['bot_seats', 'policy_prints', 'bot_seat_states']) expectResult(await peer.unsubscribe(sensor), {}, `unsubscribe ${sensor}`)
    // What the policy on a bot seat observes, pulled and watched.
    expectKind(await peer.act('watch_seat', { seat: 0 }), 'forbidden', 'a watch of the user\'s seat')
    expectKind(await peer.pull('bot_view'), 'invalid', 'a view with no seat named or watched')
    expectKind(await peer.pull('bot_view', { seat: 0 }), 'forbidden', 'a view of the user\'s seat')
    const view = (await peer.pull('bot_view', { seat: 1 })).result.value
    check(view.seat === 1 && view.tick > 0 && view.entities.length > 0 && view.entities.length === view.data.obsCount &&
      view.fields.length === view.entities[0].length && view.data.selfPlayer === 1 && view.data.gold >= 0 && view.mailbox.unread >= 0,
      `bot_view of seat 1 is ${show({ ...view, entities: view.entities?.slice(0, 2) })}`)
    expectResult(await peer.act('watch_seat', { seat: 1 }), { result: { seat: 1 } }, 'watch seat 1')
    expectResult(await peer.subscribe('bot_view', 100), { interval_ms: 250 }, 'subscribe bot_view')
    const pushed = (await peer.sense('bot_view')).frame.params.value
    check(pushed.seat === 1 && pushed.entities.length > 0, `bot_view pushed ${show({ ...pushed, entities: pushed.entities?.slice(0, 2) })}`)
    expectResult(await peer.unsubscribe('bot_view'), {}, 'unsubscribe bot_view')
    expectResult(await peer.act('watch_seat', { seat: null }), { result: { seat: null } }, 'watch no seat')
    const map = (await peer.pull('bot_map', { seat: 1 })).result.value
    check(map.size > 0 && [map.passable, map.explored, map.visible].every(grid => grid.length === map.size * map.size), `bot_map of seat 1 has size ${map.size}`)
    // The screen and its controls. This test draws no window, so no control is on screen.
    const screen = (await peer.pull('screen')).result.value
    check(typeof screen.screen === 'string', `screen is ${show(screen)}`)
    const ui = (await peer.pull('ui')).result.value
    check(ui.screen === screen.screen && isDeepStrictEqual(ui.elements, []), `ui is ${show(ui)}`)
    expectKind(await peer.act('ui_press', { id: 'nope' }), 'not_found', 'a press of a control that is not on screen')
    expectKind(await peer.act('ui_set', { id: 'nope', value: 1 }), 'not_found', 'a value for a control that is not on screen')
    expectKind(await peer.act('ui_press', {}), 'invalid', 'a press of no control')
  },
  async picked() {
    // The user picks a stored policy for the bot seat of a new match. The seat is known for it, with no submission in this match.
    peer.say('Play knobs.')
    const seats = await reads('bot_seats', value => value.seats[0]?.name === 'knobs', 'the bot seat to run the stored policy')
    check(seats.seats.length === 1 && seats.seats[0].seat === 1 && seats.seats[0].version === 1 && seats.seats[0].state === 'running', `bot_seats is ${show(seats)}`)
    const state = async () => (await peer.pull('policy_state', { seat: 1, names: ['quota', 'ticks'] })).result.value
    expectResult(await peer.act('steer_policy', { seat: 1, text: 'quota 9' }), { result: { seat: 1, unread: 1 } }, 'tell knobs')
    const told = await peer.until(async () => {
      const value = await state()
      return value.globals.quota === 9 && value
    }, { what: 'knobs to read what it was told' })
    check(told.name === 'knobs' && told.version === 1 && told.globals.ticks > 0, `policy_state of seat 1 is ${show(told)}`)
    // Edits to the stored source make a new version, which takes over on the seat with what the running one knew.
    expectResult(await peer.act('submit_policy', { name: 'knobs', edits: [{ old: 'ticks = ticks + 1', new: 'ticks = ticks + 1000' }] }),
      { result: { name: 'knobs', version: 2, seats: [1] } }, 'patch knobs')
    const swapped = await peer.until(async () => {
      const value = await state()
      return value.version === 2 && value.globals.ticks > 1000 && value
    }, { what: 'the patched knobs to run' })
    check(swapped.globals.quota === 9 && swapped.globals.ticks % 1000 >= told.globals.ticks, `the state did not carry over: ${show(swapped)}`)
    expectResult(await peer.pull('policies', { name: 'knobs' }), { value: { name: 'knobs', version: 2, source: knobs.replace('ticks + 1', 'ticks + 1000') } }, 'pull the patched source')
  },
  async policy_stops() {
    expectResult(await peer.subscribe('bot_seats', 250), { interval_ms: 250 }, 'subscribe bot_seats')
    expectResult(await peer.act('submit_policy', { name: 'late', seat: 1, source: late }), { result: { name: 'late', version: 1, seats: [1] } }, 'put late on seat 1')
    // The cogent learns that its policy stopped from the sensor, without a message from the person.
    const stopped = await peer.waitFor(frame => frame.method === 'sense' && frame.params.sensor === 'bot_seats' && frame.params.value.seats[0]?.state === 'stopped',
      { what: 'a push of bot_seats that says the policy stopped' })
    const [seat] = stopped.frame.params.value.seats
    check(seat.name === 'late' && seat.version === 1 && seat.error.includes('limit'), `the push was ${show(seat)}`)
    // What it held can still be read.
    const held = (await peer.pull('policy_state', { seat: 1 })).result.value
    check(held.name === 'late' && held.version === 1 && held.seat === 1, `policy_state of the stopped seat is ${show(held)}`)
    expectResult(await peer.unsubscribe('bot_seats'), {}, 'unsubscribe bot_seats')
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
    // The cogent's own stored policies are no league opponents.
    expectResult(await peer.pull('opponents'), { value: { opponents: [], total: 0 } }, 'pull opponents')
    // Each refusal has the kind that says whose doing it is.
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
    // No bot seat is there with no match on, and what was stored is.
    expectResult(await peer.pull('bot_seats'), { value: { seats: [] } }, 'pull bot_seats')
    expectKind(await peer.pull('policy_state', { seat: 1 }), 'not_found', 'the state of a seat with no match on')
    check(isDeepStrictEqual((await policies()).map(policy => policy.name), ['knobs', 'late', 'miner', 'rival']), `policies is ${show(await policies())}`)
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

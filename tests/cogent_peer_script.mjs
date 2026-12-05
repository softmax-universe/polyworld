/**
 * The cogent's side of `test_cogents.nim`: the AIDE 2 test peer of the Softmax SDK (`tests/system/cogent-peer.mjs`
 * in the checkout AIDE_SDK names), driven as a module against Light vs Dark's own registration. It prints
 * `{"port":n}` once the peer listens and one report line, `{ ok, steps }`, when it has ended.
 *
 * The test plays the person and the game. It is cued through the chat: it says "Hello" once connected, answers
 * the cogent's question, switches the policy off and on when told to, and leaves the match when told to.
 */
import { join } from 'node:path'
import { setTimeout as sleep } from 'node:timers/promises'
import { pathToFileURL } from 'node:url'
import { isDeepStrictEqual } from 'node:util'

const { startCogentPeer } = await import(pathToFileURL(join(process.env.AIDE_SDK, 'tests/system/cogent-peer.mjs')).href)
const peer = await startCogentPeer()
// The thread has a past, which a game that has just started does not show.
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
    for (const word of ['submit_policy', 'policy_status', 'policies', 'match', 'local matches only', '/cogent'])
      check(guide.includes(word), `the guide does not mention ${word}`)
    for (const word of ['policy_create', 'policy_update', 'policy_list', 'context:'])
      check(!guide.includes(word), `the guide still mentions ${word}`)
    const parts = sensor => ({ subscribe: sensor.subscribe ?? null, pull: Boolean(sensor.pull) })
    check(isDeepStrictEqual(Object.fromEntries(sensors.map(sensor => [sensor.name, parts(sensor)])), {
      policies: { subscribe: null, pull: true },
      match: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
      policy_status: { subscribe: { reports: 'state', min_interval_ms: 250 }, pull: true },
    }), `the sensors are ${show(sensors.map(sensor => [sensor.name, parts(sensor)]))}`)
    // The player's own switch is not the cogent's to use: one actuator, and no other.
    check(isDeepStrictEqual(actuators.map(actuator => actuator.name), ['submit_policy']), `the actuators are ${show(actuators.map(actuator => actuator.name))}`)
    check(isDeepStrictEqual(actuators[0].args.required, ['name', 'source']) && actuators[0].result.properties.version, 'submit_policy has no schemas')
    for (const item of [...sensors, ...actuators]) check(item.description.length > 0, `${item.name} has no description`)
    for (const sensor of sensors) check(sensor.value?.type === 'object' || sensor.value?.oneOf, `the sensor ${sensor.name} has no value schema`)
    // The game shows what is said from now on: it reads none of the thread's past.
    const history = await peer.waitFor(frame => frame.method === 'chat.history', { what: 'chat.history after the hello' })
    check(history.frame.params.after_seq === 1, `chat.history asked after_seq ${history.frame.params.after_seq}`)
  },
  async chat() {
    const hello = await peer.waitFor(frame => frame.method === 'chat.send', { what: 'the person\'s message' })
    check(isDeepStrictEqual(hello.frame.params, { text: 'Hello' }), `chat.send carried ${show(hello.frame.params)}: the sensors report the match, not a context`)
    peer.say('Which league?', { asks: true })
    const answer = await peer.waitFor(frame => frame.method === 'chat.send', { what: 'the answer' })
    check(answer.frame.params.text === 'The autumn league.', `the answer was ${show(answer.frame.params)}`)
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

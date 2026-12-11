// A scripted cogent that plays a single-player match by itself in the real
// game: it stores a policy, goes from the home menu through the setup to a
// running match with that policy on a bot seat, using only the controls the
// sensor `ui` lists, watches what the policy observes, and leaves the match
// through its menu. It checks every screen change on the way. It plays the
// cogent with the AIDE 2 test peer of the Softmax SDK
// (`tests/system/cogent-peer.mjs`), which is also the relay, and prints one
// JSON line for each step. It exits 0 when the whole script ran and 1 when
// a step failed or two minutes passed.
//
//   node games/light_vs_dark/tools/cogent_plays.mjs \
//     <an aide-sdk checkout with npm ci> \
//     <a policy this build can run, such as players/base.bas>
//
// It prints ["port", N] first. Start a -d:cogent build of the game against
// it within a minute, with a fresh home folder:
//
//   HOME=/tmp/lvd-home SOFTMAX_TOKEN=test SOFTMAX_WORKSPACE_ID=ws_test \
//     SOFTMAX_API_URL=ws://127.0.0.1:N ./build/lvd --mute
//
// See "Checks" in docs/cogents.md.
import fs from 'node:fs'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const [sdkPath, policyPath] = process.argv.slice(2)
const { startCogentPeer } = await import(pathToFileURL(
  join(resolve(sdkPath), 'tests/system/cogent-peer.mjs')).href)
const policy = fs.readFileSync(policyPath, 'utf8')
const log = (...parts) => console.log(JSON.stringify(parts))
// The player has to start the game, and a match takes a moment to load.
const patient = { timeoutMs: 60000 }
const peer = await startCogentPeer(patient)
log('port', peer.port)

function fail(what, detail) {
  log('failed', what, detail)
  process.exit(1)
}

async function act(actuator, args) {
  const answer = await peer.act(actuator, args, patient)
  if (answer.error) fail(`act ${actuator}`, answer.error)
  log('act', actuator, args, answer.result)
  return answer.result.result
}

async function pull(sensor, args) {
  const answer = await peer.pull(sensor, args, patient)
  if (answer.error) fail(`pull ${sensor}`, answer.error)
  return answer.result.value
}

const control = async id =>
  (await pull('ui')).elements.find(element => element.id === id)

// Waits for a control to be on screen and enabled, then returns it.
async function ready(id) {
  await peer.until(async () => (await control(id))?.enabled,
    { ...patient, what: `the control ${id}` })
  return control(id)
}

// Uses a control and waits for the game to say it took the action.
async function use(actuator, args) {
  await ready(args.id)
  const mark = peer.mark()
  await act(actuator, { ...args, tag: args.id })
  const applied = frame => frame.method === 'sense' &&
    frame.params?.sensor === 'client_events' &&
    frame.params.events.some(event => event.tag === args.id &&
      event.kind.startsWith('ui_action_'))
  const { frame } = await peer.waitFor(applied,
    { ...patient, from: mark, what: `the outcome of ${args.id}` })
  const outcome = frame.params.events.find(event =>
    event.tag === args.id && event.kind.startsWith('ui_action_'))
  if (outcome.kind !== 'ui_action_applied') fail(`use ${args.id}`, outcome)
}

const press = id => use('ui_press', { id })
const set = (id, value) => use('ui_set', { id, value })

async function screen(name) {
  await peer.until(async () => (await pull('screen')).screen === name,
    { ...patient, what: `the screen ${name}` })
  log('screen', await pull('screen'))
}

async function script() {
  const { frame } = await peer.hello(patient)
  const names = list => list.map(item => item.name)
  for (const name of ['bot_view', 'bot_map', 'screen', 'ui']) {
    if (!names(frame.params.sensors).includes(name)) fail('hello', `no sensor ${name}`)
  }
  for (const name of ['watch_seat', 'ui_press', 'ui_set']) {
    if (!names(frame.params.actuators).includes(name)) fail('hello', `no actuator ${name}`)
  }
  await peer.subscribe('client_events', undefined, patient)
  await screen('home')
  log('home', (await pull('ui')).elements.map(element => element.id))

  // A policy to play with, stored where the setup offers it.
  const stored = await act('submit_policy', { name: 'driver', source: policy })
  const entry = `Cogent: driver v${stored.version}`

  // What the cogent may not use is not listed.
  const home = (await pull('ui')).elements.map(element => element.id)
  for (const id of ['multiplayer', 'exit', 'connect_with_softmax', 'softmax']) {
    if (home.includes(id)) fail('home', `${id} is listed`)
  }
  const refused = await peer.act('ui_press', { id: 'exit' }, patient)
  if (refused.error?.data?.code !== 'not_found') fail('press exit', refused)

  await press('single_player')
  await screen('single_setup')
  log('setup', (await pull('ui')).elements.map(element =>
    [element.id, element.kind, element.enabled]))

  // Put the policy on the second seat, through the seat's dialog.
  await press('seat_2')
  const choice = await ready('seat_picker.bot')
  if (!choice.options.includes(entry)) fail('seat picker', choice.options)
  // Under the dialog, the screen's own controls take no press.
  const under = await peer.act('ui_press', { id: 'back' }, patient)
  if (under.error?.data?.code !== 'forbidden') fail('press under the dialog', under)
  await set('seat_picker.bot', entry)
  await press('seat_picker.add_bot')
  await peer.until(async () => !(await control('seat_picker.bot')),
    { ...patient, what: 'the seat dialog to close' })

  // Every seat needs a player before the match can start.
  if ((await control('fill_slots'))?.enabled) await press('fill_slots')
  await press('start_game')
  await screen('match')

  // The policy is on its seat, and the cogent sees what it observes.
  await peer.until(async () =>
    (await pull('bot_seats')).seats.some(seat => seat.name === 'driver'),
    { ...patient, what: 'the policy on a bot seat' })
  const seat = (await pull('bot_seats')).seats.find(seat => seat.name === 'driver').seat
  await act('watch_seat', { seat })
  await peer.subscribe('bot_view', undefined, patient)
  const view = (await peer.sense('bot_view', patient)).frame.params.value
  if (view.seat !== seat || view.entities.length === 0 ||
      view.entities.length !== view.data.obsCount) fail('bot_view', view)
  log('bot_view', { seat: view.seat, tick: view.tick, data: view.data,
    entities: view.entities.length, first: view.entities[0] })
  const later = (await peer.sense('bot_view', patient)).frame.params.value
  if (later.tick <= view.tick) fail('bot_view did not move on', later.tick)
  await peer.unsubscribe('bot_view', patient)
  const map = await pull('bot_map', { seat })
  if (map.passable.length !== map.size * map.size) fail('bot_map', map.size)
  log('bot_map', { size: map.size,
    visible: [...map.visible].filter(tile => tile === '1').length })
  // In a match only the way to the menu is listed: the user's units are theirs.
  log('match', (await pull('ui')).elements.map(element => element.id))

  // Leave through the match menu.
  await press('open_match_menu')
  await screen('match_menu')
  log('match menu', (await pull('ui')).elements.map(element =>
    [element.id, element.label, element.enabled]))
  await press('leave_match')
  // A player who has not lost is asked to confirm.
  await peer.until(async () => {
    const now = await pull('ui')
    if (now.screen !== 'match_menu') return true
    const confirm = now.elements.find(element =>
      element.enabled && element.id === 'confirm_quit')
    if (confirm) {
      log('confirm', now.elements.map(element => [element.id, element.label]))
      await press(confirm.id)
    }
    return false
  }, { ...patient, what: 'the match to be left' })
  log('left to', await pull('screen'))
  log('script', 'done')
}

const timer = setTimeout(() => fail('the script', 'two minutes passed'), 120000)
try {
  await script()
} catch (error) {
  fail('the script', String(error?.stack ?? error))
}
clearTimeout(timer)
await peer.close()
process.exit(0)

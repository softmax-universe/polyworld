## Local combat alerts mark victims without exposing their attackers.
import content, maps, sim

const
  AttackAlertTicks* = TickRate * 4
  AttackAlertCooldownTicks* = TickRate * 6
  AttackAlertRadius* = 6'i32
  MaxAttackAlerts* = 32

type
  AttackAlert* = object
    owner*, tick*: int32
    tile*: Tile2
  AttackAlerts* = object
    world: World
    player, tick: int32
    count: int
    alerts: array[MaxAttackAlerts, AttackAlert]

proc resetAttackAlerts*(state: var AttackAlerts) =
  ## Clears alerts and their cooldowns when a match or timeline changes.
  state.world = nil
  state.player = -1
  state.tick = 0
  state.count = 0

proc eligibleViewer(world: World, player: int32): bool =
  ## Restricts automatic warnings to a living player's perspective.
  world != nil and player >= 0 and player < 64 and
    player < world.players.len and
    not world.players[player].defeated

proc nearby(first, second: Tile2): bool =
  ## Coalesces one battle within a circular six-tile neighborhood.
  let
    dx = int64(first.x) - int64(second.x)
    dy = int64(first.y) - int64(second.y)
  dx * dx + dy * dy <= int64(AttackAlertRadius) * AttackAlertRadius

proc observeAttackAlerts*(
    state: var AttackAlerts,
    world: World,
    player: int32,
    enabled = true
) =
  ## Consumes each combat tick once, silently rebasing after seeks or role changes.
  if world == nil:
    state.resetAttackAlerts()
    return
  let
    samePerspective = state.world == world and state.player == player
    continuous = samePerspective and world.tick == state.tick + 1
  if not enabled or not world.eligibleViewer(player):
    state.count = 0
  elif samePerspective and world.tick == state.tick:
    return
  elif not continuous:
    state.count = 0
  else:
    var count = 0
    for index in 0 ..< state.count:
      let alert = state.alerts[index]
      if world.tick - alert.tick < AttackAlertCooldownTicks:
        state.alerts[count] = alert
        inc count
    state.count = count
    for event in world.damageEvents:
      if event.owner < 0 or event.owner >= world.players.len or
        (event.audience and (1'u64 shl player)) == 0 or
        not world.map.inGrid(event.tile):
          continue
      var coolingDown = false
      for index in 0 ..< state.count:
        if nearby(state.alerts[index].tile, event.tile):
          coolingDown = true
          break
      if coolingDown or state.count == MaxAttackAlerts:
        continue
      state.alerts[state.count] = AttackAlert(
        owner: event.owner,
        tile: event.tile,
        tick: world.tick
      )
      inc state.count
  state.world = world
  state.player = player
  state.tick = world.tick

proc activeAttackAlerts*(
    state: AttackAlerts,
    world: World,
    player: int32
): seq[AttackAlert] =
  ## Keeps known attack locations briefly, even if that ally is now defeated.
  if not world.eligibleViewer(player) or state.world != world or
    state.player != player or world.tick < state.tick:
      return
  for index in 0 ..< state.count:
    let
      alert = state.alerts[index]
      age = world.tick - alert.tick
    if age >= 0 and age < AttackAlertTicks:
      result.add alert

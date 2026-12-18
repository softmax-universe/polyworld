## Human hero commands for Gods of the Arena.
##
## Graphics queues intents. The decide tick applies them through the same
## `apply*` procs the BASIC bots use.

import
  content, sim, replays

type
  PlayerCommandKind = enum
    CommandDraft
    CommandWalk
    CommandAttack
    CommandAttackMove
    CommandBuy
    CommandUse
    CommandUseAt
    CommandCastTarget
    CommandCastPoint
    CommandLevelAbility
    CommandBuyback
    CommandStop
    CommandSell
    CommandSwap
    CommandQueueWalk
    CommandQueueAttackMove
    CommandQueueAttack
    CommandFortify

  PlayerCommand = object
    kind: PlayerCommandKind
    heroId: int32
    first: int32
    second: int32
    slot: int32

type PurchaseReceipt* = object
  serial*: int
  heroId*, itemId*: int32
  accepted*: bool

var
  pending: seq[PlayerCommand]
  purchaseReceipt*: PurchaseReceipt
  armedAbility* = -1'i32
  armedItem* = -1'i32
  shopOpen* = false
  itemTapTime = -1.0
  itemTapHero = 0'i32
  itemTapSlot = -1'i32

proc queueDraft*(heroId, classId: int32) =
  ## Queues a hero choice for validation on the next draft decision.
  pending.add PlayerCommand(
    kind: CommandDraft, heroId: heroId, first: classId
  )

proc queueWalkTo*(heroId, mapX, mapY: int32, append = false) =
  ## Submits a walk, optionally after the hero's current orders.
  pending.add PlayerCommand(
    kind: (if append: CommandQueueWalk else: CommandWalk),
    heroId: heroId,
    first: mapX,
    second: mapY
  )

proc queueAttackMove*(heroId, mapX, mapY: int32, append = false) =
  ## Submits an attack-move, optionally after the hero's current orders.
  pending.add PlayerCommand(
    kind: (if append: CommandQueueAttackMove else: CommandAttackMove),
    heroId: heroId,
    first: mapX,
    second: mapY
  )

proc queueAttackTarget*(heroId, targetId: int32, append = false) =
  ## Submits an attack, optionally after the hero's current orders.
  pending.add PlayerCommand(
    kind: (if append: CommandQueueAttack else: CommandAttack),
    heroId: heroId,
    first: targetId
  )

proc queueBuyItem*(heroId, itemId: int32) =
  ## Queues one shop purchase for the human hero.
  pending.add PlayerCommand(
    kind: CommandBuy,
    heroId: heroId,
    first: itemId
  )

proc queueSellItem*(heroId, slot: int32) =
  ## Queues a whole-stack sale; never mutates inventory before authority.
  pending.add PlayerCommand(kind: CommandSell, heroId: heroId, slot: slot)

proc queueSwapItems*(heroId, fromSlot, toSlot: int32) =
  ## Exchanges full stacks, or moves into an empty slot, on the decision tick.
  pending.add PlayerCommand(kind: CommandSwap, heroId: heroId,
    slot: fromSlot, first: toSlot)

proc queueUseItem*(heroId, slot: int32, targetId = 0'i32) =
  ## Queues inventory use on self or an explicitly selected allied hero.
  pending.add PlayerCommand(
    kind: CommandUse,
    heroId: heroId,
    first: slot,
    second: targetId
  )

proc queueStop*(heroId: int32) =
  ## Cancels movement and pending orders through the normal command queue.
  pending.add PlayerCommand(kind: CommandStop, heroId: heroId)

proc queueBuyback*(heroId: int32) =
  ## Queues one buyback through the shared simulation validator.
  pending.add PlayerCommand(kind: CommandBuyback, heroId: heroId)

proc queueCastTarget*(heroId, slot, targetId: int32) =
  ## Queues one ability on the object under the player's pointer.
  pending.add PlayerCommand(
    kind: CommandCastTarget, heroId: heroId, slot: slot, first: targetId
  )

proc queueUseItemAt*(heroId, slot, mapX, mapY: int32) =
  ## Queues a scroll channel toward the clicked map position.
  pending.add PlayerCommand(
    kind: CommandUseAt, heroId: heroId, slot: slot,
    first: mapX, second: mapY
  )

proc activatePlayerItem*(
    world: World,
    heroId, slot: int32,
    tapTime: float64,
    doubleClick = false
) =
  ## Arms item targeting; a second quick click or key press uses it on self.
  let hero = world.heroById(heroId)
  if hero.id == 0 or slot < 0 or slot >= InventorySlots:
    return
  let
    item = hero.inventory[slot]
    spec = item.itemSpec
    potion = spec.heal > 0 or spec.restore > 0
    doubleTap = (potion or item == HearthMap) and
      armedItem == slot and itemTapHero == heroId and
      itemTapSlot == slot and tapTime >= itemTapTime and itemTapTime >= 0 and
      (doubleClick or tapTime - itemTapTime <= 0.35)
  itemTapTime = tapTime
  itemTapHero = heroId
  itemTapSlot = slot
  armedAbility = -1
  armedItem = -1
  if doubleTap:
    if item == HearthMap:
      let home = hero.portalHome()
      queueUseItemAt(heroId, slot, mapCoordinate(home.x), mapCoordinate(home.z))
    else:
      queueUseItem(heroId, slot, heroId)
    itemTapTime = -1
  elif item == HearthMap or potion:
    armedItem = slot
  else:
    queueUseItem(heroId, slot)

proc queueCastPoint*(heroId, slot, mapX, mapY: int32) =
  ## Queues an ability toward the ground even when no object is selected.
  pending.add PlayerCommand(
    kind: CommandCastPoint, heroId: heroId, slot: slot,
    first: mapX, second: mapY
  )

proc queueFortify*(heroId: int32) =
  pending.add PlayerCommand(kind: CommandFortify, heroId: heroId)

proc queueLevelAbility*(heroId, slot: int32) =
  ## Queues a player-selected unlock or upgrade for the next decision tick.
  pending.add PlayerCommand(
    kind: CommandLevelAbility, heroId: heroId, slot: slot
  )


proc playerAbilityReady(hero: Hero, slotId: int32): bool =
  ## Resource readiness must use the learned rank, including ranked mana costs.
  if hero.id == 0 or hero.hp <= 0 or hero.state == Dying or
      slotId < 0 or slotId > HeroAbilitySlot.high.ord: return false
  let slot = HeroAbilitySlot(slotId)
  let spec = heroAbility(hero.class,slot).abilitySpec(hero.abilityLevels[slot],hero.level)
  if spec.passive or hero.abilityLevels[slot] <= 0 or hero.cooldowns[slot] > 0:
    return false
  if not spec.toggle and not spec.autocast and hero.charges[slot] <= 0:
    return false
  if hero.mana < spec.manaCost and not defined(gotaTestRoom): return false
  true

proc refreshPlayerAbilityAim*(world: World, heroId: int32): bool =
  ## Retire aim when its spell becomes unusable instead of trapping right-click.
  if armedAbility < 0: return false
  if not playerAbilityReady(world.heroById(heroId),armedAbility):
    armedAbility = -1
    return false
  true

proc activatePlayerAbility*(
    world: World,
    heroId, slotId: int32
): bool =
  ## Casts self abilities immediately and arms ready aimed abilities.
  let hero = world.heroById(heroId)
  if hero.id == 0 or hero.hp <= 0 or hero.state == Dying or
    slotId < 0 or slotId > HeroAbilitySlot.high.ord:
      return false
  let spec = heroAbility(hero.class, HeroAbilitySlot(slotId)).abilitySpec
  armedAbility = -1
  armedItem = -1
  if spec.passive: return false
  if hero.abilityLevels[HeroAbilitySlot(slotId)] == 0:
    queueCastTarget(heroId, slotId, heroId)
    return true
  if not playerAbilityReady(hero,slotId): return false
  if spec.casting == SelfCast:
    queueCastTarget(heroId, slotId, heroId)
    return true
  armedAbility = slotId
  true

proc action(command: PlayerCommand, tick: int32): ReplayAction =
  ## Converts a human intent to the same payload used by bot commands.
  const Kinds: array[PlayerCommandKind, uint8] = [
    ActionDraft, ActionWalkTo, ActionAttackTarget, ActionAttackMove,
    ActionBuyItem, ActionUseItem, ActionUseItemAt, ActionCastTarget,
    ActionCastPoint, ActionLevelAbility, ActionBuyback, ActionStop, ActionSellItem,
    ActionSwapItems, ActionQueueWalkTo, ActionQueueAttackMove,
    ActionQueueAttackTarget, ActionFortify
  ]
  ReplayAction(
    tick: uint32(tick), heroId: command.heroId, kind: Kinds[command.kind],
    first: command.first, second: command.second, slot: command.slot
  )

proc clearPlayerCommands*() =
  ## Releases input from the previous match before creating another one.
  pending.setLen(0)
  armedAbility = -1
  armedItem = -1
  shopOpen = false
  itemTapTime = -1
  itemTapHero = 0
  itemTapSlot = -1
  purchaseReceipt = PurchaseReceipt()

proc flushPlayerCommands*(game: Game) =
  ## Drains the human queue on a decision tick.
  if pending.len == 0:
    return
  let commands = pending
  pending.setLen(0)
  for command in commands:
    let accepted = game.submitAction(command.action(game.world.tick))
    if command.kind == CommandBuy and not game.networked:
      purchaseReceipt = PurchaseReceipt(
        serial: purchaseReceipt.serial + 1,
        heroId: command.heroId, itemId: command.first, accepted: accepted
      )

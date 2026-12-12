## Default local configuration: never force diplomacy to make combat pass.
import std/sequtils
import jsony
import polyworld/tapes
import ../[content, multiplayer, presets, replays, sim]

proc combatStart(w: World): Tile2 =
  ## Keep the default map and find room for the adjacent units and move order.
  let center = w.map.side div 2
  for y in center - 8 .. center + 8:
    for x in center - 8 .. center + 8:
      if (x - 1 .. x + 4).allIt(w.tileFree(it, y)):
        return tile2(x, y)
  raise newException(AssertionDefect, "Default map has no open combat test lane")

block defaultMilitaryAutoattack:
  let game = newLocalMatch(defaultConfig(2), ["", ""])
  let w = game.world
  let start = w.combatStart()
  let attacker = w.spawnUnit(0, SoldierUnit, start)
  let target = w.spawnUnit(1, PeonUnit, tile2(start.x.int32 + 1, start.y.int32))
  # Isolate acquisition and damage from the worker's retreat behavior.
  doAssert w.applyHoldPosition(1, target, true)
  doAssert w.applyHoldFire(1, target, true)
  w.rebuildVision()
  let hp = w.units[w.unitIndex(target)].hp
  for tick in 1 .. 96: w.tickWorld(nil)
  let index = w.unitIndex(target)
  let finalHp = if index < 0: 0'i32 else: w.units[index].hp
  echo "DEFAULT AUTOATTACK relation=", w.diplomacy.relation(0, 1).state,
    " targetHp=", hp, " -> ", finalHp, " attacker=", attacker
  doAssert finalHp < hp, "Default FFA military must auto-acquire and damage another player"
  for tick in 1 .. 240: w.tickWorld(nil)
  doAssert not w.entityAlive(target), "Normal attacks must kill the target"

block defaultSettingsAndOptionalDiplomacy:
  for count in [2, 4]:
    let config = parseConfig(defaultConfig(count).toJson())
    let w = newLocalMatch(config, newSeq[string](count)).world
    doAssert not config.diplomacySettings.enabled
    for a in 0'i32 ..< int32(count):
      doAssert not w.atWar(a, a)
      for b in 0'i32 ..< int32(count):
        if a != b: doAssert w.atWar(a, b)
    doAssert not w.atWar(0, -1)
  doAssert not parseConfig("{}").diplomacySettings.neutralStart
  var config = defaultConfig(2)
  config.diplomacySettings.enabled = true
  config.diplomacySettings.neutralStart = true
  let neutral = newLocalMatch(parseConfig(config.toJson()), ["", ""])
  doAssert not neutral.world.atWar(0, 1)
  doAssert neutral.recorder.data.header.setup.diplomacySettings.neutralStart

block explicitAttackMoveAndWorkerCapability:
  for kind in [SoldierUnit, PeonUnit]:
    for attackMove in [false, true]:
      let w = newLocalMatch(defaultConfig(2), ["", ""]).world
      let start = w.combatStart()
      let attacker = w.spawnUnit(0, kind, tile2(start.x.int32 - 1, start.y.int32))
      let target = w.spawnUnit(1, PeonUnit, tile2(start.x.int32 + 1, start.y.int32))
      doAssert w.applyHoldPosition(1, target, true)
      doAssert w.applyHoldFire(1, target, true)
      w.rebuildVision()
      let startingHp = w.units[w.unitIndex(target)].hp
      if attackMove:
        doAssert w.applyAttackMove(0, attacker, start.x.int32 + 4, start.y.int32)
      else:
        doAssert w.applyAttack(0, attacker, target)
      for tick in 1 .. 240: w.tickWorld(nil)
      let index = w.unitIndex(target)
      let hp = if index < 0: 0'i32 else: w.units[index].hp
      echo "ORDER kind=", kind, " attackMove=", attackMove,
        " targetHp=", startingHp, " -> ", hp
      doAssert hp < startingHp

block idlePeonsAndArmorAreIntentional:
  let w = newLocalMatch(defaultConfig(2), ["", ""]).world
  let start = w.combatStart()
  let a = w.spawnUnit(0, PeonUnit, start)
  let b = w.spawnUnit(1, PeonUnit, tile2(start.x.int32 + 1, start.y.int32))
  w.rebuildVision()
  let
    startingHp = w.units[w.unitIndex(a)].hp
    worker = unitOf(0, PeonUnit)
    soldier = unitOf(1, SoldierUnit)
  for tick in 1 .. 96: w.tickWorld(nil)
  doAssert w.units[w.unitIndex(a)].hp == startingHp
  doAssert w.units[w.unitIndex(b)].hp == startingHp
  doAssert attackDamageTenths(worker, 0) > 0
  doAssert attackDamageTenths(worker, soldier.armorTenths) > 0
  doAssert attackDamageTenths(worker, soldier.armorTenths) <
    attackDamageTenths(soldier, soldier.armorTenths)

block negotiatedWarStartPeaceThenAlliance:
  var config = defaultConfig(2)
  config.diplomacySettings.enabled = true
  let w = newLocalMatch(config, ["", ""]).world
  let enemyHome = w.map.hallOrigin[1]
  doAssert w.atWar(0, 1)
  doAssert not w.visible(0, enemyHome)
  doAssert w.applyDiplomacy(0, 1, OfferPeace)
  let peace = w.diplomacy.relation(0, 1).offerId
  doAssert w.atWar(0, 1), "An unaccepted offer cannot prevent damage"
  doAssert not w.applyDiplomacy(0, 1, AcceptOffer, peace)
  doAssert not w.applyDiplomacy(1, 0, AcceptOffer, peace + 1)
  doAssert w.applyDiplomacy(1, 0, AcceptOffer, peace)
  doAssert not w.atWar(0, 1)
  doAssert not w.diplomacy.sharesVision(0, 1)
  doAssert not w.visible(0, enemyHome)
  # The sender's offer cooldown survives acceptance; the recipient can offer
  # alliance immediately, or the original sender must wait warGraceSeconds.
  doAssert w.applyDiplomacy(1, 0, OfferAlliance)
  let alliance = w.diplomacy.relation(0, 1).offerId
  doAssert not w.visible(0, enemyHome)
  doAssert w.applyDiplomacy(0, 1, AcceptOffer, alliance)
  doAssert w.diplomacy.sharesVision(0, 1)
  doAssert w.visible(0, enemyHome)
  doAssert not w.atWar(0, 1)

block gameplayCompatibility:
  doAssert ReplayGameVersion >= 27
  var old = newLocalMatch(defaultConfig(2), ["", ""]).recorder.data
  old.header.gameVersion = 26
  var refused = false
  try: old.validate()
  except ReplayError: refused = true
  doAssert refused, "Version 26 requires its archived client"

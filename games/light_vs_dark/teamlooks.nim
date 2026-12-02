## Assigns player looks consistently across the lobby, units, and buildings.

import
  diplomacies, factions

proc appearanceSlot*(player: int32): int =
  ## Portrait slots follow the roster, regardless of team assignment.
  int(max(player, 0)) mod FactionFiles.len

proc appearanceSlot*(settings: DiplomacySettings, player: int32): int =
  ## In larger rosters, avoid a shade already used by a teammate when possible.
  if settings.enabled or player < FactionFiles.len:
    return appearanceSlot(player)
  let team = settings.teamFor(player)
  var used: set[Faction]
  for seat in 0'i32 .. player:
    if settings.teamFor(seat) != team: continue
    if used.card == FactionFiles.len: used = {}
    var slot = appearanceSlot(seat)
    while Faction(slot) in used:
      slot = (slot + 1) mod FactionFiles.len
    if seat == player: return slot
    used.incl Faction(slot)

proc appearanceOrder*(seed: int32, settings: DiplomacySettings,
    players: int): array[Faction, Faction] =
  ## Two small fixed teams use warm and cool families. The lower numbered
  ## team gets the warm palette, with shades assigned in roster order.
  result = factionOrder(seed.int64)
  if settings.enabled or players notin 3 .. 6: return
  let first = settings.teamFor(0)
  var second = -1'i32
  var counts: array[2, int]
  for player in 0 ..< players:
    let team = settings.teamFor(player.int32)
    if team != first:
      if second >= 0 and team != second: return
      second = team
    inc counts[int(team != first)]
  if second < 0 or max(counts[0], counts[1]) > 3: return
  const Palettes = [
    [Alizarin, Carrot, SunFlower],
    [PeterRiver, Amethyst, WetAsphalt]
  ]
  let warmTeam = min(first, second)
  var used: set[Faction]
  counts = [0, 0]
  for player in 0 ..< players:
    let side = int(settings.teamFor(player.int32) != warmTeam)
    let faction = Palettes[side][counts[side]]
    result[Faction(player)] = faction
    used.incl faction
    inc counts[side]
  # The atlas still packs every authored portrait, including unused looks.
  var slot = players
  for faction in Faction:
    if faction notin used:
      result[Faction(slot)] = faction
      inc slot

proc playerFactions*(seed: int32, settings: DiplomacySettings,
    players: int): seq[Faction] =
  ## Resolves one seat-indexed look per player without simulation RNG.
  let order = appearanceOrder(seed, settings, players)
  result = newSeq[Faction](players)
  for player in 0 ..< players:
    result[player] = order[Faction(settings.appearanceSlot(player.int32))]

proc teamLabel*(settings: DiplomacySettings, player: int32): string =
  ## Presents zero-based stored team identifiers as player-facing numbers.
  "Team " & $(settings.teamFor(player) + 1)

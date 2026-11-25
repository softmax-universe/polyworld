## The decks a player builds and keeps: a hero class, a deck list and the
## card shown on top of the deck's stack. The menu keeps them as JSON in the
## game's settings storage (a file natively, browser storage on the web);
## this module only encodes and decodes them.

import
  std/[algorithm, options, strutils],
  jsony,
  core, cardset

const
  DecksFile* = "decks.json"  ## The settings file the decks are kept in.
  DecksVersion = 1

type
  DecksError* = object of CatchableError
    ## The kept decks can't be read.

  DeckCard* = object
    name*: string  ## A base-set card's printed name.
    copies*: int

  SavedDeck* = object
    name*: string
    heroClass*: HeroClass
    face*: string
      ## The printed name of the card shown on top of the deck; when it names
      ## no card, `faceCard` picks one.
    cards*: seq[DeckCard]

  BinderPages* = object
    ## The base set as the binder holds it: a section per class, each
    ## starting a spread (a left page and the right page facing it), its
    ## cards in order of energy cost, then name.
    pages*: seq[seq[Card]]  ## Always an even count: whole spreads.
    sectionSpread*: array[HeroClass, int]  ## Where each class starts.

  AddOutcome* = enum
    ## What adding a card to a deck did.
    CardAdded
    TooManyCopies  ## It holds MaxCopies already; level-up cards are exempt.
    DeckFull  ## It holds DeckSize cards already.

  DeckLine* = object
    ## A card in a deck list, with its copies.
    card*: Card
    copies*: int
    cost*: int  ## What the deck's hero pays for it: printed, plus off-class.

  DeckChoice* = object
    ## What a player brings to a seat: a class, and their own deck of it or
    ## (with no cards) the class's precon.
    heroClass*: HeroClass
    cards*: DeckList

  DecksFileData = object
    version: int
    decks: seq[SavedDeck]

proc deckList*(deck: SavedDeck): DeckList =
  ## The deck as `deckProblems` and `buildDeck` read it.
  for entry in deck.cards:
    result.add (entry.name, entry.copies)

proc cardCount*(deck: SavedDeck): int =
  for entry in deck.cards:
    result += max(0, entry.copies)

proc isPlayable*(deck: SavedDeck): bool =
  ## Whether the deck can be dealt: exactly DeckSize base-set cards, within
  ## the limit on copies. An illegal deck would put its player out before
  ## the first turn.
  deck.deckList.deckProblems.len == 0

proc displayName*(deck: SavedDeck): string =
  ## Its name, or a stand-in for a deck saved without one.
  if deck.name.strip().len > 0: deck.name.strip() else: "Untitled deck"

proc namedCard(name: string): Option[Card] =
  if name.len == 0:
    return none(Card)
  try: some(baseCardNamed(name))
  except ValueError: none(Card)

proc faceCard*(deck: SavedDeck): Card =
  ## The card on top of the deck's stack: its chosen face, else its first
  ## card that isn't a level-up card, else its class's signature card.
  let chosen = namedCard(deck.face)
  if chosen.isSome:
    return chosen.get
  for entry in deck.cards:
    let card = namedCard(entry.name)
    if card.isSome and not card.get.isClassCard:
      return card.get
  classCard(deck.heroClass)

const DefaultDeckName* = "New Deck"

proc newDeck*(heroClass = Archer): SavedDeck =
  ## A deck being started: named, of a class, and empty.
  SavedDeck(name: DefaultDeckName, heroClass: heroClass)

proc copies*(deck: SavedDeck, name: string): int =
  for entry in deck.cards:
    if entry.name == name:
      result += max(0, entry.copies)

proc deckCost*(card: Card, heroClass: HeroClass): int =
  ## What a hero of `heroClass` pays for `card`, before any level-up cards
  ## are in play: its printed cost, plus the off-class cost for another
  ## class's card.
  card.energyCost + card.extraCost(heroClass, 0)

proc addCard*(deck: var SavedDeck, card: Card): AddOutcome =
  ## Adds a copy of `card`, unless the deck can't take it. Cards are kept in
  ## the order they were first added, so the first is the deck's face.
  if deck.cardCount >= DeckSize:
    return DeckFull
  if deck.copies(card.name) >= MaxCopies and not card.isClassCard:
    return TooManyCopies
  for entry in deck.cards.mitems:
    if entry.name == card.name:
      entry.copies = max(0, entry.copies) + 1
      return CardAdded
  deck.cards.add DeckCard(name: card.name, copies: 1)
  CardAdded

proc removeCard*(deck: var SavedDeck, name: string): bool =
  ## Takes one copy of the named card out; true when there was one.
  for index, entry in deck.cards.mpairs:
    if entry.name == name and entry.copies > 0:
      dec entry.copies
      if entry.copies == 0:
        deck.cards.delete(index)
      return true

proc lines*(deck: SavedDeck): seq[DeckLine] =
  ## The deck list as shown: one line per card, cheapest first for the
  ## deck's hero, then by name. Names that aren't base-set cards are left
  ## out.
  for entry in deck.cards:
    if entry.copies <= 0:
      continue
    let card = namedCard(entry.name)
    if card.isSome:
      result.add DeckLine(card: card.get, copies: entry.copies,
        cost: card.get.deckCost(deck.heroClass))
  result.sort(proc(a, b: DeckLine): int =
    cmp((a.cost, a.card.name), (b.cost, b.card.name)))

proc encodeDecks*(decks: openArray[SavedDeck]): string =
  DecksFileData(version: DecksVersion, decks: @decks).toJson()

proc decodeDecks*(bytes: string): seq[SavedDeck] =
  ## The decks kept in `bytes`; none when nothing was kept yet. Raises
  ## DecksError when they can't be read, so a damaged file is reported and
  ## never saved over.
  if bytes.strip().len == 0:
    return
  let data =
    try: bytes.fromJson(DecksFileData)
    except CatchableError as error:
      raise newException(DecksError, "Cannot read your decks: " & error.msg)
  if data.version > DecksVersion:
    raise newException(DecksError,
      "Your decks were saved by a newer version of the game")
  data.decks

proc binderSection*(card: Card): Option[HeroClass] =
  ## The class whose section holds the card: its own, or for a level-up
  ## card the class it levels up.
  if card.class.isSome: card.class else: card.levelUpClass

proc binderPages*(cards: openArray[Card], perPage: int): BinderPages =
  ## Lays `cards` out in pages of `perPage`, a section per class.
  for heroClass in HeroClass:
    var section: seq[Card]
    for card in cards:
      if card.binderSection == some(heroClass):
        section.add card
    section.sort(proc(a, b: Card): int =
      cmp((a.energyCost, a.name), (b.energyCost, b.name)))
    result.sectionSpread[heroClass] = result.pages.len div 2
    var page: seq[Card]
    for card in section:
      if page.len == perPage:
        result.pages.add page
        page = @[]
      page.add card
    result.pages.add page
    if result.pages.len mod 2 == 1:
      result.pages.add @[]

proc spreadCount*(binder: BinderPages): int =
  binder.pages.len div 2

const
  ClassLetters: array[HeroClass, char] = ['A', 'W', 'M']
  CodeDigits = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
    ## A card's copies in a deck code: 0 to 63.

proc choice*(deck: SavedDeck): DeckChoice =
  DeckChoice(heroClass: deck.heroClass, cards: deck.deckList)

proc encode*(choice: DeckChoice): string =
  ## A short, printable code for the choice, short enough for a room's seat
  ## name: the class's letter, then, for a deck of the player's own, one
  ## digit per base-set card, in the set's order, for its copies.
  result.add ClassLetters[choice.heroClass]
  if choice.cards.len == 0:
    return
  var counts = newSeq[int](baseCards.len)
  for (name, copies) in choice.cards:
    for index, card in baseCards:
      if card.name == name:
        counts[index] += copies
  for count in counts:
    result.add CodeDigits[clamp(count, 0, CodeDigits.high)]

proc decodeDeckChoice*(code: string): Option[DeckChoice] =
  ## The choice a code stands for; none for a code that is malformed or
  ## stands for a deck that can't be played.
  if code.len notin [1, 1 + baseCards.len]:
    return
  var choice: DeckChoice
  let letter = ClassLetters.find(code[0])
  if letter < 0:
    return
  choice.heroClass = HeroClass(letter)
  for index in 0 ..< code.len - 1:
    let copies = CodeDigits.find(code[index + 1])
    if copies < 0:
      return
    if copies > 0:
      choice.cards.add (baseCards[index].name, copies)
  if code.len > 1 and choice.cards.deckProblems.len > 0:
    return
  some(choice)

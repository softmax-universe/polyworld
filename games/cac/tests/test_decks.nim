## The decks a player keeps: how they are saved and read back, and the card
## each shows on top of its stack. Needs no window.
import std/[options, sequtils, strutils, unittest]
import ../core/[core, cardset, decks, sim]
import ../net/multiplayer
import polyworld/rooms

proc precon(name: string, heroClass: HeroClass, face = ""): SavedDeck =
  result = SavedDeck(name: name, heroClass: heroClass, face: face)
  for (card, copies) in baseDeckLists[heroClass]:
    result.cards.add DeckCard(name: card, copies: copies)

suite "CaC saved decks":
  test "decks read back as they were saved":
    let kept = @[precon("Arrow Storm", Archer, "Assassin"),
      precon("Shield Wall", Warrior), SavedDeck(name: "Empty", heroClass: Mage)]
    let restored = decodeDecks(encodeDecks(kept))
    check restored == kept
    check restored[0].deckList == baseDeckLists[Archer]
    check restored[0].deckList.deckProblems.len == 0
    check restored[0].cardCount == DeckSize
    check restored[2].cardCount == 0

  test "the class is saved by name":
    check "\"Warrior\"" in encodeDecks([precon("Shield Wall", Warrior)])

  test "nothing kept yet is no decks":
    check decodeDecks("").len == 0
    check decodeDecks("  \n").len == 0
    check decodeDecks(encodeDecks([])).len == 0

  test "a damaged or newer file is an error, not an empty list":
    for bytes in ["{", "{\"version\":1,\"decks\":[{\"heroClass\":\"Bard\"}]}",
        "[1, 2]", "{\"version\":2,\"decks\":[]}"]:
      expect DecksError:
        discard decodeDecks(bytes)

  test "the chosen face is shown on top":
    check precon("A", Archer, "Assassin").faceCard.name == "Assassin"

  test "without a face, the first card that isn't a level-up card":
    var deck = SavedDeck(heroClass: Mage, cards: @[
      DeckCard(name: "Archer", copies: 2), DeckCard(name: "No Such Card",
      copies: 1), DeckCard(name: "Plan", copies: 4)])
    check deck.faceCard.name == "Plan"
    deck.face = "No Such Card"
    check deck.faceCard.name == "Plan"

  test "an empty deck shows its class's signature card":
    for heroClass in HeroClass:
      check SavedDeck(heroClass: heroClass).faceCard ==
        classCard(heroClass)

  test "a deck saved without a name gets a stand-in":
    check SavedDeck(name: "  Glass Cannon ").displayName == "Glass Cannon"
    check SavedDeck(name: "   ").displayName == "Untitled deck"

suite "CaC binder pages":
  let binder = binderPages(baseCards, 9)

  test "every base card is in the binder once":
    var held: seq[string]
    for page in binder.pages:
      for card in page:
        held.add card.name
    check held.len == baseCards.len
    for card in baseCards:
      check held.count(card.name) == 1

  test "each class starts a spread, Archer first":
    check binder.pages.len mod 2 == 0
    check binder.sectionSpread[Archer] == 0
    check binder.sectionSpread[Archer] < binder.sectionSpread[Warrior]
    check binder.sectionSpread[Warrior] < binder.sectionSpread[Mage]
    check binder.sectionSpread[Mage] < binder.spreadCount
    for heroClass in HeroClass:
      let first = binder.pages[binder.sectionSpread[heroClass] * 2]
      check first.len > 0
      check first[0].binderSection == some(heroClass)

  test "pages hold at most nine cards, in order of cost, then name":
    for page in binder.pages:
      check page.len <= 9
    for heroClass in HeroClass:
      var section: seq[Card]
      for page in binder.pages:
        for card in page:
          if card.binderSection == some(heroClass):
            section.add card
      for index in 1 ..< section.len:
        check (section[index - 1].energyCost, section[index - 1].name) <
          (section[index].energyCost, section[index].name)

  test "a level-up card is filed with the class it levels up":
    check baseCardNamed("Warrior").binderSection == some(Warrior)
    check baseCardNamed("Sniper").binderSection == some(Archer)

  test "a section too big for a spread runs on to the next one":
    var many: seq[Card]
    for card in baseCards:
      if card.binderSection == some(Archer):
        many.add card
        many.add card
    let long = binderPages(many, 9)
    check long.sectionSpread[Archer] == 0
    check long.sectionSpread[Warrior] == 2
    check long.pages[0].len == 9 and long.pages[1].len == 9

suite "CaC deck editing":
  test "a new deck is named, of a class, and empty":
    let deck = newDeck(Warrior)
    check deck.name == "New Deck"
    check deck.heroClass == Warrior
    check deck.cardCount == 0

  test "cards are added one copy at a time, up to four":
    var deck = newDeck()
    let bolt = baseCardNamed("Bolt")
    for _ in 1 .. 4:
      check deck.addCard(bolt) == CardAdded
    check deck.copies("Bolt") == 4
    check deck.addCard(bolt) == TooManyCopies
    check deck.copies("Bolt") == 4
    check deck.cards.len == 1

  test "level-up cards take any number of copies":
    var deck = newDeck()
    for _ in 1 .. 7:
      check deck.addCard(baseCardNamed("Warrior")) == CardAdded
    check deck.copies("Warrior") == 7

  test "a deck takes no more than forty cards":
    var deck = newDeck()
    var added = 0
    for card in baseCards:
      if card.isClassCard:
        continue
      for _ in 1 .. 4:
        if deck.addCard(card) == CardAdded:
          inc added
    check added == DeckSize
    check deck.cardCount == DeckSize
    check deck.addCard(baseCardNamed("Archer")) == DeckFull
    check deck.deckList.deckProblems.len == 0

  test "removing takes one copy, and the last one takes the line":
    var deck = newDeck()
    discard deck.addCard(baseCardNamed("Sniper"))
    discard deck.addCard(baseCardNamed("Sniper"))
    check deck.removeCard("Sniper")
    check deck.copies("Sniper") == 1
    check deck.removeCard("Sniper")
    check deck.cards.len == 0
    check not deck.removeCard("Sniper")

  test "the first card added stays the deck's face":
    var deck = newDeck(Mage)
    discard deck.addCard(baseCardNamed("Control"))
    discard deck.addCard(baseCardNamed("Bouncer"))
    check deck.faceCard.name == "Control"

  test "lines are sorted by what the deck's hero pays, then by name":
    var deck = newDeck(Archer)
    for name in ["Assassin", "Bear", "Bolt", "Archer", "Sniper", "Plan"]:
      discard deck.addCard(baseCardNamed(name))
    var shown: seq[(string, int)]
    for line in deck.lines:
      shown.add (line.card.name, line.cost)
    # Bear (2) and Plan (3) are another class's: 3 more for an Archer.
    # Plan then ties with Assassin, and goes after it by name.
    check shown == @[("Archer", 0), ("Bolt", 1), ("Sniper", 2),
      ("Bear", 5), ("Assassin", 6), ("Plan", 6)]
    deck.heroClass = Warrior
    check deck.lines[0].card.name == "Archer"
    check deck.lines[1].card.name == "Bear"
    check deck.lines[1].cost == 2

  test "only a whole, legal deck can be played":
    check precon("A", Archer).isPlayable
    var short = precon("B", Warrior)
    check short.removeCard("Bear")
    check not short.isPlayable
    check not newDeck().isPlayable
    var unknown = precon("C", Mage)
    unknown.cards[0].name = "No Such Card"
    check not unknown.isPlayable

suite "CaC deck codes":
  test "a class alone is one letter":
    for heroClass in HeroClass:
      let code = DeckChoice(heroClass: heroClass).encode
      check code.len == 1
      check decodeDeckChoice(code) == some(DeckChoice(heroClass: heroClass))

  test "a deck comes back as the same cards, in the set's order":
    let deck = precon("Shield Wall", Warrior)
    let code = deck.choice.encode
    check code.len == 1 + baseCards.len
    check ("Human:" & code).len <= 96  # A room's seat name.
    let back = decodeDeckChoice(code)
    check back.isSome
    check back.get.heroClass == Warrior
    check back.get.cards.deckProblems.len == 0
    var copies = 0
    for (name, count) in back.get.cards:
      check count == deck.copies(name)
      copies += count
    check copies == DeckSize

  test "a deck of another class's cards keeps its own class":
    let deck = SavedDeck(heroClass: Warrior, cards:
      precon("Arcane", Mage).cards)
    check decodeDeckChoice(deck.choice.encode).get.heroClass == Warrior

  test "malformed codes and unplayable decks stand for nothing":
    let good = precon("A", Archer).choice.encode
    check decodeDeckChoice("").isNone
    check decodeDeckChoice("X").isNone
    check decodeDeckChoice(good[0 .. ^2]).isNone
    check decodeDeckChoice(good & "0").isNone
    check decodeDeckChoice(good[0 .. ^2] & "*").isNone
    var short = precon("B", Archer)
    discard short.removeCard("Bolt")
    check decodeDeckChoice(short.choice.encode).isNone

suite "CaC decks in rooms":
  test "a plain Human seat plays the precon of the class the host set":
    check "Human".seatChoice.isNone
    check dealtSeat("Human", Mage) == precon(Mage)

  test "a player's class comes with their seat":
    let name = humanSeatName(DeckChoice(heroClass: Warrior))
    check name == "Human:W"
    check name.validName
    check dealtSeat(name, Archer) == precon(Warrior)

  test "a player's own deck comes with their seat, for every client alike":
    let
      deck = SavedDeck(heroClass: Warrior, cards: precon("Arcane", Mage).cards)
      name = humanSeatName(deck.choice)
      seat = dealtSeat(name, Archer)
    check name.validName and name.len <= 96
    check seat.heroClass == Warrior
    check buildDeck(seat.deck).len == DeckSize
    for (card, copies) in seat.deck:
      check deck.copies(card) == copies

  test "a garbled seat still deals, as the class the host set":
    check "Human:W*".seatChoice.isNone
    check dealtSeat("Human:W*", Archer) == precon(Archer)

  test "a bot's seat name brings no deck":
    check "Archer bot".seatChoice.isNone
    check "Humane bot".seatChoice.isNone

## Choice ordering, retained selection, immutable inspection and responsive
## Single Player bounds; no graphics context or saved-data writes.
import bumpy, vmath
import polyworld/chrome
import ../core/[core, decks, cardset]
import ../ui/[singleplayer, uiscale]

proc inside(area: Rect, view: Vec2): bool =
  area.w > 0 and area.h > 0 and area.x >= 0 and area.y >= 0 and
    area.x + area.w <= view.x + 0.01 and area.y + area.h <= view.y + 0.01

var
  archer = starterDeck(Archer)
  warrior = starterDeck(Warrior)
  draft = newDeck(Mage)
archer.name = "My archer"
warrior.name = "My warrior"
let owned = @[archer, draft, warrior]
var screen = initSinglePlayer(owned, savedIndex = 2)
doAssert screen.decks.len == 6
doAssert screen.decks[0].deck.name == "My archer"
doAssert screen.decks[1].deck.name == draft.name
doAssert screen.decks[2].deck.name == "My warrior"
doAssert screen.selected == 2 and screen.selectedDeck.savedIndex == 2
doAssert screen.canChooseOpponents
screen.selectDeck(1)
doAssert not screen.canChooseOpponents, "Drafts can be inspected but never launched"
screen.prepareDeckInspection()
doAssert screen.inspectedDeck == 1 and screen.selectedDeck.deck.cardCount == 0
for index, hero in [Archer, Warrior, Mage]:
  let entry = screen.decks[screen.decks.len - 3 + index]
  doAssert entry.starter and entry.savedIndex == -1
  doAssert entry.deck.heroClass == hero and entry.deck.cardCount == 40
  doAssert entry.deck.isPlayable
  doAssert entry.deck.deckList == baseDeckLists[hero],
    "Starter inspection must show the same cards that the game deals"

screen.selectDeck(-100)
doAssert screen.selected == 0
screen.selectDeck(100)
doAssert screen.selected == screen.decks.high
let
  before = encodeDecks(owned)
  shownBefore = encodeDecks([screen.selectedDeck.deck])
screen.prepareDeckInspection()
doAssert screen.inspectedDeck == screen.selected
screen.previewLine = 3
doAssert encodeDecks([screen.selectedDeck.deck]) == shownBefore
doAssert encodeDecks(owned) == before, "Inspecting a deck must not change any cards"

for hero in [Archer, Warrior, Mage]:
  let emptyCollection = initSinglePlayer([], heroClass = hero)
  doAssert emptyCollection.decks.len == 3
  doAssert emptyCollection.selectedDeck.starter
  doAssert emptyCollection.selectedDeck.deck.heroClass == hero

doAssert DeckTileSize.x * 850 == DeckTileSize.y * 600,
  "Deck covers retain the same portrait proportions as a playable card"

var moving = initSinglePlayer([])
moving.moveCarousel(1)
moving.advanceCarousel(10)
doAssert moving.carouselPosition == 0
moving.advanceCarousel(10.24)
doAssert moving.carouselPosition > 0.5 and moving.carouselPosition < 1,
  "Selection eases toward the next deck instead of jumping"
moving.advanceCarousel(10.5)
doAssert moving.carouselPosition == 1
moving.moveCarousel(-2)
moving.advanceCarousel(11)
doAssert moving.selected == 2, "The carousel wraps without dropping any decks"
moving.advanceCarousel(11.5)
doAssert moving.carouselPosition == -1
let
  focus = carouselPose(vec2(2666, 1500), 1, 1, 6)
  left = carouselPose(vec2(2666, 1500), 1, 0, 6)
  right = carouselPose(vec2(2666, 1500), 1, 2, 6)
doAssert focus.stretch.x > left.stretch.x and focus.stretch.y > left.stretch.y
doAssert left.angle < 0 and right.angle > 0 and focus.angle == 0
doAssert focus.focus == 1 and left.focus == 0
doAssert left.carouselContains(left.carouselPoint(vec2(100, 100)))
doAssert not left.carouselContains(left.carouselPoint(vec2(600, 0)))

for zoom in [0, 100, 200, 400]:
  uiScaleMode = if zoom == 0: AutoUiScale else: CustomUiScale
  uiScalePercent = max(25, zoom)
  for density in [1'f32, 2]:
    for points in [vec2(800, 600), vec2(600, 1000), vec2(1280, 720),
        vec2(1920, 1080), vec2(2560, 1440)]:
      let
        pixels = points * density
        canvas = if pixels.x < pixels.y * 1.1'f32: vec2(1200, 1500)
          else: vec2(2400, 1500)
        scale = min(cacUiScale(pixels, canvas, density),
          min(pixels.x / singlePlayerCanvas(pixels).x,
            pixels.y / singlePlayerCanvas(pixels).y))
        view = pixels / scale
        layout = singlePlayerLayout(view)
        viewer = deckViewerLayout(view)
      for area in [layout.carousel, layout.previous, layout.next,
          layout.viewer, layout.back, layout.opponents, viewer.bounds,
          viewer.list, viewer.reader]:
        doAssert area.inside(view)
      doAssert layout.back.x + layout.back.w < layout.opponents.x
      doAssert viewer.list.x + viewer.list.w < viewer.reader.x
      if view.x >= 1800:
        doAssert layout.carousel.x + layout.carousel.w < layout.viewer.x
      else:
        doAssert layout.carousel.y + layout.carousel.h < layout.viewer.y

echo "Single Player ordering, immutable inspection, portrait carousel, easing and split layouts passed"

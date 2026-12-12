## The Markdown a cogent's reply may use, as the Softmax panel reads it.
import std/[strutils, unicode]
import ../cogentmarkdown

proc piece(doc: Marked, first, last: int): string =
  $doc.text.toRunes[first ..< last]

proc marked(doc: Marked, word: string): Mark =
  for mark in doc.marks:
    if doc.piece(mark.first, mark.last) == word:
      return mark
  doAssert false, "no mark on " & word & " in " & doc.text

echo "Testing that plain text stays as it is"
block:
  let doc = parseMarkdown("Hold three workers on gold.\nThen build.")
  doAssert doc.text == "Hold three workers on gold.\nThen build."
  doAssert doc.marks.len == 0
  doAssert doc.blocks.len == 1 and doc.blocks[0].kind == BlockText
  doAssert doc.piece(doc.blocks[0].first, doc.blocks[0].last) == doc.text

echo "Testing bold, italic and inline code"
block:
  let doc = parseMarkdown(
    "Use **two** barracks, *not* one: `cmdBuild(i)` and snake_case stays.")
  doAssert doc.text == "Use two barracks, not one: cmdBuild(i) and snake_case stays."
  doAssert doc.marked("two").bold
  doAssert doc.marked("cmdBuild(i)").code
  doAssert doc.marks.len == 2, "italic and intraword underscores add none"

echo "Testing links and bare web addresses"
block:
  let doc = parseMarkdown(
    "See [the replay](https://softmax.com/r/1 \"title\") or " &
    "https://softmax.com/docs/aide. Done (https://softmax.com/x).")
  doAssert doc.text ==
    "See the replay or https://softmax.com/docs/aide. Done (https://softmax.com/x)."
  doAssert doc.marked("the replay").link == "https://softmax.com/r/1"
  doAssert doc.marked("https://softmax.com/docs/aide").link ==
    "https://softmax.com/docs/aide", "the full stop is not in the address"
  doAssert doc.marked("https://softmax.com/x").link == "https://softmax.com/x"
  doAssert webAddress("https://softmax.com")
  doAssert not webAddress("file:///etc/passwd")
  doAssert not webAddress("javascript:alert(1)")

echo "Testing blocks"
block:
  let doc = parseMarkdown("""
# What went wrong

You lost the east mine.
- Scout **earlier**
  - Wall the ramp
1. First
> A quote
> in two lines

---

```basic
IF obsIdle(i) = 1 THEN cmdMine(i)
  **not bold**
```
| Unit | Lost |
| --- | --- |
| Footman | 9 |
""")
  var kinds: seq[MarkBlockKind]
  for each in doc.blocks:
    kinds.add each.kind
  doAssert kinds == @[BlockHeading, BlockText, BlockItem, BlockItem,
    BlockText, BlockQuote, BlockRule, BlockCode, BlockCode], $kinds
  proc text(index: int): string =
    doc.piece(doc.blocks[index].first, doc.blocks[index].last)
  doAssert text(0) == "What went wrong" and doc.blocks[0].depth == 1
  doAssert doc.marked("What went wrong").bold
  doAssert text(2) == "- Scout earlier" and doc.blocks[2].depth == 0,
    "got: " & repr(text(2)) & " depth=" & $doc.blocks[2].depth
  doAssert text(3) == "- Wall the ramp" and doc.blocks[3].depth == 0,
    "got: " & repr(text(3)) & " depth=" & $doc.blocks[3].depth
  doAssert text(4) == "1. First"
  doAssert text(5) == "A quote\nin two lines"
  doAssert text(6) == ""
  doAssert text(7) == "IF obsIdle(i) = 1 THEN cmdMine(i)\n  **not bold**",
    "code is kept as written"
  doAssert doc.marked(text(7)).code, "fenced code keeps its monospace span"
  doAssert doc.marked(text(8)).code, "table text keeps its monospace span"
  doAssert text(8).startsWith("| Unit") and "Lost" in text(8) and "Footman" in text(8)
  # One line break separates two blocks and belongs to neither.
  for index in 1 ..< doc.blocks.len:
    doAssert doc.blocks[index].first == doc.blocks[index - 1].last + 1
  doAssert doc.blocks[^1].last == doc.text.runeLen

echo "Testing text that only looks like Markdown"
block:
  let doc = parseMarkdown("2 * 3 * 4 and a [bracket] and an unclosed `tick")
  doAssert doc.text == "2 * 3 * 4 and a [bracket] and an unclosed `tick"
  doAssert doc.marks.len == 0
  doAssert parseMarkdown("").blocks.len == 0
  doAssert parseMarkdown("été **déjà**").marks[0].first == 4, "offsets count runes"

echo "The cogent Markdown test passed"

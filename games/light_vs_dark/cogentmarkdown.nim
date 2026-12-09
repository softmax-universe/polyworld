## Reads the Markdown a cogent writes in chat into plain text with styled
## ranges, for the Softmax panel to draw. It draws nothing and knows no
## fonts: `cogentpanels` turns the ranges into the panel's own styles.
##
## It reads the Markdown a chat reply uses, not all of Markdown: paragraphs,
## headings, bold (`**`), inline code, fenced code, lists, quotes, rules,
## links and bare web addresses. Italic `*` markers are removed, since the
## panel has no italic font. Underscores are left alone, because a reply
## about code is full of names like `__init__`. A table is kept as it was written, in the code style, so its
## columns still line up. Anything else stays as the text it was.
##
## Offsets count runes, as silky's text box does. Blocks follow each other
## with one line break between them that belongs to neither.

import std/[strutils, unicode]

type
  MarkBlockKind* = enum
    BlockText
    BlockHeading
    BlockCode
    BlockQuote
    BlockItem
    BlockRule

  Mark* = object
    ## A styled range of the text.
    first*, last*: int
    bold*, code*: bool
    link*: string
      ## The address the range opens, or "".

  MarkBlock* = object
    ## One paragraph, heading, list item, quote, code block or rule.
    first*, last*: int
    kind*: MarkBlockKind
    depth*: int
      ## A heading's level, or how deep a list item is nested, from 0.

  Marked* = object
    text*: string
    marks*: seq[Mark]
    blocks*: seq[MarkBlock]

  Writer = object
    doc: Marked
    at: int

const
  Fences = ["```", "~~~"]
  Escapable = {'\\', '`', '*', '_', '[', ']', '(', ')', '#', '>', '-', '+',
    '.', '!', '|', '~'}
  AddressEnd = {'.', ',', ';', ':', '!', '?', ')', ']', '\'', '"', '*'}
    ## Punctuation that ends a sentence, not a bare web address.

proc put(w: var Writer, text: string, bold = false, code = false,
    link = "") =
  ## Adds text, with a mark when it is styled.
  if text.len == 0:
    return
  let count = text.runeLen
  if bold or code or link.len > 0:
    w.doc.marks.add Mark(
      first: w.at, last: w.at + count, bold: bold, code: code, link: link
    )
  w.doc.text.add text
  w.at += count

proc inline(w: var Writer, s: string, bold = false) =
  ## Adds one run of text, reading its bold, code and link markers.
  var
    i = 0
    plain = ""
  template flush() =
    w.put(plain, bold)
    plain.setLen(0)
  while i < s.len:
    let c = s[i]
    if c == '\\' and i + 1 < s.len and s[i + 1] in Escapable:
      plain.add s[i + 1]
      i += 2
      continue
    if c == '`':
      let close = s.find('`', i + 1)
      if close > i + 1:
        flush()
        w.put(s[i + 1 ..< close], bold, code = true)
        i = close + 1
        continue
    if c == '[':
      let middle = s.find("](", i + 1)
      if middle > i + 1:
        let close = s.find(')', middle + 2)
        if close > middle + 2 and '\n' notin s[i ..< close]:
          flush()
          w.put(
            s[i + 1 ..< middle].multiReplace(("**", ""), ("`", "")), bold,
            link = s[middle + 2 ..< close].strip().split(' ')[0]
          )
          i = close + 1
          continue
    if s.continuesWith("https://", i) or s.continuesWith("http://", i):
      var last = i
      while last < s.len and s[last] notin Whitespace + {'<', '>', '`'}:
        inc last
      while last > i and s[last - 1] in AddressEnd:
        dec last
      flush()
      w.put(s[i ..< last], bold, link = s[i ..< last])
      i = last
      continue
    if s.continuesWith("**", i):
      let close = s.find("**", i + 2)
      if close > i + 2:
        flush()
        w.inline(s[i + 2 ..< close], bold = true)
        i = close + 2
        continue
    if c == '*' and i + 1 < s.len and s[i + 1] notin Whitespace + {'*'}:
      # Italic: the panel has no italic font, so only the markers go.
      let close = s.find('*', i + 1)
      if close > i + 1 and s[close - 1] notin Whitespace:
        flush()
        w.inline(s[i + 1 ..< close], bold)
        i = close + 1
        continue
    plain.add c
    inc i
  flush()

proc fenced(bare: string): bool =
  for fence in Fences:
    if bare.startsWith(fence):
      return true

proc rule(bare: string): bool =
  ## True for a line of three or more `-`, `*` or `_` and nothing else.
  let marks = bare.replace(" ", "")
  marks.len >= 3 and marks[0] in {'-', '*', '_'} and
    marks.allCharsInSet({marks[0]})

proc heading(bare: string): int =
  ## The level of a heading line, or 0.
  var level = 0
  while level < bare.len and bare[level] == '#':
    inc level
  if level in 1 .. 6 and level < bare.len and bare[level] == ' ':
    result = level

proc item(bare: string): int =
  ## How many characters of a list item are its marker, or 0.
  if bare.len > 2 and bare[0] in {'-', '*', '+'} and bare[1] == ' ':
    return 2
  var digits = 0
  while digits < bare.len and bare[digits] in Digits:
    inc digits
  if digits in 1 .. 9 and digits + 1 < bare.len and
      bare[digits] in {'.', ')'} and bare[digits + 1] == ' ':
    result = digits + 2

proc startsBlock(bare: string): bool =
  ## True for a line that cannot continue a paragraph.
  bare.len == 0 or bare.fenced or bare.rule or bare.heading > 0 or
    bare.item > 0 or bare[0] in {'>', '|'}

proc parseMarkdown*(source: string): Marked =
  ## Reads a chat reply into text, the styled ranges of it and its blocks.
  var
    w: Writer
    i = 0
    first = 0
  let lines = source.replace("\r\n", "\n").split('\n')
  template open() =
    if w.at > 0:
      w.doc.text.add "\n"
      inc w.at
    first = w.at
  template close(blockKind: MarkBlockKind, blockDepth = 0) =
    w.doc.blocks.add MarkBlock(
      first: first, last: w.at, kind: blockKind, depth: blockDepth
    )
  while i < lines.len:
    let
      line = lines[i]
      bare = line.strip()
    if bare.len == 0:
      inc i
    elif bare.fenced:
      var code: seq[string]
      inc i
      while i < lines.len and not lines[i].strip().fenced:
        code.add lines[i]
        inc i
      inc i
      open()
      w.put(code.join("\n"), code = true)
      close(BlockCode)
    elif bare[0] == '|':
      var rows: seq[string]
      while i < lines.len and lines[i].strip().startsWith("|"):
        rows.add lines[i].strip()
        inc i
      open()
      w.put(rows.join("\n"), code = true)
      close(BlockCode)
    elif bare.rule:
      inc i
      open()
      close(BlockRule)
    elif bare.heading > 0:
      inc i
      open()
      w.inline(bare[bare.heading + 1 .. ^1].strip(chars = {'#', ' '}),
        bold = true)
      close(BlockHeading, bare.heading)
    elif bare[0] == '>':
      var quoted: seq[string]
      while i < lines.len and lines[i].strip().startsWith(">"):
        quoted.add lines[i].strip()[1 .. ^1].strip()
        inc i
      open()
      w.inline(quoted.join("\n"))
      close(BlockQuote)
    elif bare.item > 0:
      inc i
      open()
      let marker = bare[0 ..< bare.item]
      w.put(if marker[0] in Digits: marker else: "- ")
      w.inline(bare[bare.item .. ^1].strip())
      close(BlockItem, (line.len - line.strip(trailing = false).len) div 2)
    else:
      var said = @[bare]
      inc i
      while i < lines.len and not lines[i].strip().startsBlock:
        said.add lines[i].strip()
        inc i
      open()
      w.inline(said.join("\n"))
      close(BlockText)
  w.doc

proc webAddress*(link: string): bool =
  ## True for an address the panel may hand to the browser. A reply can
  ## name any scheme, and only the web's are safe to open unasked.
  link.startsWith("https://") or link.startsWith("http://")

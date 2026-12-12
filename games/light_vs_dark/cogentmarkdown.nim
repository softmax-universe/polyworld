## Reads the Markdown a cogent writes in chat into plain text with styled
## ranges, for the Softmax panel to draw. Uses `marky` for parsing and knows no
## fonts: `cogentpanels` turns the ranges into the panel's own styles.
##
## Offsets count runes, as silky's text box does. Blocks follow each other
## with one line break between them that belongs to neither.

import std/[strutils, unicode]
import marky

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

proc webAddress*(address: string): bool =
  ## True when `address` is an http or https address safe to open.
  (address.startsWith("https://") or address.startsWith("http://")) and
    address.len > 8 and not address.contains(Whitespace)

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

proc startBlock(w: var Writer): int =
  ## Separates consecutive blocks with one line break belonging to neither.
  if w.doc.blocks.len > 0:
    w.doc.text.add '\n'
    inc w.at
  w.at

proc finishBlock(w: var Writer, first: int, kind: MarkBlockKind, depth = 0) =
  w.doc.blocks.add MarkBlock(
    first: first, last: w.at, kind: kind, depth: depth
  )

proc walkInline(w: var Writer, node: Node, bold = false, link = "") =
  ## Appends an inline marky AST node into styled rune ranges.
  case node.kind
  of NodeKind.Text:
    w.put(node.text, bold, false, link)
  of NodeKind.Strong:
    for child in node.children:
      w.walkInline(child, bold = true, link = link)
  of NodeKind.Emphasis, NodeKind.Strikethrough:
    for child in node.children:
      w.walkInline(child, bold = bold, link = link)
  of NodeKind.Code:
    w.put(node.text, bold, code = true, link = link)
  of NodeKind.Link:
    let safeLink = if webAddress(node.url): node.url else: link
    for child in node.children:
      w.walkInline(child, bold = bold, link = safeLink)
  of NodeKind.Image, NodeKind.Embed:
    let label = if node.alt.len > 0: node.alt else: node.url
    w.put(label, bold, false, link)
  of NodeKind.SoftBreak, NodeKind.HardBreak:
    w.put("\n", bold, false, link)
  else:
    for child in node.children:
      w.walkInline(child, bold = bold, link = link)

proc plainCellText(node: Node, buf: var string) =
  case node.kind
  of NodeKind.Text, NodeKind.Code:
    buf.add node.text
  of NodeKind.SoftBreak, NodeKind.HardBreak:
    buf.add ' '
  of NodeKind.Image, NodeKind.Embed:
    buf.add(if node.alt.len > 0: node.alt else: node.url)
  else:
    for child in node.children:
      plainCellText(child, buf)

proc formatTable(node: Node): string =
  ## Renders a parsed marky Table as aligned pipe-delimited monospace rows.
  var rows: seq[seq[string]]
  var cols = 0
  for row in node.children:
    if row.kind != NodeKind.TableRow: continue
    var cells: seq[string]
    for cell in row.children:
      var text = ""
      plainCellText(cell, text)
      cells.add text.strip()
    cols = max(cols, cells.len)
    rows.add cells
  if rows.len == 0 or cols == 0:
    return ""
  var widths = newSeq[int](cols)
  for row in rows:
    for c in 0 ..< row.len:
      widths[c] = max(widths[c], max(3, row[c].runeLen))
  var lines: seq[string]
  for r, row in rows:
    var line = "|"
    for c in 0 ..< cols:
      let text = if c < row.len: row[c] else: ""
      line.add " " & text & " ".repeat(max(0, widths[c] - text.runeLen)) & " |"
    lines.add line
    if r == 0:
      var sep = "|"
      for c in 0 ..< cols:
        sep.add " " & "-".repeat(widths[c]) & " |"
      lines.add sep
  lines.join("\n")

proc walkBlock(w: var Writer, node: Node, listDepth = 0, inQuote = false) =
  ## Flattens marky's block tree into sequential MarkBlocks.
  case node.kind
  of NodeKind.Document:
    for child in node.children:
      w.walkBlock(child, listDepth, inQuote)
  of NodeKind.Heading:
    let first = w.startBlock()
    for child in node.children:
      w.walkInline(child, bold = true)
    w.finishBlock(first, BlockHeading, node.level)
  of NodeKind.Paragraph:
    let first = w.startBlock()
    for child in node.children:
      w.walkInline(child)
    w.finishBlock(first, if inQuote: MarkBlockKind.BlockQuote else: BlockText)
  of NodeKind.Blockquote:
    for child in node.children:
      w.walkBlock(child, listDepth, inQuote = true)
  of NodeKind.BulletList:
    for child in node.children:
      w.walkBlock(child, listDepth, inQuote)
  of NodeKind.ListItem:
    var inlineNodes, nestedBlocks: seq[Node]
    for child in node.children:
      if child.kind in {NodeKind.BulletList, NodeKind.CodeBlock, NodeKind.Table,
          NodeKind.Blockquote, NodeKind.ThematicBreak, NodeKind.Heading}:
        nestedBlocks.add child
      else:
        inlineNodes.add child
    if inlineNodes.len > 0 or nestedBlocks.len == 0:
      let first = w.startBlock()
      w.put("- ")
      for i, child in inlineNodes:
        if child.kind == NodeKind.Paragraph:
          if i > 0: w.put("\n")
          for sub in child.children:
            w.walkInline(sub)
        else:
          w.walkInline(child)
      w.finishBlock(first, if inQuote: MarkBlockKind.BlockQuote else: BlockItem, listDepth)
    for child in nestedBlocks:
      let nextDepth = if child.kind == NodeKind.BulletList: listDepth + 1 else: listDepth
      w.walkBlock(child, nextDepth, inQuote)
  of NodeKind.ThematicBreak:
    let first = w.startBlock()
    w.finishBlock(first, BlockRule)
  of NodeKind.CodeBlock:
    var code = node.text
    if code.len > 0 and code[^1] == '\n':
      code.setLen(code.len - 1)
    let first = w.startBlock()
    w.put(code, code = true)
    w.finishBlock(first, BlockCode)
  of NodeKind.Table:
    let formatted = formatTable(node)
    if formatted.len > 0:
      let first = w.startBlock()
      w.put(formatted, code = true)
      w.finishBlock(first, BlockCode)
  else:
    let first = w.startBlock()
    w.walkInline(node)
    w.finishBlock(first, if inQuote: MarkBlockKind.BlockQuote else: BlockText)

proc parseMarkdown*(source: string): Marked =
  ## Parses Markdown using `marky`, falling back to plain text on parser limits.
  if source.len == 0:
    return
  var w: Writer
  try:
    let tree = marky.parseMarkdown(source)
    w.walkBlock(tree)
  except MarkyError:
    let first = w.startBlock()
    w.put(source)
    w.finishBlock(first, BlockText)
  w.doc

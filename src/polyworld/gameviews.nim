## The part of the window the game draws in.
##
## A side panel can take a column at the right edge of the window. Code that
## lays out or draws the game, its HUD and its menus reads `viewSize` in place
## of `window.size`, so nothing of the game is under the panel. The column is
## at the right and at full height, so the top-left corner of the game view is
## the top-left corner of the window and mouse positions do not change.

import vmath

var viewInset*: int32
  ## Width in pixels of the column reserved at the right edge. Zero when no
  ## panel is open.

proc insetSize*(size: IVec2): IVec2 =
  ## Returns the game view for a window of this size.
  ivec2(max(size.x - viewInset, 1), size.y)

template viewSize*(window: untyped): IVec2 =
  ## The size of the game view of `window`, in pixels.
  insetSize(window.size)

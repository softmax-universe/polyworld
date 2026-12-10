## The GIFs of a cogent's view: what a `gif` node may be, how one given as
## data is decoded, which frame plays when, and what the cogent reads back.
## No window, no network: a GIF given by address stays loading until its
## answer is handed in.
import std/[base64, json, strutils]
import pixie
import ../[cogentgifs, cogentviews]

const TwoFrames = "R0lGODlhEAAQAPEAAMgoKCg8yPDw8AAAACH/C05FVFNDQVBFMi4wAwEAAAAh" &
  "+QQAFAAAACwAAAAAEAAQAAACJoQhKYfKug58TlYzLUyU64hdjReSI3gyHZqVrNim3xrX8G" &
  "3auVgAACH5BAAeAAAALAAAAAAQABAAAAImjCMph8q6DnxOVjMtTJTriF2NF5IjeDIdmpWs" &
  "2KbfGtfwbdq5WAAAOw=="
  ## 16 by 16 pixels, a red frame for 0.2 s and then a blue one for 0.3 s.

proc view(nodes: varargs[JsonNode]): JsonNode =
  %*{"version": 1, "body": @nodes}

proc refused(node: JsonNode, word: string) =
  let problem = checkView(view(node))
  doAssert word in problem, problem

# A `gif` node names its picture by address or by data, never both.
let
  inline = %*{"type": "gif", "data": TwoFrames, "caption": "The fight"}
  linked = %*{"type": "gif", "url": "https://example.com/fight.gif"}
doAssert checkView(view(inline)) == ""
doAssert checkView(view(linked)) == ""
refused(%*{"type": "gif"}, "`url` or `data`")
refused(%*{"type": "gif", "url": "https://example.com/a.gif",
  "data": TwoFrames}, "not both")
refused(%*{"type": "gif", "url": "http://example.com/a.gif"}, "https")
refused(%*{"type": "gif", "url": "https://example.com/a b.gif"}, "https")
refused(%*{"type": "gif", "data": TwoFrames, "caption": 'x'.repeat(201)},
  "longer")
doAssert "at most 4 GIFs" in checkView(view(linked, linked, linked, linked,
  linked))

# One given as data is decoded at once.
doAssert showGifs(view(inline)) == ""
let gif = viewGif(inline.gifKey)
doAssert gif.state == GifReady and gif.frames.len == 2
doAssert gif.width == 16 and gif.height == 16
doAssert abs(gif.seconds - 0.5) < 0.001
doAssert gif.frames[0][0, 0].r > gif.frames[0][0, 0].b
doAssert gif.frames[1][0, 0].b > gif.frames[1][0, 0].r

# It plays each frame for its own time, and starts again at the end.
doAssert gif.frameAt(0) == 0 and gif.frameAt(0.19) == 0
doAssert gif.frameAt(0.21) == 1 and gif.frameAt(0.49) == 1
doAssert gif.frameAt(0.51) == 0 and gif.frameAt(10.3) == 1
doAssert gif.frameAt(-0.1) == 1 and gif.frameAt(-0.4) == 0
doAssert gifsJson()["gifs"][0] == %*{"source": "data", "state": "ready",
  "width": 16, "height": 16, "frames": 2, "seconds": 0.5}

# Data that is no GIF is refused, and the view on show stays as it was.
let broken = %*{"type": "gif", "data": encode("not a picture")}
doAssert "Node 2" in showGifs(view(%*{"type": "divider"}, broken))
doAssert "base64" in showGifs(view(%*{"type": "gif", "data": "!!"}))
doAssert viewGif(inline.gifKey) == gif

# One given by address is loading until the answer comes. A view that shows
# it again keeps it, and one that does not drops it.
doAssert showGifs(view(inline, linked)) == ""
doAssert viewGif(inline.gifKey) == gif
let fetched = viewGif(linked.gifKey)
doAssert fetched.state == GifLoading
doAssert gifsJson()["gifs"][1] == %*{
  "source": "https://example.com/fight.gif", "state": "loading"}
settleGif(linked.gifKey, 206, decode(TwoFrames), "")
doAssert fetched.state == GifReady and fetched.frames.len == 2

# An address that fails says how, for the player and for the cogent.
for (status, body, failure, word) in [
    (404, "", "", "404"), (0, "", "timed out", "timed out"),
    (200, "<html>", "", "not a GIF"),
    (206, 'x'.repeat(MaxGifBytes + 1), "", "larger")]:
  doAssert showGifs(view(%*{"type": "divider"})) == ""
  doAssert showGifs(view(linked)) == ""
  settleGif(linked.gifKey, status, body, failure)
  let failed = gifsJson()["gifs"][0]
  doAssert failed["state"].getStr == "failed" and
    word in failed["error"].getStr, $failed

# An answer for a view that is gone changes nothing.
doAssert showGifs(view(%*{"type": "divider"})) == ""
settleGif(linked.gifKey, 200, decode(TwoFrames), "")
doAssert gifsJson() == %*{"gifs": []}

echo "PASS cogent GIFs: the node, decoding, playing, fetching and failing"

## The GIFs of the view the cogent last showed, which the Softmax panel plays
## under its View tab.
##
## A `gif` node of a view names its picture one of two ways: `data`, the file
## itself as base64, or `url`, an https address this module fetches. Either
## way the file is decoded here into frames, and `cogentpanels` draws the
## frame whose turn it is. Nothing is drawn here and nothing here knows
## about the connection: `cogentchat` hands over each new view and reads
## back how its GIFs are doing for the cogent.
##
## A build without `-d:cogent` fetches nothing, so a GIF named by `url`
## stays loading there. That is enough for the tests of the decoding.

import std/[base64, hashes, json, math, strutils]
import pixie, pixie/fileformats/gif

const
  MaxGifBytes* = 4 * 1024 * 1024
    ## The largest GIF file taken. Every frame is decoded up front.
  MaxGifSide = 1024
  MaxGifPixels = 32 * 1024 * 1024
    ## The most pixels all the frames of one GIF hold together: 128 MiB.
  FetchSeconds = 30
  ShortestFrame = 0.02'f32
    ## A frame with no delay, or a shorter one, is shown this long, as
    ## browsers do.

type
  GifState* = enum
    GifLoading
    GifReady
    GifFailed

  ViewGif* = ref object
    key*: string         ## What `gifKey` gives for the node.
    source: string       ## The address, or "data".
    state*: GifState
    requested: bool      ## True once an HTTP fetch has been started for `source`.
    problem*: string     ## Why it failed, for the player and the cogent.
    frames*: seq[Image]  ## Every frame, each the size of the whole picture.
    ends: seq[float32]   ## When each frame ends, in seconds from the start.

var gifs: seq[ViewGif] ## Those of the view on show, in the view's order.

when defined(cogent):
  import std/options
  import polyworld/softmaxaccounts
  var http: SoftmaxHttp

proc gifKey*(node: JsonNode): string =
  ## Names the picture of a `gif` node: its address, or a mark of its data.
  if node{"url"}.getStr.len > 0:
    node["url"].getStr
  else:
    "data:" & toHex(hash(node{"data"}.getStr))

proc viewGif*(key: string): ViewGif =
  ## The GIF of this key in the view on show, or nil.
  for gif in gifs:
    if gif.key == key:
      return gif

proc width*(gif: ViewGif): int =
  if gif.frames.len > 0: gif.frames[0].width else: 0

proc height*(gif: ViewGif): int =
  if gif.frames.len > 0: gif.frames[0].height else: 0

proc seconds*(gif: ViewGif): float32 =
  ## How long one run through the frames takes.
  if gif.ends.len > 0: gif.ends[^1] else: 0

proc frameAt*(gif: ViewGif, time: float): int =
  ## The frame to show `time` seconds after the GIF started. It loops.
  if gif.frames.len < 2 or gif.seconds <= 0:
    return 0
  let into = floorMod(time, gif.seconds.float)
  for index, ending in gif.ends:
    if into < ending.float:
      return index
  gif.frames.high

proc skipSubBlocks(bytes: string, pos: var int) =
  while pos < bytes.len:
    let n = ord(bytes[pos])
    inc pos
    if n == 0:
      return
    pos += n

proc countGifFrames(bytes: string): int =
  ## Counts image descriptors without allocating pixel buffers so huge
  ## frame-count GIFs are rejected before decodeGif allocates memory.
  if bytes.len < 13:
    return 0
  var pos = 13
  let packed = ord(bytes[10])
  if (packed and 0x80) != 0:
    pos += 3 * (1 shl ((packed and 7) + 1))
  while pos < bytes.len:
    let marker = ord(bytes[pos])
    inc pos
    case marker
    of 0x3B: # Trailer
      break
    of 0x21: # Extension
      if pos >= bytes.len: break
      inc pos # label
      skipSubBlocks(bytes, pos)
    of 0x2C: # Image descriptor
      inc result
      if pos + 9 > bytes.len: break
      let imgPacked = ord(bytes[pos + 8])
      pos += 9
      if (imgPacked and 0x80) != 0:
        pos += 3 * (1 shl ((imgPacked and 7) + 1))
      if pos >= bytes.len: break
      inc pos # LZW minimum code size
      skipSubBlocks(bytes, pos)
    else:
      break

proc fail(gif: ViewGif, problem: string) =
  gif.state = GifFailed
  gif.problem = problem
  gif.frames.setLen(0)
  gif.ends.setLen(0)

proc load(gif: ViewGif, bytes: string) =
  ## Decodes a GIF file into its frames, or says why it cannot be shown.
  if bytes.len > MaxGifBytes:
    gif.fail "The GIF is larger than " & $(MaxGifBytes div (1024 * 1024)) &
      " MiB."
    return
  try:
    let size = decodeGifDimensions(bytes)
    if size.width notin 1 .. MaxGifSide or size.height notin 1 .. MaxGifSide:
      gif.fail "The GIF is " & $size.width & " by " & $size.height &
        " pixels. The most is " & $MaxGifSide & " a side."
      return
    let frameCount = countGifFrames(bytes)
    if frameCount > 0 and
        frameCount.int64 * size.width.int64 * size.height.int64 > MaxGifPixels.int64:
      gif.fail "The GIF has " & $frameCount & " frames of " &
        $size.width & " by " & $size.height & " pixels, which is too much " &
        "to hold. Make it shorter or smaller."
      return
    let decoded = decodeGif(bytes)
    if decoded.frames.len == 0:
      gif.fail "The GIF has no frames."
      return
    if decoded.frames.len.int64 * size.width.int64 * size.height.int64 >
        MaxGifPixels.int64:
      gif.fail "The GIF has " & $decoded.frames.len & " frames of " &
        $size.width & " by " & $size.height & " pixels, which is too much " &
        "to hold. Make it shorter or smaller."
      return
    gif.frames = decoded.frames
    var ending = 0'f32
    for index in 0 ..< decoded.frames.len:
      ending += max(
        if index < decoded.intervals.len: decoded.intervals[index] else: 0,
        ShortestFrame)
      gif.ends.add ending
    gif.state = GifReady
  except PixieError as error:
    gif.fail "It is not a GIF this client can read: " & error.msg

proc showGifs*(view: JsonNode): string =
  ## Makes the GIFs of `view` the ones on show: those already here are kept,
  ## the others are decoded from their data or asked for by their address.
  ## Returns "" or, for a GIF given as data that cannot be shown, why not,
  ## worded for the view's writer. Then nothing has changed.
  var wanted: seq[ViewGif]
  var index = 0
  for node in view{"body"}:
    inc index
    if node{"type"}.getStr != "gif":
      continue
    let key = node.gifKey
    var gif = viewGif(key)
    if gif == nil:
      for other in wanted:
        if other.key == key:
          gif = other
    if gif == nil:
      gif = ViewGif(key: key)
      if node{"url"}.getStr.len > 0:
        gif.source = key
      else:
        gif.source = "data"
        try:
          gif.load decode(node{"data"}.getStr)
        except ValueError:
          gif.fail "`data` is not base64."
        if gif.state == GifFailed:
          return "Node " & $index & " of `body`: " & gif.problem
    wanted.add gif
  gifs = wanted
  when defined(cogent):
    for gif in gifs:
      if gif.state == GifLoading and gif.source != "data" and not gif.requested:
        gif.requested = true
        if http == nil:
          http = newSoftmaxHttp(SoftmaxEndpoints())
        # Ask for at most MaxGifBytes + 1 bytes (0..MaxGifBytes inclusive) so
        # Range-capable servers never transfer files larger than our cap.
        http.start(gif.key, "GET", gif.key, timeout = FetchSeconds,
          extra = @[
            ("User-Agent", "LightVsDark"),
            ("Range", "bytes=0-" & $MaxGifBytes)
          ])

proc settleGif*(key: string, status: int, body, failure: string) =
  ## Takes the answer to the request for one GIF's address.
  let gif = viewGif(key)
  if gif == nil or gif.state != GifLoading:
    return # The view it was for is gone.
  if failure.len > 0:
    gif.fail "The GIF could not be fetched: " & failure
  elif status notin {200, 206}:
    gif.fail "The GIF could not be fetched: its address answered " &
      $status & "."
  else:
    gif.load body

proc pumpGifs*() =
  ## Takes the GIFs that have arrived. Call it every frame.
  when defined(cogent):
    if http == nil:
      return
    while true:
      let reply = http.poll()
      if reply.isNone:
        break
      let done = reply.get()
      settleGif(done.tag, done.status, done.body, done.failure)

proc gifsJson*(): JsonNode =
  ## How each GIF of the view on show is doing, in the view's order, as the
  ## cogent reads it.
  let listed = newJArray()
  for gif in gifs:
    var entry = %*{"source": gif.source, "state":
      (case gif.state
      of GifLoading: "loading"
      of GifReady: "ready"
      of GifFailed: "failed")}
    if gif.state == GifReady:
      entry["width"] = %gif.width
      entry["height"] = %gif.height
      entry["frames"] = %gif.frames.len
      entry["seconds"] = %round(gif.seconds.float, 2)
    elif gif.state == GifFailed:
      entry["error"] = %gif.problem
    listed.add entry
  %*{"gifs": listed}

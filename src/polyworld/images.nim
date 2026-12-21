import pixie, pixie/fileformats/png

proc decodeTexturePng*(raw: string): Image {.raises: [PixieError].} =
  ## Preserve straight RGBA for shaders, including RGB at zero alpha.
  let decoded = decodePng(raw)
  result = newImage(decoded.width, decoded.height)
  if decoded.data.len != result.data.len:
    raise newException(PixieError, "Expected an eight-bit PNG texture")
  copyMem(result.data[0].addr, decoded.data[0].addr, decoded.data.len * 4)

proc loadTexturePng*(path: string): Image {.raises: [IOError, PixieError].} =
  ## Loads PNG textures without losing RGB behind transparent pixels,
  ## falling back to pixie's decoder for other formats such as WebP or JPEG.
  let raw = readFile(path)
  if raw.len >= 8 and equalMem(raw[0].unsafeAddr, pngSignature[0].unsafeAddr, 8):
    result = decodeTexturePng(raw)
  else:
    result = decodeImage(raw)

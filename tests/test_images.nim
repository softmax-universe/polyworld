import
  std/[os, tempfiles],
  chroma, pixie, pixie/fileformats/[png, qoi],
  polyworld/images

echo "Testing PNG signature sniffing and non-PNG fallback in loadTexturePng"
block:
  let dir = createTempDir("polyworld-images-", "")
  defer:
    removeDir(dir)

  # PNG with hidden RGB behind a fully transparent pixel.
  let rawPng = Png(
    width: 2,
    height: 1,
    channels: 4,
    bitDepth: 8,
    data: @[
      rgba(12, 34, 56, 255),
      rgba(78, 90, 112, 0)
    ]
  )
  let pngPath = dir / "transparent.png"
  writeFile(pngPath, encodePng(rawPng))
  let loadedPng = loadTexturePng(pngPath)
  doAssert loadedPng.width == 2 and loadedPng.height == 1
  doAssert loadedPng.data[0] == rgbx(12, 34, 56, 255)
  doAssert loadedPng.data[1] == rgbx(78, 90, 112, 0)

  # Non-PNG payload saved under a .png filename falls back to pixie.decodeImage.
  let source = newImage(2, 2)
  source.fill(rgbx(40, 120, 200, 255))
  let fallbackPath = dir / "reencoded.png"
  writeFile(fallbackPath, encodeQoi(source))
  let loadedFallback = loadTexturePng(fallbackPath)
  doAssert loadedFallback.width == 2 and loadedFallback.height == 2
  doAssert loadedFallback.data[0] == rgbx(40, 120, 200, 255)

echo "Image loader tests passed"

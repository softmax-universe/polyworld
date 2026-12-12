## Selects the graphics backend behind shared frame and UI operations.

when defined(useDirectX) or defined(useVulkan):
  import backends/native/renderer
elif defined(useMetal4):
  import backends/metal/renderer
else:
  import backends/opengl/renderer

export renderer

when defined(useMetal4):
  import silky, vmath, windy
  proc beginGameUi*(sk: Silky, window: Window, size: IVec2) =
    sk.beginUi(window, size)

when not (defined(useDirectX) or defined(useVulkan)):
  import pixie, silky

  proc allocateUiTexture*(sk: Silky, width, height: int,
      nearest = false): uint32 =
    ## Reserves an independent image in the application's UI renderer.
    sk.allocateTexture(width, height, nearest)

  proc uploadUiTextureRows*(sk: Silky, texture: uint32, image: Image,
      firstRow, rowCount: int) =
    ## Updates selected rows without changing the image's UI handle.
    sk.uploadTextureRows(texture, image, firstRow, rowCount)

  proc deleteUiTexture*(sk: Silky, texture: uint32) =
    ## Releases an independent image after its last queued UI frame.
    sk.deleteTexture(texture)

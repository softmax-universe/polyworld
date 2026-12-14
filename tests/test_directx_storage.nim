## Exercise allocation failures on a real device without consuming all available memory.
when defined(windows) and defined(useDirectX):
  import dx12 as driver, std/strutils

  var
    attempts, failures: int
    failure = "CreateCommittedResource HRESULT -2147024882"

  # Use a typed descriptor overload in this fixture. The binding takes a pointer.
  proc createCommittedResource(device: ID3D12Device, heap: ptr D3D12_HEAP_PROPERTIES,
      flags: uint32, desc: ptr D3D12_RESOURCE_DESC, state: uint32,
      clearValue: pointer): ID3D12Resource =
    inc attempts
    if failures > 0:
      dec failures
      raise newException(Exception, failure)
    driver.createCommittedResource(device, heap, flags, desc, state, clearValue)

  include ../src/polyworld/backends/directx/gpu

  let window = newWindow("Temporary frame storage", ivec2(320, 240),
    visible = false, vsync = false)
  let ctx = newGpuContext(window)
  const MiB = 1024 * 1024
  for size in [1, 1, 5, 6, 7, 8]:
    ctx.beginFrame()
    discard ctx.uploadSlice(size * MiB, 16)
    doAssert ctx.frames[ctx.slot].uploadPages.len == 1
    doAssert ctx.frames[ctx.slot].uploads.capacityBytes == max(4, size) * MiB
    ctx.submitFrame()

  ctx.beginFrame()
  let active = ctx.slot
  let first = ctx.uploadSlice(64, 16)
  cast[ptr int](first.mapped)[] = 1234
  attempts = 0
  failures = 1
  var image = ctx.newTexture(64, 64, Rgba8)
  doAssert attempts == 2 and image.resource != nil
  doAssert ctx.frames[1 - active].uploadPages.len == 0
  let next = ctx.uploadSlice(64, 16)
  doAssert first.resource == next.resource and next.offset >= 64
  doAssert cast[ptr int](first.mapped)[] == 1234
  ctx.submitFrame()
  ctx.trimFrameStorage()
  image.freeGpu()
  for frame in ctx.frames:
    doAssert frame.uploadPages.len == 0 and frame.uploads.capacityBytes == 0
  ctx.beginFrame()
  attempts = 0
  failures = 2
  try:
    discard ctx.uploadSlice(128, 16)
    doAssert false
  except GpuError as error:
    doAssert attempts == 2
    doAssert "4194304 byte buffer" in error.msg
  doAssert ctx.frames[ctx.slot].uploads.pages.len == 0

  failure = "CreateCommittedResource HRESULT -2147024809"
  failures = 1
  attempts = 0
  try:
    discard ctx.uploadSlice(128, 16)
    doAssert false
  except Exception as error:
    doAssert attempts == 1 and error.msg == failure
  discard ctx.uploadSlice(128, 16)
  ctx.finishFrame()
  ctx.destroy()
  window.close()
  echo "DirectX storage reuse, pressure recovery and resume passed."

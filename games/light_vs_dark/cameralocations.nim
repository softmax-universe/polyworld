## Local camera bookmarks, separate from simulation and replay state.
import vmath, windy

const CameraLocationCount* = 8

type
  CameraLocation* = object
    saved*: bool
    target*: Vec3
    distance*: float32
  CameraLocations* = array[CameraLocationCount, CameraLocation]

proc cameraLocationSlot*(button: Button): int =
  ## Maps F1 through F8 to slots in keyboard order.
  # Windy does not promise contiguous function-key ordinals.
  case button
  of KeyF1: 0
  of KeyF2: 1
  of KeyF3: 2
  of KeyF4: 3
  of KeyF5: 4
  of KeyF6: 5
  of KeyF7: 6
  of KeyF8: 7
  else: -1

proc cameraLocationLabel*(slot: int): string =
  ## Returns the function key shown for a valid slot.
  if slot in 0 ..< CameraLocationCount:
    "F" & $(slot + 1)
  else:
    ""

proc clearCameraLocations*(locations: var CameraLocations) =
  ## Drops all bookmarks when the local match changes.
  locations = default(CameraLocations)

proc saveCameraLocation*(locations: var CameraLocations, slot: int,
    target: Vec3, distance: float32) =
  ## Replaces one bookmark with the current camera target and zoom distance.
  if slot in 0 ..< CameraLocationCount:
    locations[slot] = CameraLocation(saved: true, target: target,
      distance: distance)

proc recallCameraLocation*(locations: CameraLocations, slot: int,
    target: var Vec3, distance: var float32): bool =
  ## Writes a saved view; an unset or invalid slot leaves the camera alone.
  if slot in 0 ..< CameraLocationCount and locations[slot].saved:
    target = locations[slot].target
    distance = locations[slot].distance
    result = true

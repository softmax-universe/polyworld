## Camera bookmarks are local view state and never touch the simulation.
import vmath, windy
import ../cameralocations

block functionKeySlots:
  let keys = [KeyF1, KeyF2, KeyF3, KeyF4, KeyF5, KeyF6, KeyF7, KeyF8]
  doAssert keys.len == CameraLocationCount
  for slot, key in keys:
    doAssert cameraLocationSlot(key) == slot
    doAssert cameraLocationLabel(slot) == "F" & $(slot + 1)
  for key in [KeyF9, KeyF10, KeyF11, KeyF12, Key1, KeyF, MouseLeft]:
    doAssert cameraLocationSlot(key) == -1
  doAssert cameraLocationLabel(-1) == ""
  doAssert cameraLocationLabel(CameraLocationCount) == ""
echo "Camera locations map F1 through F8 in keyboard order"

block saveRecallAndReplace:
  var
    locations: CameraLocations
    camera = vec3(1, 2, 3)
    zoom = 17'f32
  for slot in 0 ..< CameraLocationCount:
    doAssert not locations.recallCameraLocation(slot, camera, zoom)
  doAssert camera == vec3(1, 2, 3)
  doAssert zoom == 17
  locations.saveCameraLocation(0, vec3(10, 0, -4), 9)
  locations.saveCameraLocation(7, vec3(-20, 1, 30), 120)
  doAssert locations.recallCameraLocation(0, camera, zoom)
  doAssert camera == vec3(10, 0, -4)
  doAssert zoom == 9
  doAssert locations.recallCameraLocation(7, camera, zoom)
  doAssert camera == vec3(-20, 1, 30)
  doAssert zoom == 120
  doAssert not locations.recallCameraLocation(3, camera, zoom)
  doAssert camera == vec3(-20, 1, 30)
  doAssert zoom == 120
  # The map origin is a real location, not an unset slot.
  locations.saveCameraLocation(0, vec3(0), 40)
  doAssert locations.recallCameraLocation(0, camera, zoom)
  doAssert camera == vec3(0)
  doAssert zoom == 40
echo "Each key recalls its own saved target and zoom; unset keys leave the camera alone"

block invalidSlotsAndClearing:
  var
    locations: CameraLocations
    camera = vec3(5, 5, 5)
    zoom = 17'f32
  locations.saveCameraLocation(-1, vec3(9), 30)
  locations.saveCameraLocation(CameraLocationCount, vec3(9), 30)
  for location in locations:
    doAssert not location.saved
  doAssert not locations.recallCameraLocation(-1, camera, zoom)
  doAssert not locations.recallCameraLocation(CameraLocationCount, camera, zoom)
  locations.saveCameraLocation(2, vec3(9), 30)
  locations.clearCameraLocations()
  doAssert not locations.recallCameraLocation(2, camera, zoom)
  doAssert camera == vec3(5, 5, 5)
  doAssert zoom == 17
echo "Invalid slots are ignored and a new match starts without bookmarks"

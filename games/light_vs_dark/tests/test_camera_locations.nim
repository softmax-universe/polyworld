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
  for slot in 0 ..< CameraLocationCount:
    doAssert not locations.recallCameraLocation(slot, camera)
  doAssert camera == vec3(1, 2, 3)
  locations.saveCameraLocation(0, vec3(10, 0, -4))
  locations.saveCameraLocation(7, vec3(-20, 1, 30))
  doAssert locations.recallCameraLocation(0, camera)
  doAssert camera == vec3(10, 0, -4)
  doAssert locations.recallCameraLocation(7, camera)
  doAssert camera == vec3(-20, 1, 30)
  doAssert not locations.recallCameraLocation(3, camera)
  doAssert camera == vec3(-20, 1, 30)
  # The map origin is a real location, not an unset slot.
  locations.saveCameraLocation(0, vec3(0))
  doAssert locations.recallCameraLocation(0, camera)
  doAssert camera == vec3(0)
echo "Each key recalls its own saved target and unset keys leave the camera alone"

block invalidSlotsAndClearing:
  var
    locations: CameraLocations
    camera = vec3(5, 5, 5)
  locations.saveCameraLocation(-1, vec3(9))
  locations.saveCameraLocation(CameraLocationCount, vec3(9))
  for location in locations:
    doAssert not location.saved
  doAssert not locations.recallCameraLocation(-1, camera)
  doAssert not locations.recallCameraLocation(CameraLocationCount, camera)
  locations.saveCameraLocation(2, vec3(9))
  locations.clearCameraLocations()
  doAssert not locations.recallCameraLocation(2, camera)
  doAssert camera == vec3(5, 5, 5)
echo "Invalid slots are ignored and a new match starts without bookmarks"

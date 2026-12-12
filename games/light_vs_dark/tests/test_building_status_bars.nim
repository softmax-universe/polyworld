import
  vmath,
  polyworld/[groves, quadterrain, rtscameras, worldbars],
  ../[buildings, content, sim]

proc screenHeight(matrix: Mat4, position: Vec3): float32 =
  ## Returns the vertical screen coordinate with upward positive.
  let clip = matrix * vec4(position, 1)
  clip.y / clip.w

let art = loadBuildingArt(Grove(), textured = false)
let stackDepth = 0.15'f + DefaultGap + 0.08'f + DefaultBorder
let centre = vec3(0, 0.5, 0)
const TargetOffsets = [vec3(0, 0, 0), vec3(1.5, 0, -1.5)]

for kind in [FarmBuilding, BarracksBuilding, TownHallBuilding]:
  for remaining in [90'i32, 50'i32, 0'i32]:
    let state = if remaining > 0: BuildingUnderConstruction
      else: BuildingComplete
    let building = Building(kind: kind, state: state,
      buildTicks: remaining, buildTotal: 100)
    let part = art.buildingParts(building, centre)[0]
    let size = part.pack.propSize(part.name) * part.scale
    for zoom in [6'f, 17'f, 32'f]:
      for offset in TargetOffsets:
        let
          target = centre + offset
          eye = rtsCameraEye(target, zoom)
          view = lookAt(eye, target, vec3(0, 1, 0))
          matrix = perspective(45'f, 16'f / 9, 0.1'f, 100'f) * view
          forward = normalize(target - eye)
          right = normalize(cross(forward, vec3(0, 1, 0)))
          up = normalize(cross(right, forward))
          anchor = art.buildingStatusAnchor(building, centre, matrix, up)
          barBottom = screenHeight(matrix, anchor - up * stackDepth)
        for x in [-size.x / 2, size.x / 2]:
          for z in [-size.z / 2, size.z / 2]:
            let roof = part.position + vec3(x, size.y, z)
            doAssert barBottom > screenHeight(matrix, roof)

echo "Building status bars clear the models at both construction stages."

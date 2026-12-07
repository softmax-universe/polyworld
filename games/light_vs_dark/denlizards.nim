import
  std/math,
  vmath,
  content, sim

const
  DenLizardHeight* = 0.23'f
  DenLizardFloor* = 0.0125'f
  DenLizardWalkSpeed = 0.65'f * 0.25'f
    ## Source walking speed at the baby scale, in building model coordinates.

type DenLizardSample* = object
  offset*: Vec3
  facing*, animationTime*: float32
  walking*: bool

proc denLizardVisible*(structure: Building, visible: bool): bool =
  ## Keeps decorative inhabitants out of unfinished, ruined or unseen dens.
  visible and structure.kind == StablesBuilding and
    structure.state == BuildingComplete and structure.hp > 0

proc denLizardSample*(id: int32, seconds: float32): DenLizardSample =
  ## Gives each den a repeatable walk and rest cycle inside its clear floor.
  let
    seed = uint32(id) * 2654435761'u32
    radius = 0.25'f + float32(seed mod 51'u32) * 0.001'f
    direction = if (seed and 256'u32) == 0: 1'f else: -1'f
    start = float32((seed shr 9) mod 6283'u32) * 0.001'f
    walkDuration = 2'f * PI.float32 * radius / DenLizardWalkSpeed
    restDuration = 2.5'f + float32((seed shr 16) mod 250'u32) * 0.01'f
    duration = walkDuration + restDuration
    time = (max(seconds, 0) + float32(seed mod 1000'u32) * 0.01'f) mod duration
    walkTime = min(time, walkDuration)
    angle = start + direction * walkTime * DenLizardWalkSpeed / radius
  result.offset = vec3(0.40'f + radius * cos(angle), 0,
    0.40'f + radius * sin(angle))
  result.facing = arctan2(-direction * sin(angle), direction * cos(angle))
  result.walking = time < walkDuration
  result.animationTime =
    if result.walking: walkTime
    else: time - walkDuration

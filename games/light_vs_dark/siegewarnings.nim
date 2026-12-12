## Ground warnings for launched catapult stones.
import
  std/math,
  chroma, vmath,
  polyworld/shapes,
  rendervisibility, siegesplashes, sim

proc catapultWarningVisible*(world: World, viewMode: int32, shot: Projectile,
    flyingAt: Vec2, frameAlpha: float32): bool =
  let age = (world.tick - shot.launchTick).float32 + frameAlpha
  if shot.kind != SiegeStone or age < 0 or age >= (shot.impactTick - shot.launchTick).float32:
    return false
  let
    viewer = if viewMode == shot.owner + 1: 0'i32 else: viewMode
    tile = shot.catapultSplashTile()
  world.renderTileVisible(viewer, tile.x, tile.y) and
    world.renderTileVisible(viewer, floor(flyingAt.x).int32, floor(flyingAt.y).int32)

proc addCatapultWarning*(shapes: var ShapeRenderer, world: World, viewMode: int32,
    shot: Projectile, flyingAt: Vec2, frameAlpha: float32) =
  if not world.catapultWarningVisible(viewMode, shot, flyingAt, frameAlpha): return
  let
    center = shot.catapultBlastCenter()
    view = world.blastView(viewMode, shot.owner, center)
    phase = ((world.tick - shot.launchTick).float32 + frameAlpha) /
      (shot.impactTick - shot.launchTick).float32
    fill = rgbx(190, 0, 69, uint8(35 + 17 * phase))
    rim = rgbx(215, 0, 77, uint8(130 + 25 * phase))
    pip = rgbx(232, 72, 91, 185)
    origin = catapultImpactPoint(shot, view.half)
  var
    pipEdge = catapultRingGround(center + CircleDirections[^1] * 0.05'f, view.half)
    outer = catapultRingGround(center + CircleDirections[^1] * CatapultRingRadius, view.half)
    inner = catapultRingGround(center + CircleDirections[^1] * (CatapultRingRadius * 0.84'f), view.half)
  for dir in CircleDirections:
    let
      nextPip = catapultRingGround(center + dir * 0.05'f, view.half)
      nextOuter = catapultRingGround(center + dir * CatapultRingRadius, view.half)
      nextInner = catapultRingGround(center + dir * (CatapultRingRadius * 0.84'f), view.half)
    shapes.addBlastTriangle(view, [origin, pipEdge, nextPip], [pip, pip, pip], grounded = true)
    shapes.addBlastTriangle(view, [pipEdge, inner, nextInner], [fill, fill, fill], grounded = true)
    shapes.addBlastTriangle(view, [pipEdge, nextInner, nextPip], [fill, fill, fill], grounded = true)
    shapes.addBlastTriangle(view, [inner, outer, nextOuter], [rim, rim, rim], grounded = true)
    shapes.addBlastTriangle(view, [inner, nextOuter, nextInner], [rim, rim, rim], grounded = true)
    pipEdge = nextPip
    inner = nextInner
    outer = nextOuter

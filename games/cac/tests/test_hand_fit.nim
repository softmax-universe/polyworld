## The hand fans only as wide as fits on screen, clear of END TURN in the
## bottom right corner and MENU in the bottom left. On a narrow screen (an
## iPad held upright) a full hand ran off both sides and under END TURN,
## which took the taps meant for the last card.
import std/[math, unittest]
import vmath
import ../scene/[table, towerarena]

const
  Button = vec2(0.79, 0.8)  ## About where END TURN starts on an iPad.
  Margin = 0.01'f32

proc towerCamera(aspect: float32): Mat4 =
  ## The Tower Arena camera, from the first seat.
  let camera = DefaultTowerArenaView.camera
  perspective(42'f32, aspect, 0.1'f32, 100'f32) *
    lookAt(camera.seatEye(1), camera.seatTarget(1), vec3(0, 1, 0))

proc towerHand(count: int): proc(fit: float32): seq[CardPose] =
  result = proc(fit: float32): seq[CardPose] =
    var view = DefaultTowerArenaView
    view.handFit = fit
    view.handPoses(0, count, 0)

suite "the hand fits on screen, clear of END TURN":
  test "a wide screen keeps the full fan":
    check fitHand(towerCamera(16 / 9), Margin, Button, towerHand(6)) == 1

  test "an upright iPad narrows a full hand until it fits":
    let
      camera = towerCamera(1024 / 1366)
      fit = fitHand(camera, Margin, Button, towerHand(8))
    check fit > 0.2 and fit < 1
    check towerHand(8)(fit).handClear(camera, Margin, Button)
    check not towerHand(8)(fit * 1.1).handClear(camera, Margin, Button)

  test "the MENU button in the bottom left keeps it clear too":
    const Menu = vec2(0.16, 0.94)  ## Where MENU ends, upright on an iPad.
    let
      camera = towerCamera(1024 / 1366)
      both = fitHand(camera, Margin, Button, towerHand(10), Menu)
    check both > 0 and both <= fitHand(camera, Margin, Button, towerHand(10))
    check towerHand(10)(both).handClear(camera, Margin, Button, Menu)
    check not towerHand(10)(both * 1.1).handClear(camera, Margin, Button,
      Menu)

  test "a button over the whole screen leaves no room":
    check fitHand(towerCamera(16 / 9), Margin, vec2(0), towerHand(6)) == 0

  test "a tilted card's edge across the button's corner is caught":
    # From above, the screen's centre is the card's centre, and a quarter
    # turn's half tips no corner into the button's corner, only an edge.
    let above = ortho(-5'f32, 5, -5, 5, 0.1, 10) *
      lookAt(vec3(0, 5, 0), vec3(0, 0, 0), vec3(0, 0, -1))
    var edgeOnly = false
    for yaw in [PI.float32 / 4, -PI.float32 / 4]:
      let card = CardPose(position: vec3(0, 0, 0), yaw: yaw)
      var cornerIn = false
      for corner in card.cardCorners:
        let point = corner.screenShare(above)
        cornerIn = cornerIn or (point.x > 0.5 and point.y > 0.5)
      if not cornerIn:
        edgeOnly = true
        check not [card].handClear(above, Margin, vec2(0.5, 0.5))
    check edgeOnly

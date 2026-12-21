## Rook, the valley courier. Each part has a 16-cube work space, front
## toward -Z. Pack the sixteen XY slices side by side for texelFetch.
type
  Part* = enum Coat, Head, Arm, Leg, Ribbon
  Voxel* = array[4, uint8]

const AtlasWidth* = 16 * 16

proc traveler*(): seq[Voxel] =
  var
    voxels = newSeq[Voxel](AtlasWidth * 16 * (ord(high(Part)) + 1))
    part = Coat
  proc box(x, y, z, w, h, d, color: int) =
    let c = [uint8(color shr 16), uint8(color shr 8 and 255),
             uint8(color and 255), if color == 0: 0'u8 else: 255'u8]
    for k in z ..< z + d:
      for j in y ..< y + h:
        for i in x ..< x + w:
          doAssert i in -8..7 and j in 0..15 and k in -8..7
          voxels[(ord(part) * 16 + j) * AtlasWidth + (k + 8) * 16 + i + 8] = c

  const
    navy = 0x202242
    ink = 0x311931
    boot = 0x64303a
    hide = 0xa74d29
    leather = 0xe18436
    gold = 0xffca46
    ivory = 0xffedbb
    teal = 0x048ca1
    lagoon = 0x13d5c6
    sea = 0x075072
    red = 0xe52239
    vermilion = 0xff472c
    skin = 0xffbf85
    copper = 0xc24924
    auburn = 0x782538
    flame = 0xf87629

  # Split tunic, belt, shoulder straps and scarf.
  box(-3,0,-2, 6,7,4, teal)
  box(-3,0,-2, 6,1,4, sea)
  box(-1,0,-2, 2,6,1, navy)
  box(-3,2,-2, 6,1,4, boot)
  box(-1,2,-3, 2,1,1, gold)
  for x in [-3,2]:
    box(x,3,-3, 1,4,1, hide)
    box(x,4,-3, 1,1,1, gold)
  box(-4,6,-3, 8,2,6, red)
  box(-3,7,-4, 6,1,1, vermilion)
  box(-2,5,-3, 4,1,1, red)
  box(-1,4,-3, 2,1,1, vermilion)
  box(-5,6,1, 2,2,3, vermilion)

  # Satchel with a brass clasp and a strapped canvas roll.
  box(-3,0,2, 6,6,3, boot)
  box(-3,1,3, 6,4,3, hide)
  box(-3,3,5, 6,2,2, leather)
  box(-2,0,5, 4,1,1, boot)
  box(-1,2,6, 2,2,1, boot)
  box(-1,4,6, 2,1,1, hide)
  box(-1,2,7, 2,1,1, gold)
  box(-4,5,3, 8,2,3, ivory)
  box(-4,5,4, 8,1,1, leather)
  for x in [-3,2]:
    box(x,5,3, 1,2,3, hide)
    box(x,5,5, 1,1,1, gold)

  part = Head
  box(-5,0,-4, 10,8,8, skin)
  box(-4,0,-4, 8,1,1, 0xffa475)
  for x in [-3,2]:
    box(x,2,-4, 1,2,1, ink)
    box(x,2,-4, 1,1,1, 0x173a68)
    box(x,4,-4, 1,1,1, 0xeb895c)
  box(-1,1,-4, 2,1,1, 0x9b353c)
  for x in [-5,3]:
    box(x,1,-4, 2,1,1, 0xff7962)
  for x in [-6,5]:
    box(x,1,-1, 1,3,2, 0xff9963)
    box(x,2,-1, 1,1,2, skin)
    box(x,0,-1, 1,1,1, gold)

  # Swept copper locks over a turquoise headband. The tufts wrap all
  # the way round the head so the silhouette also reads from behind.
  box(-5,1,1, 10,7,4, auburn)
  box(-5,5,-4, 10,4,9, copper)
  for x in [-5,4]:
    box(x,2,-4, 1,4,4, auburn)
    box(x,3,-4, 1,3,2, copper)
    box(x,3,1, 1,3,3, copper)
  box(-4,2,4, 8,4,1, copper)
  box(-4,1,4, 2,2,1, auburn)
  box(1,0,3, 2,3,2, auburn)
  box(-1,1,4, 2,3,2, 0x9e3030)
  box(-5,5,-4, 10,1,9, lagoon)
  for x in [-6,5]:
    box(x,5,-3, 1,1,7, teal)
    box(x,6,-3, 1,2,6, copper)
  box(-5,5,5, 10,1,1, lagoon)
  box(-4,6,5, 8,2,1, copper)
  box(-3,6,5, 2,2,1, 0xec6124)
  box(2,6,5, 2,1,1, 0xe95622)
  box(-3,3,4, 2,1,1, 0xed602a)
  box(1,3,4, 2,2,1, 0xd85223)
  box(3,2,3, 2,2,2, 0x912d2b)
  box(-4,8,-3, 8,2,7, flame)
  box(-5,7,-2, 3,2,6, 0xe85b20)
  box(-3,8,-4, 5,2,3, 0xff913b)
  box(-5,6,-5, 4,2,2, copper)
  box(-4,7,-5, 4,2,2, flame)
  box(-1,5,-5, 2,3,2, copper)
  box(-1,6,-5, 1,2,1, flame)
  box(1,7,-5, 3,2,2, 0xe45a21)
  box(3,5,-5, 2,3,2, copper)
  box(-2,9,0, 4,2,3, 0xf76621)
  box(1,10,1, 3,1,2, flame)
  box(3,11,1, 2,1,1, 0xffaf36)
  # Feather and brooch.
  box(-6,5,-4, 1,2,2, gold)
  box(-6,7,-3, 1,2,2, ivory)
  box(-7,8,-2, 1,2,2, ivory)
  box(-7,10,-1, 1,1,2, gold)

  part = Arm
  box(-1,0,-1, 3,7,3, sea)
  box(-1,4,-1, 3,3,3, teal)
  box(-1,6,-1, 3,1,3, lagoon)
  box(-1,3,-1, 3,1,3, ivory)
  box(-1,0,-1, 3,3,3, boot)
  box(-1,2,-1, 3,1,3, leather)
  box(0,0,-2, 1,2,1, hide)

  part = Leg
  box(-1,0,-1, 3,7,3, navy)
  box(-1,0,-2, 3,3,4, boot)
  box(-1,0,-2, 3,1,4, ink)
  box(-1,2,-1, 3,1,3, hide)
  box(-1,3,-1, 3,1,3, leather)
  box(0,3,-1, 1,1,1, gold)

  part = Ribbon
  box(-5,5,2, 2,2,3, red)
  box(-6,4,4, 2,2,2, vermilion)
  box(-7,3,5, 2,2,2, red)
  box(-7,2,6, 2,2,2, red)
  box(-7,3,6, 2,1,1, gold)
  box(-8,1,6, 2,2,2, vermilion)
  result = voxels

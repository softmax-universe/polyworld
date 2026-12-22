# Moving machines, each modelled around its own origin.

proc machines() =
  let robot = newMesh("robot", cell = 4, moving = true)
  proc skin(s: Swatch): Mesh =
    robot.cell = s.int
    robot
  skin(Teal).lathe([vec2(0.001, 0.42), vec2(0.26, 0.44), vec2(0.36, 0.58), vec2(0.35, 0.8), vec2(0.27, 1.02), vec2(0.21, 1.2), vec2(0.14, 1.32), vec2(0.001, 1.36)], 24, 8, 0.05)
  skin(Copper).lathe([vec2(0.36, 0.56), vec2(0.375, 0.6), vec2(0.36, 0.64)], 24)
  skin(Leaf).tube([vec3(0, 1.34, 0), vec3(0.02, 1.48, 0), vec3(0.1, 1.56, 0.02)], [0.03'f32, 0.022, 0.028], 6)
  skin(Leaf).ball(vec3(0.17, 1.57, 0.03), vec3(0.1, 0.015, 0.05), 8)
  for s in [-1'f32, 1]:
    skin(Cream).ball(vec3(s * 0.1, 1.06, 0.235), vec3(0.065, 0.065, 0.035), 14)
    skin(Chocolate).ball(vec3(s * 0.1, 1.06, 0.262), vec3(0.034, 0.034, 0.015), 10)
    skin(Steel).ball(vec3(s * 0.34, 0.86, 0.02), vec3(0.09), 10)
  at(place(0, 0.62, -0.46)):
    skin(Bread).lathe([vec2(0.001, 0), vec2(0.2, 0), vec2(0.27, 0.3), vec2(0.285, 0.31), vec2(0.25, 0.3), vec2(0.23, 0.22), vec2(0.001, 0.2)], 18, 18, 0.05)
    for i in 0 .. 7:
      let a = i.float32 * 0.8
      skin([Tomato, Lemon, Pumpkin, Tomato][i mod 4]).ball(vec3(cos(a) * 0.13, 0.27 + 0.03 * (i mod 2).float32, sin(a) * 0.13), vec3(0.07), 10)
  let leg = newMesh("leg", cell = Steel.int, moving = true)
  leg.ball(vec3(0), vec3(0.07), 10)
  leg.tube([vec3(0), vec3(0.17, 0.05, 0), vec3(0.24, -0.12, 0), vec3(0.27, -0.44, 0)], [0.045'f32, 0.04, 0.045, 0.03], 8)
  leg.cell = Copper.int
  leg.ball(vec3(0.27, -0.45, 0), vec3(0.07, 0.035, 0.07), 10)
  let arm = newMesh("arm", cell = Steel.int, moving = true)
  arm.tube([vec3(0), vec3(0, -0.16, 0.16), vec3(0, -0.02, 0.4), vec3(0, 0.02, 0.5)], [0.05'f32, 0.04, 0.034, 0.03], 8)
  arm.cell = Copper.int
  for i in 0 .. 2:
    let a = i.float32 * 2.094
    arm.tube([vec3(0, 0.02, 0.5), vec3(cos(a) * 0.06, 0.02 + sin(a) * 0.06, 0.55), vec3(cos(a) * 0.03, 0.02 + sin(a) * 0.03, 0.63)], [0.014'f32, 0.013, 0.008], 6)
  # Seed-pod drone: a bulb, a glass nose and two leaf wings
  let pod = newMesh("pod", cell = Cream.int, moving = true)
  pod.ball(vec3(0), vec3(0.17, 0.15, 0.26), 18, 6, 0.06)
  pod.cell = Pumpkin.int
  pod.ball(vec3(0, -0.02, -0.17), vec3(0.13, 0.12, 0.14), 14)
  pod.cell = Teal.int
  pod.ball(vec3(0, 0.03, 0.21), vec3(0.075, 0.065, 0.06), 12)
  pod.cell = Steel.int
  for s in [-1'f32, 1]: pod.tube([vec3(s * 0.08, -0.12, 0), vec3(s * 0.13, -0.24, 0.02), vec3(s * 0.05, -0.33, 0.04)], [0.014'f32, 0.012, 0.01], 6)
  pod.cell = Tomato.int
  pod.ball(vec3(0, -0.36, 0.03), vec3(0.075), 10)
  let wing = newMesh("wing", cell = Leaf.int, moving = true)
  wing.ball(vec3(0.36, 0.02, 0), vec3(0.32, 0.012, 0.11), 14)
  # Kite: a fabric ring that lifts a turbine
  let kite = newMesh("kite", cell = 0, moving = true)
  const Gores = 20
  for i in 0 ..< Gores:
    kite.cell = if i mod 2 == 0: Pumpkin.int else: Cream.int
    var arc: seq[Vec3]
    for k in 0 .. 3:
      let a = (i.float32 + k.float32 / 3) / Gores.float32 * TAU.float32
      arc.add vec3(cos(a) * 5.2, sin(a) * 5.2, 0)
    at(scale(vec3(1, 1, 2.1))): kite.tube(arc, [0.82'f32], 14)
  kite.cell = Linen.int
  for s in [-1'f32, 1]: kite.box(vec3(s * 6.6, 0, -1.6), vec3(2.6, 0.12, 1.5))
  kite.box(vec3(0, 6.7, -1.6), vec3(0.12, 2.6, 1.5))
  kite.cell = Steel.int
  for i in 0 .. 5:
    let a = i.float32 * TAU.float32 / 6
    kite.beam(vec3(0), vec3(cos(a) * 4.6, sin(a) * 4.6, 0), 0.07)
  kite.cell = Copper.int
  kite.ball(vec3(0), vec3(0.6, 0.6, 0.95), 16)
  let rotor = newMesh("rotor", cell = Coral.int, moving = true)
  for i in 0 .. 3:
    at(rotateZ(i.float32 * PI.float32 / 2)):
      rotor.cell = Linen.int
      at(translate(vec3(0, 2.1, 0.8)) * rotateY(0.45'f32)): rotor.ball(vec3(0), vec3(0.38, 1.9, 0.07), 14)
      rotor.cell = Coral.int
      at(translate(vec3(0, 3.7, 0.8)) * rotateY(0.45'f32)): rotor.ball(vec3(0), vec3(0.3, 0.6, 0.08), 12)
  let tether = newMesh("tether", cell = Linen.int, moving = true)
  tether.tube([vec3(0), vec3(0, 0.5, 0), vec3(0, 1, 0)], [1'f32], 5)
  # Lanterns for the boughs. The cord hangs from the origin.
  for (name, a, b) in [("lanternA", Pumpkin, Lemon), ("lanternB", Teal, Cream), ("lanternC", Coral, Copper)]:
    let m = newMesh(name, cell = Bread.int, moving = true)
    m.beam(vec3(0), vec3(0, -1.1, 0), 0.014)
    m.cell = a.int
    m.lathe([vec2(0.05, -1.62), vec2(0.17, -1.56), vec2(0.2, -1.36), vec2(0.17, -1.16), vec2(0.05, -1.1)], 12, 12, 0.12)
    m.cell = b.int
    m.lathe([vec2(0.205, -1.4), vec2(0.215, -1.36), vec2(0.205, -1.32)], 12)
    m.tube([vec3(0, -1.6, 0), vec3(0.01, -1.72, 0), vec3(0, -1.85, 0)], [0.012'f32, 0.02, 0.006], 5)
  let lamp = newMesh("lamp", cell = Copper.int, moving = true)
  lamp.lathe([vec2(0.3, 0), vec2(0.31, 0.02), vec2(0.2, 0.1), vec2(0.06, 0.15), vec2(0.001, 0.16)], 20)
  lamp.lathe([vec2(0.001, 0.13), vec2(0.18, 0.07), vec2(0.29, 0.0)], 20)
  let bulb = newMesh("bulb", cell = Lamp.int, moving = true)
  bulb.ball(vec3(0, 0.02, 0), vec3(0.085), 12)

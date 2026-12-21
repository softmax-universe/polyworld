## The checked-in interface must agree with the shader modules. A body edit
## or declaration reorder needs no regeneration.
import std/strutils
import vmath
import polyworld/backends/opengl/niftyprograms
import ../tools/generate_nifty_uniforms

static:
  var water: OceanWaterPass
  var station: StationWaterPass
  var sky: StationSkyPass
  doAssert compiles(block: water.uniforms.time = 1'f32)
  doAssert compiles(block: water.uniforms.sun = vec3(1, 2, 3))
  doAssert compiles(block: station.uniforms.steps = default(array[6, Vec3]))
  doAssert not compiles(block: station.uniforms.steps = default(array[5, Vec3]))
  doAssert not compiles(block: water.uniforms.time = vec3(1, 2, 3))
  doAssert not compiles(block: water.uniforms.tim = 1'f32)
  doAssert not compiles(block: sky.uniforms.vp = mat4())
  doAssert not compiles(block: water.uniforms.sun = true)

doAssert readFile(output).replace("\r\n", "\n") == bindings(),
  "Run nim r tools/generate_nifty_uniforms.nim to refresh the checked-in bindings."
echo "Nifty uniform setter types and generated interfaces passed"

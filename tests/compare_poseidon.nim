## Compare corresponding pixels from Chrome WebGPU and the Nifty VM.
import std/[os, strformat]
import pixie

const dest = "tmp/livetest"
var report = """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Poseidon · Render comparison</title>
<style>
body{background:#07131e;color:#f4f9ff;font:16px/1.5 system-ui;width:94%;margin:4vh auto;max-width:1600px}
h1,h2{margin:0}h2{margin-top:2em}a{color:#8be5ff}
p{margin:.4em 0 1em;color:#b5d3e4}
figure{position:relative;margin:0;--split:50%}img{display:block;width:100%}
.web{position:absolute;inset:0;clip-path:inset(0 calc(100% - var(--split)) 0 0)}
figure:after{content:"";position:absolute;top:0;bottom:0;left:var(--split);width:2px;background:white;pointer-events:none}
input{margin:0;position:absolute;inset:0;width:100%;height:100%;opacity:0;cursor:ew-resize}
figure:focus-within{outline:2px solid #8be5ff}footer{display:flex;justify-content:space-between;padding-top:.5em}
</style>
<h1>Poseidon</h1><p>Drag across any view to reveal Chrome on the left and Polyworld on the right.
All views use 40 ms steps at 1600 × 900. Surface views are at 8 seconds, the dive at 4 seconds.</p>
"""
for (name,title) in [("swell","Midday · Open ocean"),("sun","Golden hour · Sun glitter"),
    ("deck","Golden hour · Tropical water"),("aerial","Midday · Aerial"),("under","Below the surface")]:
  let reference = readImage(dest / ("chrome-" & name & ".png"))
  let native = readImage(dest / (name & ".png"))
  for img in [reference,native]: doAssert img.width==1600 and img.height==900
  var total, matches: int64
  let diff = newImage(native.width,native.height)
  for i,p in native.data:
    let q = reference.data[i]
    let r = abs(p.r.int-q.r.int)
    let g = abs(p.g.int-q.g.int)
    let b = abs(p.b.int-q.b.int)
    total += r+g+b
    if max(max(r,g),b)<=10: inc matches
    diff.data[i] = rgbx(min(255,r*3).uint8,min(255,g*3).uint8,min(255,b*3).uint8,255)
  let mean = total.float/(3*native.data.len).float
  let within = matches.float*100/native.data.len.float
  echo &"{name}   mean absolute RGB error {mean:.3f}/255   within 10 per channel {within:.2f}%"
  diff.writeFile(dest / ("delta-" & name & ".png"))
  report.add &"""<h2>{title}</h2>
  <p>Mean absolute RGB error <b>{mean:.2f}/255</b> · {within:.2f}% within 10 per channel · <a href="delta-{name}.png">Difference ×3</a></p>
  <figure><img src="{name}.png" alt="Native {name}"><img class="web" src="chrome-{name}.png" alt="Original {name}">
  <input aria-label="Reveal original {name}" type="range" step=".1" oninput="this.parentElement.style.setProperty('--split',this.value+'%')"></figure>
  <footer><a href="chrome-{name}.png">Chrome WebGPU</a><a href="{name}.png">Polyworld OpenGL</a></footer>
  """
writeFile(dest / "comparison.html",report & "</html>")

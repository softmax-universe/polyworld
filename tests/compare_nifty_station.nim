## Compare the browser and OpenGL captures without scaling or registration.
## Inputs and diagnostic images stay in tmp/livetest.
import std/[json, math, os, strformat]
import pixie

const root = "tmp/livetest"

proc compare(year, scene, title: string): string =
  let
    reference = parseFile(root / ("browser" & year & ".json"))
    camera = parseFile(root / (scene & ".json"))
    source = readImage(root / ("browser" & year & ".png"))
    native = readImage(root / (scene & ".png"))
    w = source.width
    h = source.height
    n = w*h
    heat = newImage(w, h)
  doAssert w == native.width and h == native.height
  doAssert reference["size"] == camera["size"] and camera["size"] == %*[w,h]
  doAssert abs(reference["elapsed"].getFloat - camera["elapsed"].getFloat) < 1e-6
  doAssert abs(reference["fov"].getFloat - camera["fov"].getFloat) < 1e-5
  var matrixError: float
  for i in 0..<16:
    matrixError = max(matrixError, abs(reference["view"][i].getFloat - camera["view"][i].getFloat))
  echo &"{year} maximum view matrix difference {matrixError:.8f}"
  doAssert matrixError < 1e-5, "Reference and native cameras differ"
  var
    sum, squared, error: int64
    within10: int
    channels: array[3, int64]
    histogram: array[256, int]
  for i, a in source.data:
    let b = native.data[i]
    let d = [b.r.int-a.r.int, b.g.int-a.g.int, b.b.int-a.b.int]
    var largest = 0
    for ch, v in d:
      channels[ch] += v
      sum += abs(v)
      squared += v*v
      largest = max(largest, abs(v))
    inc histogram[largest]
    if largest <= 10: inc within10
    heat.data[i] = rgbx(min(255, abs(d[0])*3).uint8,
      min(255, abs(d[1])*3).uint8, min(255, abs(d[2])*3).uint8, 255)
  heat.writeFile(root / ("difference" & year & ".png"))
  let mae = sum.float/(3*n).float
  let rms = sqrt(squared.float/(3*n).float)
  let psnr = if rms == 0: Inf else: 20*log10(255/rms)
  echo &"{year} {scene} {w}x{h} MAE {mae:.3f} RMSE {rms:.3f} PSNR {psnr:.2f} dB"
  echo &"RGB bias {channels[0].float/n.float:.2f}, {channels[1].float/n.float:.2f}, {channels[2].float/n.float:.2f}"
  echo &"{within10.float*100/n.float:.2f}% of pixels within 10 in all channels"
  for i, freq in histogram:
    error += freq
    if error*2 >= n:
      echo "Median maximum channel error ", i
      break
  result = &"""
    <section>
      <h2>{title}</h2>
      <p>{camera["elapsed"].getFloat:.3f} s · Mean absolute RGB error <b>{mae:.2f} / 255</b> ·
         <b>{within10.float*100/n.float:.2f}%</b> of pixels within 10 on every channel ·
         <a href="difference{year}.png">Difference ×3</a></p>
      <div class="pair">
        <img src="{scene}.png" alt="Nim OpenGL, {year}">
        <img class="web" src="browser{year}.png" alt="Chrome WebGPU, {year}">
        <input type="range" aria-label="Reveal Chrome frame for {year}" min="0" max="100" value="50" step="0.1"
          oninput="this.parentElement.style.setProperty('--split',this.value+'%')">
      </div>
      <footer><a href="browser{year}.png">Chrome · WebGPU</a><a href="{scene}.png">Nim · OpenGL</a></footer>
    </section>
  """

const header = """<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kōenji Station comparison</title>
<style>
  body{background:#101513;color:#f4f5e9;font:16px/1.5 system-ui;margin:4vh auto;max-width:1600px;width:94%}
  h1,h2{margin:0}p{margin:.35em 0 1em;color:#becbc6}a{color:#b4e5c7}
  section{margin:2.5em 0}footer{display:flex;justify-content:space-between;padding-top:.5em}
  .pair{position:relative;--split:50%}img{display:block;width:100%}
  .web{position:absolute;inset:0;clip-path:inset(0 calc(100% - var(--split)) 0 0)}
  .pair:after{content:"";position:absolute;inset:0 auto 0 var(--split);width:2px;background:#fff;pointer-events:none}
  input{position:absolute;inset:0;margin:0;width:100%;height:100%;cursor:ew-resize;opacity:0}
  .pair:focus-within{outline:2px solid #b4e5c7}
</style>
<h1>Kōenji Station</h1>
<p>Drag across each frame to compare Chrome on the left with Nim on the right.
Both cameras start at the same spot. 1600 × 900 · 61° vertical field of view.</p>
"""
let sunset = compare("2026", "sunset", "2026 · Sunset")
let summer = compare("2126", "summer", "2126 · Flooded platform")
let wave = compare("wave", "wave", "Time crossing")
let night = compare("eclipse", "night", "Eclipse")
let sky = compare("sky", "sky", "Eclipse · Sky")
writeFile(root / "comparison.html", header & wave & night & sky & sunset & summer & "</html>")

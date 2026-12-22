## Bake Great Circle's world from Natural Earth (public domain).
## Writes atlas.png (coast distance, blocs, city lights), lines.png (map
## vectors) and places.nifty (cities, forces and bases of 2026).
import std/[algorithm, json, math, os, osproc, sets, strformat, strutils, tables]
import pixie/fileformats/png

const
  root = currentSourcePath.parentDir / "game"
  cache = "tmp/naturalearth"
  source = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/"
  Wide = 2048
  Tall = 1024
  Reach = 4.0       # Degrees covered by the coast distance channel.
  PerRow = 512      # Line segments per row, three texels each.
  MaxLines = 24576
  Neutral = 0
  West = 1
  East = 2
  # NATO and the Pacific allies face Russia, Belarus and China.
  Allied = toHashSet(["USA", "CAN", "GRL", "ISL", "GBR", "FRA", "ESP", "PRT", "BEL", "NLD",
    "LUX", "DEU", "ITA", "NOR", "DNK", "GRC", "TUR", "POL", "CZE", "SVK", "HUN", "ROU",
    "BGR", "LTU", "LVA", "EST", "SVN", "HRV", "ALB", "MNE", "MKD", "FIN", "SWE", "JPN",
    "KOR", "AUS", "NZL"])
  Eastern = toHashSet(["RUS", "BLR", "CHN", "HKG", "MAC"])
  Names = {"Washington, D.C.": "Washington", "Ft. Worth": "Fort Worth",
    "Naberezhnyye Chelny": "Nab. Chelny", "Rostov": "Rostov-on-Don"}.toTable

type
  Pt = tuple[lon, lat: float]
  Ring = seq[Pt]
  Line = object
    a, b: Pt
    bloc, kind: int
  Country = object
    code: string
    parts: seq[seq[Ring]]

proc load(name: string): JsonNode =
  let path = cache / name & ".geojson"
  if not fileExists(path):
    createDir(cache)
    if execCmd("curl -sSfL -o " & path & " " & source & name & ".geojson") != 0:
      quit("Could not download " & name)
  parseFile(path)["features"]

proc ring(n: JsonNode): Ring =
  for p in n: result.add (p[0].getFloat, p[1].getFloat)

proc paths(geometry: JsonNode): seq[Ring] =
  ## Every line or ring in a feature, whatever its nesting.
  let c = geometry["coordinates"]
  case geometry["type"].getStr
  of "LineString": result.add ring(c)
  of "MultiLineString", "Polygon":
    for r in c: result.add ring(r)
  of "MultiPolygon":
    for p in c:
      for r in p: result.add ring(r)

func bloc(code: string, p: Pt): int =
  # Natural Earth draws Crimea by control. Keep it with neutral Ukraine.
  if code == "RUS" and p.lon > 32.3 and p.lon < 36.62 and p.lat > 44.2 and p.lat < 46.2: return Neutral
  if code in Allied: return West
  if code in Eastern: return East
  Neutral

proc span(p: Pt): float = max(0.05, cos(degToRad(p.lat)))

# Country polygons, filled per scanline into an ownership map.
var
  countries: seq[Country]
  owner = newSeq[int16](Wide*Tall)
for f in load("ne_50m_admin_0_countries"):
  var c = Country(code: f["properties"]["ADM0_A3"].getStr)
  let g = f["geometry"]
  if g["type"].getStr == "Polygon": c.parts.add paths(g)
  else:
    for p in g["coordinates"]:
      var rings: seq[Ring]
      for r in p: rings.add ring(r)
      c.parts.add rings
  countries.add c

func center(x, y: int): Pt = ((x.float+0.5)*360/Wide-180, 90-(y.float+0.5)*180/Tall)
for index, c in countries:
  for part in c.parts:
    for y in 0..<Tall:
      let lat = center(0,y).lat
      var cuts: seq[float]
      for r in part:
        for i in 0..<r.high:
          let (a, b) = (r[i], r[i+1])
          if (a.lat > lat) != (b.lat > lat):
            cuts.add (b.lon-a.lon)*(lat-a.lat)/(b.lat-a.lat)+a.lon
      cuts.sort()
      for i in countup(0,cuts.len-2,2):
        for x in max(0,ceil((cuts[i]+180)*Wide/360-0.5).int)..min(Wide-1,floor((cuts[i+1]+180)*Wide/360-0.5).int):
          owner[y*Wide+x] = int16(index+1)

# Large lakes read as water, with their own shore.
var lakes: seq[Ring]
for f in load("ne_50m_lakes"):
  if f["properties"]["scalerank"].getInt > 1: continue
  let rings = paths(f["geometry"])
  lakes.add rings
  for y in 0..<Tall:
    for r in rings[0..0]:
      var cuts: seq[float]
      let lat = center(0,y).lat
      for i in 0..<r.high:
        let (a, b) = (r[i], r[i+1])
        if (a.lat > lat) != (b.lat > lat):
          cuts.add (b.lon-a.lon)*(lat-a.lat)/(b.lat-a.lat)+a.lon
      cuts.sort()
      for i in countup(0,cuts.len-2,2):
        for x in max(0,ceil((cuts[i]+180)*Wide/360-0.5).int)..min(Wide-1,floor((cuts[i+1]+180)*Wide/360-0.5).int):
          owner[y*Wide+x] = 0

proc codeAt(p: Pt): string =
  let
    x = (floor((p.lon+180)*Wide/360).int+Wide) mod Wide
    y = clamp(floor((90-p.lat)*Tall/180).int,0,Tall-1)
    k = owner[y*Wide+x]
  if k > 0: countries[k-1].code else: ""

proc near(p: Pt): int =
  ## The bloc owning the closest land around a shoreline point.
  for r in 0..5:
    for i in 0..<12:
      let t = TAU*i.float/12
      let q: Pt = (p.lon+cos(t)*r.float*0.15/p.span, p.lat+sin(t)*r.float*0.15)
      let c = codeAt(q)
      if c.len > 0: return bloc(c,p)
  Neutral

func slack(p, a, b: Pt): float =
  let
    k = max(0.05, cos(degToRad(p.lat)))
    dx = (b.lon-a.lon)*k
    dy = b.lat-a.lat
    px = (p.lon-a.lon)*k
    py = p.lat-a.lat
    t = clamp((px*dx+py*dy)/max(1e-12,dx*dx+dy*dy),0,1)
  hypot(px-dx*t,py-dy*t)

proc simplify(r: Ring, limit: float): Ring =
  var
    keep = newSeq[bool](r.len)
    work = @[(0,r.high)]
  keep[0] = true
  keep[r.high] = true
  while work.len > 0:
    let (a, b) = work.pop()
    var
      best = limit
      at = -1
    for i in a+1..<b:
      # Rings start and end on the same point.
      let d = if r[a] == r[b]: hypot((r[i].lon-r[a].lon)*r[i].span,r[i].lat-r[a].lat) else: slack(r[i],r[a],r[b])
      if d > best:
        best = d
        at = i
    if at > 0:
      keep[at] = true
      work.add (a,at)
      work.add (at,b)
  for i, p in r:
    if keep[i]: result.add p

var lines: seq[Line]
proc trace(r: Ring, kind: int, limit: float, pick: proc(m, a, b: Pt): int) =
  let s = simplify(r,limit)
  for i in 0..<s.high:
    let (a, b) = (s[i], s[i+1])
    # Natural Earth closes polygons along the map edge and the south pole.
    if abs(a.lon) > 179.95 and abs(b.lon) > 179.95: continue
    if a.lat < -89 or b.lat < -89 or abs(b.lon-a.lon) > 180: continue
    let n = max(1,ceil(hypot((b.lon-a.lon)*a.span,b.lat-a.lat)/3).int)
    for k in 0..<n:
      let
        u = k.float/n.float
        v = (k+1).float/n.float
        p: Pt = (a.lon+(b.lon-a.lon)*u, a.lat+(b.lat-a.lat)*u)
        q: Pt = (a.lon+(b.lon-a.lon)*v, a.lat+(b.lat-a.lat)*v)
        m: Pt = ((p.lon+q.lon)/2, (p.lat+q.lat)/2)
      let owner = pick(m,a,b)
      if owner >= 0: lines.add Line(a: p, b: q, bloc: owner, kind: kind)

proc extent(r: Ring): float =
  var lo = r[0]
  var hi = r[0]
  for p in r:
    lo = (min(lo.lon,p.lon), min(lo.lat,p.lat))
    hi = (max(hi.lon,p.lon), max(hi.lat,p.lat))
  hypot((hi.lon-lo.lon)*r[0].span,hi.lat-lo.lat)

let shore = proc(m, a, b: Pt): int = near(m)
for f in load("ne_50m_coastline"):
  for r in paths(f["geometry"]):
    if r.extent > 0.45: trace(r,0,0.055,shore)
for r in lakes: trace(r,0,0.07,shore)
let coasts = lines.len

let border = proc(m, a, b: Pt): int =
  let
    dx = (b.lon-a.lon)*m.span
    dy = b.lat-a.lat
    k = 0.22/max(1e-9,hypot(dx,dy))
    p: Pt = (m.lon-dy*k/m.span, m.lat+dx*k)
    q: Pt = (m.lon+dy*k/m.span, m.lat-dx*k)
    u = codeAt(p)
    v = codeAt(q)
  let sides = [bloc(u,p), bloc(v,q)]
  if East in sides: East elif West in sides: West else: Neutral
for f in load("ne_50m_admin_0_boundary_lines_land"):
  for r in paths(f["geometry"]): trace(r,1,0.075,border)
doAssert lines.len <= MaxLines, $lines.len
echo coasts, " coast and ", lines.len-coasts, " border segments"

# Stamp the distance to each shoreline into the texels around it.
var
  gap = newSeq[float](Wide*Tall)
  tint = newSeq[int](Wide*Tall)
for i in 0..gap.high: gap[i] = Reach
for s in lines[0..<coasts]:
  let n = max(1,ceil(hypot((s.b.lon-s.a.lon)*s.a.span,s.b.lat-s.a.lat)/0.6).int)
  for k in 0..<n:
    let
      u = k.float/n.float
      v = (k+1).float/n.float
      a: Pt = (s.a.lon+(s.b.lon-s.a.lon)*u, s.a.lat+(s.b.lat-s.a.lat)*u)
      b: Pt = (s.a.lon+(s.b.lon-s.a.lon)*v, s.a.lat+(s.b.lat-s.a.lat)*v)
      y = floor((90-a.lat)*Tall/180).int
      rows = ceil(Reach*Tall/180).int+1
      cols = min(Wide div 2, ceil(Reach*Wide/360/a.span).int+1)
      x = floor((a.lon+180)*Wide/360).int
    for j in max(0,y-rows)..min(Tall-1,y+rows):
      for i in x-cols..x+cols:
        let at = j*Wide+(i+2*Wide) mod Wide
        let d = slack(center(i,j),a,b)
        if d < gap[at]:
          gap[at] = d
          tint[at] = s.bloc

var glow = newSeq[float](Wide*Tall)
let towns = load("ne_50m_populated_places")
for f in towns:
  let
    p = f["properties"]
    pop = p["POP_MAX"].getFloat
    lon = p["LONGITUDE"].getFloat
    lat = p["LATITUDE"].getFloat
    size = 0.16+0.13*pow(max(0.0,pop)/1e6,0.36)
    peak = min(1.4,0.35+0.4*pow(pop/1e6,0.4))
    x = floor((lon+180)*Wide/360).int
    y = floor((90-lat)*Tall/180).int
    k = max(0.05,cos(degToRad(lat)))
  for j in max(0,y-9)..min(Tall-1,y+9):
    for i in x-24..x+24:
      let c = center(i,j)
      let d = hypot((c.lon-lon)*k,c.lat-lat)/size
      glow[j*Wide+(i+Wide) mod Wide] += peak*exp(-d*d)

var pixels = newSeq[array[4,uint8]](Wide*Tall)
func byte8(f: float): uint8 = uint8(clamp(round(f*255),0,255))
for y in 0..<Tall:
  for x in 0..<Wide:
    let i = y*Wide+x
    let land = owner[i] > 0
    let b = if land: bloc(countries[owner[i]-1].code,center(x,y)) else: tint[i]
    pixels[i] = [byte8(0.5+(if land: 0.5 else: -0.5)*gap[i]/Reach), byte8(float(b == West)),
      byte8(float(b == East)), byte8(1-min(1.0,glow[i]))]
writeFile(root / "atlas.png",encodePng(Wide,Tall,4,pixels[0].addr,pixels.len*4))

var data: seq[array[4,uint8]]
proc pack(p: Pt) =
  let
    x = clamp(round((p.lon+180)/360*65535).int,0,65535)
    y = clamp(round((p.lat+90)/180*65535).int,0,65535)
  data.add [uint8(x shr 8),uint8(x and 255),uint8(y shr 8),uint8(y and 255)]
for s in lines:
  pack(s.a)
  pack(s.b)
  data.add [uint8(s.bloc*100),uint8(s.kind*100),0'u8,255'u8]
let rows = (lines.len+PerRow-1) div PerRow
while data.len < rows*PerRow*3: data.add [0'u8,0,0,255]
writeFile(root / "lines.png",encodePng(PerRow*3,rows,4,data[0].addr,data.len*4))

# Every missile and aircraft below flies as its own track. Counts follow
# the Federation of American Scientists' Nuclear Notebooks. See the README
# for sources and for the splits this file estimates.
const
  City = 0
  Silo = 1
  Boat = 2
  Base = 3
  Port = 4
  Field = 5
  Mobile = 6
type Place = object
  name, arm: string
  lat, lon: float
  side, kind, stock, people, reach: int
  loads: int    # Warheads on each missile or aircraft.
  points: int   # Separate aim points, such as silos in a missile field.
  spread: int   # Radius in kilometres.
  pace: int     # Seconds between launches.
var places: seq[Place]
proc force(side, kind: int, name, arm: string, lat, lon: float, stock, loads, reach: int,
           points = 1, spread = 12, pace = 20) =
  places.add Place(name: name, arm: arm, lat: lat, lon: lon, side: side, kind: kind, stock: stock,
    loads: loads, reach: reach, points: points, spread: spread, pace: pace)

# United States: 400 Minuteman III in 450 silos, 12 of 14 boats with 20
# Trident II each, and 60 bombers with a nuclear mission.
force West, Silo, "Malmstrom", "Minuteman III", 47.3, -110.2, 134, 1, 13000, 150, 130, 6
force West, Silo, "Minot field", "Minuteman III", 48.4, -101.9, 133, 1, 13000, 150, 95, 6
force West, Silo, "F. E. Warren", "Minuteman III", 41.2, -103.7, 133, 1, 13000, 150, 105, 6
force West, Boat, "Gulf of Alaska patrol", "Trident II", 49.5, -146.0, 60, 4, 11000, 1, 700, 6
force West, Boat, "West Pacific patrol", "Trident II", 32.0, 162.0, 40, 4, 11000, 1, 900, 9
force West, Boat, "North Atlantic patrol", "Trident II", 48.0, -36.0, 40, 4, 11000, 1, 700, 9
force West, Boat, "Norwegian Sea patrol", "Trident II", 67.0, 0.0, 40, 4, 11000, 1, 350, 9
force West, Port, "Bangor", "Trident II", 47.73, -122.71, 40, 4, 11000, 2, 3, 15
force West, Port, "Kings Bay", "Trident II", 30.8, -81.52, 20, 4, 11000, 2, 3, 15
force West, Field, "Minot", "B-52H", 48.42, -101.35, 22, 5, 14000, 1, 4, 30
force West, Field, "Barksdale", "B-52H", 32.5, -93.66, 20, 5, 14000, 1, 4, 30
force West, Field, "Whiteman", "B-2A", 38.73, -93.55, 18, 5, 14000, 1, 4, 30
# United Kingdom: one boat at sea and two able to follow, eight missiles each.
force West, Boat, "Rockall patrol", "Trident II (UK)", 57.5, -17.0, 8, 5, 11000, 1, 120, 20
force West, Port, "Faslane", "Trident II (UK)", 56.07, -4.82, 16, 5, 11000, 2, 3, 20
# France: 48 M51 for three boats, 40 land and 10 naval Rafales.
force West, Boat, "Biscay patrol", "M51", 46.0, -13.0, 16, 5, 9000, 1, 200, 15
force West, Port, "Ile Longue", "M51", 48.3, -4.51, 32, 5, 9000, 2, 3, 15
force West, Field, "Saint-Dizier", "Rafale", 48.64, 4.9, 40, 1, 3500, 1, 4, 20
force West, Field, "Landivisiau", "Rafale M", 48.53, -4.15, 10, 1, 3500, 1, 4, 20

# Russia: 324 ICBMs, 13 boats with 16 missiles each and about 60 bombers.
force East, Silo, "Dombarovsky", "SS-18", 51.1, 60.0, 18, 5, 14000, 18, 55, 15
force East, Silo, "Yasny", "SS-19 Avangard", 51.06, 59.7, 12, 1, 10000, 12, 30, 20
force East, Silo, "Uzhur", "SS-18", 55.2, 89.85, 22, 5, 14000, 28, 45, 15
force East, Silo, "Kozelsk", "SS-27 Yars", 53.86, 35.6, 24, 3, 11000, 30, 35, 15
force East, Silo, "Tatishchevo", "SS-27 Topol-M", 51.85, 45.45, 50, 1, 11000, 60, 50, 10
force East, Mobile, "Teykovo", "SS-27 mobile", 56.85, 40.4, 36, 2, 11000, 4, 60, 20
force East, Mobile, "Yoshkar-Ola", "SS-27 Yars mobile", 56.65, 48.3, 27, 3, 11000, 3, 60, 24
force East, Mobile, "Vypolzovo", "SS-27 Yars mobile", 57.82, 33.76, 18, 3, 11000, 2, 60, 30
force East, Mobile, "Nizhny Tagil", "SS-27 Yars mobile", 58.15, 60.53, 27, 3, 11000, 3, 60, 24
force East, Mobile, "Novosibirsk", "SS-27 Yars mobile", 55.32, 83.05, 27, 3, 11000, 3, 60, 24
force East, Mobile, "Barnaul", "SS-27 Yars mobile", 53.4, 84.3, 36, 3, 11000, 4, 60, 20
force East, Mobile, "Irkutsk", "SS-27 Yars mobile", 52.58, 104.35, 27, 3, 11000, 3, 60, 24
force East, Boat, "Barents Sea bastion", "Sineva and Bulava", 74.0, 40.0, 48, 3, 9500, 1, 350, 9
force East, Port, "Gadzhiyevo", "Sineva and Bulava", 69.26, 33.33, 80, 3, 9500, 5, 4, 10
force East, Boat, "Sea of Okhotsk bastion", "Bulava", 54.5, 149.5, 32, 3, 9300, 1, 300, 12
force East, Port, "Rybachiy", "Bulava", 52.92, 158.49, 48, 3, 9300, 3, 4, 12
force East, Field, "Ukrainka", "Tu-95MS and Tu-160", 51.17, 128.45, 48, 3, 13000, 1, 4, 20
force East, Field, "Engels", "Tu-95MS and Tu-160", 51.48, 46.2, 4, 3, 13000, 1, 4, 30
force East, Field, "Belaya", "Tu-95MS", 52.91, 103.57, 3, 3, 13000, 1, 4, 30
force East, Field, "Olenya", "Tu-95MS", 68.15, 33.45, 2, 3, 13000, 1, 4, 30
force East, Field, "Anadyr", "Tu-160", 64.73, 177.74, 3, 3, 13000, 1, 4, 30

# China: 475 ICBM launchers. Only about 100 of the 320 new silos count as
# loaded, but an attacker still has to aim at every one of them.
force East, Silo, "Yumen", "DF-31A", 40.15, 96.55, 37, 1, 11200, 120, 45, 15
force East, Silo, "Hami", "DF-31A", 42.28, 92.5, 35, 1, 11200, 110, 45, 15
force East, Silo, "Yulin", "DF-31A", 40.16, 108.11, 28, 1, 11200, 90, 40, 15
force East, Silo, "Jingzhou", "DF-5B", 26.58, 109.67, 6, 5, 13000, 6, 40, 45
force East, Silo, "Huitong", "DF-5A", 26.89, 109.74, 6, 1, 12000, 6, 40, 45
force East, Silo, "Lushi", "DF-5B", 34.52, 110.86, 6, 5, 13000, 6, 40, 45
for (name, lat, lon) in [("Yuxi",24.36,102.49), ("Nanyang",33.01,112.41)]:
  force East, Mobile, name, "DF-31A", lat, lon, 12, 1, 11200, 2, 40, 30
for (name, lat, lon) in [("Shaoyang",27.25,111.39), ("Hancheng",35.48,110.45), ("Datong",36.95,101.67),
    ("Tianshui",34.53,105.91), ("Xiangyang",31.94,112.12), ("Yibin",28.76,104.79), ("Leping",28.98,117.12)]:
  force East, Mobile, name, "DF-31AG", lat, lon, 12, 1, 11200, 2, 40, 30
force East, Mobile, "Chifeng", "DF-41", 42.26, 118.82, 10, 3, 12000, 2, 40, 30
force East, Mobile, "Hanzhong", "DF-41", 33.13, 106.94, 10, 3, 12000, 2, 40, 30
force East, Mobile, "Yinchuan", "DF-41", 38.59, 106.23, 8, 3, 12000, 2, 40, 30
for (name, lat, lon, n) in [("Qingyang",30.69,117.9,13), ("Jianshui",23.74,102.87,13), ("Qingyuan",23.68,113.18,13),
    ("Korla",41.69,86.17,12), ("Zhangye",38.86,100.44,12), ("Dengshahe",39.3,122.07,13),
    ("Changzhi",36.26,113.18,12), ("Xinyang",32.17,114.13,12)]:
  force East, Mobile, name, "DF-26", lat, lon, n, 1, 4000, 2, 40, 30
force East, Boat, "South China Sea patrol", "JL-3", 17.0, 113.5, 24, 1, 9000, 1, 250, 15
force East, Port, "Longpo", "JL-3", 18.22, 109.69, 48, 1, 9000, 4, 4, 12
force East, Field, "Neixiang", "H-6N", 33.05, 111.86, 20, 1, 6000, 1, 4, 20

for (name, lat, lon) in [("Cheyenne Mountain",38.74,-104.85), ("Offutt",41.12,-95.9),
    ("Raven Rock",39.73,-77.42), ("Vandenberg",34.74,-120.57), ("Fort Greely",63.95,-145.73),
    ("Fairchild",47.6,-117.65), ("Kirtland",35.04,-106.55), ("Norfolk",36.95,-76.3),
    ("San Diego Bay",32.68,-117.15), ("Pearl Harbor",21.35,-157.95), ("Clear",64.3,-149.2),
    ("Pituffik",76.55,-68.3), ("Fylingdales",54.36,-0.67), ("Lakenheath",52.41,0.56),
    ("Ramstein",49.44,7.6), ("Buchel",50.17,7.06), ("Kleine Brogel",51.17,5.47),
    ("Volkel",51.66,5.7), ("Aviano",46.03,12.6), ("Incirlik",37.0,35.43),
    ("Keflavik",63.98,-22.6), ("Redzikowo",54.48,17.1), ("Deveselu",44.08,24.42),
    ("Andersen",13.58,144.93), ("Yokosuka",35.29,139.67), ("Kadena",26.35,127.77),
    ("Osan",37.09,127.03), ("Pine Gap",-23.8,133.74)]:
  force West, Base, name, "Base or command site", lat, lon, 0, 0, 0
for (name, lat, lon) in [("Severomorsk",69.07,33.42), ("Severodvinsk",64.56,39.8),
    ("Plesetsk",62.93,40.57), ("Chekhov",55.15,37.5), ("Kosvinsky",59.52,59.06),
    ("Yamantau",54.25,58.1), ("Sarov",54.93,43.32), ("Pechora",65.2,57.3),
    ("Armavir",44.93,40.98), ("Mozdok",43.79,44.6), ("Shaykovka",54.23,34.37),
    ("Chkalovsk",54.77,20.4), ("Fokino",42.97,132.4), ("Tiksi",71.7,128.9),
    ("Vorkuta",67.49,63.99), ("Asipovichy",53.3,28.64), ("Western Hills",39.93,116.05),
    ("Baoji",34.2,107.3), ("Jiuquan",40.96,100.29), ("Xichang",28.25,102.03),
    ("Mianyang",31.5,104.7), ("Qingdao naval base",36.05,120.2), ("Ningbo naval base",29.95,121.75),
    ("Zhanjiang",21.2,110.42), ("Lop Nur",41.57,88.35)]:
  force East, Base, name, "Base or command site", lat, lon, 0, 0, 0

var crowd: array[4, seq[Place]]
for f in towns:
  let
    p = f["properties"]
    at: Pt = (p["LONGITUDE"].getFloat, p["LATITUDE"].getFloat)
    code = p["ADM0_A3"].getStr
    side = bloc(code,at)
    raw = p["NAMEASCII"].getStr
    people = int(p["POP_MAX"].getFloat/1000)
  if side == Neutral: continue
  # Keep separate lists so Russia is not crowded out by China's cities.
  let list = if side == West: 1 elif code in ["RUS","BLR"]: 2 else: 3
  crowd[list].add Place(name: Names.getOrDefault(raw,raw), arm: "thousand people", lat: at.lat, lon: at.lon,
    side: side, kind: City, people: people, points: 1+people div 1500, spread: 6+int(sqrt(people.float)/5), pace: 1)
proc apart(a, b: Place): float =
  let k = cos(degToRad(a.lat))
  hypot((a.lon-b.lon)*k,a.lat-b.lat)
for list, quota in [0,100,44,64]:
  crowd[list].sort(proc(a, b: Place): int = cmp(b.people,a.people))
  var kept: seq[Place]
  for c in crowd[list]:
    var free = true
    for k in kept:
      if apart(c,k) < 0.6: free = false
    if free and kept.len < quota: kept.add c
  places.add kept
  var total = 0
  for c in kept: total += c.people
  if quota > 0: echo kept.len, " cities, ", total div 1000, "M people"
for side in [West,East]:
  var missiles, aircraft, warheads = 0
  for p in places:
    if p.side == side:
      if p.kind == Field: aircraft += p.stock
      else: missiles += p.stock
      warheads += p.stock*p.loads
  echo (if side == West: "West: " else: "East: "), missiles, " missiles, ", aircraft, " aircraft, ", warheads, " warheads"

var code = "# Generated by atlas.nim. Positions are unit vectors in millionths.\n" &
  "const LineCount = " & $lines.len & "\nconst PlaceCount = " & $places.len & "\ntype Place = 0 .. " & $places.high & "\n" &
  "type Micro = -1000000 .. 1000000\nobject PlaceInfo =\n  name: int\n  x: Micro\n  y: Micro\n" &
  "  z: Micro\n  side: 0 .. 2\n  kind: 0 .. 6\n  stock: 0 .. 200\n  people: 0 .. 60000\n  reach: 0 .. 20000\n" &
  "  arm: int\n  loads: 0 .. 8\n  points: 0 .. 200\n  spread: 0 .. 1000\n  pace: 1 .. 100\n" &
  "var sites: array[PlaceCount, PlaceInfo]\n"
for i, p in places: code.add &"const N{i} = staticText(\"{p.name}\")\n"
for i, p in places: code.add &"const A{i} = staticText(\"{p.arm}\")\n"
# Fixed-width clock digits and casualty labels, drawn as plain text.
for i in 0..99: code.add &"const P{i} = staticText(\"{i:02}\")\n"
for i in 0..249: code.add &"const M{i} = staticText(\"{i div 10}.{i mod 10}M dead\")\n"
code.add "var pairs: array[100, int]\nvar tolls: array[250, int]\nproc fillPlaces() =\n"
for i, p in places:
  let
    c = cos(degToRad(p.lat))
    x = round(c*cos(degToRad(p.lon))*1e6).int
    y = round(sin(degToRad(p.lat))*1e6).int
    z = round(-c*sin(degToRad(p.lon))*1e6).int
  code.add &"  sites[{i}] = PlaceInfo(N{i},{x},{y},{z},{p.side},{p.kind},{p.stock},{p.people},{p.reach},A{i},{p.loads},{p.points},{p.spread},{p.pace})\n"
code.add "proc fillLabels() =\n"
for i in 0..99: code.add &"  pairs[{i}] = P{i}\n"
for i in 0..249: code.add &"  tolls[{i}] = M{i}\n"
writeFile(root / "places.nifty",code)
echo places.len, " places, ", lines.len, " segments in ", PerRow*3, " x ", rows

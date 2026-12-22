## Bake Great Circle's world from Natural Earth (public domain).
## Writes atlas.png (coast distance, blocs, city lights), lines.png (map
## vectors) and places.nifty (cities, launch sites and bases of 1983).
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
  West1983 = toHashSet(["USA", "CAN", "GRL", "ISL", "GBR", "IRL_", "FRA", "ESP", "PRT", "BEL",
    "NLD", "LUX", "DEU", "ITA", "NOR", "DNK", "GRC", "TUR", "JPN", "KOR", "AUS", "NZL"])
  Soviet = toHashSet(["RUS", "UKR", "BLR", "KAZ", "LTU", "LVA", "EST", "MDA", "GEO", "ARM",
    "AZE", "UZB", "TKM", "KGZ", "TJK", "KAB"])
  Pact = toHashSet(["POL", "CZE", "SVK", "HUN", "ROU", "BGR"])
  Yugoslavia = toHashSet(["SRB", "HRV", "SVN", "BIH", "MNE", "MKD", "KOS"])
  Names1983 = {"St. Petersburg": "Leningrad", "Nizhny Novgorod": "Gorky",
    "Yekaterinburg": "Sverdlovsk", "Samara": "Kuybyshev", "Dnipro": "Dnepropetrovsk",
    "Almaty": "Alma-Ata", "Bishkek": "Frunze", "Kharkiv": "Kharkov", "Tver": "Kalinin",
    "Chisinau": "Kishinev", "Rostov": "Rostov-on-Don", "Busan": "Pusan",
    "Washington, D.C.": "Washington", "Naberezhnyye Chelny": "Brezhnev"}.toTable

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

func inside(p: Pt, r: openArray[Pt]): bool =
  var j = r.high
  for i in 0..r.high:
    if (r[i].lat > p.lat) != (r[j].lat > p.lat) and
        p.lon < (r[j].lon-r[i].lon)*(p.lat-r[i].lat)/(r[j].lat-r[i].lat)+r[i].lon:
      result = not result
    j = i

# The inner German border, from Lübeck Bay to the Czech corner.
const Inner = [(10.9,53.96), (10.75,53.75), (10.6,53.38), (11.2,53.08), (11.6,52.98),
  (10.98,52.9), (10.76,52.82), (10.95,52.6), (11.05,52.2), (10.6,52.02), (10.6,51.6),
  (10.0,51.4), (9.95,51.27), (10.2,51.0), (9.95,50.65), (10.1,50.52), (10.6,50.35),
  (10.75,50.22), (11.2,50.28), (11.3,50.5), (11.9,50.4), (12.1,50.32)]
var ddr: Ring
for p in Inner: ddr.add p
for p in [(13.0,50.0), (15.6,50.5), (15.6,55.2), (11.4,55.2)]: ddr.add p

func bloc(code: string, p: Pt, ddr: Ring): int =
  if code == "DEU": return (if p.inside(ddr): East else: West)
  if code in West1983: return West
  if code in Soviet or code in Pact: return East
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
      if c.len > 0: return bloc(c,p,ddr)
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

proc group(code: string, p: Pt): string =
  if code in Soviet: "USSR"
  elif code in Yugoslavia: "YUG"
  elif code in ["CZE","SVK"]: "CSK"
  else: code
let border = proc(m, a, b: Pt): int =
  let
    dx = (b.lon-a.lon)*m.span
    dy = b.lat-a.lat
    k = 0.22/max(1e-9,hypot(dx,dy))
    p: Pt = (m.lon-dy*k/m.span, m.lat+dx*k)
    q: Pt = (m.lon+dy*k/m.span, m.lat-dx*k)
    u = codeAt(p)
    v = codeAt(q)
  if u.len > 0 and v.len > 0 and group(u,p) == group(v,q) and group(u,p) in ["USSR","YUG","CSK"]: return -1
  let sides = [bloc(u,p,ddr), bloc(v,q,ddr)]
  if East in sides: East elif West in sides: West else: Neutral
for f in load("ne_50m_admin_0_boundary_lines_land"):
  for r in paths(f["geometry"]): trace(r,1,0.075,border)
var inner: Ring
for p in Inner: inner.add p
trace(inner,1,0.01,proc(m, a, b: Pt): int = East)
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
    let b = if land: bloc(countries[owner[i]-1].code,center(x,y),ddr) else: tint[i]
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

# Places. Each track stands for a strike package rather than one warhead.
const
  City = 0
  Silo = 1
  Boat = 2
  Base = 3
type Place = object
  name: string
  lat, lon: float
  side, kind, stock, people, reach: int
var places: seq[Place]
proc site(side, kind: int, name: string, lat, lon: float, stock = 0, reach = 14000) =
  places.add Place(name: name, lat: lat, lon: lon, side: side, kind: kind, stock: stock, reach: reach)

site West, Silo, "Malmstrom", 47.5, -111.2, 22
site West, Silo, "Minot", 48.4, -101.3, 18
site West, Silo, "Grand Forks", 47.95, -97.4, 18
site West, Silo, "Ellsworth", 44.1, -103.1, 14
site West, Silo, "F. E. Warren", 41.1, -104.9, 20
site West, Silo, "Whiteman", 38.7, -93.5, 14
site West, Silo, "Davis-Monthan", 32.2, -110.9, 6
site West, Silo, "McConnell", 37.6, -97.3, 6
site West, Silo, "Little Rock", 34.9, -92.1, 6
site West, Silo, "Plateau d'Albion", 43.95, 5.5, 6, 4500
site West, Silo, "Mutlangen", 48.8, 9.8, 10, 2400
site West, Boat, "Norwegian Sea patrol", 68.0, 2.0, 18, 7400
site West, Boat, "North Atlantic patrol", 55.0, -28.0, 20, 7400
site West, Boat, "Mediterranean patrol", 35.3, 18.5, 14, 4600
site West, Boat, "North Pacific patrol", 46.0, 172.0, 20, 7400
site West, Boat, "Arabian Sea patrol", 17.0, 63.0, 12, 7400
site East, Silo, "Kozelsk", 54.0, 35.8, 14
site East, Silo, "Kostroma", 57.8, 41.0, 12
site East, Silo, "Tatishchevo", 51.7, 45.5, 18
site East, Silo, "Pervomaisk", 48.0, 30.8, 16
site East, Silo, "Khmelnitsky", 49.4, 27.0, 12
site East, Silo, "Yoshkar-Ola", 56.6, 47.9, 10
site East, Silo, "Dombarovsky", 51.0, 59.8, 18
site East, Silo, "Kartaly", 53.0, 60.6, 14
site East, Silo, "Derzhavinsk", 51.1, 66.3, 16
site East, Silo, "Zhangiz-Tobe", 49.2, 81.0, 16
site East, Silo, "Aleysk", 52.5, 82.8, 10
site East, Silo, "Uzhur", 55.3, 89.8, 18
site East, Silo, "Drovyanaya", 51.4, 113.0, 12
site East, Silo, "Svobodny", 51.7, 128.0, 12
site East, Silo, "Lida", 53.8, 25.3, 16, 4800
site East, Silo, "Kansk", 56.2, 95.7, 12, 4800
site East, Boat, "Barents Sea bastion", 73.5, 42.0, 20, 9000
site East, Boat, "Sea of Okhotsk bastion", 55.0, 149.0, 16, 9000
site East, Boat, "Greenland Sea patrol", 76.0, -4.0, 12, 7800
site East, Boat, "West Atlantic patrol", 33.5, -61.0, 14, 3000
site East, Boat, "East Pacific patrol", 38.0, -138.0, 12, 3000

for (name, lat, lon) in [("Cheyenne Mountain",38.74,-104.85), ("Offutt",41.12,-95.9),
    ("Barksdale",32.5,-93.66), ("Fairchild",47.6,-117.65), ("Loring",46.95,-67.9),
    ("Griffiss",43.23,-75.4), ("Castle",37.38,-120.57), ("Bangor",47.73,-122.7),
    ("Kings Bay",30.8,-81.55), ("Norfolk",36.95,-76.3), ("Pearl Harbor",21.35,-157.95),
    ("Clear",64.3,-149.2), ("Thule",76.55,-68.3), ("Fylingdales",54.36,-0.67),
    ("Holy Loch",55.98,-4.9), ("Ramstein",49.44,7.6), ("Keflavik",63.98,-22.6),
    ("Incirlik",37.0,35.43), ("Andersen",13.58,144.93), ("Yokosuka",35.29,139.67)]:
  site West, Base, name, lat, lon
for (name, lat, lon) in [("Severomorsk",69.07,33.42), ("Olenegorsk",68.15,33.45),
    ("Pechora",65.2,57.3), ("Engels",51.48,46.2), ("Chekhov",55.15,37.5),
    ("Baikonur",45.96,63.3), ("Plesetsk",62.93,40.57), ("Mozyr",52.05,29.2),
    ("Dolon",50.53,79.2), ("Belaya",52.91,103.57), ("Ukrainka",51.17,128.45),
    ("Rybachiy",52.92,158.49), ("Anadyr",64.73,177.74), ("Tiksi",71.7,128.9),
    ("Skrunda",56.7,21.95), ("Vorkuta",67.49,63.99)]:
  site East, Base, name, lat, lon

var crowd: array[3, seq[Place]]
for f in towns:
  let
    p = f["properties"]
    at: Pt = (p["LONGITUDE"].getFloat, p["LATITUDE"].getFloat)
    side = bloc(p["ADM0_A3"].getStr,at,ddr)
    raw = p["NAMEASCII"].getStr
  if side == Neutral: continue
  # Prefer the 1985 census estimate, with a modest rollback otherwise.
  let then = p["POP1985"].getFloat*1000
  let pop = if then > 0: then else: p["POP_MAX"].getFloat*0.8
  crowd[side].add Place(name: Names1983.getOrDefault(raw,raw), lat: at.lat, lon: at.lon,
    side: side, kind: City, people: int(pop/1000))
proc apart(a, b: Place): float =
  let k = cos(degToRad(a.lat))
  hypot((a.lon-b.lon)*k,a.lat-b.lat)
for side in [West,East]:
  crowd[side].sort(proc(a, b: Place): int = cmp(b.people,a.people))
  var kept: seq[Place]
  for c in crowd[side]:
    var free = true
    for k in kept:
      if apart(c,k) < 0.6: free = false
    if free and kept.len < 64: kept.add c
  places.add kept
  var total = 0
  for c in kept: total += c.people
  echo kept.len, " cities on side ", side, ", ", total div 1000, "M people"

var code = "# Generated by atlas.nim. Positions are unit vectors in millionths.\n" &
  "const PlaceCount = " & $places.len & "\ntype Place = 0 .. " & $places.high & "\n" &
  "type Micro = -1000000 .. 1000000\nobject PlaceInfo =\n  name: int\n  x: Micro\n  y: Micro\n" &
  "  z: Micro\n  side: 0 .. 2\n  kind: 0 .. 3\n  stock: 0 .. 40\n  people: 0 .. 60000\n  reach: 0 .. 20000\n" &
  "var sites: array[PlaceCount, PlaceInfo]\n"
for i, p in places: code.add &"const N{i} = staticText(\"{p.name}\")\n"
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
  code.add &"  sites[{i}] = PlaceInfo(N{i},{x},{y},{z},{p.side},{p.kind},{p.stock},{p.people},{p.reach})\n"
code.add "proc fillLabels() =\n"
for i in 0..99: code.add &"  pairs[{i}] = P{i}\n"
for i in 0..249: code.add &"  tolls[{i}] = M{i}\n"
writeFile(root / "places.nifty",code)
echo places.len, " places, ", lines.len, " segments in ", PerRow*3, " x ", rows

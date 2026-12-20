## Build the offline and hosted Atlas page from the same viewer sources.
## Run from the repository root after battle_catalog export.
import std/[os, strtabs, xmltree]

const
  here = currentSourcePath().parentDir
  art = "../polyworld_art"
  icons = [
    ("play", "M5.6 3.95Q5.6 2.2 7.2 3.1L21 11.12Q22.55 12 21 12.88L7.2 20.9Q5.6 21.8 5.6 20.05Z"),
    ("pause", "M7.5 3v18M16.5 3v18"),
    ("expand", "M9 4H4v5m11-5h5v5M4 15v5h5m11-5v5h-5"),
    ("close", "M5 5l14 14M5 19L19 5"),
    ("next", "m9 5 7 7-7 7"),
    ("back", "m15 5-7 7 7 7"),
    ("loop", "M4 10a8 8 0 1 1 2 7M4 4v6h6"),
    ("book", "M12 6C8 3 5 3 2 4v15c3-1 6-1 10 1 4-2 7-2 10-1V4c-3-1-6-1-10 2v14"),
    ("search", "m15.6 15.6 5.6 5.6"),
    ("link", "m10 9 4-4a4.2 4.2 0 1 1 6 6l-4 4M8 9l-4 4a4.2 4.2 0 1 0 6 6l4-4m-5 2 6-6"),
    ("sort", "M7 4v16m-4-4 4 4 4-4M17 20V4m-4 4 4-4 4 4"),
    ("arrow", "M3 12h17m-6-6 6 6-6 6"),
    ("network", "M12 2l3 3-3 3-3-3 3-3ZM5 15l3 3-3 3-3-3 3-3Zm14 0 3 3-3 3-3-3 3-3ZM10 7l-4 7m8-7 4 7M8 18h8"),
    ("data", "M4 4v16h17M9 15v-5m5 5V5m5 10v-3"),
    ("download", "M12 3v12m-5-5 5 5 5-5M3 16v4h18v-4"),
    ("target", ""),
    ("check", "m4 12 5 5L20 6"),
    ("hammer", "m12 6 5 5-3 3-5-5 3-3ZM16 10l-4 4L4 22l-2-2 9-9M10 8 8 6l4-4 9 5 1 3-4 4-2-2"),
    ("swords", "M3 3l4 1 13 15-1 1L4 7 3 3Zm11 17 6-6M20 20l1 1M14 8l3-4 4-1-1 4-4 4M8 13l-5 7 1 1 7-5m-7-2 6 6")
  ]

proc sprites(): XmlNode =
  result = <>svg(class="sprites", xmlns="http://www.w3.org/2000/svg", aria-hidden="true")
  for (name, shape) in icons:
    let symbol = <>symbol(id="i-" & name, viewBox="0 0 24 24")
    case name
    of "search": symbol.add <>circle(cx="10.4", cy="10.4", r="6.8")
    of "target":
      for radius in ["9", "5", "1"]:
        symbol.add <>circle(cx="12", cy="12", r=radius)
      result.add symbol
      continue
    else: discard
    let line = <>path(d=shape)
    case name
    of "play":
      line.attrs["fill"] = "currentColor"
      line.attrs["stroke"] = "none"
    of "pause":
      line.attrs["stroke-width"] = "5"
      line.attrs["stroke-linecap"] = "butt"
    of "check": line.attrs["stroke-width"] = "3.25"
    else: discard
    symbol.add line
    result.add symbol

proc icon(name: string): XmlNode =
  <>svg(aria-hidden="true", <>use(href="#i-" & name))

proc control(id, name, label: string): XmlNode =
  <>button(id=id, aria-label=label, title=label, icon(name))

proc tab(id, name, label: string): XmlNode =
  <>button(id=id, icon(name), newText(label & " "), <>span(newText("")))

proc navigation(): XmlNode =
  <>header(class="top",
    <>Div(class="wrap topin",
      <>a(href="./index.html", class="brand",
        <>img(src="assets/logo.png", alt="Light vs Dark"), <>i(newText("")),
        <>h1(newText("Balance Atlas"))),
      <>nav(id="sections", aria-label="Atlas sections",
        tab("battlesTab", "swords", "Battles"),
        <>button(id="countersTab", aria-pressed="false", icon("network"), newText("Counters")),
        tab("buildsTab", "hammer", "Build orders")),
      <>span(id="version", class="version", newText("")),
      <>button(id="help", class="outline", aria-label="How it works",
        icon("book"), newText("How it works"))))

proc player(): XmlNode =
  let speed = <>select(id="speed", aria-label="Playback speed")
  for rate in ["0.25", "0.5", "1", "1.5", "2"]:
    let choice = <>option(value=rate, newText(rate & "×"))
    if rate == "1": choice.attrs["selected"] = ""
    speed.add choice
  let play = control("center", "play", "Play battle")
  play.attrs["class"] = "center"
  <>Div(class="player", id="player",
    <>video(id="film", muted="", playsinline="", preload="none",
      aria-label="Recorded simulation", newText("")),
    <>Div(class="shade", newText("")),
    <>span(id="clipMark", class="flag", newText("")),
    <>Div(id="buildCue", hidden="", newText("")),
    <>Div(class="live", id="live", hidden="",
      <>span(id="liveA", newText("")), <>span(id="liveB", newText(""))),
    play, <>Div(class="end", id="end", hidden="", newText("")),
    <>Div(class="controls",
      <>input(Type="range", aria-label="Seek through the battle", id="seek", min="0", max="10000", value="0"),
      <>Div(class="bar",
        control("toggle", "play", "Play"), control("restart", "loop", "Restart battle"),
        <>span(id="time", newText("")), <>span(class="spacer", newText("")),
        <>span(id="speedNote", newText("")),
        <>label(class="speed", title="Playback speed relative to the clip",
          <>span(id="speedText", newText("1×")), speed),
        control("full", "expand", "Fullscreen"))))

proc details(): XmlNode =
  <>article(class="analysis",
    <>Div(class="line", <>span(class="eyebrow", id="context", newText("")),
      <>Div(class="arrows", control("prev", "back", "Previous matchup"),
        control("next", "next", "Next matchup"))),
    <>h2(id="title", newText("")), <>Div(id="goal", newText("")),
    <>p(id="brief", newText("")), <>Div(id="scores", newText("")),
    <>Div(id="steps", hidden="",
      <>Div(class="stephead", <>strong(newText("Build order")),
        <>label(<>input(Type="checkbox", id="showDone"), newText(" Show completions"))),
      <>Div(id="stepList", role="group", aria-label="Jump to a build step", newText(""))),
    <>button(id="moment", hidden="", title="Jump to this moment", newText("")),
    <>Div(class="links",
      <>button(id="details", icon("data"), newText("Trial breakdown"), icon("arrow")),
      control("share", "link", "Copy matchup link"),
      <>a(id="download", aria-label="Download video", title="Download video", icon("download"))))

proc menu(id, label: string, items: openArray[(string, string)]): XmlNode =
  result = <>select(id=id, aria-label=label)
  for (value, text) in items:
    result.add <>option(value=value, newText(text))

proc gallery(): XmlNode =
  let
    status = menu("status", "Filter by recording result",
      [("all", "All results"), ("miss", "Goal missed"), ("met", "Goal met")])
    sort = menu("sort", "Sort matchups", [("order", "Poster order"), ("close", "Closest fights"),
      ("quick", "Shortest fights"), ("long", "Longest fights"), ("miss", "Lowest goal rate")])
  <>section(id="browse", aria-labelledby="browseTitle",
    <>Div(class="browsehead",
      <>h2(id="browseTitle", newText("Matchups")), <>span(id="count", aria-live="polite", newText("")),
      <>Div(class="tools",
        <>label(class="sort outcome", status),
        <>label(class="search", icon("search"),
          <>input(id="search", Type="search", aria-label="Search matchups", placeholder="Search units or upgrades")),
        <>label(class="sort", icon("sort"), sort))),
    <>nav(id="tabs", aria-label="Poster category", newText("")),
    <>Div(id="buildIntro", hidden="", newText("Fastest measured openings on Battle Map · Seed 42 · Idle opponent")),
    <>Div(id="grid", newText("")),
    <>Div(id="empty", hidden="", <>h3(newText("No matches")),
      <>p(newText("Try a different unit, upgrade or category.")),
      <>button(id="reset", class="outline", newText("Clear filters"))))

proc page(): string =
  let head = <>head(<>meta(charset="utf-8"),
    <>meta(name="viewport", content="width=device-width, initial-scale=1"),
    <>meta(name="theme-color", content="#101117"),
    <>title(newText("Balance Atlas · Light vs Dark")),
    <>link(rel="icon", href="assets/battle.png"),
    <>link(rel="stylesheet", href="atlas.css?v=2"),
    <>link(rel="stylesheet", href="counters.css?v=3"))
  for name in ["battles", "openings", "counters", "atlas"]:
    head.add <>script(src=name & ".js?v=4", Defer="", newText(""))
  let body = <>body(sprites(), navigation(),
    <>main(class="wrap",
      <>noscript(newText("Enable JavaScript to explore the battle recordings.")),
      <>section(id="counters", hidden="", aria-labelledby="counterTitle", newText("")),
      <>section(class="feature", id="featured", aria-label="Selected battle", player(), details()),
      gallery(),
      <>footer(<>span(id="footer", newText("")), <>a(href="#featured", newText("Back to player ↑")))),
    <>dialog(id="dialog", aria-labelledby="modal-title",
      <>Div(class="dialoghead", <>h2(id="modal-title", newText("")), control("dismiss", "close", "Close dialog")),
      <>Div(id="body", newText(""))),
    <>Div(id="toast", role="status", hidden="", newText("")))
  result = "<!doctype html>\n"
  result.add(<>html(lang="en", head, body))

proc assemble(outDir: string) =
  let
    site = outDir / "site"
    assets = site / "assets"
  if not fileExists(site / "battles.js"):
    quit("Run battle_catalog export first", 1)
  createDir(assets)
  createDir(outDir / "publish")
  for file in ["worker.mjs", "wrangler.toml"]:
    copyFile(here / file, outDir / "publish" / file)
  for file in ["atlas.css", "atlas.js", "openings.js", "counters.css", "counters.js"]:
    copyFile(here / file, site / file)
  for unit in ["Archer", "Soldier", "Rider", "Catapult", "Worker", "Necrolyte",
      "Warlock", "Daemon", "Skeleton", "Spider", "GuardTowers", "CannonTowers"]:
    let portrait = outDir / "portraits" / (unit & ".png")
    if not fileExists(portrait):
      quit("Generate portraits with render_armies OUTPUT_ROOT/portraits --counter-chart first", 1)
    copyFile(portrait, assets / ("counter-" & unit & ".png"))
  copyFile(art / "terrain" / "tiles" / "grass-1.rgb.png", assets / "counter-field.png")
  for file in ["OverpassMono-Regular.ttf", "Rubik-Regular.ttf", "Rubik-Bold.ttf",
      "OFL-OverpassMono.txt", "OFL-Rubik.txt"]:
    copyFile(art / "fonts" / file, assets / file)
  for name in ["anvil", "attack", "battle", "bow", "catapult", "fire", "gold", "guard_tower",
      "health", "horse", "mana", "poison", "skull", "tower", "wood"]:
    copyFile(art / "icons" / (name & ".png"), assets / (name & ".png"))
  for upgrade in ["keenflight_arrows", "runed_plating", "tempered_edges", "windrunner_training"]:
    for tier in 1 .. 2:
      let file = upgrade & "_" & $tier & ".png"
      copyFile(art / "icons" / file, assets / file)
  copyFile(art / "themes" / "lvd" / "menu" / "logo.png", assets / "logo.png")
  copyFile(art / "LICENSE", assets / "ART-LICENSE.txt")
  writeFile(site / "index.html", page())
  echo site / "index.html"

when isMainModule:
  if paramCount() != 1: quit("Usage: build OUTPUT_ROOT", 1)
  assemble(paramStr(1))

"""Render the offline interactive Light vs Dark Scaling Atlas into docs/lvd-balance/report.html.

Combines:
- Single-revision engine-derived mechanics-snapshot.json (D1-D12 cliffs, 4..64 upgrade &
  Lanchester curves, armor floor curves, gold/wood economy saturation, tower repair & spell sustain)
- Existing build-orders.json milestones
- Existing concrete_rules_report rule catalog (#rules) and preserved historical matchup tables
"""

from __future__ import annotations

import collections
import html
import json
import math
from pathlib import Path
from typing import Any

import concrete_rules_report as crr


def _build_embedded_atlas_data(
    snapshot: dict[str, Any],
    build_orders: dict[str, Any] | None,
) -> dict[str, Any]:
    rules = snapshot["rules"]
    derived = snapshot["derived"]
    meas = snapshot["measurements"]
    cliffs = snapshot["cliffs"]
    tick_rate = rules["clock"]["tick_rate"]

    # 1. Headline cards: pick top 4 distinct categories by severity.
    picked: list[dict[str, Any]] = []
    seen_cats: set[str] = set()
    preferred = [
        "d3.upgrade_super_buff.SoldierUnit.TemperedEdges",
        "d2.gold_saturation_knees",
        "d4.armor_floor.GuardTowerUpgrade:arm0",
        "d5.tower_repair_equilibrium.guard_p0",
    ]
    by_id = {c["id"]: c for c in cliffs}
    for cid in preferred:
        if cid in by_id:
            picked.append(by_id[cid])
            seen_cats.add(by_id[cid]["category"])
    for c in cliffs:
        if len(picked) >= 4:
            break
        if c["category"] not in seen_cats:
            picked.append(c)
            seen_cats.add(c["category"])

    # 2. Upgrade curves from d1.upgrade_breakeven_curves + combat trials.
    upg_cliff = by_id.get("d1.upgrade_breakeven_curves", {})
    curves = upg_cliff.get("metrics", {}).get("curves", {})

    # 3. Tier delta table for all upgraded units.
    tier_rows: list[dict[str, Any]] = []
    by_unit: dict[str, list[dict[str, Any]]] = collections.defaultdict(list)
    for r in derived["unit_levels"]:
        if r["armor_level"] == 0 and r["speed_level"] == 0 and r["attack_research"] != "none":
            by_unit[r["unit"]].append(r)
    for unit, rows in sorted(by_unit.items()):
        rows.sort(key=lambda x: x["attack_level"])
        if len(rows) >= 3:
            res = rows[0]["attack_research"]
            costs = [lv["gold"] for lv in rules["research"][res]["levels"]]
            tier_rows.append({
                "unit": unit,
                "research": res,
                "basic": [r["basic_tenths"] / 10.0 for r in rows[:3]],
                "piercing": [r["piercing_tenths"] / 10.0 for r in rows[:3]],
                "zero_dps": [round(r["zero_armor_dps_num"] / r["zero_armor_dps_den"], 2) for r in rows[:3]],
                "costs": costs,
            })

    # 4. Damage vs armor curves (armor 0..24 in 0.5 steps) for flagship attackers.
    armor_grid = [i * 5 for i in range(0, 49)]  # tenths: 0.0 .. 24.0
    atk_specs = [
        ("Soldier TE0", "SoldierUnit", 0),
        ("Soldier TE1", "SoldierUnit", 1),
        ("Soldier TE2", "SoldierUnit", 2),
        ("Knight TE0", "KnightUnit", 0),
        ("Knight TE2", "KnightUnit", 2),
        ("Archer KA0", "ArcherUnit", 0),
        ("Archer KA2", "ArcherUnit", 2),
    ]
    ul_lookup = {
        (r["unit"], r["attack_level"]): r
        for r in derived["unit_levels"]
        if r["armor_level"] == 0 and r["speed_level"] == 0
    }
    armor_series: list[dict[str, Any]] = []
    for label, unit, lv in atk_specs:
        u = ul_lookup.get((unit, lv))
        if not u:
            continue
        pts = [
            round((u["piercing_tenths"] + max(0, u["basic_tenths"] - a)) / 10.0, 2)
            for a in armor_grid
        ]
        armor_series.append({
            "label": label,
            "basic": u["basic_tenths"] / 10.0,
            "piercing": u["piercing_tenths"] / 10.0,
            "values": pts,
        })

    # 5. Gold economy saturation curves.
    econ_cliff = by_id.get("d2.gold_saturation_knees", {})
    gold_curves = econ_cliff.get("metrics", {}).get("by_fixture", {})
    service_ceil = round(derived["mining_service_ceiling_num"] / derived["mining_service_ceiling_den"], 3)

    # 6. Wood depletion summary (Hall vs Mill at 300s) + shared tree plateau.
    wood_300s: list[dict[str, Any]] = []
    for t in meas.get("wood", []):
        if t["fixture_id"].startswith("wood_depletion_"):
            inp = t["inputs"]
            wood_300s.append({
                "depot": inp["depot"],
                "distance": inp["distance_tiles"],
                "workers": inp["workers"],
                "wps_300s": round(t["metrics"]["wood_300s"] / 300.0, 2),
                "trees_felled": t["metrics"]["trees_felled"],
            })
    shared_tree = by_id.get("d2.wood_chop_cadence_and_plateau", {}).get("metrics", {}).get("shared_tree_depleted_ticks", {})

    # 7. Repair diverging heatmap + live survival overlays.
    repair_hps = rules["combat"]["worker_repair_hp"] * tick_rate / rules["combat"]["worker_repair_ticks"]
    dmg_lookup = {(r["attacker_id"], r["defender_id"]): r for r in derived["damage_matrix"]}
    repair_attackers = [
        ("Soldier TE0", "SoldierUnit:atk0", "SoldierUnit", 0),
        ("Soldier TE2", "SoldierUnit:atk2", "SoldierUnit", 2),
        ("Knight TE0", "KnightUnit:atk0", "KnightUnit", 0),
        ("Archer KA0", "ArcherUnit:atk0", "ArcherUnit", 0),
        ("Catapult", "CatapultUnit:atk0", "CatapultUnit", 0),
        ("Daemon", "SummonUnit:atk0", "SummonUnit", 0),
    ]
    live_rep: dict[tuple[str, int, int, int], list[bool]] = collections.defaultdict(list)
    for t in meas.get("tower_holds", []):
        if t["fixture_id"] == "tower_repair_hold_funded" and t["inputs"]["tower_upgrade"] == "GuardTowerUpgrade" and t["inputs"]["tower_plating"] == 0:
            inp = t["inputs"]
            live_rep[(inp["attacker_unit"], inp["attack_level"], inp["repairers"], inp["attacker_count"])].append(
                bool(t["metrics"]["tower_survived"])
            )
    repair_rows: list[dict[str, Any]] = []
    for label, atk_id, unit_k, lv in repair_attackers:
        row = dmg_lookup.get((atk_id, "GuardTowerUpgrade:arm0"))
        if not row:
            continue
        dps = row["expected_dps_num"] / row["expected_dps_den"]
        n_star_1 = math.floor(repair_hps / dps) + 1 if dps > 0 else 0
        n_star_2 = math.floor(2 * repair_hps / dps) + 1 if dps > 0 else 0
        live_r0 = sorted(
            (cnt, round(sum(vals) / len(vals), 2))
            for (u, l, r, cnt), vals in live_rep.items()
            if u == unit_k and l == lv and r == 0
        )
        live_r1 = sorted(
            (cnt, round(sum(vals) / len(vals), 2))
            for (u, l, r, cnt), vals in live_rep.items()
            if u == unit_k and l == lv and r == 1
        )
        repair_rows.append({
            "label": label,
            "dps_p0": round(dps, 3),
            "n_star_1": n_star_1,
            "n_star_2": n_star_2,
            "live_r0": live_r0,
            "live_r1": live_r1,
        })

    # 8. Lanchester & Spell sustain summary.
    lanchester = by_id.get("d6.lanchester_army_scaling", {}).get("metrics", {}).get("by_unit", {})
    spell_cards = [
        by_id[k]
        for k in (
            "d8.flesh_bind_burst_and_bolt_waste",
            "d8.poison_cloud_stacking",
            "d8.summon_decay_and_mana_cliffs",
            "d9.siege_deadzone_and_dodge",
        )
        if k in by_id
    ]

    # 9. Build-order milestones (from build-orders.json when available).
    milestones: list[dict[str, Any]] = []
    if build_orders and "goals" in build_orders:
        for g in build_orders["goals"]:
            runs = g.get("runs") or []
            completed = [r for r in runs if r.get("completed") and r.get("ticks")]
            best = min(completed, key=lambda r: r["ticks"]) if completed else None
            if best:
                ticks = int(best["ticks"])
                milestones.append({
                    "goal": g.get("title") or g.get("id", ""),
                    "ticks": ticks,
                    "seconds": round(ticks / tick_rate, 1),
                })

    return {
        "game_ver": snapshot["game_ver"],
        "commit": snapshot["engine"]["commit"],
        "rules_hash": snapshot["rules_hash"],
        "results_hash": snapshot["results_hash"],
        "service_ceiling_gps": service_ceil,
        "repair_hps": repair_hps,
        "headline_cliffs": picked,
        "cliffs": cliffs,
        "upgrade_curves": curves,
        "tier_rows": tier_rows,
        "armor_grid": [a / 10.0 for a in armor_grid],
        "armor_series": armor_series,
        "gold_curves": gold_curves,
        "wood_300s": wood_300s,
        "shared_tree": shared_tree,
        "repair_rows": repair_rows,
        "lanchester": lanchester,
        "spell_cards": spell_cards,
        "milestones": milestones,
    }


def render_rules_redirect() -> str:
    return (
        '<!doctype html><meta charset="utf-8">'
        '<meta http-equiv="refresh" content="0; url=report.html#rules">'
        '<title>LvD Balance Rules</title>'
        '<body style="background:#0c131c;color:#edf1f7;font:16px system-ui;margin:40px">'
        '<p>Balance rules moved into <a style="color:#e8be72" href="report.html#rules">report.html#rules</a>.</p>'
        "</body>\n"
    )


def render_scaling_atlas_html(
    snapshot: dict[str, Any],
    concrete_report: dict[str, Any] | None = None,
    build_orders: dict[str, Any] | None = None,
) -> str:
    esc = html.escape
    atlas = _build_embedded_atlas_data(snapshot, build_orders)
    atlas_json = json.dumps(atlas, separators=(",", ":")).replace("</", "<\\/")

    # Build server-rendered fallback sections for #rules and historical #matchups.
    rules_html = ""
    matchups_html = ""
    if concrete_report:
        cases = {c["id"]: c for c in concrete_report["cases"]}
        r_rows = [
            f"<p class='sub'>{crr.revision_summary(concrete_report)} · PASS requires 75% at every shown upgrade level.</p>",
            "<table><thead><tr><th>Rule</th><th>Exact armies / required outcome</th><th>Result</th></tr></thead><tbody>",
        ]
        for group in concrete_report.get("rule_catalog", []):
            entries = []
            for cid in group["case_ids"]:
                c = cases[cid]
                def _alabel(side: str) -> str:
                    tag = crr.research_label(c[side])
                    return crr.description(c[side], current_labels=True) + (f" [{tag}]" if tag else "")
                lbl = f"{_alabel('a')} {c['goal_text'].lower()} {_alabel('b')}"
                entries.append(f'<li><a href="#{esc(cid)}">{esc(lbl)}</a></li>')
            ul = "<ul>" + "".join(entries) + "</ul>"
            if len(entries) > 6:
                ul = f"<details><summary>{len(entries)} exact upgrade matchups</summary>{ul}</details>"
            r_rows.append(
                f'<tr><td>{esc(group["title"])}</td><td>{ul}</td>'
                f'<td class="{esc(group["status"])}"><b>{esc(group["status"])}</b><br>'
                f'{group["met"]}/{group["cases"]} matchups; need {group["target"]}</td></tr>'
            )
        for goal in concrete_report.get("design_goals", []):
            if goal.get("archived"):
                continue
            r_rows.append(
                f'<tr class="muted"><td>{esc(goal["title"])}</td><td>{esc(goal["description"])}</td>'
                f'<td>{esc(goal["status"])}</td></tr>'
            )
        r_rows.append("</tbody></table>")
        rules_html = "\n".join(r_rows)

        active = [c for c in concrete_report["cases"] if not c.get("archived")]
        archived = [c for c in concrete_report["cases"] if c.get("archived")]
        m_parts = [
            f"<p class='sub'>Preserved historical study: {crr.revision_summary(concrete_report)} "
            f"(distinct from the single-revision v{snapshot['game_ver']} Scaling Atlas above).</p>"
        ]
        m_parts.extend(crr.render_matchups(active))
        if archived:
            m_parts.append(f"<details><summary>Archived matchups ({len(archived)})</summary>")
            m_parts.extend(crr.render_matchups(archived))
            m_parts.append("</details>")
        matchups_html = "\n".join(m_parts)

    commit8 = snapshot["engine"]["commit"][:8]
    rhash12 = snapshot["rules_hash"][:12]
    reshash12 = snapshot["results_hash"][:12]
    ver = snapshot["game_ver"]

    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Light vs Dark · Scaling Atlas (v{ver})</title>
<style>
  :root {{
    --bg:#0b111a; --panel:#121b28; --panel2:#172233; --border:#273549;
    --text:#edf2f7; --muted:#95a7be; --gold:#e8be72; --green:#5cd6a5;
    --red:#ff6b78; --amber:#f5b041; --blue:#64b5f6; --purple:#b794f4;
  }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; background:var(--bg); color:var(--text); font:15px/1.5 system-ui,-apple-system,sans-serif; }}
  a {{ color:var(--gold); text-decoration:none; }}
  a:hover {{ text-decoration:underline; }}
  .wrap {{ max-width:1360px; margin:0 auto; padding:24px 28px 64px; }}
  header {{ display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:14px; border-bottom:1px solid var(--border); padding-bottom:16px; }}
  h1 {{ margin:0; font-size:24px; letter-spacing:0.3px; }}
  .pill {{ display:inline-block; padding:3px 9px; border-radius:999px; font-size:12px; font-weight:600; background:var(--panel2); border:1px solid var(--border); color:var(--muted); margin-right:6px; }}
  .pill.critical {{ border-color:var(--red); color:#ffb3ba; background:#2b151c; }}
  .pill.high {{ border-color:var(--amber); color:#fde0a6; background:#2b2113; }}
  .pill.medium {{ border-color:var(--blue); color:#b3dcff; background:#132336; }}
  .sub {{ color:var(--muted); font-size:13px; margin:6px 0 12px; }}
  .cards {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(270px,1fr)); gap:14px; margin:18px 0 22px; }}
  .card {{ background:var(--panel); border:1px solid var(--border); border-radius:10px; padding:14px 16px; cursor:pointer; transition:border-color .15s; }}
  .card:hover {{ border-color:var(--gold); }}
  .card h3 {{ margin:6px 0 6px; font-size:15px; line-height:1.3; }}
  .card p {{ margin:0; color:var(--muted); font-size:13px; }}
  .tabs {{ display:flex; flex-wrap:wrap; gap:8px; margin:14px 0 18px; border-bottom:1px solid var(--border); padding-bottom:10px; }}
  .tab {{ background:var(--panel); color:var(--muted); border:1px solid var(--border); padding:7px 14px; border-radius:8px; cursor:pointer; font-weight:600; font-size:13px; }}
  .tab.active {{ background:var(--gold); color:#0b111a; border-color:var(--gold); }}
  .grid2 {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(520px,1fr)); gap:18px; }}
  .box {{ background:var(--panel); border:1px solid var(--border); border-radius:10px; padding:16px 18px; margin-bottom:18px; }}
  .box h2 {{ margin:0 0 8px; font-size:17px; }}
  .controls {{ display:flex; flex-wrap:wrap; align-items:center; gap:10px; margin-bottom:10px; font-size:13px; color:var(--muted); }}
  select, input[type=file] {{ background:var(--panel2); color:var(--text); border:1px solid var(--border); border-radius:6px; padding:5px 8px; font-size:13px; }}
  svg {{ width:100%; height:auto; display:block; background:#0d1520; border:1px solid #1e2b3c; border-radius:8px; }}
  table {{ border-collapse:collapse; width:100%; margin:12px 0; font-size:13.5px; }}
  th, td {{ border-bottom:1px solid var(--border); padding:9px 10px; text-align:left; vertical-align:top; }}
  th {{ color:var(--muted); font-weight:600; }}
  .num {{ text-align:right; font-variant-numeric:tabular-nums; }}
  .PASS, .pass {{ color:var(--green); }}
  .FAIL, .fail {{ color:var(--red); }}
  .PARTIAL {{ color:var(--amber); }}
  .muted {{ color:var(--muted); }}
  .heat {{ display:inline-block; min-width:44px; text-align:center; padding:2px 6px; border-radius:5px; font-weight:600; font-size:12px; }}
  .section {{ display:none; }}
  .section.active {{ display:block; }}
  .alert {{ background:#2b1b15; border:1px solid var(--amber); border-radius:8px; padding:10px 14px; margin:10px 0; font-size:13px; }}
  .diff-banner {{ background:#162538; border:1px solid var(--blue); border-radius:8px; padding:10px 14px; margin:12px 0; display:none; font-size:13px; }}
  .poster-bar {{ font-size:13px; color:var(--muted); margin-top:8px; }}
  #matchups img {{ width:260px; max-width:100%; display:block; border-radius:6px; }}
  #matchups .pass {{ background:#14332b; padding:6px 8px; border-radius:6px; margin:4px 0; }}
  #matchups .fail {{ background:#4a1b22; padding:6px 8px; border-radius:6px; margin:4px 0; color:#ffd7dc; }}
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div>
      <h1>LIGHT VS DARK · Scaling Atlas</h1>
      <div class="sub">
        <span class="pill">game_ver {ver}</span>
        <span class="pill">commit {esc(commit8)}</span>
        <span class="pill">rules {esc(rhash12)}</span>
        <span class="pill">results {esc(reshash12)}</span>
        <a href="mechanics-snapshot.json">mechanics-snapshot.json</a> ·
        <a href="mechanics-provenance.json">provenance</a>
      </div>
      <div class="poster-bar">
        Print posters:
        <a href="poster-tier-1.png">Tier 1</a> ·
        <a href="poster-tier-2.png">Tier 2</a> ·
        <a href="poster-tier-3.png">Tier 3</a> ·
        <a href="poster-build-orders.png">Build orders</a> ·
        <a href="poster-upgrades-break-even.png">Upgrade break-even</a> ·
        <a href="poster.png">Archived combined</a>
      </div>
    </div>
    <div>
      <label class="sub" for="compareFile">Compare baseline snapshot JSON:</label><br>
      <input id="compareFile" type="file" accept=".json">
    </div>
  </header>

  <div id="diffBanner" class="diff-banner"></div>
  <div id="headlineCards" class="cards"></div>

  <nav class="tabs" role="tablist">
    <button class="tab active" data-tab="scaling">Scaling &amp; Combat</button>
    <button class="tab" data-tab="economy">Economy (Gold &amp; Wood)</button>
    <button class="tab" data-tab="sustain">Repair &amp; Spells</button>
    <button class="tab" data-tab="cliffs">All Cliffs (<span id="cliffTotal"></span>)</button>
    <button class="tab" data-tab="rules">Rules</button>
    <button class="tab" data-tab="matchups">Historical Matchups</button>
  </nav>

  <section id="scaling" class="section active">
    <div class="grid2">
      <div class="box">
        <h2>Upgrade Scaling (Army Size 4..64)</h2>
        <div class="controls">
          <label for="curveSelect">Series:</label>
          <select id="curveSelect"></select>
          <span id="curveMeta"></span>
        </div>
        <div id="upgradeSvg"></div>
        <div id="upgradeHeatmap"></div>
      </div>
      <div class="box">
        <h2>Damage vs Armor Floor (0..24)</h2>
        <p class="sub">Shaded zone shows basic-damage absorption (<code>armor &ge; basic</code>), leaving piercing only.</p>
        <div id="armorSvg"></div>
        <div id="tierTable"></div>
      </div>
    </div>
    <div class="grid2">
      <div class="box">
        <h2>Lanchester Army Scaling (4..64)</h2>
        <p class="sub">Solved from <code>B&#x2080;&#x1D56; &minus; B_f&#x1D56; = A&#x2080;&#x1D56;</code> across N vs ceil(1.25N) mirrors. Near 1 = frontage cap; near 2 = full ranged concentration.</p>
        <div id="lanchesterTable"></div>
      </div>
      <div class="box">
        <h2>Production Feasibility Milestones (Seed 42)</h2>
        <p class="sub">Measured build-order timings from <code>build-orders.json</code> beside combat upgrade break-evens.</p>
        <div id="milestonesTable"></div>
      </div>
    </div>
  </section>

  <section id="economy" class="section">
    <div class="grid2">
      <div class="box">
        <h2>Gold Mining Saturation by Route Distance</h2>
        <p class="sub">Dashed line marks the engine hard mine ceiling (<code>{atlas['service_ceiling_gps']:.2f} g/s</code>). Extra miners past the knee yield near-zero marginal income.</p>
        <div id="goldTotalSvg"></div>
      </div>
      <div class="box">
        <h2>Marginal Value of Next Gold Miner</h2>
        <p class="sub">Additional gold/s gained by adding miner N across legal Hall geometries.</p>
        <div id="goldMarginalSvg"></div>
      </div>
    </div>
    <div class="box">
      <h2>Measured Saturation Knees vs Engine Bot Estimate</h2>
      <div id="goldTable"></div>
    </div>
    <div class="grid2">
      <div class="box">
        <h2>Wood Chopping (Hall vs Lumber Mill, 300s Depletion)</h2>
        <div id="woodTable"></div>
      </div>
      <div class="box">
        <h2>Shared-Tree Depletion Plateau (100w Tree)</h2>
        <p class="sub">Synchronized choppers follow <code>36 &times; ceil(100 / 5n)</code> ticks.</p>
        <div id="sharedTreeTable"></div>
      </div>
    </div>
  </section>

  <section id="sustain" class="section">
    <div class="box">
      <h2>Tower Repair Equilibrium (Guard Tower P0 · {atlas['repair_hps']:.1f} HP/s per Peon)</h2>
      <p class="sub">Analytical continuous break-even <code>N*(K)</code> compared against live <code>tickWorld</code> funded survival probes.</p>
      <div id="repairTable"></div>
    </div>
    <div class="box">
      <h2>Spells, Summon 420s Decay Horizon &amp; Siege Cliffs</h2>
      <div id="spellCards" class="cards"></div>
    </div>
  </section>

  <section id="cliffs" class="section">
    <div class="box">
      <h2>Automated D1–D12 Cliff Catalog</h2>
      <div id="allCliffsTable"></div>
    </div>
  </section>

  <section id="rules" class="section">
    <div class="box">
      <h2>Designer Rule Catalog</h2>
      {rules_html or '<p class="sub">No concrete rule catalog loaded.</p>'}
    </div>
  </section>

  <section id="matchups" class="section">
    <div class="box">
      <h2>Historical Concrete Matchup Table</h2>
      {matchups_html or '<p class="sub">No concrete matchup table loaded.</p>'}
    </div>
  </section>
</div>

<script id="atlasData" type="application/json">{atlas_json}</script>
<script>
const ATLAS = JSON.parse(document.getElementById("atlasData").textContent);
let BASELINE = null;

function esc(s) {{
  return String(s).replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;");
}}

function switchTab(id) {{
  document.querySelectorAll(".tab").forEach(b => b.classList.toggle("active", b.dataset.tab === id));
  document.querySelectorAll(".section").forEach(s => s.classList.toggle("active", s.id === id));
}}

document.querySelectorAll(".tab").forEach(b => b.addEventListener("click", () => switchTab(b.dataset.tab)));
if (location.hash) {{
  const h = location.hash.slice(1);
  if (document.getElementById(h)?.classList.contains("section")) switchTab(h);
}}

function renderHeadlines() {{
  document.getElementById("cliffTotal").textContent = ATLAS.cliffs.length;
  const el = document.getElementById("headlineCards");
  const tabMap = {{
    upgrade_super_buff: "scaling",
    armor_floor: "scaling",
    economy_saturation: "economy",
    repair_equilibrium: "sustain",
  }};
  el.innerHTML = ATLAS.headline_cliffs.map(c => `
    <div class="card" onclick="switchTab('${{tabMap[c.category] || 'cliffs'}}')">
      <div><span class="pill ${{esc(c.severity)}}">${{esc(c.severity.toUpperCase())}} · ${{esc(c.detector)}}</span>
           <span class="pill">${{esc(c.evidence_kind)}}</span></div>
      <h3>${{esc(c.headline)}}</h3>
      <p>${{esc(c.summary)}}</p>
    </div>
  `).join("");
}}

function svgLineChart(opts) {{
  const W = 560, H = 250, ml = 46, mr = 18, mt = 18, mb = 34;
  const pw = W - ml - mr, ph = H - mt - mb;
  const sx = x => ml + ((x - opts.xMin) / (opts.xMax - opts.xMin || 1)) * pw;
  const sy = y => mt + ph - ((y - opts.yMin) / (opts.yMax - opts.yMin || 1)) * ph;
  let out = `<svg viewBox="0 0 ${{W}} ${{H}}">`;
  for (const yt of opts.yTicks) {{
    const y = sy(yt);
    out += `<line x1="${{ml}}" y1="${{y}}" x2="${{W-mr}}" y2="${{y}}" stroke="#1e2d40" stroke-width="1"/>`;
    out += `<text x="${{ml-6}}" y="${{y+4}}" fill="#95a7be" font-size="11" text-anchor="end">${{yt}}</text>`;
  }}
  for (const xt of opts.xTicks) {{
    const x = sx(xt);
    out += `<line x1="${{x}}" y1="${{mt}}" x2="${{x}}" y2="${{H-mb}}" stroke="#1a2636" stroke-width="1"/>`;
    out += `<text x="${{x}}" y="${{H-12}}" fill="#95a7be" font-size="11" text-anchor="middle">${{xt}}</text>`;
  }}
  if (opts.refLines) {{
    for (const r of opts.refLines) {{
      const y = sy(r.y);
      out += `<line x1="${{ml}}" y1="${{y}}" x2="${{W-mr}}" y2="${{y}}" stroke="${{r.color}}" stroke-dasharray="5,4" stroke-width="1.4"/>`;
      out += `<text x="${{W-mr-2}}" y="${{y-4}}" fill="${{r.color}}" font-size="10.5" text-anchor="end">${{esc(r.label)}}</text>`;
    }}
  }}
  if (opts.vBands) {{
    for (const b of opts.vBands) {{
      const x1 = sx(b.x1), x2 = sx(b.x2);
      out += `<rect x="${{x1}}" y="${{mt}}" width="${{Math.max(1,x2-x1)}}" height="${{ph}}" fill="${{b.fill}}"/>`;
    }}
  }}
  for (const s of opts.series) {{
    const d = s.points.map((p,i) => `${{i===0?"M":"L"}}${{sx(p[0]).toFixed(1)}},${{sy(p[1]).toFixed(1)}}`).join(" ");
    out += `<path d="${{d}}" fill="none" stroke="${{s.color}}" stroke-width="${{s.dashed?1.6:2.3}}" ${{s.dashed?'stroke-dasharray="4,4"':""}}/>`;
    if (s.dots) {{
      for (const p of s.points) {{
        out += `<circle cx="${{sx(p[0]).toFixed(1)}}" cy="${{sy(p[1]).toFixed(1)}}" r="3" fill="${{s.color}}"><title>${{esc(s.label)}}: (${{p[0]}}, ${{p[1]}})</title></circle>`;
      }}
    }}
  }}
  if (opts.legend) {{
    let lx = ml + 6;
    for (const s of opts.series) {{
      out += `<rect x="${{lx}}" y="${{mt+2}}" width="10" height="3" fill="${{s.color}}"/>`;
      out += `<text x="${{lx+14}}" y="${{mt+7}}" fill="#d6e2f0" font-size="10.5">${{esc(s.label)}}</text>`;
      lx += s.label.length * 6.5 + 26;
    }}
  }}
  out += `</svg>`;
  return out;
}}

function renderUpgradePanel() {{
  const keys = Object.keys(ATLAS.upgrade_curves);
  const sel = document.getElementById("curveSelect");
  if (!sel.options.length) {{
    sel.innerHTML = keys.map(k => `<option value="${{esc(k)}}">${{esc(k)}}</option>`).join("");
    if (keys.includes("soldier_te2")) sel.value = "soldier_te2";
    sel.addEventListener("change", renderUpgradeChart);
  }}
  renderUpgradeChart();

  const cols = [4, 8, 16, 32, 64];
  let tbl = `<table><thead><tr><th>Upgrade</th>${{cols.map(c=>`<th class="num">${{c}}</th>`).join("")}}<th>Maj</th><th>Sust 75%</th><th>Rev</th></tr></thead><tbody>`;
  for (const k of keys) {{
    const c = ATLAS.upgrade_curves[k];
    const cells = cols.map(n => {{
      const v = c.win_rates[String(n)];
      if (v === undefined) return `<td class="num muted">—</td>`;
      const pct = Math.round(v * 100);
      const bg = pct >= 75 ? "#164436" : (pct >= 50 ? "#3f3216" : "#441c24");
      return `<td class="num"><span class="heat" style="background:${{bg}}">${{pct}}%</span></td>`;
    }}).join("");
    tbl += `<tr><td><code>${{esc(k)}}</code></td>${{cells}}<td>${{c.first_majority_n ?? "—"}}</td><td>${{c.sustained_75_n ?? "—"}}</td><td>${{c.has_reversal ? "<span class='PARTIAL'>YES</span>" : "no"}}</td></tr>`;
  }}
  tbl += "</tbody></table>";
  document.getElementById("upgradeHeatmap").innerHTML = tbl;
}}

function renderUpgradeChart() {{
  const key = document.getElementById("curveSelect").value;
  const c = ATLAS.upgrade_curves[key];
  if (!c) return;
  const pts = Object.entries(c.win_rates).map(([n,r]) => [Number(n), Math.round(r*1000)/10]).sort((a,b)=>a[0]-b[0]);
  const series = [{{ label: `v${{ATLAS.game_ver}} ${{key}}`, color: "#e8be72", points: pts, dots: true }}];
  if (BASELINE) {{
    const bc = BASELINE.cliffs?.find(x => x.id === "d1.upgrade_breakeven_curves")?.metrics?.curves?.[key];
    if (bc) {{
      const bpts = Object.entries(bc.win_rates).map(([n,r]) => [Number(n), Math.round(r*1000)/10]).sort((a,b)=>a[0]-b[0]);
      series.push({{ label: `baseline v${{BASELINE.game_ver}}`, color: "#64b5f6", points: bpts, dashed: true }});
    }}
  }}
  document.getElementById("curveMeta").innerHTML =
    `Maj: <b>${{c.first_majority_n ?? "none"}}</b> · Sust 75%: <b>${{c.sustained_75_n ?? "none"}}</b>` +
    (c.has_reversal ? ` · <span class="PARTIAL">Non-monotonic reversal</span>` : "");
  document.getElementById("upgradeSvg").innerHTML = svgLineChart({{
    xMin: 4, xMax: 64, yMin: 0, yMax: 100,
    xTicks: [4, 8, 16, 32, 48, 64], yTicks: [0, 25, 50, 75, 100],
    refLines: [
      {{ y: 50, color: "#64b5f6", label: "50% majority" }},
      {{ y: 75, color: "#5cd6a5", label: "75% target" }},
    ],
    series, legend: true,
  }});
}}

function renderArmorAndTiers() {{
  const colors = ["#95a7be", "#64b5f6", "#ff6b78", "#b794f4", "#e8be72", "#5cd6a5", "#f5b041"];
  const series = ATLAS.armor_series.map((s, i) => ({{
    label: s.label,
    color: colors[i % colors.length],
    points: ATLAS.armor_grid.map((a, idx) => [a, s.values[idx]]),
  }}));
  document.getElementById("armorSvg").innerHTML = svgLineChart({{
    xMin: 0, xMax: 24, yMin: 0, yMax: 24,
    xTicks: [0, 4, 8, 9.5, 12, 16, 20, 22, 24], yTicks: [0, 5, 10, 15, 20, 24],
    vBands: [{{ x1: 20, x2: 24, fill: "rgba(255,107,120,0.12)" }}],
    refLines: [{{ y: 1, color: "#95a7be", label: "1.0 Soldier pierce" }}],
    series, legend: true,
  }});

  let html = "<table><thead><tr><th>Unit / Research</th><th class='num'>T0 Basic</th><th class='num'>T1 Basic</th><th class='num'>T2 Basic</th><th class='num'>&Delta;2/&Delta;1</th><th class='num'>0-Arm DPS</th></tr></thead><tbody>";
  for (const r of ATLAS.tier_rows) {{
    const d1 = r.basic[1] - r.basic[0] || (r.piercing[1] - r.piercing[0]);
    const d2 = r.basic[2] - r.basic[1] || (r.piercing[2] - r.piercing[1]);
    const ratio = d1 > 0 ? (d2 / d1).toFixed(2) + "x" : "—";
    const hi = d1 > 0 && d2 / d1 >= 2.0 ? " style='color:var(--red);font-weight:700'" : "";
    html += `<tr><td>${{esc(r.unit)}} · ${{esc(r.research)}}</td><td class="num">${{r.basic[0]+r.piercing[0]}}</td><td class="num">${{r.basic[1]+r.piercing[1]}}</td><td class="num"${{hi}}>${{r.basic[2]+r.piercing[2]}}</td><td class="num"${{hi}}>${{ratio}}</td><td class="num">${{r.zero_dps.join(" → ")}}</td></tr>`;
  }}
  html += "</tbody></table>";
  document.getElementById("tierTable").innerHTML = html;
}}

function renderLanchesterAndMilestones() {{
  let lHtml = "<table><thead><tr><th>Unit</th><th class='num'>Open Mean p&#x0302;</th><th class='num'>Small (4..12)</th><th class='num'>Large (24..64)</th><th class='num'>4-Tile Choke p&#x0302;</th></tr></thead><tbody>";
  for (const [u, v] of Object.entries(ATLAS.lanchester)) {{
    lHtml += `<tr><td><code>${{esc(u)}}</code></td><td class="num"><b>${{v.mean_p}}</b></td><td class="num">${{v.small_army_p ?? "—"}}</td><td class="num">${{v.large_army_p ?? "—"}}</td><td class="num">${{v.choke_p ?? "—"}}</td></tr>`;
  }}
  lHtml += "</tbody></table>";
  document.getElementById("lanchesterTable").innerHTML = lHtml;

  if (ATLAS.milestones.length) {{
    let mHtml = "<table><thead><tr><th>Measured Build-Order Goal</th><th class='num'>Ticks</th><th class='num'>Sim Seconds</th></tr></thead><tbody>";
    for (const m of ATLAS.milestones) {{
      mHtml += `<tr><td>${{esc(m.goal)}}</td><td class="num">${{m.ticks.toLocaleString()}}</td><td class="num">${{m.seconds.toFixed(1)}}s</td></tr>`;
    }}
    mHtml += "</tbody></table>";
    document.getElementById("milestonesTable").innerHTML = mHtml;
  }} else {{
    document.getElementById("milestonesTable").innerHTML = "<p class='sub'>No build-orders.json milestones available.</p>";
  }}
}}

function renderEconomy() {{
  const show = ["tight_diagonal", "axial_d3", "axial_d4", "axial_d6", "axial_d8", "axial_d12"];
  const colors = ["#5cd6a5", "#e8be72", "#64b5f6", "#b794f4", "#f5b041", "#ff6b78"];
  const totalSeries = [], margSeries = [];
  show.forEach((k, i) => {{
    const f = ATLAS.gold_curves[k];
    if (!f) return;
    totalSeries.push({{
      label: k.replace("axial_", ""),
      color: colors[i % colors.length],
      points: Object.entries(f.rates_gps).map(([w,v])=>[Number(w),v]).sort((a,b)=>a[0]-b[0]),
      dots: true,
    }});
    margSeries.push({{
      label: k.replace("axial_", ""),
      color: colors[i % colors.length],
      points: Object.entries(f.marginal_gps).map(([w,v])=>[Number(w),v]).sort((a,b)=>a[0]-b[0]),
      dots: true,
    }});
  }});
  document.getElementById("goldTotalSvg").innerHTML = svgLineChart({{
    xMin: 1, xMax: 16, yMin: 0, yMax: 68,
    xTicks: [1,2,4,6,8,10,12,14,16], yTicks: [0,15,30,45,60],
    refLines: [{{ y: ATLAS.service_ceiling_gps, color: "#ff6b78", label: `Mine ceiling ${{ATLAS.service_ceiling_gps}} g/s` }}],
    series: totalSeries, legend: true,
  }});
  document.getElementById("goldMarginalSvg").innerHTML = svgLineChart({{
    xMin: 1, xMax: 16, yMin: -2, yMax: 16,
    xTicks: [1,2,4,6,8,10,12,14,16], yTicks: [0,4,8,12,16],
    refLines: [{{ y: 0, color: "#95a7be", label: "0 marginal gain" }}],
    series: margSeries, legend: true,
  }});

  let gTbl = "<table><thead><tr><th>Geometry</th><th class='num'>Route Cost</th><th class='num'>Bot Est</th><th class='num'>Measured Knee (98%)</th><th class='num'>Peak g/s</th><th class='num'>Utilization</th></tr></thead><tbody>";
  for (const [k, f] of Object.entries(ATLAS.gold_curves)) {{
    const mismatch = f.bot_capacity_estimate !== f.measured_knee_98pct ? " style='color:var(--amber);font-weight:700'" : "";
    gTbl += `<tr><td><code>${{esc(k)}}</code></td><td class="num">${{f.route_cost}}</td><td class="num">${{f.bot_capacity_estimate}}</td><td class="num"${{mismatch}}>${{f.measured_knee_98pct}}</td><td class="num">${{f.peak_gps.toFixed(2)}}</td><td class="num">${{(f.peak_utilization*100).toFixed(1)}}%</td></tr>`;
  }}
  gTbl += "</tbody></table>";
  document.getElementById("goldTable").innerHTML = gTbl;

  const wRows = ATLAS.wood_300s.filter(r => r.workers <= 8 && [4, 8, 12].includes(r.distance));
  let wTbl = "<table><thead><tr><th>Depot</th><th class='num'>Dist</th><th class='num'>Choppers</th><th class='num'>300s w/s</th><th class='num'>Trees Felled</th></tr></thead><tbody>";
  for (const r of wRows) {{
    wTbl += `<tr><td>${{esc(r.depot)}}</td><td class="num">${{r.distance}}</td><td class="num">${{r.workers}}</td><td class="num">${{r.wps_300s.toFixed(2)}}</td><td class="num">${{r.trees_felled}}</td></tr>`;
  }}
  wTbl += "</tbody></table>";
  document.getElementById("woodTable").innerHTML = wTbl;

  let sTbl = "<table><thead><tr><th class='num'>Choppers</th><th class='num'>Tree Depleted Tick</th><th class='num'>Seconds</th></tr></thead><tbody>";
  for (const [n, tk] of Object.entries(ATLAS.shared_tree).sort((a,b)=>Number(a[0])-Number(b[0]))) {{
    sTbl += `<tr><td class="num">${{n}}</td><td class="num">${{tk}}</td><td class="num">${{(tk/24).toFixed(2)}}s</td></tr>`;
  }}
  sTbl += "</tbody></table>";
  document.getElementById("sharedTreeTable").innerHTML = sTbl;
}}

function renderSustain() {{
  let rTbl = "<table><thead><tr><th>Attacker (vs Guard P0)</th><th class='num'>DPS Each</th><th class='num'>Theory N*(1 rep)</th><th class='num'>Theory N*(2 rep)</th><th>Live Hold (0 rep)</th><th>Live Hold (1 funded rep)</th></tr></thead><tbody>";
  for (const r of ATLAS.repair_rows) {{
    const fmt = arr => arr.map(([n, rate]) => `<span class="heat" style="background:${{rate>=0.5?'#164436':'#441c24'}}">${{n}}:${{rate>=0.5?'HOLD':'DIE'}}</span>`).join(" ");
    rTbl += `<tr><td><b>${{esc(r.label)}}</b></td><td class="num">${{r.dps_p0.toFixed(3)}}</td><td class="num"><b>${{r.n_star_1}}</b></td><td class="num">${{r.n_star_2}}</td><td>${{fmt(r.live_r0) || "—"}}</td><td>${{fmt(r.live_r1) || "—"}}</td></tr>`;
  }}
  rTbl += "</tbody></table>";
  document.getElementById("repairTable").innerHTML = rTbl;

  document.getElementById("spellCards").innerHTML = ATLAS.spell_cards.map(c => `
    <div class="card">
      <div><span class="pill ${{esc(c.severity)}}">${{esc(c.severity.toUpperCase())}} · ${{esc(c.detector)}}</span></div>
      <h3>${{esc(c.headline)}}</h3>
      <p>${{esc(c.summary)}}</p>
    </div>
  `).join("");
}}

function renderAllCliffs() {{
  let html = "<table><thead><tr><th>Severity</th><th>Det</th><th>Evidence</th><th>ID</th><th>Finding</th></tr></thead><tbody>";
  for (const c of ATLAS.cliffs) {{
    html += `<tr><td><span class="pill ${{esc(c.severity)}}">${{esc(c.severity.toUpperCase())}}</span></td><td>${{esc(c.detector)}}</td><td>${{esc(c.evidence_kind)}}</td><td><code>${{esc(c.id)}}</code></td><td><b>${{esc(c.headline)}}</b><div class="sub">${{esc(c.summary)}}</div></td></tr>`;
  }}
  html += "</tbody></table>";
  document.getElementById("allCliffsTable").innerHTML = html;
}}

document.getElementById("compareFile").addEventListener("change", async ev => {{
  const file = ev.target.files?.[0];
  if (!file) return;
  BASELINE = JSON.parse(await file.text());
  const banner = document.getElementById("diffBanner");
  const bCliffs = new Map((BASELINE.cliffs || []).map(c => [c.id, c]));
  const changed = [];
  for (const c of ATLAS.cliffs) {{
    const prev = bCliffs.get(c.id);
    if (!prev) changed.push(`NEW ${{c.id}}: ${{c.headline}}`);
    else if (prev.headline !== c.headline) changed.push(`MOVED ${{c.id}}: ${{prev.headline}} => ${{c.headline}}`);
  }}
  banner.style.display = "block";
  banner.innerHTML = `<b>Comparing baseline v${{BASELINE.game_ver}} (${{(BASELINE.engine?.commit||"").slice(0,8)}}) vs v${{ATLAS.game_ver}} (${{ATLAS.commit.slice(0,8)}})</b>: ` +
    (changed.length ? `<ul>${{changed.map(x=>`<li>${{esc(x)}}</li>`).join("")}}</ul>` : "Zero cliff headline differences.");
  renderUpgradeChart();
}});

renderHeadlines();
renderUpgradePanel();
renderArmorAndTiers();
renderLanchesterAndMilestones();
renderEconomy();
renderSustain();
renderAllCliffs();
</script>
</body>
</html>
"""

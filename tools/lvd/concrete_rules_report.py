"""Validate concrete matchups and produce poster data plus a complete HTML table.

Rebuild with nimby.lock dependencies and a materialized polyworld_art checkout:
  nim c -d:headless --out:tmp/lvd_rules tools/lvd/balance_rules.nim
  mkdir -p tmp/lvd-balance-poster
  cp tools/lvd/balance_rules.json tmp/lvd-balance-poster/rules.json
  tmp/lvd_rules prices tmp/lvd-balance-poster/prices.json
  tmp/lvd_rules concrete tmp/lvd-balance-poster/battles.csv 8
  python3 tools/lvd/concrete_rules_report.py tmp/lvd-balance-poster
  nim c -r tools/lvd/render_armies.nim tmp/lvd-balance-poster/armies
  nim c -r tools/lvd/stitch_poster.nim tmp/lvd-balance-poster
"""
import collections
import csv
import html
import json
import statistics
import sys
from pathlib import Path

from balance_rules_report import army_outlasts, mirrored_interval, seed_uncertainty


NAMES = {"Soldiers": "soldiers", "Archers": "archers", "Riders": "riders",
         "Catapults": "catapults", "Spiders": "spiders", "Mages": "mages",
         "Necrolytes": "healers", "GuardTowers": "guard towers", "CannonTowers": "cannon towers"}
GOALS = {"winA": "BEATS", "surviveA": "OUTLASTS 180s", "holdA": "HOLDS AGAINST", "nonLossA": "IS NOT DEFEATED BY"}


def resources(army, prices):
    price = prices["forces"][army["kind"]]
    gold, wood = price["gold"] * army["count"], price["wood"] * army["count"]
    for name, key in [("Necrolytes", "healers"), ("Soldiers", "soldiers")]:
        extra = prices["forces"][name]
        gold += extra["gold"] * army.get(key, 0)
        wood += extra["wood"] * army.get(key, 0)
    return gold + army.get("research_gold", 0), wood


def description(army):
    name = NAMES[army["kind"]]
    parts = [f'{army["count"]} {name if army["count"] != 1 else name.rstrip("s")}']
    for key, name in [("soldiers", "soldiers"), ("healers", "healer")]:
        if army.get(key):
            parts.append(f'{army[key]} {name if army[key] == 1 else name.rstrip("s") + "s"}')
    if army.get("summon"):
        summoned = army["count"] * (4 if army["summon"] == "SpidersSpell" else 1)
        return parts[0] + f' → {summoned} ' + ("spiders" if army["summon"] == "SpidersSpell" else "daemon")
    return " + ".join(parts)


def success(row, goal):
    if goal == "winA":
        return row["outcome"] == "A"
    if goal in {"holdA", "nonLossA"}:
        return row["outcome"] != "B"
    if goal == "surviveA":
        return army_outlasts(row)
    raise ValueError(f"Unknown goal {goal}")


def summarize(spec, rows, upgrade, manifest):
    pairs = {(int(row["seed"]), int(row["mirror"])) for row in rows}
    expected = {(seed, mirror) for seed in range(1, manifest["seeds"] + 1) for mirror in (0, 1)}
    if pairs != expected or len(rows) != len(pairs):
        raise ValueError(f'Incomplete or duplicate seed pairs: {spec["id"]} U{upgrade}')
    criterion = lambda row: success(row, spec["goal"])
    met = sum(map(criterion, rows))
    rate = met / len(rows)
    ci = mirrored_interval(rows, criterion)
    spread = seed_uncertainty([rows], criterion)
    passing = rate >= manifest["pass_rate"]
    return dict(upgrade=upgrade, trials=len(rows), met=met, rate=rate,
                passed=passing, status="PASS" if passing else "FAIL",
                confidence="confirmed" if (ci[0] >= manifest["pass_rate"] if passing else ci[1] < manifest["pass_rate"]) else "uncertain",
                ci95=list(ci), seed_sd=spread["seed_sd"], seed_se=spread["seed_se"],
                outcome_counts=dict(collections.Counter(row["outcome"] for row in rows)),
                median_seconds=statistics.median(float(row["seconds"]) for row in rows),
                median_winning_seconds=statistics.median([float(row["seconds"]) for row in rows if row["outcome"] == "A"]) if any(row["outcome"] == "A" for row in rows) else None,
                median_left_a=statistics.median(int(row["left_a"]) for row in rows),
                median_left_b=statistics.median(int(row["left_b"]) for row in rows))


def build(manifest, prices, rows):
    if manifest["wood_gold_equivalent"] != .5 or manifest["duration_seconds"] != 180:
        raise ValueError("This audit requires wood = half gold and a 180-second limit")
    groups = collections.defaultdict(list)
    for row in rows:
        groups[row["label"]].append(row)
    wanted = {spec["id"] + "-u" + str(upgrade) for spec in manifest["cases"] for upgrade in spec["upgrade_levels"]}
    if set(groups) != wanted:
        raise ValueError("Matchup labels do not exactly match the concrete manifest")
    cases = []
    for spec in manifest["cases"]:
        case = dict(spec)
        for side in ("a", "b"):
            army = dict(spec[side])
            charged = 0
            for purchase in army.get("purchases", []):
                tiers = prices["research"][purchase["research"]]
                price = next(t for t in tiers if t["level"] == purchase["level"])
                if price["wood"]:
                    raise ValueError("Research wood needs explicit resource accounting")
                charged += price["gold"]
            if charged != army.get("research_gold", 0):
                raise ValueError("Research purchases do not match authoritative prices")
            gold, wood = resources(army, prices)
            army.update(gold=gold, wood=wood, equivalent=gold + wood / 2,
                        description=description(army), image=spec["id"] + "-" + side + ".png")
            case[side] = army
        case["results"] = []
        for upgrade in spec["upgrade_levels"]:
            selected = groups[spec["id"] + "-u" + str(upgrade)]
            for row in selected:
                for side in ("a", "b"):
                    army = case[side]
                    if (int(row["gold_" + side]), int(row["wood_" + side])) != (army["gold"], army["wood"]):
                        raise ValueError(f'Resource mismatch: {spec["id"]} {side}')
                    if float(row["cost_" + side]) != army["equivalent"]:
                        raise ValueError("Gold-equivalent cost mismatch")
                    if row[side] != army["kind"] or int(row["count_" + side]) != army["count"]:
                        raise ValueError("Army composition mismatch")
                    if int(row["upgrade_" + side]) != army.get("upgrade", upgrade):
                        raise ValueError("Upgrade level mismatch")
                    if int(row["research_" + side]) != army.get("research_gold", 0):
                        raise ValueError("Research charge mismatch")
                if int(row["healers"]) != spec["a"].get("healers", 0):
                    raise ValueError("Healer count mismatch")
                if spec["a"].get("healers", 0) and row["healing"] != "true":
                    raise ValueError("Auto Heal must be on")
                if spec["a"].get("summon"):
                    if row["mages_withdraw"] != "true" or int(row["summon_casts_a"]) != spec["a"]["count"]:
                        raise ValueError("Summoners must cast once and withdraw")
                    if row["summon_spell_a"] != spec["a"]["summon"]:
                        raise ValueError("Wrong summon")
            case["results"].append(summarize(spec, selected, upgrade, manifest))
        case["passed"] = all(result["passed"] for result in case["results"])
        case["status"] = "PASS" if case["passed"] else "FAIL"
        case["goal_text"] = GOALS[spec["goal"]]
        cases.append(case)
    return dict(revision=manifest["revision"], art_revision="ec3412a0cc3cbe0b24ba43f16e931d38d3334329",
                battles=len(rows), cells=len(groups), manifest=manifest, cases=cases)


def render_html(report):
    esc = html.escape
    provenance = report.get("provenance", {})
    lineage = (f'<p class="note">The latest simulation refresh reran {provenance["retested_battles"]:,} battles and reused '
               f'{provenance["reused_battles"]:,} results from {esc(provenance["reused_from_game_revision"])}. '
               + esc(provenance["reuse_reason"]) + '</p>') if provenance.get("retested_battles") else ''
    for update in provenance.get("scoring_updates", []):
        lineage += '<p class="note">' + esc(update["description"]) + '</p>'
    parts = ['<!doctype html><meta charset="utf-8"><title>LvD concrete balance rules</title>',
        '<style>body{background:#0e141d;color:#e9edf4;font:16px/1.5 system-ui;margin:40px}a{color:#e5bf78}table{border-collapse:collapse;width:100%;margin:24px 0}td,th{border-bottom:1px solid #334155;padding:16px;text-align:left}th{color:#9dabc0}.fail{background:#652027;color:#fff}.pass{background:#163d34}small{color:#aebcd0}img{width:300px;max-width:100%;display:block}.cost{color:#e7bb66}h2{margin-top:55px}.note{max-width:1100px}</style>',
        '<h1>LvD: concrete balance rules</h1>',
        f'<p>Game revision {esc(report["revision"])} · {report["battles"]:,} battles · {report["cells"]} matchup cells · eight independent seeds, both sides.</p>',
        lineage,
        '<p class="note">Fixed open-field starting formations. Seeds vary combat RNG; side assignments mirror the factions. These are controlled skirmishes, with no randomized maps, economy, new production, tower repairs or reinforcements.</p>',
        '<p class="note">Wood counts as half gold for purchasing comparisons. Both resource totals below are actual gold and wood. Counts are explicit; whole-unit prices rarely permit perfect equality. Existing infrastructure and research are sunk unless specifically charged. U0/U1/U2 are passive upgrade levels, separate from Tech 1/2/3.</p>',
        '<p class="note"><strong>Red FAIL</strong> means the observed criterion is below 75%. PASS is an observed target, not proof of the true win rate. Every result shows a conservative mirrored 95% interval, plus the standard deviation of seed-pair success rates. “Uncertain” means the interval crosses the 75% threshold. A timeout at 180 seconds is never an elimination win. Holds and non-loss goals explicitly allow it; survival goals require 180s or an earlier victory. No forced enemy reacquisition after losing sight.</p>',
        '<p><a href="poster.png">Full poster PNG</a> · <a href="battles.csv">Raw battles</a> · <a href="rules.json">Exact rules</a> · <a href="report.json">Validated results</a></p>',
        '<p>Section posters: ' + ' · '.join(f'<a href="poster-{section.lower().replace(" ", "-")}.png">{esc(section)}</a>' for section in dict.fromkeys(c['section'] for c in report['cases'])) + '</p>']
    section = None
    for case in report["cases"]:
        if case["section"] != section:
            if section: parts.append('</tbody></table>')
            section = case["section"]
            parts.append(f'<h2>{esc(section)}</h2><table><thead><tr><th>Army A</th><th>Required relation and current results</th><th>Army B</th></tr></thead><tbody>')
        def army_cell(side):
            a = case[side]
            text = f'<img src="armies/{esc(a["image"])}" alt="Game render: {esc(a["description"])}"><strong>{esc(a["description"])}</strong><div class="cost">{a["gold"]:,} gold + {a["wood"]:,} wood</div><small>{a["equivalent"]:,.0f} gold-equivalent'
            if a.get("research_gold"): text += f' · includes {a["research_gold"]:,} research gold'
            if a["kind"] == "Spiders": text += ' · unpriced summon test; no independent purchase price'
            if a.get("levels") is not None: text += ' · research ' + esc(str(a["levels"]))
            return '<td>' + text + '</small></td>'
        results = []
        for r in case["results"]:
            c = r["outcome_counts"]
            lo, hi = r["ci95"]
            results.append(f'<div class="{r["status"].lower()}"><strong>U{r["upgrade"]}: {r["status"]}</strong> · goal {r["met"]}/{r["trials"]} ({r["rate"]:.0%})<br>95% CI {lo:.0%}–{hi:.0%} · seed SD ±{r["seed_sd"] * 100:.1f} pp · {r["confidence"]}<br>{c.get("A",0)} A wins / {c.get("B",0)} B wins / {c.get("timeout",0)} timeouts / {c.get("draw",0)} draws · median {r["median_seconds"]:.1f}s</div>')
        parts.append('<tr>' + army_cell('a') + '<td><strong>' + esc(case["title"]) + '</strong><br>Wanted: ' + esc(case["goal_text"]) + '<br>' + ''.join(results) + '<small>' + esc(case["note"]) + '</small></td>' + army_cell('b') + '</tr>')
    parts += ['</tbody></table>', '<p class="note">Equal-number spider goal: at least three of four conventional opponent types meet 75% at each matching upgrade level. The paid four-mage package must pass against every conventional type. Bare-spider prices are not an economic claim. Full mages start at 255 mana, summon once and leave; surviving mages do not prevent a summon defeat. Healers always auto-heal. Catapult dodging and archer kiting/minimum-range approaches are enabled. Towers receive no repairs or support.</p>',
        '<p class="note">Screenshots use actual LvD model assemblies, faction materials, poses and toon renderers. Pixie stitches and typesets the poster. The images are staged full-army screenshots, not battle-outcome screenshots. “Costly but rewarding tech” still needs a numeric economic target; no new building/research payback rule was invented.</p>']
    return '\n'.join(parts)


def main():
    output = Path(sys.argv[1] if len(sys.argv) > 1 else 'tmp/lvd-balance-poster')
    manifest = json.loads((output / 'rules.json').read_text())
    prices = json.loads((output / 'prices.json').read_text())
    with (output / 'battles.csv').open() as f:
        report = build(manifest, prices, list(csv.DictReader(f)))
    if (output / 'provenance.json').exists():
        report['provenance'] = json.loads((output / 'provenance.json').read_text())
    (output / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    (output / 'report.html').write_text(render_html(report))
    for case in report['cases']:
        if not case['poster']: continue
        r = case['results'][0]
        print(f'{case["status"]:4} {case["a"]["description"]:32} {case["goal_text"]:20} {case["b"]["description"]:24} main {r["met"]}/{r["trials"]} median {r["median_seconds"]:.1f}s')


if __name__ == '__main__':
    main()

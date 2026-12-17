"""Validate concrete matchups and produce poster data plus a complete HTML table.

Rebuild a single-revision report with matching game, manifest and prices, nimby.lock
dependencies and a materialized polyworld_art checkout:
  nim c -d:headless --out:tmp/lvd_rules tools/lvd/balance_rules.nim
  mkdir -p tmp/lvd-balance-poster
  cp tools/lvd/balance_rules.json tmp/lvd-balance-poster/rules.json
  tmp/lvd_rules prices tmp/lvd-balance-poster/prices.json
  tmp/lvd_rules concrete tmp/lvd-balance-poster/battles.csv 8
  python3 tools/lvd/concrete_rules_report.py tmp/lvd-balance-poster
  nim c -r tools/lvd/render_armies.nim tmp/lvd-balance-poster/armies
  nim c -r tools/lvd/stitch_poster.nim tmp/lvd-balance-poster

The battle runner uses all available CPU cores by default. Pass --jobs=1 for a
serial run or --jobs=N to cap the number of isolated game processes.
The default concrete manifest measures base levels. Dedicated upgrade
comparisons specify their army levels explicitly.

For the checked-in mixed-revision report, keep the retained CSV rows and root
price table. Run the refreshed cases with --concrete-manifest=PATH, replace only
their CSV rows, and put the matching price export under prices.json's "current"
key for cases marked with that price basis.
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
SUMMONS = {"SpidersSpell": ("spiders", 4), "DaemonSpell": ("daemon", 1),
           "RaiseDeadSpell": ("skeletons", 3)}
GOALS = {"winA": "BEATS", "surviveA": "OUTLASTS 180s", "holdA": "HOLDS AGAINST", "nonLossA": "IS NOT DEFEATED BY"}
POSTER_LINKS = (
    '<p><a href="poster-tier-1.png">Tier 1 battle poster</a> · '
    '<a href="poster-tier-2.png">Tier 2 battle poster</a> · '
    '<a href="poster-tier-3.png">Tier 3 battle poster</a> · '
    '<a href="poster-build-orders.png">Build orders poster</a> · '
    '<a href="poster-upgrades-break-even.png">Upgrade break-even poster</a></p>'
)


def research_label(army):
    names = {"TemperedEdges": "weapon", "KeenflightArrows": "weapon",
             "RunedPlating": "armor", "WindrunnerTraining": "riding"}
    if army.get('levels') is not None:
        return ', '.join(f'{names.get(kind, kind)} {level}' for kind, level in army['levels'].items())
    if 'upgrade' in army:
        return 'U' + str(army['upgrade'])
    return ''


def resources(army, prices):
    price = prices["forces"][army["kind"]]
    gold, wood = price["gold"] * army["count"], price["wood"] * army["count"]
    for name, key in [("Necrolytes", "healers"), ("Soldiers", "soldiers")]:
        extra = prices["forces"][name]
        gold += extra["gold"] * army.get(key, 0)
        wood += extra["wood"] * army.get(key, 0)
    return gold + army.get("research_gold", 0), wood


def description(army, current_labels=False):
    name = NAMES[army["kind"]]
    spell = army.get("summon")
    if spell == "RaiseDeadSpell":
        name = "necrolytes"
    elif spell and current_labels:
        name = "warlocks"
    parts = [f'{army["count"]} {name if army["count"] != 1 else name.rstrip("s")}']
    for key, name in [("soldiers", "soldiers"), ("healers", "healer")]:
        if army.get(key):
            parts.append(f'{army[key]} {name if army[key] == 1 else name.rstrip("s") + "s"}')
    if spell:
        summon, per_caster = SUMMONS[spell]
        return f'{parts[0]} → {army["count"] * per_caster} {summon}'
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


def rule_catalog(manifest, cases):
    """Summarize active rules, including the majority-of-types target."""
    result = []
    for spec in manifest.get("rule_groups", []):
        selected = [c for c in cases if not c.get("diagnostic") and not c.get("archived") and
                    (c["id"] in spec["case_ids"] if "case_ids" in spec else c.get("rule_id") == spec["id"])]
        if not selected:
            raise ValueError("Rule has no concrete matchups: " + spec["id"])
        met = sum(c["passed"] for c in selected)
        target = len(selected) // 2 + 1 if spec["aggregation"] == "majority" else len(selected)
        status = "PASS" if met >= target else "PARTIAL" if met else "FAIL"
        result.append(dict(spec, status=status, met=met, target=target, cases=len(selected),
                           case_ids=[c["id"] for c in selected]))
    return result


def validate_summon(row, army, side):
    spell = army.get("summon")
    if not spell:
        return
    if row["mages_withdraw"] != "true" or int(row[f"summon_casts_{side}"]) != army["count"]:
        raise ValueError("Summoners must cast once and withdraw")
    if row[f"summon_spell_{side}"] != spell:
        raise ValueError("Wrong summon")
    if spell == "RaiseDeadSpell":
        expected = army["count"] * SUMMONS[spell][1]
        if int(row[f"corpses_staged_{side}"]) != army["corpses"] or army["corpses"] != expected:
            raise ValueError("Wrong staged corpse count")
        if int(row[f"skeletons_{side}"]) != expected:
            raise ValueError("Every staged corpse must produce one skeleton")
        survivors = int(row[f"live_skeletons_{side}"])
        if not 0 <= survivors <= expected or survivors != int(row[f"left_{side}"]):
            raise ValueError("Only skeletons may count as survivors of the Raise Dead army")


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
        current = spec.get("price_basis") == "current"
        case_prices = prices.get("current", prices) if current else prices
        for side in ("a", "b"):
            army = dict(spec[side])
            charged = 0
            for purchase in army.get("purchases", []):
                tiers = case_prices["research"][purchase["research"]]
                price = next(t for t in tiers if t["level"] == purchase["level"])
                if price["wood"]:
                    raise ValueError("Research wood needs explicit resource accounting")
                charged += price["gold"]
            if charged != army.get("research_gold", 0):
                raise ValueError("Research purchases do not match authoritative prices")
            gold, wood = resources(army, case_prices)
            army.update(gold=gold, wood=wood, equivalent=gold + wood / 2,
                        description=description(army), image=spec["id"] + "-" + side + ".png")
            if current and army.get("summon") and not charged:
                research = army["summon"].removesuffix("Spell") + "Research"
                army["unlock_gold"] = case_prices["research"][research][0]["gold"]
            if "budget_gold_equivalent" in spec:
                cap = spec["budget_gold_equivalent"]
                unit = case_prices["forces"][army["kind"]]
                if not army["equivalent"] <= cap < army["equivalent"] + unit["gold"] + unit["wood"] / 2:
                    raise ValueError(f'{spec["id"]} {side} must field the largest army within budget')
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
                    validate_summon(row, army, side)
                if int(row["healers"]) != spec["a"].get("healers", 0):
                    raise ValueError("Healer count mismatch")
                if spec["a"].get("healers", 0) and row["healing"] != "true":
                    raise ValueError("Auto Heal must be on")
            case["results"].append(summarize(spec, selected, upgrade, manifest))
        case["passed"] = all(result["passed"] for result in case["results"])
        case["status"] = "PASS" if case["passed"] else "FAIL"
        case["goal_text"] = GOALS[spec["goal"]]
        cases.append(case)
    panel_names = set(manifest.get("poster_panels", []))
    if panel_names:
        for case in cases:
            if case["poster"] and case.get("poster_panel") not in panel_names:
                raise ValueError("Poster would omit case: " + case["id"])
    return dict(revision=manifest["revision"], art_revision="ec3412a0cc3cbe0b24ba43f16e931d38d3334329",
                battles=len(rows), cells=len(groups), manifest=manifest, cases=cases,
                rule_catalog=rule_catalog(manifest, cases), design_goals=manifest.get("design_goals", []))


def render_rule_table(report):
    esc = html.escape
    cases = {c["id"]: c for c in report["cases"]}
    parts = ['<!doctype html><meta charset="utf-8"><title>LvD balance rules</title>',
             '<style>body{font:16px/1.45 system-ui;background:#0c131c;color:#edf1f7;margin:36px}a{color:#e8be72}table{border-collapse:collapse;width:100%}td,th{border-bottom:1px solid #344154;padding:14px;text-align:left;vertical-align:top}.PASS{color:#7ed3aa}.FAIL{color:#ff7a83}.PARTIAL{color:#e8be72}.unmeasured{color:#aab6c9}li{margin:5px 0}</style>',
             '<h1>Balance rules</h1>',
             POSTER_LINKS,
             '<p><a href="report.html">Matchup results and costs</a> · <a href="poster.png">Archived combined poster</a></p>',
             f'<p>{revision_summary(report)}</p>',
             '<p>PASS requires 75% at every shown upgrade level.</p>',
             '<table><tr><th>Rule</th><th>Exact armies / required outcome</th><th>Result</th></tr>']
    for group in report.get('rule_catalog', []):
        entries=[]
        for id in group['case_ids']:
            c=cases[id]
            def army_label(side):
                tag=research_label(c[side])
                return description(c[side], current_labels=True) + (' [' + tag + ']' if tag else '')
            label=army_label('a')+' '+c['goal_text'].lower()+' '+army_label('b')
            entries.append(f'<li><a href="report.html#{esc(id)}">{esc(label)}</a></li>')
        matchups='<ul>'+''.join(entries)+'</ul>'
        if len(entries)>6:matchups=f'<details><summary>{len(entries)} exact upgrade matchups</summary>{matchups}</details>'
        parts.append(f'<tr><td>{esc(group["title"])}</td><td>{matchups}</td><td class="{group["status"]}"><b>{group["status"]}</b><br>{group["met"]}/{group["cases"]} matchups; need {group["target"]}</td></tr>')
    for goal in report.get('design_goals', []):
        if goal.get('archived'):
            continue
        parts.append(f'<tr class="unmeasured"><td>{esc(goal["title"])}</td><td>{esc(goal["description"])}</td><td>{esc(goal["status"])}</td></tr>')
    parts.append('</table>')
    return '\n'.join(parts)


def render_matchups(cases):
    esc = html.escape
    parts = []
    section = None
    for case in cases:
        if case["section"] != section:
            if section: parts.append('</tbody></table>')
            section = case["section"]
            parts.append(f'<h2>{esc(section)}</h2><table><thead><tr><th>Army A</th><th>Required relation and benchmark results</th><th>Army B</th></tr></thead><tbody>')
        def army_cell(side):
            a = case[side]
            label = esc(description(a, current_labels=True))
            text = f'<img src="armies/{esc(a["image"])}" alt="Game render: {label}"><strong>{label}</strong><div class="cost">{a["gold"]:,} gold + {a["wood"]:,} wood</div><small>{a["equivalent"]:,.0f} gold-equivalent'
            if a.get("research_gold"): text += f' · includes {a["research_gold"]:,} research gold'
            if a.get("unlock_gold"): text += f' · {a["unlock_gold"]:,} gold unlock already owned'
            if a["kind"] == "Spiders": text += ' · unpriced summon test; no independent purchase price'
            if a.get("levels") is not None: text += ' · ' + esc(research_label(a))
            return '<td>' + text + '</small></td>'
        results = []
        for r in case["results"]:
            c = r["outcome_counts"]
            lo, hi = r["ci95"]
            results.append(f'<div class="{r["status"].lower()}"><strong>U{r["upgrade"]}: {r["status"]}</strong> · goal {r["met"]}/{r["trials"]} ({r["rate"]:.0%})<br>95% CI {lo:.0%}–{hi:.0%} · seed SD ±{r["seed_sd"] * 100:.1f} pp · {r["confidence"]}<br>{c.get("A",0)} A wins / {c.get("B",0)} B wins / {c.get("timeout",0)} timeouts / {c.get("draw",0)} draws · median {r["median_seconds"]:.1f}s</div>')
        parts.append('<tr id="' + esc(case['id']) + '">' + army_cell('a') + '<td><strong>' + esc(case["title"]) + '</strong><br>Wanted: ' + esc(case["goal_text"]) + '<br>' + ''.join(results) + '<small>' + esc(case["note"]) + '</small></td>' + army_cell('b') + '</tr>')
    if section:
        parts.append('</tbody></table>')
    return parts


def revision_summary(report):
    provenance = report.get("provenance", {})
    if not provenance.get("refreshed_scope"):
        return f'Game {html.escape(report["revision"])}'
    scope = html.escape(provenance["refreshed_scope"])
    updated = html.escape(provenance["game_revision"])
    summary = f'{scope} tested on {updated}'
    if provenance.get("retained_scopes"):
        retained = " · ".join(f'{html.escape(entry["scope"])}: {html.escape(entry["game_revision"])}'
                              for entry in provenance["retained_scopes"])
        summary += f' · {retained}'
    else:
        previous = html.escape(provenance["reused_from_game_revision"])
        summary += f' · retained matchups use {previous} balance and prices'
    if price_update := provenance.get("price_update"):
        price_revision = html.escape(price_update["game_revision"])
        summary += f' · Tier 3 unlock prices from {price_revision} shown with recorded battle results'
    return summary


def render_html(report):
    active = [case for case in report["cases"] if not case.get("archived")]
    archived = [case for case in report["cases"] if case.get("archived")]
    battles = sum(result["trials"] for case in active for result in case["results"])
    cells = sum(len(case["results"]) for case in active)
    parts = ['<!doctype html><meta charset="utf-8"><title>LvD matchup results</title>',
        '<style>body{background:#0e141d;color:#e9edf4;font:16px/1.5 system-ui;margin:40px}a{color:#e5bf78}table{border-collapse:collapse;width:100%;margin:24px 0}td,th{border-bottom:1px solid #334155;padding:16px;text-align:left}th{color:#9dabc0}.fail{background:#652027;color:#fff}.pass{background:#163d34}small{color:#aebcd0}img{width:300px;max-width:100%;display:block}.cost{color:#e7bb66}h2{margin-top:55px}.note{max-width:1100px}</style>',
        '<h1>LvD matchup results</h1>', POSTER_LINKS,
        f'<p>{revision_summary(report)} · {battles:,} active battles · {cells} matchup cells</p>',
        '<p><a href="rules-table.html">Balance rules</a> · <a href="poster.png">Archived combined poster</a> · <a href="battles.csv">Raw battles</a> · <a href="rules.json">Rule definitions</a> · <a href="report.json">Validated results</a></p>',
        '<details class="note"><summary>Test conditions and scoring</summary>',
        '<p>Fixed open-field formations use eight seeds and both faction assignments. The arena excludes new production, reinforcements and tower repairs. Auto Heal, archer kiting and catapult dodging are enabled. Summoners cast once at full mana and leave.</p>',
        '<p>PASS means at least 75% observed success. “Uncertain” marks an interval that crosses 75%. A hold permits a draw or timeout. A survival target requires 180 seconds or a win. A win requires elimination.</p>',
        '<p>Wood counts as half gold. Existing infrastructure and research are included only where a matchup explicitly charges for them. U0/U1/U2 refer to passive upgrades.</p>',
        '<p>Displayed Tier 3 matches use fixed formations and current fielded-army prices. One-time spell unlocks are already owned and listed separately.</p>',
        '</details>']
    parts.extend(render_matchups(active))
    if archived:
        parts.append(f'<details><summary>Archived matchups ({len(archived)})</summary>')
        parts.extend(render_matchups(archived))
        parts.append('</details>')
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
    (output / 'rules-table.html').write_text(render_rule_table(report))
    for case in report['cases']:
        if not case['poster']: continue
        r = case['results'][0]
        print(f'{case["status"]:4} {case["a"]["description"]:32} {case["goal_text"]:20} {case["b"]["description"]:24} main {r["met"]}/{r["trials"]} median {r["median_seconds"]:.1f}s')


if __name__ == '__main__':
    main()

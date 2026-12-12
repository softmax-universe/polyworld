"""Report hypothetical healing research prices without changing balance rules.

python3 tools/lvd/healing_price_report.py STUDY.csv REPORT.html
"""
import argparse
import collections
import json
from pathlib import Path

from balance_rules_report import (load, seed_uncertainty, mirrored_interval,
                                  rate_label, interval_label, table, MIN_WIN_RATE)


def analyze(groups):
    pricing = collections.defaultdict(dict)
    raw = collections.defaultdict(list)
    for (rule, _), rows in groups.items():
        if rule != "healing-price-study":
            continue
        r = rows[0]
        n, h = int(r["count_a"]), int(r["healers"])
        fee, building = int(r["research_a"]), int(r.get("infrastructure_a", 0))
        upgrade = int(r["upgrade_a"])
        if n <= 0 or h * 5 != n or r["a"] != "Archers" or r["b"] != "Archers" or r["healing"] != "true":
            raise ValueError("Price studies require a 5:1 archer/healer composition versus pure archers")
        if r["upgrade_a"] != r["upgrade_b"] or upgrade not in (0, 1, 2):
            raise ValueError("Both armies need the same passive upgrade level")
        key = n, h, fee, building
        if upgrade in pricing[key]:
            raise ValueError(f"Duplicate price/army/upgrade case: {key}, {upgrade}")
        count = int(r["count_b"])
        cost_a, cost_b = float(r["cost_a"]), float(r["cost_b"])
        archer_price = cost_b / count
        healer_price = (cost_a - n * archer_price - fee - building) / h
        if archer_price <= 0 or healer_price <= 0 or cost_b > cost_a or cost_a - cost_b >= archer_price:
            raise ValueError("Opponent must buy the largest whole archer army within the same total budget")
        wins = sum(x["outcome"] == "A" for x in rows)
        noise = seed_uncertainty([rows], lambda x: x["outcome"] == "A")
        ci = mirrored_interval(rows, lambda x: x["outcome"] == "A")
        pricing[key][upgrade] = dict(wins=wins, trials=len(rows), rate=wins / len(rows), ci95=ci,
                                    opponent_archers=count, cost_a=cost_a, cost_b=cost_b,
                                    archer_price=archer_price, healer_price=healer_price, **noise)
        raw[key].append(rows)
    result = []
    for (n, h, fee, building), upgrades in sorted(pricing.items()):
        if set(upgrades) != {0, 1, 2}:
            raise ValueError("Each army/price combination needs all three upgrade levels")
        if len({(v["opponent_archers"], v["cost_a"], v["cost_b"]) for v in upgrades.values()}) != 1:
            raise ValueError("Upgrade levels changed the purchase budget")
        seed_sets = [{(x["seed"], x["mirror"]) for x in rows} for rows in raw[(n, h, fee, building)]]
        if any(pairs != seed_sets[0] for pairs in seed_sets):
            raise ValueError("Match seeds across upgrade levels before averaging a price/army result")
        wins = sum(v["wins"] for v in upgrades.values())
        trials = sum(v["trials"] for v in upgrades.values())
        result.append(dict(archers=n, healers=h, research=fee, infrastructure=building,
                           opponent_archers=upgrades[0]["opponent_archers"], budget=upgrades[0]["cost_a"],
                           passes_screen=all(v["rate"] >= MIN_WIN_RATE for v in upgrades.values()),
                           overall_rate=wins / trials, total_wins=wins, total_trials=trials,
                           overall_uncertainty=seed_uncertainty(raw[(n, h, fee, building)], lambda x: x["outcome"] == "A"),
                           upgrades=upgrades))
    if not result:
        raise ValueError("No healing price studies")
    return result


def render_group(rows):
    return table(["Archers + healers", "Research fee", "New building cost", "Total budget", "Pure archers", "Upgrade 0 wins ± SE", "Upgrade 1 wins ± SE", "Upgrade 2 wins ± SE", "Meets 75% at every level"],
                 [(f'{r["archers"]} + {r["healers"]}', r["research"], r["infrastructure"], f'{r["budget"]:,.0f}', r["opponent_archers"],
                   *[rate_label(r["upgrades"][u]["rate"], r["upgrades"][u]["seed_se"]) for u in (0, 1, 2)],
                   "Yes" if r["passes_screen"] else "No") for r in rows])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv")
    parser.add_argument("html")
    parser.add_argument("--current-price", type=int, default=750,
                        help="Current healing research gold price (default: 750)")
    args = parser.parse_args()
    groups = load(args.csv, balanced_within_rule=False)
    result = analyze(groups)
    first_passing = []
    for fee in sorted({r["research"] for r in result if r["infrastructure"] == 0}):
        candidates = [r for r in result if r["research"] == fee and r["infrastructure"] == 0 and r["passes_screen"]]
        if candidates: first_passing.append(min(candidates, key=lambda r: r["archers"]))
    detail = []
    for r in result:
        for u, v in r["upgrades"].items():
            detail.append((r["archers"], r["healers"], r["research"], r["infrastructure"], u,
                           f'{v["wins"]}/{v["trials"]}', rate_label(v["rate"], v["seed_se"]), interval_label(v["ci95"])))
    parts = ["<!doctype html><html><meta charset='utf-8'><title>Healing research price study</title>",
             "<style>body{font:15px/1.5 system-ui;margin:30px;max-width:1500px}table{border-collapse:collapse;width:100%;margin:20px 0}th,td{border:1px solid #ccd3da;padding:7px;text-align:left}th{background:#edf2f6}h2{margin-top:35px}</style>",
             "<h1>When does healing research pay for itself?</h1>",
             "<p>Hypothetical research prices; game values remain unchanged. Archers cost 475 gold-equivalent and Necrolytes 700, valuing wood at half a gold. One fresh 85-mana healer per five archers. Healers retain the existing attack-and-heal orders. Both armies have the same passive upgrade level, with levels 0/1/2 shown separately. Archers use the audit's kiting policy. No raising or other caster spells.</p>",
             "<p>The archer-only opponent buys the largest whole army within the mixed army's total unit + research + stated building budget; unspent resources do not fight. All required production already exists except where a new Church is explicitly charged (800 gold + 500 wood = 1,050 gold-equivalent, assuming Barracks and Lumber Mill already exist). Shared research is charged once; each healer is paid for. Queue time, research time, supply, worker opportunity cost and mana charging are excluded.</p>",
             "<p>Single-battle screening target: at least 75% observed elimination wins at every upgrade level. The 180-second timeouts do not count as wins. Cases start with four seeds and mirrored side assignments; selected price/army boundaries are extended to sixteen seeds. Existing endpoint results reuse the same first four seeds. Exact counts are shown below. ± means one seed-aware standard error in percentage points; per-case conservative 95% intervals appear below. These are tested price/army brackets, not exact universal break-even prices. A permanent research unlock can also provide value over later battles, which this first-battle comparison does not measure.</p>",
             "<h2>First tested army meeting the target at each price (Church already owned)</h2>",
             table(["Research price", "Archers + healers", "Pure archers", "Total wins", "Mean win rate ± SE"],
                   [(r["research"], f'{r["archers"]} + {r["healers"]}', r["opponent_archers"],
                     f'{r["total_wins"]}/{r["total_trials"]}', rate_label(r["overall_rate"], r["overall_uncertainty"]["seed_se"])) for r in first_passing]),
             f"<h2>Current {args.current_price:,} research price; Church already owned</h2>",
             render_group([r for r in result if r["research"] == args.current_price and r["infrastructure"] == 0]),
             "<h2>Other tested research prices; Church already owned</h2>",
             render_group([r for r in result if r["research"] != args.current_price and r["infrastructure"] == 0]),
             "<h2>Tested research prices plus a new Church</h2>",
             render_group([r for r in result if r["infrastructure"] > 0]),
             "<h2>Individual case confidence ranges</h2>",
             table(["Archers", "Healers", "Research", "New buildings", "Upgrade level", "Wins", "Win rate ± SE", "95% interval"], detail), "</html>"]
    Path(args.html).write_text("\n".join(parts))
    payload = dict(cases=len(groups), battles=sum(map(len, groups.values())), first_tested_passing=first_passing, results=result)
    Path(args.html).with_suffix(".json").write_text(json.dumps(payload, indent=2))
    for r in result:
        rates = " / ".join(f'{r["upgrades"][u]["wins"]}/{r["upgrades"][u]["trials"]}' for u in (0, 1, 2))
        print(f'{r["archers"]}+{r["healers"]}, fee {r["research"]}, buildings {r["infrastructure"]}, vs {r["opponent_archers"]}: {rates}; screen={r["passes_screen"]}')


if __name__ == "__main__":
    main()

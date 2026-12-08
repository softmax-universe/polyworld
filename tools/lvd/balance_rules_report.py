"""Summarize balance_rules.nim CSV without treating combat timeouts as wins.

python3 tools/lvd/balance_rules_report.py RESULTS.csv REPORT.html --stats STATS.csv
"""
import argparse
import collections
import csv
import html
import json
from pathlib import Path

MIN_WIN_RATE = 0.75


def load(path):
    groups = collections.defaultdict(list)
    seen = set()
    for row in csv.DictReader(Path(path).open()):
        key = (row["rule"], row["label"], int(row["seed"]), int(row["mirror"]))
        if key in seen:
            raise ValueError(f"Duplicate trial: {key}")
        seen.add(key)
        if row["outcome"] not in {"A", "B", "timeout", "draw"}:
            raise ValueError(f"Invalid outcome: {row['outcome']}")
        if key[3] not in (0, 1):
            raise ValueError(f"Invalid side assignment: {key}")
        groups[key[:2]].append(row)
    samples = None
    for key, rows in groups.items():
        pairs = {(int(r["seed"]), int(r["mirror"])) for r in rows}
        expected = {(s, m) for s in range(1, max(s for s, _ in pairs) + 1) for m in (0, 1)}
        if pairs != expected:
            raise ValueError(f"Incomplete mirrored seed set: {key}")
        if samples is None:
            samples = pairs
        elif pairs != samples:
            raise ValueError(f"Inconsistent samples: {key}")
    if not groups:
        raise ValueError("No completed battles")
    return groups


def summarize(groups):
    definitions = [
        ("Archers beat soldiers at equal cost", "archers-soldiers", lambda r: r["label"].startswith("1x-"), "A"),
        ("Soldiers at 2x cost beat archers", "archers-soldiers", lambda r: r["label"].startswith("2x-"), "B"),
        ("Soldiers at 3x cost beat archers", "archers-soldiers", lambda r: r["label"].startswith("3x-"), "B"),
        ("Every mobile combat type beats catapults at cost", "units-catapult", lambda r: True, "A"),
        ("Catapults beat towers worth 2x their cost", "siege-towers", lambda r: "-x0-" in r["label"], "A"),
        ("Towers hold against non-siege at equal cost", "units-towers", lambda r: "-x1-" in r["label"], "hold"),
        ("Non-siege at 2x cost can take towers", "units-towers", lambda r: "-x2-" in r["label"], "A"),
        ("1 healer per 5 troops beats pure troops at cost", "healer-value", lambda r: r["healing"] == "true" and r["a"] not in {"Riders", "Necrolytes"}, "A"),
        ("First healer package, including 3000 research", "healer-unlock", lambda r: True, "A"),
        ("Upgrades beat extra units at army size 15", "upgrade-value", lambda r: "-n15-" in r["label"], "A"),
        ("Upgrades beat extra units at army size 30", "upgrade-value", lambda r: "-n30-" in r["label"], "A"),
        ("Riders beat archers at equal cost", "riders-archers", lambda r: True, "A"),
        ("Base riders cannot beat fully upgraded archers at total cost", "upgraded-archers-base-riders", lambda r: True, "not-B"),
        ("Mixed soldiers/archers beat pure soldiers", "mixed-army", lambda r: r["b"] == "Soldiers", "A"),
        ("Mixed soldiers/archers beat pure archers", "mixed-army", lambda r: r["b"] == "Archers", "A"),
    ]
    result = []
    for title, rule, select, goal in definitions:
        cells = [rs for (kind, _), rs in groups.items() if kind == rule and select(rs[0])]
        def success(r):
            if goal == "hold": return r["outcome"] != "A"
            if goal == "not-B": return r["outcome"] != "B"
            return r["outcome"] == goal
        count = sum(len(rs) for rs in cells)
        met = sum(sum(map(success, rs)) / len(rs) >= MIN_WIN_RATE for rs in cells)
        rate = sum(sum(map(success, rs)) for rs in cells) / count if count else 0
        timeouts = sum(r["outcome"] == "timeout" for rs in cells for r in rs)
        status = "Untested" if not cells else "Pass" if met == len(cells) else "Partial" if met else "Fail"
        result.append(dict(rule=title, status=status, met=met, cells=len(cells), rate=rate,
                           criterion="holds" if goal == "hold" else "non-losses" if goal == "not-B" else "wins",
                           battles=count, timeouts=timeouts))
    return result


def table(headers, rows):
    return "<table><thead><tr>" + "".join(f"<th>{html.escape(str(h))}</th>" for h in headers) + "</tr></thead><tbody>" + "".join(
        "<tr>" + "".join(f"<td>{html.escape(str(x))}</td>" for x in row) + "</tr>" for row in rows
    ) + "</tbody></table>"


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("csv")
    ap.add_argument("html")
    ap.add_argument("--stats")
    ap.add_argument("--revision", default="unspecified")
    args = ap.parse_args()
    groups = load(args.csv)
    summary = summarize(groups)
    total = sum(map(len, groups.values()))
    parts = ["<!doctype html><html><meta charset='utf-8'><title>LvD balance rules audit</title>",
             "<style>body{font:15px/1.5 system-ui;margin:32px;max-width:1500px;color:#20252b}table{border-collapse:collapse;margin:20px 0;width:100%}th,td{border:1px solid #d6dce1;padding:7px;text-align:left}th{background:#eef2f5}tbody tr:nth-child(even){background:#f8fafb}code{background:#eef2f5;padding:2px 4px}h2{margin-top:40px}</style>",
             "<h1>LvD balance rules audit</h1>",
             f"<p>Baseline {html.escape(args.revision)}. {total:,} battles, {len(groups)} matchup cells. Gold-equivalent cost = gold + wood / 2. Current game balance only.</p>",
             "<p>Open field; 24-tile approach; actual attack, movement, mana, cooldown, fog, misses, projectiles, splash and catapult dodging. Archers kite visible melee and close inside catapult minimum range. Riders accelerate through the approach normally. Mixed formations start with soldiers two tiles ahead of archers, then use ordinary soldier attack-move and the same archer controller. No coordinated formation-holding micro is added.</p>",
             "<p>16 seeds and both side assignments per cell in the full study. Battles end after elimination or 180 simulation seconds. A timeout is never an elimination win. Tower holds and the base-rider non-loss condition explicitly count failure to breach/defeat, with timeouts still shown separately. Adjacent whole-unit counts bracket nonintegral purchase budgets. Two army sizes and tech levels 0/1/2 are tested.</p>",
             "<p>Pass means every tested cell reaches 75% for its stated criterion; partial means some cells do; fail means none do. These are diagnostic soft targets, not universal game-win guarantees. Small mismatches around an indivisible unit price are visible in the detailed costs.</p>",
             "<p>All Necrolytes in the primary comparisons have Auto Heal enabled and healing unlocked. Heal-off support rows are separate diagnostic controls. Fresh mana is 85. Healing research is a sunk cost except in the explicitly charged first-unlock study. Ordinary army costs exclude production buildings, queue time and existing passive research. Upgrade-value tests charge the newly purchased research and give both sides the previous level of that category. Other categories remain at zero in those tests. Caster spells other than healing, workers, free summons, repairs and tower support armies are outside this audit. Necrolytes are not treated as a separate core troop type for the 1:5 healer rule.</p>",
             "<h2>Rule results</h2>",
             table(["Rule", "Status", "Cells meeting 75%", "Overall criterion rate", "Timeouts / trials"],
                   [(r["rule"], r["status"], f'{r["met"]}/{r["cells"]}', f'{r["rate"]:.1%} {r["criterion"]}', f'{r["timeouts"]}/{r["battles"]}') for r in summary])]
    stats = list(csv.DictReader(Path(args.stats).open())) if args.stats else []
    if stats:
        growth = []
        for kind in dict.fromkeys(r["kind"] for r in stats):
            rs = sorted((r for r in stats if r["kind"] == kind), key=lambda r: int(r["tier"]))
            ds = [(int(r["basic_tenths"]) + int(r["piercing_tenths"])) / 10 for r in rs]
            first, second = ds[1] / ds[0] - 1, ds[2] / ds[1] - 1
            status = "N/A" if kind == "CatapultUnit" else "Pass" if .20 <= first <= .30 and .40 <= second <= .60 else "Fail"
            growth.append((kind, " / ".join(f"{d:g}" for d in ds), f"{first:.1%}", f"{second:.1%}", status))
        parts += ["<h2>Damage-upgrade progression</h2><p>Nominal successful-hit damage against zero armor. Armor changes effective basic damage by target, so these percentages are not universal DPS gains. Catapults have no weapon upgrade. Target: first +20–30%, second +40–60%.</p>",
                  table(["Unit", "Damage by tier", "First increase", "Second increase", "Target"], growth)]
    parts.append("<h2>Detailed matchup cells</h2>")
    for rule in dict.fromkeys(k[0] for k in groups):
        details = []
        for (kind, label), rs in groups.items():
            if kind != rule: continue
            r = rs[0]
            outcomes = collections.Counter(x["outcome"] for x in rs)
            details.append((label, f'{r["cost_a"]} / {r["cost_b"]}', outcomes["A"], outcomes["B"], outcomes["timeout"], outcomes["draw"], f'{sum(int(x["healed"]) for x in rs)/len(rs):.1f}'))
        parts += [f"<h3>{html.escape(rule)}</h3>", table(["Matchup (A first)", "Cost A / B", "A wins", "B wins", "Timeout", "Draw", "Recorded support HP healed"], details)]
    parts.append("</html>")
    Path(args.html).write_text("\n".join(parts))
    Path(args.html).with_suffix(".json").write_text(json.dumps(dict(revision=args.revision, battles=total, cells=len(groups), summary=summary), indent=2))
    print(f"{total:,} battles; {len(groups)} cells; {len(next(iter(groups.values())))} trials per cell")
    print("| Rule | Status | Cells meeting 75% | Criterion rate |")
    print("|---|---|---:|---:|")
    for r in summary:
        print(f'| {r["rule"]} | {r["status"]} | {r["met"]}/{r["cells"]} | {r["rate"]:.1%} {r["criterion"]} |')


if __name__ == "__main__":
    main()

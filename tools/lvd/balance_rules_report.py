"""Summarize balance_rules.nim CSV without treating combat timeouts as wins.

python3 tools/lvd/balance_rules_report.py RESULTS.csv REPORT.html --stats STATS.csv
"""
import argparse
import collections
import csv
import html
import json
import math
import re
import statistics
from pathlib import Path

MIN_WIN_RATE = 0.75
EXCLUDED_COMBAT_FORCES = {"Mages", "Necrolytes"}
EXCLUDED_COMBAT_STATS = {"MageUnit", "ClericUnit"}
SURVIVAL_SECONDS = 180


def army_outlasts(row, side="a"):
    """A survivor at 180 seconds or an earlier elimination victory passes."""
    other = "b" if side == "a" else "a"
    if int(row["left_" + side]) <= 0:
        return False
    if row["outcome"] == side.upper() and int(row["left_" + other]) == 0:
        return True
    return row["outcome"] == "timeout" and float(row["seconds"]) >= SURVIVAL_SECONDS


def soldiers_outlast_archers(row):
    """A = archers, B = soldiers. Early elimination or 180s survival passes."""
    return army_outlasts(row, "b")


def normalize_upgrade_terms(row):
    """Read historical 'tech' columns as passive upgrades, not tech stages."""
    for side in ("a", "b"):
        new, old = row.get(f"upgrade_{side}"), row.get(f"tech_{side}")
        if new not in (None, "") and old not in (None, "") and new != old:
            raise ValueError(f"Conflicting passive upgrade columns for side {side}")
        row[f"upgrade_{side}"] = new if new not in (None, "") else old or ""
        row.pop(f"tech_{side}", None)
    row["label"] = re.sub(r"(?<=-)tier([012])(?=-|$)", r"upgrade\1", row["label"])
    row["label"] = re.sub(r"(?<=-)t([012])(?=-|$)", r"u\1", row["label"])
    return row


def tech_stage(force, healers=0):
    if force in {"GuardTowers", "CannonTowers"}: return "Defense"
    stage = {"Soldiers": 1, "Archers": 1, "Riders": 2, "Catapults": 2,
             "Necrolytes": 2, "Spiders": 3, "Mages": 3, "Daemons": 3, "Skeletons": 3}.get(force)
    if stage is None: return "Unspecified"
    if int(healers or 0): stage = max(stage, 2)
    return f"Tech {stage}"


def seed_uncertainty(cells, success):
    """Use seeds as independent blocks; retain mirrors/shared seeds together."""
    by_seed = collections.defaultdict(list)
    for rows in cells:
        for row in rows:
            by_seed[int(row["seed"])].append(float(success(row)))
    means = [statistics.mean(values) for values in by_seed.values()]
    sd = statistics.stdev(means) if len(means) > 1 else None
    return dict(seed_count=len(means), seed_sd=sd,
                seed_se=sd / math.sqrt(len(means)) if sd is not None else None)


def exact_binomial_interval(wins, trials, alpha=0.05):
    """Clopper-Pearson limits by inversion of binomial tails; no dependencies."""
    if not 0 <= wins <= trials or trials < 1 or not 0 < alpha < 1:
        raise ValueError("Invalid binomial interval arguments")
    weights = [math.factorial(trials) // (math.factorial(j) * math.factorial(trials - j))
               for j in range(trials + 1)]
    def tail(p, start, end):
        return sum(weights[j] * p ** j * (1 - p) ** (trials - j)
                   for j in range(start, end + 1))
    lower, upper = 0.0, 1.0
    if wins:
        lo, hi = 0.0, 1.0
        for _ in range(60):
            mid = (lo + hi) / 2
            if tail(mid, wins, trials) < alpha / 2: lo = mid
            else: hi = mid
        lower = (lo + hi) / 2
    if wins < trials:
        lo, hi = 0.0, 1.0
        for _ in range(60):
            mid = (lo + hi) / 2
            if tail(mid, 0, wins) > alpha / 2: lo = mid
            else: hi = mid
        upper = (lo + hi) / 2
    return lower, upper


def mirrored_interval(rows, success, alpha=0.05):
    """Conservative per-cell CI without assuming independent mirrored games.

    Compute exact (1-alpha/2) intervals in each owner assignment, then average
    endpoints. Bonferroni gives at least 1-alpha coverage for their mean even
    if outcomes in the two assignments correlate within each seed. This is a
    per-matchup interval, not simultaneous coverage across the entire catalog.
    """
    bounds = []
    for mirror in (0, 1):
        selected = [r for r in rows if int(r["mirror"]) == mirror]
        bounds.append(exact_binomial_interval(sum(map(success, selected)), len(selected), alpha / 2))
    return tuple(statistics.mean(bound[i] for bound in bounds) for i in (0, 1))


def rate_label(rate, se):
    spread = f"{se * 100:.1f} pp" if se is not None else "unavailable"
    return f"{rate:.1%} ± {spread} SE"


def interval_label(interval):
    return f"{interval[0]:.1%}–{interval[1]:.1%}"


def load(path, balanced_within_rule=True):
    groups = collections.defaultdict(list)
    seen = set()
    with Path(path).open() as source:
        records = list(csv.DictReader(source))
    for row in records:
        row = normalize_upgrade_terms(row)
        key = (row["rule"], row["label"], int(row["seed"]), int(row["mirror"]))
        if row["outcome"] not in {"A", "B", "timeout", "draw"}:
            raise ValueError(f"Invalid outcome: {row['outcome']}")
        if key[3] not in (0, 1):
            raise ValueError(f"Invalid side assignment: {key}")
        # Apply the current scope to historical CSVs as well as new runs.
        # Added healers are a separate column; they remain in scope.
        summoner_study = (row["rule"] == "spider-summoners" and row["a"] == "Mages"
                          and int(row["count_a"]) == 4
                          and row.get("mage_start_mana") in {"85", "255"}
                          and row["b"] in {"Soldiers", "Archers", "Catapults", "Riders"}
                          and row.get("mages_withdraw") == "true")
        daemon_spiders = (row["rule"] == "daemon-spiders" and row["a"] == row["b"] == "Mages"
                          and int(row["count_a"]) == 1
                          and row.get("summon_spell_a") == "DaemonSpell"
                          and row.get("summon_spell_b") == "SpidersSpell"
                          and row.get("mage_start_mana") == row.get("mage_start_mana_b") == "255"
                          and row.get("mages_withdraw") == "true")
        daemon_towers = (row["rule"] == "daemon-towers" and row["a"] == "Mages"
                        and row["b"] in {"GuardTowers", "CannonTowers"}
                        and row.get("summon_spell_a") == "DaemonSpell"
                        and row.get("mage_start_mana") == "255" and row.get("mages_withdraw") == "true")
        if ((row["a"] in EXCLUDED_COMBAT_FORCES and not (summoner_study or daemon_spiders or daemon_towers))
                or (row["b"] in EXCLUDED_COMBAT_FORCES and not daemon_spiders)):
            continue
        if row["rule"] == "healer-unlock" and int(row["count_a"]) < 35:
            continue
        if key in seen:
            raise ValueError(f"Duplicate trial: {key}")
        seen.add(key)
        groups[key[:2]].append(row)
    samples = {}
    for key, rows in groups.items():
        pairs = {(int(r["seed"]), int(r["mirror"])) for r in rows}
        expected = {(s, m) for s in range(1, max(s for s, _ in pairs) + 1) for m in (0, 1)}
        if pairs != expected:
            raise ValueError(f"Incomplete mirrored seed set: {key}")
        # Core rule summaries need balanced seeds for the same fixed case set.
        # Independent-case diagnostics may opt out for adaptive repeat budgets.
        if key[0] not in samples:
            samples[key[0]] = pairs
        elif balanced_within_rule and pairs != samples[key[0]]:
            raise ValueError(f"Inconsistent samples within rule: {key}")
    if not groups:
        raise ValueError("No completed battles")
    return groups


def summarize(groups):
    definitions = [
        ("Archers beat soldiers at equal cost", "archers-soldiers", lambda r: r["label"].startswith("1x-"), "A"),
        ("Soldiers at 2x cost outlast archers for 3 minutes", "archers-soldiers", lambda r: r["label"].startswith("2x-"), "outlast"),
        ("Soldiers at 3x cost outlast archers for 3 minutes", "archers-soldiers", lambda r: r["label"].startswith("3x-"), "outlast"),
        ("Soldiers, archers and riders beat catapults at cost", "units-catapult", lambda r: True, "A"),
        ("Catapults beat towers worth 2x their cost", "siege-towers", lambda r: "-x0-" in r["label"], "A"),
        ("Towers hold against non-siege at equal cost", "units-towers", lambda r: "-x1-" in r["label"], "hold"),
        ("Non-siege at 2x cost can take towers", "units-towers", lambda r: "-x2-" in r["label"], "A"),
        ("Riders at 2x cost defeat Guard and Cannon Towers", "units-towers", lambda r: "-x2-" in r["label"] and r["a"] == "Riders", "A"),
        ("1 healer per 5 troops beats pure troops at cost", "healer-value", lambda r: r["healing"] == "true" and r["a"] not in {"Riders", "Necrolytes"}, "A"),
        ("Healers justify their first healing unlock for armies of 35+ archers", "healer-unlock", lambda r: int(r["count_a"]) >= 35, "A"),
        ("Upgrades beat extra units at army size 15", "upgrade-value", lambda r: "-n15-" in r["label"], "A"),
        ("Upgrades beat extra units at army size 30", "upgrade-value", lambda r: "-n30-" in r["label"], "A"),
        ("Riders beat archers at equal cost", "riders-archers", lambda r: True, "A"),
        ("Base riders cannot beat fully upgraded archers at total cost", "upgraded-archers-base-riders", lambda r: True, "not-B"),
        ("Mixed soldiers/archers outlast pure soldiers for 3 minutes", "mixed-army", lambda r: r["b"] == "Soldiers", "outlast-A"),
        ("Mixed soldiers/archers outlast pure archers for 3 minutes", "mixed-army", lambda r: r["b"] == "Archers", "outlast-A"),
        ("Spiders beat most conventional types at equal numbers", "spider-numbers", lambda r: True, "A"),
        ("Four full-mana mages + Spider research beat conventional armies at cost", "spider-summoners", lambda r: r.get("mage_start_mana") == "255" and float(r["cost_b"]) <= float(r["cost_a"]), "A"),
        ("One daemon summoner beats equal-cost spider summoners", "daemon-spiders", lambda r: float(r["cost_b"]) <= float(r["cost_a"]), "A"),
        ("Daemons beat towers worth 2x total summoner cost", "daemon-towers", lambda r: float(r["cost_b"]) <= 2 * float(r["cost_a"]), "A"),
    ]
    result = []
    for title, rule, select, goal in definitions:
        cells = [rs for (kind, _), rs in groups.items() if kind == rule and select(rs[0])]
        def success(r):
            if goal == "hold": return r["outcome"] != "A"
            if goal == "not-B": return r["outcome"] != "B"
            if goal == "outlast": return soldiers_outlast_archers(r)
            if goal == "outlast-A": return army_outlasts(r)
            return r["outcome"] == goal
        count = sum(len(rs) for rs in cells)
        met = sum(sum(map(success, rs)) / len(rs) >= MIN_WIN_RATE for rs in cells)
        rate = sum(sum(map(success, rs)) for rs in cells) / count if count else 0
        timeouts = sum(r["outcome"] == "timeout" for rs in cells for r in rs)
        cell_rates = [sum(map(success, rs)) / len(rs) for rs in cells]
        intervals = [mirrored_interval(rs, success) for rs in cells]
        uncertain = sum(lo <= MIN_WIN_RATE <= hi for lo, hi in intervals)
        status = "Untested" if not cells else "Pass" if met == len(cells) else "Partial" if met else "Fail"
        if rule == "spider-numbers" and cells:
            by_type = collections.defaultdict(list)
            for rs, cell_rate in zip(cells, cell_rates):
                by_type[rs[0]["b"]].append(cell_rate >= MIN_WIN_RATE)
            passing_types = sum(all(values) for values in by_type.values())
            status = "Pass" if passing_types > len(by_type) / 2 else "Partial" if passing_types else "Fail"
        result.append(dict(rule=title, status=status, met=met, cells=len(cells), rate=rate,
                           criterion="holds" if goal == "hold" else "non-losses" if goal == "not-B" else "survival successes" if goal in {"outlast", "outlast-A"} else "wins",
                           battles=count, timeouts=timeouts, uncertain_cells=uncertain,
                           case_rate_min=min(cell_rates) if cell_rates else None,
                           case_rate_max=max(cell_rates) if cell_rates else None,
                           **seed_uncertainty(cells, success)))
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
    ap.add_argument("--tech-costs")
    ap.add_argument("--revision", default="unspecified")
    args = ap.parse_args()
    groups = load(args.csv)
    summary = summarize(groups)
    total = sum(map(len, groups.values()))
    trial_counts = sorted({len(rows) for rows in groups.values()})
    trial_label = str(trial_counts[0]) if len(trial_counts) == 1 else f"{trial_counts[0]}–{trial_counts[-1]}"
    parts = ["<!doctype html><html><meta charset='utf-8'><title>LvD balance rules audit</title>",
             "<style>body{font:15px/1.5 system-ui;margin:32px;max-width:1500px;color:#20252b}table{border-collapse:collapse;margin:20px 0;width:100%}th,td{border:1px solid #d6dce1;padding:7px;text-align:left}th{background:#eef2f5}tbody tr:nth-child(even){background:#f8fafb}code{background:#eef2f5;padding:2px 4px}h2{margin-top:40px}</style>",
             "<h1>LvD balance rules audit</h1>",
             f"<p>Baseline {html.escape(args.revision)}. {total:,} battles, {len(groups)} matchup cells. Gold-equivalent cost = gold + wood / 2. Current game balance only.</p>",
             "<h2>Tech stages and upgrade levels</h2>",
             table(["Stage", "Role"], [("Tech 1", "Soldiers and archers"), ("Tech 2", "Riders, catapults and healing"), ("Tech 3", "Spiders, daemons and skeletons")]),
             "<p>Tech stages describe army roles and progression. Passive damage, armor and riding research instead use <strong>upgrade levels 0/1/2</strong>, shown as u0/u1/u2 in matchup labels. Historical CSV fields named tech_a/tech_b are read as upgrade levels, not these stages. Towers are listed as Defense because no tech stage has been assigned to them.</p>",
             "<p><strong>Progression guideline:</strong> reaching higher tech should require meaningful building and research investment and reward that investment. Combat after a path is unlocked and the full cost of reaching it are separate comparisons. The current skirmishes measure the former, charging named spell research where specified; they do not establish economic payback for a complete tech-up. The unlock-cost table records actual prerequisites without inventing new in-game gates.</p>",
             "<p>Open field; 24-tile approach; actual attack, movement, mana, cooldown, fog, misses, projectiles, splash and catapult dodging. Archers kite visible melee and close inside catapult minimum range. Riders accelerate through the approach normally. Mixed formations start with soldiers two tiles ahead of archers, then use ordinary soldier attack-move and the same archer controller. No coordinated formation-holding micro is added.</p>",
             "<p>Both side assignments are run for each independent seed. Battles end after elimination or <strong>180 simulation seconds (3 minutes)</strong>. A timeout is never an elimination win. Tower holds and the base-rider non-loss condition explicitly count failure to breach/defeat, with timeouts still shown separately. Adjacent whole-unit counts bracket nonintegral purchase budgets. Army sizes vary by rule; passive upgrade levels 0/1/2 are tested.</p>",
             "<p><strong>Archer/soldier rules:</strong> at equal purchase cost, archers must eliminate the soldiers within 180 seconds; merely kiting until timeout does not pass. At 2x or 3x soldier spending, the soldiers instead pass by surviving to 180 seconds with at least one soldier alive, or by eliminating the archers earlier while retaining a survivor. A 180-second timeout counts as a survival success for those two rules, while remaining a timeout in all raw win/loss tables. Mutual elimination and premature timeouts do not pass.</p>",
             "<p><strong>Mixed-army rules:</strong> mixed soldiers/archers must survive for 180 seconds against each pure army, with at least one mixed-army unit still alive, or eliminate the enemy earlier while retaining a survivor. Either troop type can be the survivor. The goal does not require an elimination win; premature timeouts, destruction of the mixed force and mutual elimination fail.</p>",
             "<p><strong>Rider/tower rule:</strong> riders spending about twice the completed tower force's purchase cost should destroy both Guard Tower and Cannon Tower armies within 180 seconds. Mere survival does not pass. Both army sizes, all passive upgrade levels and the adjacent whole-unit budget counts are tested. This target is scored separately so other non-siege wins cannot hide a rider failure. Mages are excluded; their role is summoning infrastructure.</p>",
             "<p>Pass means every tested cell reaches 75% for its stated criterion; partial means some cells do; fail means none do. The equal-number spider rule instead requires a majority of enemy unit types (at least 3 of 4) to meet 75% at every tested upgrade level. These are diagnostic soft targets, not universal game-win guarantees. Small mismatches around an indivisible unit price are visible in the detailed costs.</p>",
             "<p>Win rates show ± one <strong>standard error (SE), in percentage points</strong>. SD measures variation across independent seeds; SE = SD / sqrt(number of seeds) measures uncertainty in the mean. Mirrored games share a seed and are averaged before computing SD/SE. The summary keeps the same seed together across every matchup, so hundreds of related trials do not falsely imply hundreds of independent samples. Summary uncertainty describes repeat seeds for this fixed catalog; the separate matchup range shows differences across tech, units and sizes.</p>",
             '<p>Each detailed matchup also has a conservative <strong>95% confidence interval</strong>. We average exact 97.5% binomial bounds for the two side assignments; the Bonferroni construction allows correlation between mirrors. These are individual-matchup intervals, not simultaneous confidence across all matchups. <a href="https://www.itl.nist.gov/div898/software/dataplot/refman1/auxillar/propconf.htm">Exact binomial method</a>. At 0% or 100%, observed SD/SE can be zero; the confidence interval still shows limited evidence. “Uncertain at 75%” means that interval crosses the target; status remains an observed-score label.</p>',
             "<p>Pure combat comparisons cover soldiers, archers, riders, catapults and armed towers. Mages and Necrolytes are excluded as pure armies and from pure upgrade/damage-progression tests. Necrolytes appear only as added healers. Mages enter only explicit spider/daemon summoning studies. Primary healer comparisons have Auto Heal enabled and healing unlocked. Heal-off support rows are separate diagnostic controls. Fresh mana is 85. Healing research is a sunk cost except in the first-unlock rule for large armies: 35 archers + 7 healers and 50 archers + 10 healers, charging the recorded healing unlock price once plus every healer's purchase cost against an archer-only army. The former small-army first-unlock diagnostic is excluded. Repeat budgets may differ between rule suites; exact counts are shown in the matchup tables. Ordinary army costs exclude production buildings, queue time and existing passive research. Upgrade-value tests charge the newly purchased research and give both sides the previous level of that category. Other categories remain at zero in those tests. Workers, repairs and tower support armies are outside this audit.</p>",
             "<p><strong>Spider rule:</strong> four mages cost 3,600 gold and Spider research costs 750, paid once: 4,350 gold-equivalent total. The rule uses the largest conventional army within that budget; the next whole-unit count above budget is a separate sensitivity check in the detail table. Full-mana mages start at 255 and initially summon 16 spiders; fresh 85-mana controls initially summon four. Mages cast exactly once before combat, hold fire, then withdraw toward their own arena edge. They do not stay, reinforce, or participate in combat. Spiders attack-move; enemy archers use the standard kiting policy. Actual mana regeneration, summon decay, collision, dodging and spell-order resets apply. Only the summoned forces count toward elimination: losing every summon is an immediate loss even when the mage survives. Withdrawn mages never turn a defeated summon army into a timeout. Historical results with mages following and resummoning are excluded. Equal-number 4-spider vs 4-unit tests are separate and do not assign a purchase price to a free summon. Poison, accumulated pre-battle armies of summons and new production buildings are not bundled into this rule.</p>",
             "<p><strong>Daemon rules:</strong> one full mage (900 gold) + Daemon research (3,000, paid once) costs 3,900, and casts one daemon. The closest spider force within that budget is three full mages + Spider research (3,450), initially casting 12 spiders. Four spider mages at 4,350 are an above-budget sensitivity check. Tower tests use one or four full mages, sharing the 3,000 research cost: packages cost 3,900 or 6,600. Guard/Cannon Tower armies spend up to twice that amount; the next tower above budget is diagnostic. All mages on both sides cast once and withdraw. Research/building prerequisites and waiting to fill mana are not simulated; the stated mage/research purchase costs are charged.</p>",
             "<h2>Rule results</h2>",
             table(["Rule", "Observed status", "Cells meeting 75%", "Criterion rate ± seed SE", "Range across matchups", "Uncertain at 75%", "Timeouts / trials"],
                   [(r["rule"], r["status"], f'{r["met"]}/{r["cells"]}', f'{rate_label(r["rate"], r["seed_se"])} {r["criterion"]}',
                     interval_label((r["case_rate_min"], r["case_rate_max"])) if r["cells"] else "unavailable",
                     f'{r["uncertain_cells"]}/{r["cells"]}', f'{r["timeouts"]}/{r["battles"]}') for r in summary])]
    stats = list(csv.DictReader(Path(args.stats).open())) if args.stats else []
    stats = [r for r in stats if r["kind"] not in EXCLUDED_COMBAT_STATS]
    if stats:
        damage_rows = []
        for kind in dict.fromkeys(r["kind"] for r in stats):
            rs = sorted((r for r in stats if r["kind"] == kind), key=lambda r: int(r.get("upgrade_level", r.get("tier"))))
            ds = [(int(r["basic_tenths"]) + int(r["piercing_tenths"])) / 10 for r in rs]
            damage_rows.append((kind, *[f"{damage:g}" for damage in ds]))
        parts += ["<h2>Weapon damage reference</h2><p>Nominal successful-hit damage against zero armor, shown as reference data. Armor changes effective basic damage by target. Catapults have no weapon upgrade.</p>",
                  table(["Unit", "Upgrade 0", "Upgrade 1", "Upgrade 2"], damage_rows)]
    tech_costs = []
    if args.tech_costs:
        with Path(args.tech_costs).open() as source:
            tech_costs = list(csv.DictReader(source))
        parts += ["<h2>Actual building and research costs to unlock each path</h2>",
                  "<p>Shared prerequisites are counted once. The opening Town Hall and economy are assumed to exist. The incremental column assumes Barracks and Lumber Mill already exist (Tech 1 archers unlocked); it charges only missing buildings plus the named spell research. Passive upgrades, farms, workers, build/research/train time, mana charging and corpse availability are excluded. These are access costs, not a simulated return-on-investment test.</p>",
                  table(["Tech", "Path", "Required buildings", "Building cost", "Research cost", "Unlock total (gold-equivalent)", "New cost after archers unlocked", "Unlock + first unit/producer"],
                        [(r["tech_stage"], r["path"], r["buildings"], f'{r["building_gold"]}g + {r["building_wood"]}w',
                          f'{r["research_gold"]}g + {r["research_wood"]}w', r["unlock_gold_equivalent"], r["new_from_archers_gold_equivalent"],
                          r["first_producer_gold_equivalent"]) for r in tech_costs])]
    parts.append("<h2>Detailed matchup cells</h2>")
    matchups = []
    for rule in dict.fromkeys(k[0] for k in groups):
        details = []
        for (kind, label), rs in groups.items():
            if kind != rule: continue
            r = rs[0]
            outcomes = collections.Counter(x["outcome"] for x in rs)
            a = seed_uncertainty([rs], lambda x: x["outcome"] == "A")
            b = seed_uncertainty([rs], lambda x: x["outcome"] == "B")
            a_ci = mirrored_interval(rs, lambda x: x["outcome"] == "A")
            b_ci = mirrored_interval(rs, lambda x: x["outcome"] == "B")
            a_rate, b_rate = outcomes["A"] / len(rs), outcomes["B"] / len(rs)
            sd_label = " / ".join(f'{x["seed_sd"] * 100:.1f}' if x["seed_sd"] is not None else "unavailable" for x in (a, b))
            stage_a, stage_b = tech_stage(r["a"], r["healers"]), tech_stage(r["b"])
            details.append((label, f'{r["cost_a"]} / {r["cost_b"]}', f"{stage_a} / {stage_b}", f'{outcomes["A"]}/{len(rs)}', rate_label(a_rate, a["seed_se"]), interval_label(a_ci),
                            f'{outcomes["B"]}/{len(rs)}', rate_label(b_rate, b["seed_se"]), interval_label(b_ci), sd_label,
                            outcomes["timeout"], outcomes["draw"], f'{sum(int(x["healed"]) for x in rs)/len(rs):.1f}'))
            matchups.append(dict(rule=kind, label=label, trials=len(rs), outcomes=outcomes,
                                 tech_stage_a=stage_a, tech_stage_b=stage_b,
                                 upgrade_preset_a=r["upgrade_a"], upgrade_preset_b=r["upgrade_b"],
                                 a=dict(rate=a_rate, ci95=a_ci, **a), b=dict(rate=b_rate, ci95=b_ci, **b)))
            if kind in {"archers-soldiers", "mixed-army"}:
                survival_goal = kind == "mixed-army" or label.startswith(("2x-", "3x-"))
                objective = army_outlasts if kind == "mixed-army" else soldiers_outlast_archers if survival_goal else lambda x: x["outcome"] == "A"
                met = sum(map(objective, rs))
                goal_rate = met / len(rs)
                goal_error = seed_uncertainty([rs], objective)
                goal_ci = mirrored_interval(rs, objective)
                details[-1] += (f'{met}/{len(rs)} · {rate_label(goal_rate, goal_error["seed_se"])}', interval_label(goal_ci))
                matchups[-1].update(goal="mixed_survival_180s_or_early_win" if kind == "mixed-army" else "soldier_survival_180s_or_early_win" if survival_goal else "archer_elimination_win",
                                    goal_met=met, goal_rate=goal_rate, goal_ci95=goal_ci, goal_seed_se=goal_error["seed_se"])
            if kind == "spider-summoners":
                summoned = statistics.mean(int(x["spiders_summoned"]) for x in rs)
                casts = statistics.mean(int(x["spider_casts"]) for x in rs)
                details[-1] += (r["mage_start_mana"], f"{summoned:.1f}", f"{casts:.1f}")
                matchups[-1].update(mage_start_mana=int(r["mage_start_mana"]), mean_spiders_summoned=summoned, mean_spider_casts=casts)
            if kind in {"daemon-spiders", "daemon-towers"}:
                def mean_int(field): return statistics.mean(int(x[field]) for x in rs)
                daemons = mean_int("daemons_summoned_a")
                spiders = mean_int("spiders_summoned_b")
                mages_a, mages_b = mean_int("mages_alive_a"), mean_int("mages_alive_b")
                details[-1] += (f"{daemons:.1f}", f"{spiders:.1f}", f"{mages_a:.1f} / {mages_b:.1f}")
                matchups[-1].update(mean_daemons_summoned_a=daemons, mean_spiders_summoned_b=spiders,
                                    mean_mages_alive_a=mages_a, mean_mages_alive_b=mages_b)
        headers = ["Matchup (A first; u = upgrade level)", "Cost A / B", "Tech stage A / B", "A wins", "A win rate ± SE", "A 95% CI", "B wins", "B win rate ± SE", "B 95% CI", "Seed SD A / B (pp)", "Timeout", "Draw", "Recorded support HP healed"]
        if rule == "spider-summoners": headers += ["Mage starting mana", "Mean spiders spawned", "Mean summon casts"]
        if rule in {"archers-soldiers", "mixed-army"}: headers += ["Rule met / trials · rate ± SE", "Rule 95% CI"]
        if rule in {"daemon-spiders", "daemon-towers"}: headers += ["Daemons cast (A)", "Spiders cast (B)", "Withdrawn mages alive A / B"]
        parts += [f"<h3>{html.escape(rule)}</h3>", table(headers, details)]
    parts.append("</html>")
    Path(args.html).write_text("\n".join(parts))
    Path(args.html).with_suffix(".json").write_text(json.dumps(dict(revision=args.revision, battles=total, cells=len(groups), trial_counts=trial_counts, tech_costs=tech_costs, summary=summary, matchups=matchups), indent=2))
    print(f"{total:,} battles; {len(groups)} cells; {trial_label} trials per cell")
    print("| Rule | Status | Cells meeting 75% | Criterion rate ± seed SE |")
    print("|---|---|---:|---:|")
    for r in summary:
        print(f'| {r["rule"]} | {r["status"]} | {r["met"]}/{r["cells"]} | {rate_label(r["rate"], r["seed_se"])} {r["criterion"]} |')


if __name__ == "__main__":
    main()

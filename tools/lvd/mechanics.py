#!/usr/bin/env python3
"""Single-source Light vs Dark mechanics builder, validator, D1-D12 cliff detector, and diff engine.

Usage:
  python3 tools/lvd/mechanics.py build [--suite static|fast|full] [--out DIR] [--engine-commit SHA] [--jobs N]
  python3 tools/lvd/mechanics.py validate SNAPSHOT.json
  python3 tools/lvd/mechanics.py cliffs SNAPSHOT.json [--format markdown|json]
  python3 tools/lvd/mechanics.py diff BEFORE.json AFTER.json [--format markdown|json] [--cliffs]
  python3 tools/lvd/mechanics.py check SNAPSHOT.json
"""

from __future__ import annotations

import argparse
import collections
import concurrent.futures
import datetime as dt
import hashlib
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

SCHEMA_VERSION = "lvd-mechanics/1"
REPO_ROOT = Path(__file__).resolve().parents[2]
SCHEMA_PATH = Path(__file__).resolve().parent / "mechanics" / "snapshot.schema.json"
PRODUCER_FILES = [
    "tools/lvd/scaling_atlas.nim",
    "tools/lvd/cost_analysis.nim",
    "tools/lvd/mechanics/rules.nim",
    "tools/lvd/mechanics/economy.nim",
    "tools/lvd/mechanics/spells.nim",
    "tools/lvd/mechanics/repair.nim",
    "tools/lvd/mechanics/combat.nim",
]

SEVERITY_ORDER = {"critical": 0, "high": 1, "medium": 2, "info": 3}


def canonical_bytes(obj: Any) -> bytes:
    return (json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n").encode("utf-8")


def canonical_pretty(obj: Any) -> str:
    return json.dumps(obj, sort_keys=True, indent=2, ensure_ascii=False) + "\n"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(path.read_bytes())


def git_output(args: list[str], cwd: Path = REPO_ROOT) -> str:
    return subprocess.check_output(["git", *args], cwd=cwd, text=True).strip()


def find_nim_bin(explicit: str | None = None) -> str:
    if explicit:
        return explicit
    env_nim = os.environ.get("NIM_BIN")
    if env_nim:
        return env_nim
    for candidate in (
        Path.home() / ".nimby" / "nim-2.2.10" / "bin" / "nim",
        Path("/usr/local/bin/nim"),
    ):
        if candidate.exists():
            return str(candidate)
    found = shutil.which("nim")
    if found:
        return found
    raise FileNotFoundError("Could not find nim compiler; pass --nim-bin or set NIM_BIN")


def nim_version(nim_bin: str) -> str:
    out = subprocess.check_output([nim_bin, "--version"], text=True)
    first = out.splitlines()[0]
    for tok in first.split():
        if tok[0].isdigit() and "." in tok:
            return tok.rstrip(",")
    return first.strip()


def resolve_polyworld_deps(root: Path) -> str | None:
    if os.environ.get("POLYWORLD_DEPS"):
        return os.environ["POLYWORLD_DEPS"]
    for candidate in (
        root / ".deps",
        root / "tmp" / "coworld" / "deps",
        Path.home() / "wt-polyworld-terra-bridge" / "tmp" / "coworld" / "deps",
        Path.home() / "p",
    ):
        if candidate.is_dir() and (candidate / "fixxy").is_dir():
            return str(candidate)
    return None


def compute_snapshot_hashes(snapshot: dict[str, Any]) -> tuple[str, str, str]:
    rules_hash = sha256_bytes(
        canonical_bytes({"rules": snapshot["rules"], "derived": snapshot["derived"]})
    )
    protocol_hash = sha256_bytes(canonical_bytes(snapshot["protocol"]))
    sorted_meas = {
        k: sorted(v, key=lambda row: row["case_id"])
        for k, v in snapshot["measurements"].items()
    }
    results_hash = sha256_bytes(canonical_bytes(sorted_meas))
    return rules_hash, protocol_hash, results_hash


# ---------------------------------------------------------------------------
# Automated D1-D12 Cliff & Anomaly Detectors (data-driven across any game_ver)
# ---------------------------------------------------------------------------

def solve_lanchester_exponent(a0: float, b0: float, bf: float) -> float | None:
    """Unique positive root p of (bf/b0)^p + (a0/b0)^p = 1 when B defeats A."""
    if a0 <= 0 or b0 <= 0 or bf <= 0 or bf >= b0 or a0 >= b0:
        return None
    ra = a0 / b0
    rb = bf / b0
    lo, hi = 0.2, 4.0
    if (ra**hi + rb**hi) > 1.0:
        return hi
    if (ra**lo + rb**lo) < 1.0:
        return lo
    for _ in range(48):
        mid = 0.5 * (lo + hi)
        val = (ra**mid) + (rb**mid)
        if val > 1.0:
            lo = mid
        else:
            hi = mid
    return round(0.5 * (lo + hi), 3)


def _detect_d3_upgrades(rules: dict[str, Any], derived: dict[str, Any]) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    research_tbl = rules["research"]
    by_unit: dict[str, list[dict[str, Any]]] = collections.defaultdict(list)
    for row in derived["unit_levels"]:
        by_unit[row["unit"]].append(row)

    for unit_name, rows in sorted(by_unit.items()):
        # Attack upgrade scaling (hold armor=0, speed=0).
        atk_rows = sorted(
            [r for r in rows if r["armor_level"] == 0 and r["speed_level"] == 0],
            key=lambda r: r["attack_level"],
        )
        if len(atk_rows) >= 3:
            res_name = atk_rows[0]["attack_research"]
            levels_cost = {lv["level"]: lv["gold"] for lv in research_tbl[res_name]["levels"]}
            for metric, label in (("basic_tenths", "basic damage"), ("piercing_tenths", "piercing damage")):
                v0, v1, v2 = atk_rows[0][metric], atk_rows[1][metric], atk_rows[2][metric]
                d1, d2 = v1 - v0, v2 - v1
                if d1 == 0 and d2 > 0:
                    findings.append({
                        "id": f"d3.upgrade_delayed.{unit_name}.{res_name}.{metric}",
                        "detector": "D3",
                        "category": "upgrade_super_buff",
                        "severity": "high",
                        "evidence_kind": "derived",
                        "subject": f"{unit_name}/{res_name}",
                        "headline": f"{unit_name} {res_name} delayed T2 activation (+{d2/10:.1f} {label})",
                        "summary": f"Tier 1 adds 0 {label}, then Tier 2 adds +{d2/10:.1f} ({v0/10:.1f} -> {v1/10:.1f} -> {v2/10:.1f}).",
                        "metrics": {"v0": v0, "v1": v1, "v2": v2, "d1": d1, "d2": d2},
                        "case_ids": [],
                    })
                elif d1 > 0 and d2 > 0:
                    ratio = d2 / d1
                    c1, c2 = levels_cost.get(1, 1), levels_cost.get(2, 1)
                    cost_ratio = (d2 / c2) / (d1 / c1) if c1 > 0 and c2 > 0 else ratio
                    if ratio >= 1.5 or cost_ratio > 1.0:
                        sev = "critical" if ratio >= 4.0 else ("high" if ratio >= 2.0 else "medium")
                        findings.append({
                            "id": f"d3.upgrade_super_buff.{unit_name}.{res_name}",
                            "detector": "D3",
                            "category": "upgrade_super_buff",
                            "severity": sev,
                            "evidence_kind": "derived",
                            "subject": f"{unit_name}/{res_name}",
                            "headline": f"{unit_name} {res_name} II super-buff ({ratio:.2f}x tier-1 gain, +{d2/10:.1f} vs +{d1/10:.1f})",
                            "summary": (
                                f"{unit_name} {label} jumps {v0/10:.1f} -> {v1/10:.1f} -> {v2/10:.1f} "
                                f"(marginal ratio {ratio:.2f}x, cost-normalized {cost_ratio:.2f}x; "
                                f"tier costs {c1}g / {c2}g)."
                            ),
                            "metrics": {
                                "v0_tenths": v0,
                                "v1_tenths": v1,
                                "v2_tenths": v2,
                                "delta1_tenths": d1,
                                "delta2_tenths": d2,
                                "marginal_ratio": round(ratio, 4),
                                "cost_normalized_ratio": round(cost_ratio, 4),
                                "tier1_gold": c1,
                                "tier2_gold": c2,
                            },
                            "case_ids": [],
                        })

        # Speed upgrade scaling (hold attack=0, armor=0).
        spd_rows = sorted(
            [r for r in rows if r["attack_level"] == 0 and r["armor_level"] == 0],
            key=lambda r: r["speed_level"],
        )
        if len(spd_rows) >= 3:
            v0, v1, v2 = spd_rows[0]["move_milli_tiles"], spd_rows[1]["move_milli_tiles"], spd_rows[2]["move_milli_tiles"]
            d1, d2 = v1 - v0, v2 - v1
            if d1 > 0 and d2 / d1 >= 1.5:
                ratio = d2 / d1
                c1 = research_tbl["WindrunnerTraining"]["levels"][0]["gold"]
                c2 = research_tbl["WindrunnerTraining"]["levels"][1]["gold"]
                findings.append({
                    "id": f"d3.speed_super_buff.{unit_name}.WindrunnerTraining",
                    "detector": "D3",
                    "category": "speed_cliff",
                    "severity": "medium",
                    "evidence_kind": "derived",
                    "subject": f"{unit_name}/WindrunnerTraining",
                    "headline": f"{unit_name} Windrunner II speed jump ({ratio:.2f}x tier-1 gain: +{d1} -> +{d2} milli-tiles)",
                    "summary": (
                        f"Internal move speed rises {v0} -> {v1} -> {v2} milli-tiles/s "
                        f"(raw fixed {spd_rows[0]['move_raw']} -> {spd_rows[1]['move_raw']} -> {spd_rows[2]['move_raw']})."
                    ),
                    "metrics": {
                        "v0_milli": v0,
                        "v1_milli": v1,
                        "v2_milli": v2,
                        "delta1_milli": d1,
                        "delta2_milli": d2,
                        "marginal_ratio": round(ratio, 4),
                        "cost_normalized_ratio": round((d2 / c2) / (d1 / c1), 4),
                        "move_raw": [r["move_raw"] for r in spd_rows[:3]],
                    },
                    "case_ids": [],
                })
    return findings


def _detect_d4_armor_floors(derived: dict[str, Any]) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    matrix = derived["damage_matrix"]
    lookup = {(r["attacker_id"], r["defender_id"]): r for r in matrix}

    # 1. Defenders whose armor absorbs basic damage from >= 4 attacker profiles.
    by_def: dict[str, list[dict[str, Any]]] = collections.defaultdict(list)
    for r in matrix:
        if r["basic_absorbed"]:
            by_def[r["defender_id"]].append(r)

    # Summarize Tower base armor wall (GuardTowerUpgrade:arm0 / TowerBase:arm0).
    for def_id in sorted(by_def):
        if def_id in ("GuardTowerUpgrade:arm0", "GuardTowerUpgrade:arm1", "KnightUnit:arm2"):
            absorbed = by_def[def_id]
            sample = absorbed[0]
            atk_list = sorted({r["attacker_id"] for r in absorbed})
            sev = "critical" if def_id in ("GuardTowerUpgrade:arm0", "KnightUnit:arm2") else "high"
            findings.append({
                "id": f"d4.armor_floor.{def_id}",
                "detector": "D4",
                "category": "armor_floor",
                "severity": sev,
                "evidence_kind": "derived",
                "subject": def_id,
                "headline": f"{def_id} (armor {sample['defender_armor_tenths']/10:.1f}) absorbs 100% basic dmg from {len(atk_list)} profiles",
                "summary": f"Basic damage floors to 0 (leaving piercing only) for: {', '.join(atk_list[:6])}{'...' if len(atk_list) > 6 else ''}.",
                "metrics": {
                    "armor_tenths": sample["defender_armor_tenths"],
                    "absorbed_profile_count": len(atk_list),
                    "absorbed_profiles": atk_list,
                },
                "case_ids": [],
            })

    # 2. Defensive tier transitions causing >= 2.0x durability jump or new floor crossing.
    seen_dur: set[tuple[str, str]] = set()
    for r in matrix:
        if r["defender_armor_level"] == 0:
            continue
        prev_def = f"{r['defender']}:arm{r['defender_armor_level'] - 1}"
        prev = lookup.get((r["attacker_id"], prev_def))
        if not prev:
            continue
        d_before = prev["expected_landed_num"] / prev["expected_landed_den"]
        d_after = r["expected_landed_num"] / r["expected_landed_den"]
        if d_before <= 0:
            continue
        dur_ratio = (d_before / d_after) if d_after > 0 else 999.0
        crossed_floor = (not prev["basic_absorbed"]) and r["basic_absorbed"]
        if (dur_ratio >= 2.0 or crossed_floor) and r["defender"] in ("KnightUnit", "SoldierUnit", "GuardTowerUpgrade"):
            key = (r["attacker_id"], r["defender_id"])
            if key in seen_dur:
                continue
            seen_dur.add(key)
            sev = "critical" if dur_ratio >= 2.5 or (r["defender"] == "GuardTowerUpgrade" and crossed_floor) else "high"
            findings.append({
                "id": f"d4.durability_cliff.{r['attacker_id']}.vs.{r['defender_id']}",
                "detector": "D4",
                "category": "armor_floor",
                "severity": sev,
                "evidence_kind": "derived",
                "subject": f"{r['attacker_id']} vs {r['defender_id']}",
                "headline": (
                    f"{r['defender_id']} cuts {r['attacker_id']} hit {d_before:.2f} -> {d_after:.2f} "
                    f"({dur_ratio:.2f}x durability{', basic floored' if crossed_floor else ''})"
                ),
                "summary": (
                    f"Armor rises {prev['defender_armor_tenths']/10:.1f} -> {r['defender_armor_tenths']/10:.1f}; "
                    f"expected HTK jumps {prev['expected_htk_ceil']} -> {r['expected_htk_ceil']}."
                ),
                "metrics": {
                    "damage_before": round(d_before, 4),
                    "damage_after": round(d_after, 4),
                    "durability_ratio": round(dur_ratio, 4),
                    "htk_before": prev["expected_htk_ceil"],
                    "htk_after": r["expected_htk_ceil"],
                    "crossed_basic_floor": crossed_floor,
                },
                "case_ids": [],
            })

    # 3. Offensive tier transitions breaching an armor floor or jumping >= 2.0x damage.
    for r in matrix:
        if r["attack_level"] == 0 or r["defender"] not in ("SoldierUnit", "KnightUnit", "GuardTowerUpgrade"):
            continue
        prev_atk = f"{r['attacker']}:atk{r['attack_level'] - 1}"
        prev = lookup.get((prev_atk, r["defender_id"]))
        if not prev:
            continue
        d_before = prev["expected_landed_num"] / prev["expected_landed_den"]
        d_after = r["expected_landed_num"] / r["expected_landed_den"]
        restored_pen = prev["basic_absorbed"] and (not r["basic_absorbed"])
        mult = (d_after / d_before) if d_before > 0 else 0.0
        if restored_pen or mult >= 1.95:
            sev = "critical" if (restored_pen or mult >= 4.0) else "high"
            findings.append({
                "id": f"d4.penetration_breach.{r['attacker_id']}.vs.{r['defender_id']}",
                "detector": "D4",
                "category": "penetration_breach",
                "severity": sev,
                "evidence_kind": "derived",
                "subject": f"{r['attacker_id']} vs {r['defender_id']}",
                "headline": (
                    f"{r['attacker_id']} vs {r['defender_id']}: hit jumps {d_before:.2f} -> {d_after:.2f} "
                    f"({mult:.2f}x{', breaches armor floor' if restored_pen else ''})"
                ),
                "summary": f"HTK drops {prev['expected_htk_ceil']} -> {r['expected_htk_ceil']}.",
                "metrics": {
                    "damage_before": round(d_before, 4),
                    "damage_after": round(d_after, 4),
                    "damage_multiplier": round(mult, 4),
                    "htk_before": prev["expected_htk_ceil"],
                    "htk_after": r["expected_htk_ceil"],
                    "restored_penetration": restored_pen,
                },
                "case_ids": [],
            })
    return findings


def _detect_d5_repair(
    rules: dict[str, Any],
    derived: dict[str, Any],
    measurements: dict[str, Any],
) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    c = rules["combat"]
    tick_rate = rules["clock"]["tick_rate"]
    repair_hps = c["worker_repair_hp"] * tick_rate / c["worker_repair_ticks"]

    # Compute analytical N*(1) against GuardTowerUpgrade:arm0 & arm1 for key attackers.
    lookup = {(r["attacker_id"], r["defender_id"]): r for r in derived["damage_matrix"]}
    n_star_p0: dict[str, int] = {}
    dps_p0: dict[str, float] = {}
    for atk_id in (
        "SoldierUnit:atk0",
        "SoldierUnit:atk1",
        "SoldierUnit:atk2",
        "KnightUnit:atk0",
        "ArcherUnit:atk0",
        "CatapultUnit:atk0",
        "SpiderUnit:atk0",
        "SummonUnit:atk0",
    ):
        row = lookup.get((atk_id, "GuardTowerUpgrade:arm0"))
        if not row:
            continue
        dps = row["expected_dps_num"] / row["expected_dps_den"]
        if dps > 0:
            n_star_p0[atk_id] = math.floor(repair_hps / dps) + 1
            dps_p0[atk_id] = round(dps, 4)

    # Pair with live tower_holds measurements when present.
    live_holds: dict[tuple[str, int, int, int], dict[str, Any]] = {}
    by_group: dict[tuple[str, int, int, int], list[dict[str, Any]]] = collections.defaultdict(list)
    for t in measurements.get("tower_holds", []):
        if t["fixture_id"] != "tower_repair_hold_funded":
            continue
        inp = t["inputs"]
        if inp["tower_upgrade"] != "GuardTowerUpgrade":
            continue
        k = (inp["attacker_unit"], inp["attack_level"], inp["tower_plating"], inp["repairers"])
        by_group[k].append(t)
    for k, trials in by_group.items():
        by_n: dict[int, list[bool]] = collections.defaultdict(list)
        case_ids: list[str] = []
        for t in trials:
            by_n[t["inputs"]["attacker_count"]].append(bool(t["metrics"]["tower_survived"]))
            case_ids.append(t["case_id"])
        max_held = 0
        min_killed = None
        for n in sorted(by_n):
            surv_rate = sum(by_n[n]) / len(by_n[n])
            if surv_rate >= 0.5:
                max_held = n
            elif min_killed is None:
                min_killed = n
        live_holds[k] = {"max_held": max_held, "min_killed": min_killed, "case_ids": sorted(case_ids)}

    s0 = n_star_p0.get("SoldierUnit:atk0")
    s2 = n_star_p0.get("SoldierUnit:atk2")
    a0 = n_star_p0.get("ArcherUnit:atk0")
    c0 = n_star_p0.get("CatapultUnit:atk0")
    live_s0 = live_holds.get(("SoldierUnit", 0, 0, 1))
    live_s2 = live_holds.get(("SoldierUnit", 2, 0, 1))

    extra_live = ""
    cids: list[str] = []
    if live_s0:
        extra_live += f" Live Guard Tower+1 repairer held up to {live_s0['max_held']} TE0 Soldiers"
        if live_s0["min_killed"] is not None:
            extra_live += f" (fell at {live_s0['min_killed']})"
        extra_live += "."
        cids.extend(live_s0["case_ids"][:6])
    if live_s2:
        extra_live += f" Against TE2 Soldiers, held up to {live_s2['max_held']} (fell at {live_s2['min_killed']})."
        cids.extend(live_s2["case_ids"][:6])

    findings.append({
        "id": "d5.tower_repair_equilibrium.guard_p0",
        "detector": "D5",
        "category": "repair_equilibrium",
        "severity": "critical",
        "evidence_kind": "measured" if live_s0 else "derived",
        "subject": "GuardTowerUpgrade:arm0/repair",
        "headline": (
            f"1 Peon repair ({repair_hps:.1f} HP/s) requires {s0} TE0 or {s2} TE2 Soldiers "
            f"({a0} Archers, {c0} Catapult) continuously"
        ),
        "summary": (
            f"Repair costs {c['worker_repair_gold']}g+{c['worker_repair_wood']}w per {c['worker_repair_hp']} HP pulse. "
            f"Theoretical N*(1): TE0 Soldier={s0}, TE2 Soldier={s2}, Archer={a0}, Catapult={c0}.{extra_live}"
        ),
        "metrics": {
            "repair_hps_per_peon": repair_hps,
            "theoretical_n_star_1_repairer": n_star_p0,
            "expected_dps_vs_tower_p0": dps_p0,
            "live_te0_guard_r1": live_s0,
            "live_te2_guard_r1": live_s2,
        },
        "case_ids": cids,
    })
    return findings


def _detect_d2_d7_economy(
    rules: dict[str, Any],
    derived: dict[str, Any],
    measurements: dict[str, Any],
) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    econ = rules["economy"]
    tick_rate = rules["clock"]["tick_rate"]
    ceil_gps = derived["mining_service_ceiling_num"] / derived["mining_service_ceiling_den"]

    # D7 structural dwell lock (always present from compiled rules).
    findings.append({
        "id": "d7.gold_mine_dwell_lock",
        "detector": "D7",
        "category": "economy_cap",
        "severity": "critical",
        "evidence_kind": "compiled",
        "subject": "GoldMineBuilding",
        "headline": (
            f"Gold mine single-occupancy dwell ({econ['miners_per_mine']} slot, {econ['mine_ticks']}t) "
            f"caps income at {ceil_gps:.2f} g/s"
        ),
        "summary": (
            f"Hard mine ceiling is {ceil_gps:.3f} g/s ({ceil_gps * 60:.1f} g/min) per mine regardless of worker count. "
            f"Producer queue={econ['queue_slots']}, path budget={econ['path_budget_per_player_tick']}/tick, unit cap={econ['unit_cap']}."
        ),
        "metrics": {
            "miners_per_mine": econ["miners_per_mine"],
            "mine_ticks": econ["mine_ticks"],
            "deposit_ticks": econ["deposit_ticks"],
            "service_ceiling_gps": round(ceil_gps, 4),
            "queue_slots": econ["queue_slots"],
            "path_budget_per_player_tick": econ["path_budget_per_player_tick"],
            "unit_cap": econ["unit_cap"],
            "food_cap": econ["food_cap"],
        },
        "case_ids": [],
    })

    # D2 measured gold saturation knees per fixture.
    by_fix: dict[str, dict[int, list[dict[str, Any]]]] = collections.defaultdict(lambda: collections.defaultdict(list))
    for t in measurements.get("gold", []):
        by_fix[t["fixture_id"]][t["inputs"]["workers"]].append(t)

    knees_summary: dict[str, dict[str, Any]] = {}
    gold_cids: list[str] = []
    for fix_id in sorted(by_fix):
        workers_map = by_fix[fix_id]
        ws = sorted(workers_map)
        rates: dict[int, float] = {}
        util: dict[int, float] = {}
        bot_cap = workers_map[ws[0]][0]["metrics"]["bot_capacity_estimate"]
        route_cost = workers_map[ws[0]][0]["inputs"]["route_cost"]
        for w in ws:
            trials = workers_map[w]
            rates[w] = sum(t["metrics"]["gold_gathered"] * tick_rate / t["measurement_ticks"] for t in trials) / len(trials)
            util[w] = sum(t["metrics"]["mine_occupied_ticks"] / t["measurement_ticks"] for t in trials) / len(trials)
            if fix_id in ("tight_diagonal", "axial_d3", "axial_d4", "axial_d6"):
                gold_cids.append(trials[0]["case_id"])
        peak = max(rates.values())
        knee = None
        for w in ws:
            if rates[w] >= 0.98 * peak and all(rates[w2] >= 0.96 * peak for w2 in ws if w2 >= w):
                knee = w
                break
        marginals = {w: round(rates[w] - rates.get(w - 1, 0.0), 2) for w in ws}
        neg_congestion = [w for w in ws if w > ws[0] and rates[w] < rates[w - 1] - 0.5]
        knees_summary[fix_id] = {
            "route_cost": route_cost,
            "bot_capacity_estimate": bot_cap,
            "measured_knee_98pct": knee,
            "peak_gps": round(peak, 2),
            "peak_utilization": round(max(util.values()), 3),
            "rates_gps": {str(w): round(rates[w], 2) for w in ws},
            "marginal_gps": {str(w): marginals[w] for w in ws},
            "negative_congestion_at": neg_congestion,
        }

    if knees_summary:
        d3_k = knees_summary.get("axial_d3", {}).get("measured_knee_98pct")
        d4_k = knees_summary.get("axial_d4", {}).get("measured_knee_98pct")
        d6_k = knees_summary.get("axial_d6", {}).get("measured_knee_98pct")
        diag_k = knees_summary.get("tight_diagonal", {}).get("measured_knee_98pct")
        findings.append({
            "id": "d2.gold_saturation_knees",
            "detector": "D2",
            "category": "economy_saturation",
            "severity": "critical",
            "evidence_kind": "measured",
            "subject": "GoldMineBuilding/workers",
            "headline": f"Gold saturation knee is route-dependent: {diag_k} (diag), {d3_k} (d=3), {d4_k} (d=4), {d6_k} (d=6) miners",
            "summary": (
                f"Measured 98%-peak saturation curves across {len(knees_summary)} legal geometries. "
                f"Extra miners past the knee yield near-zero marginal gold/s."
            ),
            "metrics": {"by_fixture": knees_summary},
            "case_ids": sorted(gold_cids)[:12],
        })

    # D2 wood shared-tree depletion plateaus + opening 100w shortfall.
    shared_trials = [t for t in measurements.get("wood", []) if t["fixture_id"] == "wood_shared_tree"]
    if shared_trials:
        plateaus = {
            str(t["inputs"]["workers"]): t["metrics"]["tree_depleted_tick"]
            for t in sorted(shared_trials, key=lambda x: x["inputs"]["workers"])
        }
        findings.append({
            "id": "d2.wood_chop_cadence_and_plateau",
            "detector": "D2",
            "category": "economy_wood",
            "severity": "medium",
            "evidence_kind": "measured",
            "subject": "PeonUnit/wood",
            "headline": (
                f"Wood takes {econ['chop_ticks']}t ({econ['chop_ticks']/tick_rate:.0f}s) per load; "
                f"shared-tree depletion plateaus at 36*ceil(100/5n)"
            ),
            "summary": (
                f"Each chop swing yields {econ['wood_per_chop']}w every {econ['chop_swing_ticks']}t. "
                f"Opening wood ({econ['starting_wood']}w) falls 100w short of first Barracks/Lumber Mill (500w)."
            ),
            "metrics": {
                "chop_ticks": econ["chop_ticks"],
                "chop_swing_ticks": econ["chop_swing_ticks"],
                "wood_per_chop": econ["wood_per_chop"],
                "shared_tree_depleted_ticks": plateaus,
            },
            "case_ids": [t["case_id"] for t in shared_trials],
        })
    return findings


def _detect_d8_spells(
    rules: dict[str, Any],
    derived: dict[str, Any],
    measurements: dict[str, Any],
) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    spells_m = measurements.get("spells", [])
    by_id = {t["case_id"]: t for t in spells_m}
    magic = rules["magic"]
    tick_rate = rules["clock"]["tick_rate"]

    # 1. Flesh Bind burst & hold-fire bolt waste.
    hc = derived["heal_costs"]
    hf_on = by_id.get(f"spell:flesh_bind:sustain:m{magic['caster_starting_mana']}:hf_true")
    hf_off = by_id.get(f"spell:flesh_bind:sustain:m{magic['caster_starting_mana']}:hf_false")
    cids = [t["case_id"] for t in (hf_on, hf_off) if t]
    bolt_note = ""
    if hf_on and hf_off:
        bolt_note = (
            f" Over 60s near a hostile target, hold_fire=true healed {hf_on['metrics']['total_healed_60s']} HP "
            f"vs {hf_off['metrics']['total_healed_60s']} HP with bolts enabled."
        )
    findings.append({
        "id": "d8.flesh_bind_burst_and_bolt_waste",
        "detector": "D8",
        "category": "spell_cliff",
        "severity": "high",
        "evidence_kind": "measured" if hf_on else "derived",
        "subject": "ClericUnit/FleshBindSpell",
        "headline": (
            f"Cleric {magic['caster_starting_mana']} start mana bursts {hc['full_cast_burst_hp_at_start_mana']}-{hc['optimal_burst_hp_at_start_mana']} HP; "
            f"attack bolts burn {magic['caster_attack_mana_cost']} mana each"
        ),
        "summary": (
            f"Flesh Bind costs ceil({magic['flesh_bind_mana_per_hp_tenths']}/{magic['flesh_bind_mana_scale']} * HP) mana "
            f"(min 1) on a {magic['flesh_bind_cooldown_ticks']}t cooldown.{bolt_note}"
        ),
        "metrics": {
            "start_mana": magic["caster_starting_mana"],
            "full_cast_burst_hp": hc["full_cast_burst_hp_at_start_mana"],
            "optimal_burst_hp": hc["optimal_burst_hp_at_start_mana"],
            "bolt_mana_cost": magic["caster_attack_mana_cost"],
            "hold_fire_true_healed_60s": hf_on["metrics"]["total_healed_60s"] if hf_on else None,
            "hold_fire_false_healed_60s": hf_off["metrics"]["total_healed_60s"] if hf_off else None,
        },
        "case_ids": cids,
    })

    # 2. Poison Cloud stacking & friendly fire.
    p1 = by_id.get("spell:poison_cloud:aligned:k1")
    p4 = by_id.get("spell:poison_cloud:aligned:k4")
    p8 = by_id.get("spell:poison_cloud:aligned:k8")
    if p1 and p4:
        d1 = p1["metrics"]["victim_damage_taken"]
        d4 = p4["metrics"]["victim_damage_taken"]
        ff1 = p1["metrics"]["friendly_building_damage_taken"]
        findings.append({
            "id": "d8.poison_cloud_stacking",
            "detector": "D8",
            "category": "spell_cliff",
            "severity": "high",
            "evidence_kind": "measured",
            "subject": "MageUnit/PoisonCloudSpell",
            "headline": f"Poison Cloud stacks linearly ({d1} -> {d4} dmg for 1 vs 4 casts) and damages friendly buildings ({ff1}/cast)",
            "summary": (
                f"One cast deals {d1} dmg over {magic['poison_cloud_duration_ticks']/tick_rate:.0f}s "
                f"({magic['poison_cloud_cooldown_ticks']/tick_rate:.0f}s cooldown); 8 aligned clouds deal "
                f"{p8['metrics']['victim_damage_taken'] if p8 else d4*2} dmg."
            ),
            "metrics": {
                "dmg_1_cloud": d1,
                "dmg_4_clouds": d4,
                "dmg_8_clouds": p8["metrics"]["victim_damage_taken"] if p8 else None,
                "friendly_building_dmg_1_cloud": ff1,
            },
            "case_ids": [t["case_id"] for t in (p1, p4, p8) if t],
        })

    # 3. Summon decay cliff (>180s horizon) & Daemon 255-mana gate.
    daemon0 = by_id.get("spell:summon_decay:daemon:clerics_0")
    daemon1 = by_id.get("spell:summon_decay:daemon:clerics_1")
    spider0 = by_id.get("spell:summon_decay:spider:clerics_0")
    skel0 = by_id.get("spell:summon_decay:skeleton:clerics_0")
    if daemon0:
        loss_t = daemon0["metrics"]["first_hp_loss_ticks"]
        death_t = daemon0["metrics"]["death_ticks"]
        findings.append({
            "id": "d8.summon_decay_and_mana_cliffs",
            "detector": "D8",
            "category": "mana_and_decay_cliff",
            "severity": "high",
            "evidence_kind": "measured",
            "subject": "SummonUnit/decay",
            "headline": (
                f"Summon HP decay starts at {loss_t}t ({loss_t/tick_rate:.1f}s > 180s cap); "
                f"Daemon requires exact {rules['spells']['DaemonSpell']['minimum_mana']} mana"
            ),
            "summary": (
                f"After 255 mana drains ({magic['summon_decay_ticks']}t/mana), decay removes {magic['summon_decay_damage']} HP/{magic['summon_decay_ticks']}t. "
                f"Death ticks: Spider={spider0['metrics']['death_ticks'] if spider0 else 0}t, "
                f"Skeleton={skel0['metrics']['death_ticks'] if skel0 else 0}t, Daemon={death_t}t ({death_t/tick_rate:.1f}s). "
                f"1 Cleric keeps Daemon alive through 420s ({daemon1['metrics']['survived_420s'] if daemon1 else None})."
            ),
            "metrics": {
                "first_hp_loss_ticks": loss_t,
                "daemon_death_ticks": death_t,
                "spider_death_ticks": spider0["metrics"]["death_ticks"] if spider0 else None,
                "skeleton_death_ticks": skel0["metrics"]["death_ticks"] if skel0 else None,
                "daemon_1_cleric_survived_420s": daemon1["metrics"]["survived_420s"] if daemon1 else None,
                "raise_dead_mana_step": rules["spells"]["RaiseDeadSpell"]["minimum_mana"],
                "spiders_mana_step": rules["spells"]["SpidersSpell"]["minimum_mana"],
                "daemon_mana_gate": rules["spells"]["DaemonSpell"]["minimum_mana"],
            },
            "case_ids": [t["case_id"] for t in (daemon0, daemon1, spider0, skel0) if t],
        })
    return findings


def _detect_d9_range_siege(
    rules: dict[str, Any],
    derived: dict[str, Any],
    measurements: dict[str, Any],
) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    cat_flights = [p for p in derived["projectile_flight"] if p["projectile"] == "SiegeStone"]
    min_f = min((p["flight_ticks"] for p in cat_flights), default=0)
    max_f = max((p["flight_ticks"] for p in cat_flights), default=0)
    cat = rules["units"]["CatapultUnit"]
    cannon = rules["tower_upgrades"]["CannonTowerUpgrade"]
    guard = rules["tower_upgrades"]["GuardTowerUpgrade"]

    dodge_trials = [t for t in measurements.get("battles", []) if t["fixture_id"] == "catapult_splash_dodge"]
    dodge_summary: dict[str, Any] = {}
    for t in dodge_trials:
        inp = t["inputs"]
        if inp["target_count"] == 9:
            k = f"d{inp['distance_tiles']}_dodge_{inp['dodge_enabled']}"
            dodge_summary[k] = t["metrics"]["total_damage_dealt"]

    findings.append({
        "id": "d9.siege_deadzone_and_dodge",
        "detector": "D9",
        "category": "siege_range_cliff",
        "severity": "high",
        "evidence_kind": "measured" if dodge_trials else "derived",
        "subject": "CatapultUnit/CannonTowerUpgrade",
        "headline": (
            f"Catapult ({cat['basic_tenths']/10:.0f} direct / {cat['splash_hp']} splash, {min_f}-{max_f}t flight) "
            f"& Cannon ({cannon['min_range_tiles']}-{cannon['center_range_raw']/65536:.0f}t) deadzones"
        ),
        "summary": (
            f"Catapult min range={rules['combat']['catapult_min_range_tiles']}t, max={cat['range_tiles']}t, "
            f"splash radius={rules['combat']['catapult_splash_radius_raw']/65536:.2f}t. "
            f"Guard center reach={guard['center_range_raw']/65536:.1f}t; Cannon deadzone<{cannon['min_range_tiles']}t."
        ),
        "metrics": {
            "catapult_min_flight_ticks_legal": min_f,
            "catapult_max_flight_ticks_legal": max_f,
            "cannon_min_range_tiles": cannon["min_range_tiles"],
            "cannon_center_range_tiles": cannon["center_range_raw"] / 65536.0,
            "guard_center_range_tiles": guard["center_range_raw"] / 65536.0,
            "catapult_9_soldier_dodge_damage": dodge_summary,
        },
        "case_ids": [t["case_id"] for t in dodge_trials[:6]],
    })
    return findings


def _detect_d6_d1_combat(measurements: dict[str, Any]) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    battles = measurements.get("battles", [])
    if not battles:
        return findings

    # 1. Lanchester exponent p̂ from open-field and narrow-choke asymmetric mirrors.
    by_unit: dict[str, list[tuple[int, float]]] = collections.defaultdict(list)
    by_unit_choke: dict[str, list[tuple[int, float]]] = collections.defaultdict(list)
    lanch_cids: list[str] = []
    for t in battles:
        if t["fixture_id"] not in ("lanchester_asym_mirror", "lanchester_choke_mirror"):
            continue
        inp = t["inputs"]
        m = t["metrics"]
        if m["outcome"] == "B" and m["left_b"] > 0:
            p_hat = solve_lanchester_exponent(float(inp["a_count"]), float(inp["b_count"]), float(m["left_b"]))
            if p_hat is not None:
                if t["fixture_id"] == "lanchester_choke_mirror":
                    by_unit_choke[inp["a_unit"]].append((inp["a_count"], p_hat))
                else:
                    by_unit[inp["a_unit"]].append((inp["a_count"], p_hat))
                lanch_cids.append(t["case_id"])

    if by_unit:
        exponents: dict[str, dict[str, Any]] = {}
        for u, pts in sorted(by_unit.items()):
            small = [p for n, p in pts if n <= 12]
            large = [p for n, p in pts if n >= 24]
            all_p = [p for _, p in pts]
            choke_pts = [p for _, p in by_unit_choke.get(u, [])]
            exponents[u] = {
                "mean_p": round(sum(all_p) / len(all_p), 3),
                "small_army_p": round(sum(small) / len(small), 3) if small else None,
                "large_army_p": round(sum(large) / len(large), 3) if large else None,
                "choke_p": round(sum(choke_pts) / len(choke_pts), 3) if choke_pts else None,
                "samples": len(all_p),
            }
        sp = exponents.get("SoldierUnit", {}).get("mean_p")
        sp_c = exponents.get("SoldierUnit", {}).get("choke_p")
        ap = exponents.get("ArcherUnit", {}).get("mean_p")
        ap_c = exponents.get("ArcherUnit", {}).get("choke_p")
        kp = exponents.get("KnightUnit", {}).get("mean_p")
        findings.append({
            "id": "d6.lanchester_army_scaling",
            "detector": "D6",
            "category": "lanchester_scaling",
            "severity": "high",
            "evidence_kind": "measured",
            "subject": "ArmyScaling/4..64",
            "headline": f"Lanchester exponents (4..64): Archer p={ap} (choke {ap_c}), Soldier p={sp} (choke {sp_c}), Knight p={kp}",
            "summary": (
                "Solved from exact survivor invariant B_0^p - B_f^p = A_0^p across N vs ceil(1.25N) mirrors. "
                "Values near 1 indicate frontage saturation; values near 2 indicate full ranged focus concentration."
            ),
            "metrics": {"by_unit": exponents},
            "case_ids": sorted(lanch_cids)[:12],
        })

    # 2. Complete upgrade break-even curves & non-monotonic reversals (D1 / D6).
    by_curve: dict[str, dict[int, list[dict[str, Any]]]] = collections.defaultdict(lambda: collections.defaultdict(list))
    for t in battles:
        if t["fixture_id"].startswith("upgrade_curve_"):
            curve_id = t["fixture_id"].removeprefix("upgrade_curve_")
            by_curve[curve_id][t["inputs"]["a_count"]].append(t)

    curve_summaries: dict[str, dict[str, Any]] = {}
    reversals: list[str] = []
    curve_cids: list[str] = []
    for curve_id, by_n in sorted(by_curve.items()):
        sizes = sorted(by_n)
        rates: dict[int, float] = {}
        for n in sizes:
            rows = by_n[n]
            wins = sum(1 for r in rows if r["metrics"]["outcome"] == "A")
            rates[n] = wins / len(rows)
            if n in (8, 16, 32):
                curve_cids.append(rows[0]["case_id"])
        first_maj = next((n for n in sizes if rates[n] > 0.5), None)
        first_75 = next((n for n in sizes if rates[n] >= 0.75), None)
        sustained_75 = None
        for idx, n in enumerate(sizes):
            if all(rates[n2] >= 0.75 for n2 in sizes[idx:]):
                sustained_75 = n
                break
        has_reversal = False
        if first_maj is not None:
            after = [rates[n] for n in sizes if n > first_maj]
            if any(r < 0.5 for r in after):
                has_reversal = True
                reversals.append(curve_id)
        curve_summaries[curve_id] = {
            "first_majority_n": first_maj,
            "first_75_n": first_75,
            "sustained_75_n": sustained_75,
            "has_reversal": has_reversal,
            "win_rates": {str(n): round(rates[n], 3) for n in sizes},
        }

    if curve_summaries:
        s_te2 = curve_summaries.get("soldier_te2", {})
        a_ka1 = curve_summaries.get("archer_ka1", {})
        findings.append({
            "id": "d1.upgrade_breakeven_curves",
            "detector": "D1",
            "category": "upgrade_scaling_curve",
            "severity": "high",
            "evidence_kind": "measured",
            "subject": "UpgradeCurves/4..64",
            "headline": (
                f"Complete 4..64 upgrade break-evens: Soldier TE2 maj@{s_te2.get('first_majority_n')} "
                f"(sust75@{s_te2.get('sustained_75_n')}), Archer KA1 maj@{a_ka1.get('first_majority_n')}"
            ),
            "summary": (
                f"Measured {len(curve_summaries)} complete upgrade curves without early stopping. "
                f"Reversals detected in: {', '.join(reversals) if reversals else 'none'}."
            ),
            "metrics": {"curves": curve_summaries, "reversals": reversals},
            "case_ids": sorted(curve_cids)[:12],
        })
    return findings


def _detect_d10_d12_rules(
    rules: dict[str, Any],
    derived: dict[str, Any],
    measurements: dict[str, Any],
) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    by_id = {t["case_id"]: t for t in measurements.get("spells", [])}
    lookup = {(r["attacker_id"], r["defender_id"]): r for r in derived["damage_matrix"]}

    # D10: Cross-upgrade log-interaction TE2 x Knight RP2.
    m00 = lookup.get(("SoldierUnit:atk0", "KnightUnit:arm0"))
    m10 = lookup.get(("SoldierUnit:atk2", "KnightUnit:arm0"))
    m01 = lookup.get(("SoldierUnit:atk0", "KnightUnit:arm2"))
    m11 = lookup.get(("SoldierUnit:atk2", "KnightUnit:arm2"))
    if m00 and m10 and m01 and m11:
        y00 = m00["expected_landed_num"] / m00["expected_landed_den"]
        y10 = m10["expected_landed_num"] / m10["expected_landed_den"]
        y01 = m01["expected_landed_num"] / m01["expected_landed_den"]
        y11 = m11["expected_landed_num"] / m11["expected_landed_den"]
        if y00 > 0 and y10 > 0 and y01 > 0 and y11 > 0:
            synergy_ratio = (y11 * y00) / (y10 * y01)
            if synergy_ratio >= 2.0:
                findings.append({
                    "id": "d10.synergy.soldier_te2_x_knight_rp2",
                    "detector": "D10",
                    "category": "cross_upgrade_synergy",
                    "severity": "critical",
                    "evidence_kind": "derived",
                    "subject": "SoldierUnit:TE2 x KnightUnit:RP2",
                    "headline": f"TE2 x RP2 multiplicative swing: {y01:.1f} -> {y11:.1f} ({y11/y01:.1f}x; log-synergy {synergy_ratio:.2f}x)",
                    "summary": (
                        f"Against Knight P0, Soldier TE2 multiplies damage {y10/y00:.2f}x ({y00:.1f}->{y10:.1f}). "
                        f"Against Knight P2, TE2 multiplies damage {y11/y01:.2f}x ({y01:.1f}->{y11:.1f})."
                    ),
                    "metrics": {
                        "te0_vs_p0": y00,
                        "te2_vs_p0": y10,
                        "te0_vs_p2": y01,
                        "te2_vs_p2": y11,
                        "log_interaction_ratio": round(synergy_ratio, 4),
                    },
                    "case_ids": [],
                })

    # D10: Soldier contact slow & Hold Position repair behavior.
    slow_t = by_id.get("rule:soldier_contact_knight_slow")
    if slow_t:
        base_d = slow_t["metrics"]["baseline_distance_raw"]
        slow_d = slow_t["metrics"]["contact_distance_raw"]
        ratio = slow_d / base_d if base_d > 0 else 1.0
        findings.append({
            "id": "d10.soldier_contact_knight_slow",
            "detector": "D10",
            "category": "speed_cliff",
            "severity": "high",
            "evidence_kind": "measured",
            "subject": "KnightUnit/SoldierContact",
            "headline": f"Soldier contact cuts Windrunner II Knight travel to {ratio*100:.0f}% over 48t",
            "summary": (
                f"Engine rule sets speed to {rules['combat']['soldier_contact_rider_speed_percent']}% for "
                f"{rules['combat']['soldier_contact_slow_ticks']}t; measured 48t travel drops {base_d/65536:.2f} -> {slow_d/65536:.2f} tiles."
            ),
            "metrics": {"baseline_distance_raw": base_d, "contact_distance_raw": slow_d, "travel_ratio": round(ratio, 4)},
            "case_ids": [slow_t["case_id"]],
        })

    hp_rep = by_id.get("rule:hold_position_repair_behavior")
    if hp_rep:
        m = hp_rep["metrics"]
        if m["auto_repair_hold_position_hp"] == 0 and m["explicit_repair_hold_position_hp"] > 0:
            findings.append({
                "id": "d10.hold_position_auto_repair",
                "detector": "D10",
                "category": "repair_stance",
                "severity": "medium",
                "evidence_kind": "measured",
                "subject": "PeonUnit/HoldPosition",
                "headline": "Hold Position disables automatic repair while preserving explicit repair orders",
                "summary": (
                    f"Over 72t adjacent to damaged Tower: normal auto-repair={m['auto_repair_normal_hp']} HP, "
                    f"hold-position auto-repair={m['auto_repair_hold_position_hp']} HP, "
                    f"hold-position explicit repair={m['explicit_repair_hold_position_hp']} HP."
                ),
                "metrics": m,
                "case_ids": [hp_rep["case_id"]],
            })

    # D11: Phoenix Hall foundation cancel cycle & Surrender cap bypass.
    phoenix = by_id.get("rule:phoenix_hall_cancel_cycle")
    if phoenix:
        m = phoenix["metrics"]
        if m["deadline_with_foundation"] == 0 and m["gold_net_delta_after_cancel"] == 0 and m["wood_net_delta_after_cancel"] == 0:
            findings.append({
                "id": "d11.phoenix_hall_cancel_cycle",
                "detector": "D11",
                "category": "rule_cycle",
                "severity": "critical",
                "evidence_kind": "measured",
                "subject": "TownHallBuilding/defeat_timer",
                "headline": f"1-HP Hall foundation clears {rules['victory']['hall_defeat_grace_ticks']}t defeat timer; cancel refunds 100%",
                "summary": (
                    f"Verified zero-cost cycle: deadline {m['deadline_after_loss']}t -> foundation HP {m['foundation_initial_hp']} "
                    f"clears deadline to 0 -> cancel refunds 100% gold/wood -> fresh {m['deadline_after_cancel']}t timer."
                ),
                "metrics": m,
                "case_ids": [phoenix["case_id"]],
            })

    surr = by_id.get("rule:surrender_cap_bypass")
    if surr and surr["metrics"].get("exceeded_unit_cap"):
        m = surr["metrics"]
        teams = surr["inputs"].get("teams", [])
        findings.append({
            "id": "d11.surrender_transfer_cap_bypass",
            "detector": "D11",
            "category": "rule_transition",
            "severity": "critical",
            "evidence_kind": "measured",
            "subject": "Diplomacy/Surrender",
            "headline": f"Inherited troops exceed the {rules['economy']['unit_cap']}-unit cap ({m['p0_units_before']} to {m['p0_units_after_surrender']})",
            "summary": (
                "A player at the unit cap can still inherit units from a surrendering teammate."
                if len(teams) >= 2 and teams[0] == teams[1]
                else "A player at the unit cap received additional units after another player surrendered."
            ),
            "metrics": m,
            "case_ids": [surr["case_id"]],
        })

    # D12: Require a change in the observer's readings before scouting.
    fog = by_id.get("rule:fog_visibility")
    if fog:
        m = fog["metrics"]
        leaked = [key for key in m["initial"] if m["initial"][key] != m["hidden"][key]]
        if leaked:
            findings.append({
                "id": "d12.fog_visibility",
                "detector": "D12",
                "category": "information_surface",
                "severity": "high",
                "evidence_kind": "measured",
                "subject": "Fog of war",
                "headline": "Map queries reveal changes outside the player's sight",
                "summary": "Before a scout arrived, the observer saw changes in " + ", ".join(leaked) + ".",
                "metrics": m,
                "case_ids": [fog["case_id"]],
            })
    return findings


def detect_cliffs(snapshot: dict[str, Any]) -> list[dict[str, Any]]:
    rules = snapshot["rules"]
    derived = snapshot["derived"]
    measurements = snapshot.get("measurements", {})
    all_findings: list[dict[str, Any]] = []
    all_findings.extend(_detect_d3_upgrades(rules, derived))
    all_findings.extend(_detect_d4_armor_floors(derived))
    all_findings.extend(_detect_d5_repair(rules, derived, measurements))
    all_findings.extend(_detect_d2_d7_economy(rules, derived, measurements))
    all_findings.extend(_detect_d8_spells(rules, derived, measurements))
    all_findings.extend(_detect_d9_range_siege(rules, derived, measurements))
    all_findings.extend(_detect_d6_d1_combat(measurements))
    all_findings.extend(_detect_d10_d12_rules(rules, derived, measurements))
    all_findings.sort(key=lambda f: (SEVERITY_ORDER.get(f["severity"], 9), f["detector"], f["id"]))
    return all_findings


# ---------------------------------------------------------------------------
# Semantic Version Diff Engine
# ---------------------------------------------------------------------------

def _flatten_dict(obj: Any, prefix: str = "") -> dict[str, Any]:
    out: dict[str, Any] = {}
    if isinstance(obj, dict):
        for k in sorted(obj):
            p = f"{prefix}.{k}" if prefix else str(k)
            out.update(_flatten_dict(obj[k], p))
    else:
        out[prefix] = obj
    return out


def diff_snapshots(before: dict[str, Any], after: dict[str, Any]) -> dict[str, Any]:
    rules_before = _flatten_dict(before["rules"])
    rules_after = _flatten_dict(after["rules"])
    rule_changes: list[dict[str, Any]] = []
    for key in sorted(set(rules_before) | set(rules_after)):
        if key not in rules_before:
            rule_changes.append({"path": key, "status": "added", "before": None, "after": rules_after[key]})
        elif key not in rules_after:
            rule_changes.append({"path": key, "status": "removed", "before": rules_before[key], "after": None})
        elif rules_before[key] != rules_after[key]:
            rule_changes.append({"path": key, "status": "changed", "before": rules_before[key], "after": rules_after[key]})

    # Derived damage matrix semantic diff & repair break-even cascade.
    dmg_b = {(r["attacker_id"], r["defender_id"]): r for r in before["derived"]["damage_matrix"]}
    dmg_a = {(r["attacker_id"], r["defender_id"]): r for r in after["derived"]["damage_matrix"]}
    combat_changes: list[dict[str, Any]] = []
    new_armor_floors: list[dict[str, Any]] = []
    for k in sorted(set(dmg_b) | set(dmg_a)):
        rb, ra = dmg_b.get(k), dmg_a.get(k)
        if rb is None:
            combat_changes.append({"pair": list(k), "status": "added"})
        elif ra is None:
            combat_changes.append({"pair": list(k), "status": "removed"})
        else:
            db = rb["expected_landed_num"] / rb["expected_landed_den"]
            da = ra["expected_landed_num"] / ra["expected_landed_den"]
            if rb["mitigated_tenths"] != ra["mitigated_tenths"] or rb["basic_absorbed"] != ra["basic_absorbed"]:
                rec = {
                    "pair": list(k),
                    "status": "changed",
                    "landed_before": round(db, 4),
                    "landed_after": round(da, 4),
                    "htk_before": rb["expected_htk_ceil"],
                    "htk_after": ra["expected_htk_ceil"],
                    "basic_absorbed_before": rb["basic_absorbed"],
                    "basic_absorbed_after": ra["basic_absorbed"],
                }
                combat_changes.append(rec)
                if rb["basic_absorbed"] != ra["basic_absorbed"]:
                    new_armor_floors.append(rec)

    # Repair break-even shift (1 repairer on GuardTowerUpgrade:arm0).
    def repair_table(snap: dict[str, Any]) -> dict[str, int]:
        c = snap["rules"]["combat"]
        tr = snap["rules"]["clock"]["tick_rate"]
        hps = c["worker_repair_hp"] * tr / c["worker_repair_ticks"]
        out: dict[str, int] = {}
        for r in snap["derived"]["damage_matrix"]:
            if r["defender_id"] != "GuardTowerUpgrade:arm0":
                continue
            dps = r["expected_dps_num"] / r["expected_dps_den"]
            if dps > 0:
                out[r["attacker_id"]] = math.floor(hps / dps) + 1
        return out

    rep_b = repair_table(before)
    rep_a = repair_table(after)
    repair_shifts: list[dict[str, Any]] = []
    for atk in sorted(set(rep_b) | set(rep_a)):
        if rep_b.get(atk) != rep_a.get(atk):
            repair_shifts.append({
                "attacker_id": atk,
                "status": "changed" if atk in rep_b and atk in rep_a else ("added" if atk in rep_a else "removed"),
                "attackers_exceeding_1_repairer_before": rep_b.get(atk),
                "attackers_exceeding_1_repairer_after": rep_a.get(atk),
            })

    # Measurement trial-by-trial comparison with protocol compatibility check.
    same_protocol = before["protocol_hash"] == after["protocol_hash"]
    meas_summary: dict[str, dict[str, int]] = {}
    meas_changes: list[dict[str, Any]] = []
    for family in sorted(set(before["measurements"]) | set(after["measurements"])):
        mb = {t["case_id"]: t for t in before["measurements"].get(family, [])}
        ma = {t["case_id"]: t for t in after["measurements"].get(family, [])}
        counts = collections.Counter()
        for cid in sorted(set(mb) | set(ma)):
            tb, ta = mb.get(cid), ma.get(cid)
            if tb is None:
                counts["added"] += 1
            elif ta is None:
                counts["removed"] += 1
            elif (
                not same_protocol
                or tb["warmup_ticks"] != ta["warmup_ticks"]
                or tb["measurement_ticks"] != ta["measurement_ticks"]
                or tb["seed"] != ta["seed"]
                or tb["mirror"] != ta["mirror"]
                or tb["inputs"] != ta["inputs"]
            ):
                counts["incomparable"] += 1
            elif tb["metrics"] == ta["metrics"] and tb["stop_reason"] == ta["stop_reason"]:
                counts["unchanged"] += 1
            else:
                counts["changed"] += 1
                meas_changes.append({
                    "family": family,
                    "case_id": cid,
                    "status": "changed",
                    "before": tb["metrics"],
                    "after": ta["metrics"],
                })
        if not mb and not ma:
            counts["missing_coverage"] += 1
        meas_summary[family] = dict(counts)

    # Cliffs diff.
    cliffs_b = {c["id"]: c for c in before.get("cliffs", []) or detect_cliffs(before)}
    cliffs_a = {c["id"]: c for c in after.get("cliffs", []) or detect_cliffs(after)}
    cliff_changes: list[dict[str, Any]] = []
    for cid in sorted(set(cliffs_b) | set(cliffs_a)):
        cb, ca = cliffs_b.get(cid), cliffs_a.get(cid)
        if cb is None:
            cliff_changes.append({"id": cid, "status": "added", "severity": ca["severity"], "headline": ca["headline"]})
        elif ca is None:
            cliff_changes.append({"id": cid, "status": "removed", "severity": cb["severity"], "headline": cb["headline"]})
        elif cb["metrics"] != ca["metrics"] or cb["severity"] != ca["severity"]:
            cliff_changes.append({
                "id": cid,
                "status": "changed",
                "severity": ca["severity"],
                "before_headline": cb["headline"],
                "after_headline": ca["headline"],
            })

    return {
        "schema": SCHEMA_VERSION,
        "before": {
            "game_ver": before["game_ver"],
            "commit": before["engine"]["commit"],
            "rules_hash": before["rules_hash"],
            "results_hash": before["results_hash"],
        },
        "after": {
            "game_ver": after["game_ver"],
            "commit": after["engine"]["commit"],
            "rules_hash": after["rules_hash"],
            "results_hash": after["results_hash"],
        },
        "protocol_compatible": same_protocol,
        "rule_changes": rule_changes,
        "combat_changes_count": len(combat_changes),
        "combat_changes": combat_changes[:200],
        "armor_floor_transitions": new_armor_floors,
        "repair_shifts": repair_shifts,
        "measurement_summary": meas_summary,
        "measurement_changes_count": len(meas_changes),
        "measurement_changes": meas_changes[:100],
        "cliff_changes": cliff_changes,
    }


def render_diff_markdown(diff: dict[str, Any]) -> str:
    b, a = diff["before"], diff["after"]
    lines = [
        f"# LvD Mechanics Diff: v{b['game_ver']} ({b['commit'][:8]}) -> v{a['game_ver']} ({a['commit'][:8]})",
        "",
        f"- Rules hash: `{b['rules_hash'][:12]}` -> `{a['rules_hash'][:12]}`",
        f"- Results hash: `{b['results_hash'][:12]}` -> `{a['results_hash'][:12]}`",
        f"- Protocol compatible: `{diff['protocol_compatible']}`",
        "",
    ]
    if diff["rule_changes"]:
        lines.append(f"## Rule & ABI Changes ({len(diff['rule_changes'])})")
        for rc in diff["rule_changes"][:40]:
            lines.append(f"- `{rc['path']}` ({rc['status']}): `{rc['before']}` -> `{rc['after']}`")
        lines.append("")
    if diff["repair_shifts"]:
        lines.append("## Tower Repair Break-Even Shifts (Guard Tower P0, 1 Repairer)")
        for rs in diff["repair_shifts"]:
            lines.append(
                f"- **HIGH** `{rs['attacker_id']}`: attackers exceeding 1 repairer "
                f"**{rs['attackers_exceeding_1_repairer_before']} -> {rs['attackers_exceeding_1_repairer_after']}**"
            )
        lines.append("")
    if diff["armor_floor_transitions"]:
        lines.append("## Armor-Floor Crossings")
        for af in diff["armor_floor_transitions"][:30]:
            state = "NEW FLOOR" if af["basic_absorbed_after"] else "FLOOR BREACHED"
            lines.append(
                f"- **HIGH** `{af['pair'][0]}` vs `{af['pair'][1]}` ({state}): "
                f"{af['landed_before']} -> {af['landed_after']} (HTK {af['htk_before']} -> {af['htk_after']})"
            )
        lines.append("")
    if diff["combat_changes_count"]:
        lines.append(f"## Combat Matrix Delta ({diff['combat_changes_count']} affected cells)")
        for cc in diff["combat_changes"][:20]:
            if cc["status"] == "changed":
                lines.append(
                    f"- `{cc['pair'][0]}` vs `{cc['pair'][1]}`: "
                    f"{cc['landed_before']} -> {cc['landed_after']} (HTK {cc['htk_before']} -> {cc['htk_after']})"
                )
        lines.append("")
    if diff["cliff_changes"]:
        lines.append(f"## Cliff Detector Changes ({len(diff['cliff_changes'])})")
        for cc in diff["cliff_changes"]:
            if cc["status"] == "changed":
                lines.append(f"- `{cc['id']}` ({cc['severity']}): {cc['before_headline']}  =>  {cc['after_headline']}")
            else:
                lines.append(f"- `{cc['id']}` ({cc['status']}, {cc['severity']}): {cc['headline']}")
        lines.append("")
    lines.append("## Measured Suite Comparison")
    for fam, counts in sorted(diff["measurement_summary"].items()):
        summary = ", ".join(f"{k}={v}" for k, v in sorted(counts.items()))
        lines.append(f"- `{fam}`: {summary}")
    return "\n".join(lines) + "\n"


def render_cliffs_markdown(snapshot: dict[str, Any], cliffs: list[dict[str, Any]]) -> str:
    lines = [
        f"# Light vs Dark Scaling Cliffs · game_ver {snapshot['game_ver']} · {snapshot['engine']['commit'][:8]}",
        "",
        f"- `rules_hash`: `{snapshot['rules_hash'][:16]}` · `results_hash`: `{snapshot['results_hash'][:16]}`",
        f"- Detected cliffs: **{len(cliffs)}**",
        "",
    ]
    for c in cliffs:
        lines.append(
            f"- **[{c['severity'].upper()} · {c['detector']} · {c['evidence_kind']}]** "
            f"`{c['id']}` — {c['headline']}\n  {c['summary']}"
        )
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------------------
# Validation & Building
# ---------------------------------------------------------------------------

def validate_snapshot(snapshot: dict[str, Any]) -> list[str]:
    errors: list[str] = []
    if snapshot.get("schema") != SCHEMA_VERSION:
        errors.append(f"Expected schema {SCHEMA_VERSION}, got {snapshot.get('schema')}")
    if snapshot.get("game") != "light_vs_dark":
        errors.append(f"Unexpected game {snapshot.get('game')}")
    for req in ("game_ver", "engine", "producer", "rules_hash", "protocol_hash", "results_hash",
                "rules", "derived", "protocol", "measurements", "cliffs"):
        if req not in snapshot:
            errors.append(f"Missing top-level field: {req}")
    if errors:
        return errors

    rules_h, proto_h, res_h = compute_snapshot_hashes(snapshot)
    if snapshot["rules_hash"] != rules_h:
        errors.append(f"rules_hash mismatch: stored {snapshot['rules_hash']} != computed {rules_h}")
    if snapshot["protocol_hash"] != proto_h:
        errors.append(f"protocol_hash mismatch: stored {snapshot['protocol_hash']} != computed {proto_h}")
    if snapshot["results_hash"] != res_h:
        errors.append(f"results_hash mismatch: stored {snapshot['results_hash']} != computed {res_h}")

    seen_ids: set[str] = set()
    for fam, rows in snapshot["measurements"].items():
        if not isinstance(rows, list):
            errors.append(f"measurements.{fam} must be a list")
            continue
        for row in rows:
            cid = row.get("case_id")
            if not cid:
                errors.append(f"Missing case_id in measurements.{fam}")
            elif cid in seen_ids:
                errors.append(f"Duplicate case_id: {cid}")
            seen_ids.add(cid)
            if row.get("stop_reason") == "invalid":
                errors.append(f"Invalid stop_reason on {cid}")

    # Verify required entity inventories are non-empty.
    for sect in ("units", "buildings", "tower_upgrades", "research", "spells"):
        if not snapshot["rules"].get(sect):
            errors.append(f"Empty rules.{sect}")
    return errors


def compile_producer(work_root: Path, nim_bin: str, out_bin: Path, deps_dir: str | None) -> None:
    env = os.environ.copy()
    if deps_dir:
        env["POLYWORLD_DEPS"] = deps_dir
    cmd = [
        nim_bin, "c", "-d:release", "-d:headless", "--hints:off",
        f"--out:{out_bin}", str(work_root / "tools/lvd/scaling_atlas.nim"),
    ]
    subprocess.run(cmd, cwd=work_root, env=env, check=True)


def run_producer_suites(
    binary: Path,
    suite: str,
    fast: bool,
    jobs: int,
    tmp_dir: Path,
) -> dict[str, Any]:
    if suite != "all" or jobs <= 1:
        out_path = tmp_dir / "raw.json"
        cmd = [str(binary), suite, str(out_path)]
        if fast:
            cmd.append("--fast")
        subprocess.run(cmd, check=True)
        return json.loads(out_path.read_text())

    # Fan out independent probe families across worker processes cleanly.
    sub_suites = ["economy", "spells", "repair", "combat"]
    results: dict[str, dict[str, Any]] = {}

    def run_one(sub: str) -> tuple[str, dict[str, Any]]:
        p = tmp_dir / f"raw_{sub}.json"
        cmd = [str(binary), sub, str(p)]
        if fast and sub in ("economy", "repair", "combat"):
            cmd.append("--fast")
        subprocess.run(cmd, check=True)
        return sub, json.loads(p.read_text())

    with concurrent.futures.ThreadPoolExecutor(max_workers=min(jobs, len(sub_suites))) as pool:
        for sub, data in pool.map(run_one, sub_suites):
            results[sub] = data

    merged = results["spells"]
    merged["protocol"]["suite"] = "all"
    merged["protocol"]["fast"] = fast
    merged["measurements"]["gold"] = results["economy"]["measurements"]["gold"]
    merged["measurements"]["wood"] = results["economy"]["measurements"]["wood"]
    merged["measurements"]["tower_holds"] = results["repair"]["measurements"]["tower_holds"]
    merged["measurements"]["battles"] = results["combat"]["measurements"]["battles"]
    return merged


def build_snapshot(
    engine_commit: str | None,
    suite: str,
    fast: bool,
    out_dir: Path,
    jobs: int,
    nim_bin: str,
    clean_archive: bool,
) -> tuple[Path, Path]:
    t0 = time.monotonic()
    head_commit = git_output(["rev-parse", "HEAD"])
    target_commit = git_output(["rev-parse", engine_commit]) if engine_commit else head_commit
    deps_dir = resolve_polyworld_deps(REPO_ROOT)

    with tempfile.TemporaryDirectory(prefix="lvd-mechanics-") as tmp_str:
        tmp_dir = Path(tmp_str)
        if clean_archive or (engine_commit and target_commit != head_commit):
            work_root = tmp_dir / "engine"
            work_root.mkdir()
            tar_bytes = subprocess.check_output(["git", "archive", target_commit], cwd=REPO_ROOT)
            subprocess.run(["tar", "-xf", "-"], cwd=work_root, input=tar_bytes, check=True)
            for rel in PRODUCER_FILES:
                src = REPO_ROOT / rel
                dst = work_root / rel
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src, dst)
        else:
            work_root = REPO_ROOT

        nimby_sha = sha256_file(work_root / "nimby.lock")
        binary = tmp_dir / "lvd-scaling-atlas"
        compile_producer(work_root, nim_bin, binary, deps_dir)
        t_compile = time.monotonic()

        raw = run_producer_suites(binary, suite, fast, jobs, tmp_dir)
        t_run = time.monotonic()

    # Sort measurement arrays deterministically by case_id.
    sorted_meas = {
        k: sorted(raw["measurements"][k], key=lambda row: row["case_id"])
        for k in ("gold", "wood", "spells", "tower_holds", "battles")
    }
    eng = raw["engine"]
    snapshot: dict[str, Any] = {
        "schema": SCHEMA_VERSION,
        "game": eng["game"],
        "game_ver": eng["game_ver"],
        "engine": {
            "commit": target_commit,
            "replay_format": eng["replay_format"],
            "content_hash": eng["content_hash"],
            "nimby_lock_sha256": nimby_sha,
        },
        "producer": {
            "commit": head_commit,
            "nim_version": nim_version(nim_bin),
            "flags": ["-d:release", "-d:headless"],
        },
        "rules": raw["rules"],
        "derived": raw["derived"],
        "protocol": raw["protocol"],
        "measurements": sorted_meas,
        "cliffs": [],
    }
    snapshot["cliffs"] = detect_cliffs(snapshot)
    rules_h, proto_h, res_h = compute_snapshot_hashes(snapshot)
    snapshot["rules_hash"] = rules_h
    snapshot["protocol_hash"] = proto_h
    snapshot["results_hash"] = res_h

    errs = validate_snapshot(snapshot)
    if errs:
        raise RuntimeError("Snapshot validation failed:\n" + "\n".join(errs))

    out_dir.mkdir(parents=True, exist_ok=True)
    snap_path = out_dir / "mechanics-snapshot.json"
    snap_text = canonical_pretty(snapshot)
    snap_path.write_text(snap_text, encoding="utf-8")
    snap_sha = sha256_bytes(snap_text.encode("utf-8"))

    prov_path = out_dir / "mechanics-provenance.json"
    provenance = {
        "schema": SCHEMA_VERSION,
        "built_at_utc": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "game_ver": snapshot["game_ver"],
        "engine_commit": target_commit,
        "producer_commit": head_commit,
        "rules_hash": rules_h,
        "protocol_hash": proto_h,
        "results_hash": res_h,
        "snapshot_sha256": snap_sha,
        "compile_seconds": round(t_compile - t0, 3),
        "probe_seconds": round(t_run - t_compile, 3),
        "total_seconds": round(time.monotonic() - t0, 3),
        "trial_counts": {k: len(v) for k, v in sorted_meas.items()},
        "cliff_count": len(snapshot["cliffs"]),
    }
    prov_path.write_text(canonical_pretty(provenance), encoding="utf-8")
    return snap_path, prov_path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Light vs Dark mechanics snapshot & cliff detector")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_build = sub.add_parser("build", help="Compile producer and generate canonical snapshot")
    p_build.add_argument("--engine-commit", default=None)
    p_build.add_argument("--suite", default="all", choices=["static", "economy", "spells", "repair", "combat", "all"])
    p_build.add_argument("--fast", action="store_true", help="Reduced seed/size grid for quick iteration")
    p_build.add_argument("--clean-archive", action="store_true", help="Build against git archive of target commit")
    p_build.add_argument("--jobs", type=int, default=4)
    p_build.add_argument("--out", default="tmp/mechanics")
    p_build.add_argument("--nim-bin", default=None)

    p_val = sub.add_parser("validate", help="Validate snapshot schema and cryptographic hashes")
    p_val.add_argument("snapshot")

    p_cliffs = sub.add_parser("cliffs", help="Run D1-D12 cliff detection on a snapshot")
    p_cliffs.add_argument("snapshot")
    p_cliffs.add_argument("--format", default="markdown", choices=["markdown", "json"])
    p_cliffs.add_argument("--severity", default="all", choices=["all", "medium", "high", "critical"])

    p_diff = sub.add_parser("diff", help="Semantic comparison between two mechanics snapshots")
    p_diff.add_argument("before")
    p_diff.add_argument("after")
    p_diff.add_argument("--format", default="markdown", choices=["markdown", "json"])
    p_diff.add_argument("--cliffs", action="store_true", help="Focus output on cliff & break-even changes")

    p_check = sub.add_parser("check", help="Offline integrity check for a committed snapshot")
    p_check.add_argument("snapshot")

    args = parser.parse_args(argv)
    if args.cmd == "build":
        nim_bin = find_nim_bin(args.nim_bin)
        snap_path, prov_path = build_snapshot(
            engine_commit=args.engine_commit,
            suite=args.suite,
            fast=args.fast,
            out_dir=Path(args.out),
            jobs=args.jobs,
            nim_bin=nim_bin,
            clean_archive=args.clean_archive,
        )
        prov = json.loads(prov_path.read_text())
        print(
            f"Built {snap_path} (game_ver={prov['game_ver']}, cliffs={prov['cliff_count']}, "
            f"trials={sum(prov['trial_counts'].values())}, {prov['total_seconds']:.2f}s, "
            f"sha256={prov['snapshot_sha256'][:12]})"
        )
        return 0

    if args.cmd in ("validate", "check"):
        snap = json.loads(Path(args.snapshot).read_text())
        errs = validate_snapshot(snap)
        if errs:
            for e in errs:
                print(f"ERROR: {e}", file=sys.stderr)
            return 1
        print(
            f"OK {args.snapshot}: schema={snap['schema']} game_ver={snap['game_ver']} "
            f"rules={snap['rules_hash'][:12]} results={snap['results_hash'][:12]} "
            f"cliffs={len(snap['cliffs'])}"
        )
        return 0

    if args.cmd == "cliffs":
        snap = json.loads(Path(args.snapshot).read_text())
        cliffs = detect_cliffs(snap)
        if args.severity != "all":
            cutoff = SEVERITY_ORDER[args.severity]
            cliffs = [c for c in cliffs if SEVERITY_ORDER[c["severity"]] <= cutoff]
        if args.format == "json":
            print(canonical_pretty({"game_ver": snap["game_ver"], "rules_hash": snap["rules_hash"], "cliffs": cliffs}))
        else:
            print(render_cliffs_markdown(snap, cliffs))
        return 0

    if args.cmd == "diff":
        b = json.loads(Path(args.before).read_text())
        a = json.loads(Path(args.after).read_text())
        d = diff_snapshots(b, a)
        if args.format == "json":
            if args.cliffs:
                d = {
                    "before": d["before"],
                    "after": d["after"],
                    "repair_shifts": d["repair_shifts"],
                    "armor_floor_transitions": d["armor_floor_transitions"],
                    "cliff_changes": d["cliff_changes"],
                }
            print(canonical_pretty(d))
        else:
            print(render_diff_markdown(d))
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())

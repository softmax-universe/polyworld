#!/usr/bin/env python3
"""Unified parameterized upgrade sweep runner (replaces upgrade_break_even.py and upgrade_matchups.py).

Supports both historical floor-budget 75% break-even scans and nearest-whole-unit majority
curves with optional --complete (no early stop) and without requiring historical archives.
"""

from __future__ import annotations

import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

if __package__:
    from .poster_workers import default_jobs
else:
    from poster_workers import default_jobs

# Indices match UpgradeStudies in balance_rules.nim.
ALL_STUDIES = (
    (0, "archer-arrows", "Archers", "Keenflight Arrows"),
    (1, "soldier-sword", "Soldiers", "Tempered Edges"),
    (2, "soldier-armor", "Soldiers", "Runed Plating"),
    (3, "archer-armor", "Archers", "Runed Plating"),
    (4, "rider-armor", "Riders", "Runed Plating"),
    (5, "catapult-armor", "Catapults", "Runed Plating"),
    (6, "rider-speed", "Riders", "Windrunner Training"),
    (7, "rider-sword", "Riders", "Tempered Edges"),
)
MAJORITY_STUDIES = ALL_STUDIES[:4]
BUDGET_FIELDS = ("unit", "upgrade", "tier", "researchGold", "researchWood", "unitGold", "unitWood", "extraUnits")


def _run_batch(
    engine: Path,
    directory: Path,
    mode: str,
    study_idx: int,
    tier: int,
    first: int,
    last: int,
    seeds: int,
    complete: bool,
) -> tuple[int, int, list[dict]]:
    output = directory / f"{study_idx}-{tier}-{first}.jsonl"
    if mode == "break-even":
        cmd = [str(engine), "break-even", str(output), str(study_idx), str(tier), str(first), str(last), str(seeds)]
    else:
        prefix = directory / f"{study_idx}-{tier}-{first}-prefix.json"
        empty_prefix = [
            {"count": n, "wins": 0, "trials": 0, "draws": 0, "timeouts": 0}
            for n in range(first, last + 1)
        ]
        prefix.write_text(json.dumps(empty_prefix), encoding="utf-8")
        cmd = [
            str(engine), "upgrade-matchup", str(output), str(study_idx), str(tier),
            str(first), str(last), str(seeds), str(prefix),
        ]
        if complete:
            cmd.append("--complete")
    subprocess.run(cmd, check=True)
    return study_idx, tier, [json.loads(line) for line in output.read_text(encoding="utf-8").splitlines()]


def _summarize_series(study_id: str, series: list[dict], maximum: int, seeds: int, mode: str) -> dict:
    series.sort(key=lambda item: item["count"])
    trials = seeds * 2
    required = (3 * trials + 3) // 4 if mode == "break-even" else seeds + 1
    meta = {k: series[0][k] for k in BUDGET_FIELDS}
    first_pass = next((p for p in series if p["wins"] >= required), None)
    last_miss = next((p for p in reversed(series) if p["wins"] < required), None)
    sustained = (last_miss["count"] + 1 if last_miss else series[0]["count"])
    if sustained > maximum:
        sustained = None
    return dict(
        meta,
        id=study_id,
        firstPassCount=first_pass["count"] if first_pass else None,
        qualifyingWins=first_pass["wins"] if first_pass else None,
        sustainedFrom=sustained,
        trials=trials,
        series=[
            {k: p[k] for k in ("count", "wins", "trials", "draws", "timeouts", "status")}
            for p in series
        ],
    )


def run_sweep(engine: Path, mode: str, maximum: int, seeds: int, jobs: int, complete: bool) -> dict:
    studies = ALL_STUDIES if mode == "break-even" else MAJORITY_STUDIES
    grouped: dict[tuple[int, int], list[dict]] = defaultdict(list)
    step = 5
    with TemporaryDirectory(prefix="lvd-upgrade-sweeps-") as temp, ThreadPoolExecutor(jobs) as pool:
        directory = Path(temp)
        futures = [
            pool.submit(_run_batch, engine, directory, mode, idx, tier, first, min(first + step - 1, maximum), seeds, complete)
            for first in range(1, maximum + 1, step)
            for idx, _, _, _ in studies
            for tier in (1, 2)
        ]
        for done, future in enumerate(as_completed(futures), 1):
            idx, tier, points = future.result()
            grouped[idx, tier].extend(points)
            if done % 32 == 0 or done == len(futures):
                print(f"Measured {done}/{len(futures)} upgrade batches", flush=True)

    names = {idx: slug for idx, slug, _, _ in studies}
    rows = [
        _summarize_series(f"{names[idx]}-{tier}", series, maximum, seeds, mode)
        for (idx, tier), series in sorted(grouped.items())
    ]
    return {
        "mode": mode,
        "complete": complete or mode == "break-even",
        "budgetRounding": "floor" if mode == "break-even" else "nearest-whole-unit",
        "minimum": 1,
        "maximum": maximum,
        "seedCount": seeds,
        "mirrors": 2,
        "trials": seeds * 2,
        "totalBattles": sum(p["trials"] for r in rows for p in r["series"]),
        "rows": rows,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--mode", choices=("break-even", "majority"), default="majority")
    parser.add_argument("--complete", action="store_true", help="Measure every army size without early stop")
    parser.add_argument("--maximum", type=int, default=65)
    parser.add_argument("--seeds", type=int, default=8)
    parser.add_argument("--jobs", type=int, default=default_jobs())
    args = parser.parse_args()
    if not 1 <= args.maximum <= 100 or args.seeds < 1 or args.jobs < 1:
        parser.error("maximum must be 1..100 and seeds/jobs must be positive")
    report = run_sweep(args.engine.resolve(), args.mode, args.maximum, args.seeds, args.jobs, args.complete)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()

"""Measure the next research tier against as many lower-tier units as it buys."""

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


STUDIES = 8  # In the same order as UpgradeStudies in balance_rules.nim.


def matches(engine, directory, seeds, study, tier, first, last):
    output = directory / f"{study}-{tier}-{first}.jsonl"
    command = [str(engine), "break-even", str(output), str(study), str(tier),
               str(first), str(last), str(seeds)]
    subprocess.run(command, check=True)
    return study, tier, [json.loads(line) for line in output.read_text().splitlines()]


def summarize(series, maximum, seeds):
    trials = seeds * 2
    required = (3 * trials + 3) // 4
    series.sort(key=lambda item: item["count"])
    if [point["count"] for point in series] != list(range(1, maximum + 1)):
        raise ValueError("Incomplete or repeated army sizes")
    for point in series:
        if point["status"] == "clears":
            if point["trials"] != trials or point["wins"] < required:
                raise ValueError(f"Unconfirmed win target: {point}")
        elif (point["status"] != "misses" or
              point["wins"] + trials - point["trials"] >= required):
            raise ValueError(f"Unconfirmed miss: {point}")
    metadata = {key: series[0][key] for key in ("unit", "upgrade", "tier", "researchGold",
                "researchWood", "unitGold", "unitWood", "extraUnits")}
    if any(point[key] != value for point in series for key, value in metadata.items()):
        raise ValueError("Study changed budget or troops across counts")
    first_pass = next((point for point in series if point["status"] == "clears"), None)
    last_miss = next((point for point in reversed(series) if point["status"] == "misses"), None)
    sustained = (last_miss["count"] + 1 if last_miss else 1)
    if sustained > maximum:
        sustained = None
    sustained_text = f"All tested sizes {sustained}–{maximum} clear" if sustained else "No passing tail"
    return dict(metadata, minimumCount=first_pass["count"] if first_pass else None,
                qualifyingWins=first_pass["wins"] if first_pass else None, trials=trials,
                sustainedFrom=sustained, repeatAbove=sustained_text,
                series=[{key: point[key] for key in ("count", "wins", "trials", "draws", "timeouts", "status")}
                        for point in series])


def study_upgrades(engine, maximum, seeds, jobs):
    grouped = defaultdict(list)
    with TemporaryDirectory(prefix="lvd-upgrade-break-even-") as temp, ThreadPoolExecutor(jobs) as pool:
        directory = Path(temp)
        futures = [pool.submit(matches, engine, directory, seeds, study, tier, first, min(first + 4, maximum))
                   for first in range(1, maximum + 1, 5) for study in range(STUDIES) for tier in (1, 2)]
        for completed, future in enumerate(as_completed(futures), 1):
            study, tier, points = future.result()
            grouped[study, tier].extend(points)
            if completed % 32 == 0 or completed == len(futures):
                print(f"Measured {completed}/{len(futures)} upgrade batches", flush=True)
    rows = [summarize(series, maximum, seeds) for _, series in sorted(grouped.items())]
    for row in rows:
        print(f"{row['unit']} / {row['upgrade']} {row['tier']}: {row['minimumCount']} "
              f"(+{row['extraUnits']} opponent); sustained from {row['sustainedFrom']}", flush=True)
    return {"minimum": 1, "maximum": maximum, "seedCount": seeds, "mirrors": 2,
            "requiredWins": (6 * seeds + 3) // 4, "trials": 2 * seeds, "timeLimitSeconds": 180,
            "totalBattles": sum(point["trials"] for row in rows for point in row["series"]), "rows": rows}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--maximum", type=int, default=65)
    parser.add_argument("--seeds", type=int, default=8)
    parser.add_argument("--jobs", type=int, default=default_jobs(), help="Concurrent match workers")
    args = parser.parse_args()
    if not 1 <= args.maximum <= 100 or args.seeds < 1 or args.jobs < 1:
        parser.error("maximum must be 1–100 and seeds/jobs must be positive")
    report = study_upgrades(args.engine.resolve(), args.maximum, args.seeds, args.jobs)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()

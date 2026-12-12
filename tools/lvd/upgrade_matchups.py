"""Find the first matchup the upgraded army wins against the nearest-budget force."""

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


# The study index matches UpgradeStudies in balance_rules.nim.
STUDIES = (
    (0, "archer-arrows", "Archers", "Keenflight Arrows"),
    (1, "soldier-sword", "Soldiers", "Tempered Edges"),
    (2, "soldier-armor", "Soldiers", "Runed Plating"),
    (3, "archer-armor", "Archers", "Runed Plating"),
)
TRIAL_FIELDS = ("count", "wins", "trials")
BUDGET_FIELDS = ("unit", "upgrade", "tier", "researchGold", "researchWood", "unitGold", "unitWood", "extraUnits")
SIZES_PER_BATCH = 4


def nearest_extra_units(budget):
    unit_cost = 2 * budget["unitGold"] + budget["unitWood"]
    research_cost = 2 * budget["researchGold"] + budget["researchWood"]
    return (research_cost + unit_cost // 2) // unit_cost


def matchup_prefix(archive, reuse_archive):
    extra = nearest_extra_units(archive)
    if reuse_archive:
        if archive["extraUnits"] != extra:
            raise ValueError("Cannot reuse archive with a different opposing army size")
        return archive
    series = [dict(count=point["count"], wins=0, trials=0, draws=0, timeouts=0)
              for point in archive["series"]]
    return dict(archive, extraUnits=extra, series=series)


def summarize(study_id, archive, observed, maximum, total_trials):
    if (not 0 < len(observed) <= maximum
            or [point["count"] for point in observed] != list(range(1, len(observed) + 1))):
        raise ValueError(f"Incomplete matchup prefix for {study_id}")
    budget = {key: archive[key] for key in BUDGET_FIELDS}
    first_win = None
    added_battles = 0
    for old, new in zip(archive["series"], observed, strict=False):
        if any(new[key] != value for key, value in budget.items()):
            raise ValueError(f"Budget changed in {study_id} at {new['count']}")
        added = new["trials"] - old["trials"]
        counts = [new[key] - old[key] for key in ("wins", "draws", "timeouts")]
        if any(count < 0 for count in counts) or sum(counts) > added or new["trials"] > total_trials:
            raise ValueError(f"Matchup no longer agrees with its earlier trials: {study_id}")
        added_battles += added
        if new["wins"] * 2 > total_trials:
            if new["trials"] != total_trials or new is not observed[-1]:
                raise ValueError(f"First winning matchup needs its full trial set: {study_id}")
            first_win = new
        elif (new["wins"] + total_trials - new["trials"]) * 2 > total_trials:
            raise ValueError(f"Could still win with additional trials: {study_id} at {new['count']}")
    if first_win is None and len(observed) != maximum:
        raise ValueError(f"Missing army sizes for {study_id}")

    count = first_win["count"] if first_win else None
    return dict(
        budget,
        id=study_id,
        count=count,
        opponentCount=count + budget["extraUnits"] if first_win else None,
        wins=first_win["wins"] if first_win else None,
        trials=total_trials,
        examinedThrough=len(observed),
        additionalBattles=added_battles,
        observations=[{key: point[key] for key in TRIAL_FIELDS} for point in observed],
    )


def measure_chunk(engine, directory, study, archive, first, last, seeds):
    index, name, _, _ = study
    tier = archive["tier"]
    study_id = f"{name}-{tier}"
    prefix = directory / f"{study_id}-{first}-prefix.json"
    output = directory / f"{study_id}-{first}.jsonl"
    prefix.write_text(json.dumps(archive["series"][first - 1:last]))
    subprocess.run([str(engine), "upgrade-matchup", str(output), str(index), str(tier), str(first),
                    str(last), str(seeds), str(prefix)], check=True)
    return [json.loads(line) for line in output.read_text().splitlines()]


def first_majority(points, seeds):
    return next((point["count"] for point in points if point["wins"] > seeds), None)


def build_report(engine, archive, jobs, reuse_archived=()):
    maximum = archive["maximum"]
    seeds = archive["seedCount"]
    if archive["minimum"] != 1 or archive["mirrors"] != 2 or archive["trials"] != seeds * 2:
        raise ValueError("Expected the archived mirrored study from size 1")
    previous = {(row["unit"], row["upgrade"], row["tier"]): row for row in archive["rows"]}
    if any(len(row["series"]) != maximum for row in previous.values()):
        raise ValueError("Each archived series must contain all army sizes")
    studies = {f"{study[1]}-{tier}": (study, previous[study[2:] + (tier,)])
               for tier in (1, 2) for study in STUDIES}
    if set(reuse_archived) - studies.keys():
        raise ValueError("Unknown upgrade study requested for archive reuse")
    studies = {key: (study, matchup_prefix(old, key in reuse_archived))
               for key, (study, old) in studies.items()}
    # Existing wins can bound the search. Earlier sizes may still win after resuming.
    limits = {key: first_majority(old["series"], seeds) or maximum for key, (_, old) in studies.items()}
    measured = defaultdict(list)
    with TemporaryDirectory(prefix="lvd-upgrade-matchups-") as tmp, ThreadPoolExecutor(jobs) as workers:
        directory = Path(tmp)
        pending = {
            workers.submit(measure_chunk, engine, directory, study, old, first,
                           min(first + SIZES_PER_BATCH - 1, limits[key]), seeds): (key, first)
            for first in range(1, maximum + 1, SIZES_PER_BATCH)
            for key, (study, old) in studies.items() if first <= limits[key]
        }
        for future in as_completed(pending):
            if future.cancelled():
                continue
            key, _ = pending[future]
            points = future.result()
            measured[key].extend(points)
            winner = first_majority(points, seeds)
            if winner is not None and winner < limits[key]:
                limits[key] = winner
                for later, (study_id, batch_start) in pending.items():
                    if study_id == key and batch_start > winner:
                        later.cancel()

    rows = []
    for key, (_, old) in studies.items():
        # Concurrent batches can finish out of order or beyond the first winner.
        observed = sorted((point for point in measured[key] if point["count"] <= limits[key]),
                          key=lambda point: point["count"])
        result = summarize(key, old, observed, maximum, seeds * 2)
        rows.append(result)
        print(f"{key}: {result['count']} vs {result['opponentCount']}, {result['wins']}/{result['trials']} wins, "
              f"searched through {result['examinedThrough']}, {result['additionalBattles']} new trials", flush=True)
    return {"minimum": 1, "maximum": maximum, "seedCount": seeds, "mirrors": 2,
            "trials": seeds * 2, "budgetRounding": "nearest-whole-unit",
            "reusedArchiveStudies": sorted(reuse_archived),
            "additionalBattles": sum(row["additionalBattles"] for row in rows),
            "rows": rows}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--jobs", type=int, default=default_jobs(), help="Concurrent match workers")
    parser.add_argument("--reuse-archived", action="append", default=[], metavar="STUDY-ID",
                        help="Reuse archived seed pairs for a matchup with unchanged budget and combat stats")
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("jobs must be positive")
    report = build_report(args.engine.resolve(), json.loads(args.archive.read_text()), args.jobs,
                          reuse_archived=args.reuse_archived)
    args.output.write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()

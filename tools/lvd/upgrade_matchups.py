"""Find the first same-budget matchup the upgraded army wins in a majority of trials."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


# The study index matches UpgradeStudies in balance_rules.nim.
STUDIES = (
    (0, "archer-arrows", "Archers", "Keenflight Arrows"),
    (1, "soldier-sword", "Soldiers", "Tempered Edges"),
    (2, "soldier-armor", "Soldiers", "Runed Plating"),
    (3, "archer-armor", "Archers", "Runed Plating"),
    (6, "rider-speed", "Riders", "Windrunner Training"),
)
TRIAL_FIELDS = ("count", "wins", "trials")
BUDGET_FIELDS = ("unit", "upgrade", "tier", "researchGold", "researchWood", "unitGold", "unitWood", "extraUnits")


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


def study_matchup(engine, directory, study, archive, maximum, seeds):
    index, name, _, _ = study
    tier = archive["tier"]
    study_id = f"{name}-{tier}"
    prefix = directory / f"{study_id}-prefix.json"
    output = directory / f"{study_id}.jsonl"
    prefix.write_text(json.dumps(archive["series"]))
    subprocess.run([str(engine), "upgrade-matchup", str(output), str(index), str(tier), "1",
                    str(maximum), str(seeds), str(prefix)], check=True)
    result = summarize(study_id, archive, [json.loads(line) for line in output.read_text().splitlines()],
                       maximum, seeds * 2)
    print(f"{study_id}: {result['count']} vs {result['opponentCount']}, {result['wins']}/{result['trials']} wins, "
          f"searched through {result['examinedThrough']}, {result['additionalBattles']} new trials", flush=True)
    return result


def build_report(engine, archive, jobs):
    maximum = archive["maximum"]
    seeds = archive["seedCount"]
    if archive["minimum"] != 1 or archive["mirrors"] != 2 or archive["trials"] != seeds * 2:
        raise ValueError("Expected the archived mirrored study from size 1")
    previous = {(row["unit"], row["upgrade"], row["tier"]): row for row in archive["rows"]}
    if any(len(row["series"]) != maximum for row in previous.values()):
        raise ValueError("Each archived series must contain all army sizes")
    with TemporaryDirectory(prefix="lvd-upgrade-matchups-") as tmp, ThreadPoolExecutor(jobs) as workers:
        directory = Path(tmp)
        futures = [workers.submit(study_matchup, engine, directory, study, previous[study[2:] + (tier,)],
                                  maximum, seeds) for tier in (1, 2) for study in STUDIES]
        rows = [future.result() for future in futures]
    return {"minimum": 1, "maximum": maximum, "seedCount": seeds, "mirrors": 2,
            "trials": seeds * 2, "additionalBattles": sum(row["additionalBattles"] for row in rows),
            "rows": rows}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--jobs", type=int, default=6)
    args = parser.parse_args()
    report = build_report(args.engine.resolve(), json.loads(args.archive.read_text()), args.jobs)
    args.output.write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()

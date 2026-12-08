"""Replay modeled orders, test nearby alternatives, and keep the fastest verified builds."""

import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from itertools import zip_longest
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

if __package__:
    from .poster_workers import default_jobs
else:
    from poster_workers import default_jobs


def order_key(plan):
    settings = dict(builderResource="gold", priorityMode="opportunistic", workerRally=[],
                    goldWorkersAfterWood=3, reassignWhenFunded=True, trainingQueueLimit=1,
                    earliestCast=False, expandGoldWorkers=0)
    settings.update({key: value for key, value in plan.items()
                     if key not in {"planId", "plannedSeconds", "actions"}})
    settings["actions"] = [{key: value for key, value in action.items() if key != "second"}
                           for action in plan["actions"]]
    return json.dumps(settings, sort_keys=True)


def uses_expansion(plan):
    return any(action["kind"] == "build" and action["item"] == "TownHallBuilding"
               for action in plan["actions"])


def variations(plan):
    """Vary worker assignments and production priorities through legal game orders."""
    has_cast = any(action["kind"] == "cast" for action in plan["actions"])
    if has_cast and uses_expansion(plan):
        for workers in (2, 4, 6, 8):
            yield dict(plan, expandGoldWorkers=workers, expansionMineSplit=[1, 1])
    for workers in range(6):
        yield dict(plan, initialGoldWorkers=workers)
    for resource in ("gold", "wood"):
        yield dict(plan, builderResource=resource)
    for mode in ("opportunistic", "strict"):
        yield dict(plan, priorityMode=mode)
    if has_cast:
        yield dict(plan, earliestCast=True)
    if any(action["kind"] == "train" for action in plan["actions"]):
        yield dict(plan, trainingQueueLimit=2)
    if uses_expansion(plan):
        yield dict(plan, expansionMineSplit=[1, 2])
    for workers in (4, 6):
        yield dict(plan, goldWorkersAfterWood=workers)
    yield dict(plan, reassignWhenFunded=False)

    rally = plan.get("workerRally", [])
    for index, resource in enumerate(rally):
        if resource not in {"gold", "wood"}:
            continue
        alternate = "wood" if resource == "gold" else "gold"
        yield dict(plan, workerRally=[*rally[:index], alternate, *rally[index + 1:]])
    if len(rally) > 1:
        yield dict(plan, workerRally=rally[::-1])

    prioritized = set()
    actions = plan["actions"]
    for index, action in enumerate(actions):
        kind, item = action["kind"], action["item"]
        identity = kind, item
        if index == 0 or kind == "cast" or identity in prioritized:
            continue
        prioritized.add(identity)
        # Leave the underlying prerequisite and affordability checks to the simulation.
        yield dict(plan, actions=[action, *actions[:index], *actions[index + 1:]])


def replay(engine, scenario, batch, temp, index):
    orders = temp / f"orders-{index}.json"
    measured = temp / f"measured-{index}.json"
    orders.write_text(json.dumps({"scenario": scenario, "goals": batch}))
    subprocess.run([engine, str(orders), str(measured)], check=True)
    return json.loads(measured.read_text())


def candidate_batches(goals, jobs):
    """Spread each goal's candidates across workers, including single-goal searches."""
    total = sum(len(goal["candidates"]) for goal in goals)
    # Two batches per worker give peers work to pick up when a replay runs long.
    size = min(total, jobs * 2 if jobs > 1 else 1)
    shards = [{} for _ in range(size)]
    index = 0
    for goal in goals:
        goal_id = goal["id"]
        for candidate in goal["candidates"]:
            shard = shards[index % size]
            if goal_id not in shard:
                shard[goal_id] = dict(goal, candidates=[])
            shard[goal_id]["candidates"].append(candidate)
            index += 1
    return [list(shard.values()) for shard in shards]


def best_runs(runs):
    return sorted((run for run in runs if run["completed"]), key=lambda run: run["seconds"])


def seed_plans(candidates, limit):
    base = [candidate for candidate in candidates if not uses_expansion(candidate)]
    expansion = [candidate for candidate in candidates if uses_expansion(candidate)]
    if not base or not expansion:
        return candidates[:limit]
    reserved = min(len(base), len(expansion), max(1, limit // 3))
    seeds = base[:reserved] + expansion[:reserved]
    for candidate in candidates:
        if len(seeds) >= limit:
            break
        if candidate not in seeds:
            seeds.append(candidate)
    return sorted(seeds, key=lambda candidate: candidate["plannedSeconds"])[:limit]


def check_builds(engine, model, seed_count, alternatives, rounds, jobs):
    scenario = model["scenario"]
    goals = model["goals"]
    tested = defaultdict(dict)
    seen = defaultdict(set)
    runs = defaultdict(list)
    baseline = {}
    measured_scenario = None

    def register(goal_id, plan):
        key = order_key(plan)
        if key in seen[goal_id]:
            return None
        seen[goal_id].add(key)
        plan = dict(plan, planId=f"{goal_id}-{len(tested[goal_id]) + 1:03d}")
        tested[goal_id][plan["planId"]] = plan
        return plan

    def measure(batch, temp, pool):
        nonlocal measured_scenario
        pending = [pool.submit(replay, engine, scenario, shard, temp, index)
                   for index, shard in enumerate(candidate_batches(batch, jobs))]
        by_plan = {}
        for process in pending:
            measured = process.result()
            measured_scenario = measured["scenario"]
            for goal in measured["goals"]:
                for run in goal["runs"]:
                    by_plan[goal["id"], run["planId"]] = run
        # Equal times favor the earlier registered candidate, independent of sharding.
        for goal in batch:
            goal_id = goal["id"]
            runs[goal_id].extend(by_plan[goal_id, plan["planId"]] for plan in goal["candidates"])

    with TemporaryDirectory(prefix="lvd-build-orders-") as directory, ThreadPoolExecutor(jobs) as pool:
        temp = Path(directory)
        batch = []
        for goal in goals:
            candidates = []
            for candidate in seed_plans(goal["candidates"], seed_count):
                registered = register(goal["id"], candidate)
                if registered is not None:
                    candidates.append(registered)
                if len(candidates) == seed_count:
                    break
            if not candidates:
                raise ValueError(f"Missing modeled candidates for {goal['id']}")
            baseline[goal["id"]] = candidates[0]["planId"]
            batch.append(dict(goal, candidates=candidates))
        measure(batch, temp, pool)

        for _ in range(rounds):
            batch = []
            for goal in goals:
                goal_id = goal["id"]
                ranked = best_runs(runs[goal_id])
                leaders = [tested[goal_id][run["planId"]] for run in ranked[:3]]
                if leaders and all(uses_expansion(plan) == uses_expansion(leaders[0]) for plan in leaders):
                    other = next((tested[goal_id][run["planId"]] for run in ranked
                                  if uses_expansion(tested[goal_id][run["planId"]]) != uses_expansion(leaders[0])), None)
                    if other is not None:
                        leaders.append(other)
                if not leaders:
                    leaders = list(tested[goal_id].values())[:3]
                candidates = []
                for neighbors in zip_longest(*(variations(plan) for plan in leaders)):
                    for candidate in neighbors:
                        if candidate is None:
                            continue
                        registered = register(goal_id, candidate)
                        if registered is not None:
                            candidates.append(registered)
                        if len(candidates) >= alternatives:
                            break
                    if len(candidates) >= alternatives:
                        break
                if candidates:
                    batch.append(dict(goal, candidates=candidates))
            if not batch:
                break
            measure(batch, temp, pool)

    results = []
    for goal in goals:
        goal_id = goal["id"]
        measured = runs[goal_id]
        ranked = best_runs(measured)
        if not ranked:
            reasons = sorted({run.get("stopReason", "") for run in measured})
            raise ValueError(f"No verified completion for {goal_id} after {len(measured)} runs: {reasons}")
        winner = ranked[0]
        first = next(run for run in measured if run["planId"] == baseline[goal_id])
        shortlisted = {run["planId"]: run for run in (winner, first)}
        best_by_economy = {}
        for expanded, label in ((False, "oneHall"), (True, "twoHalls")):
            eligible = [run for run in ranked if uses_expansion(tested[goal_id][run["planId"]]) == expanded]
            if eligible:
                best = eligible[0]
                best_by_economy[label] = {"plan": tested[goal_id][best["planId"]], "seconds": best["seconds"]}
                shortlisted[best["planId"]] = best
        result = {key: value for key, value in goal.items() if key != "candidates"}
        result.update(plannedSeconds=tested[goal_id][first["planId"]]["plannedSeconds"],
                      testedCandidates=len(measured), completedCandidates=len(ranked),
                      modelBestPlan=tested[goal_id][first["planId"]],
                      selectedPlan=tested[goal_id][winner["planId"]],
                      runs=list(shortlisted.values()), bestByEconomy=best_by_economy,
                      measuredCandidates=[{key: run[key] for key in ("planId", "seconds", "ticks",
                                          "completed", "stopReason", "finalStateHash")}
                                          for run in measured])
        results.append(result)
        baseline_time = f"{first['seconds']:.2f}s" if first["completed"] else "incomplete"
        print(f"{goal_id}  model {result['plannedSeconds']:.2f}s  first replay {baseline_time}  "
              f"best {winner['seconds']:.2f}s  ({len(ranked)}/{len(measured)} completed)", flush=True)
        if "twoHalls" in best_by_economy:
            times = ", ".join(f"{label} {run['seconds']:.2f}s" for label, run in best_by_economy.items())
            print(f"  {times}", flush=True)
    return {"scenario": measured_scenario, "estimatedEconomy": scenario.get("economy"),
            "search": {"seeds": seed_count, "alternativesPerRound": alternatives, "rounds": rounds},
            "goals": results}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("plans", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--seeds", type=int, default=8, help="Number of modeled candidates per goal")
    parser.add_argument("--alternatives", type=int, default=24, help="Candidates per goal per search round")
    parser.add_argument("--rounds", type=int, default=2)
    parser.add_argument("--jobs", type=int, default=default_jobs(),
                        help="Parallel game runner processes (default: all available CPUs)")
    args = parser.parse_args()
    if args.seeds < 1 or args.alternatives < 1 or args.rounds < 0 or args.jobs < 1:
        parser.error("seeds, alternatives, and jobs must be positive and rounds non-negative")
    model = json.loads(args.plans.read_text())
    report = check_builds(str(args.engine.resolve()), model, args.seeds, args.alternatives,
                          args.rounds, args.jobs)
    args.output.write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()

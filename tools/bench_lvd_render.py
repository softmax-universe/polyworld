#!/usr/bin/env python3
"""Build frozen LvD crowd renderers, then compare completed-frame throughput.

python3 tools/bench_lvd_render.py build --label opengl --backend opengl
python3 tools/bench_lvd_render.py build --label metal-baseline --backend metal
# Build a separately labelled candidate after the renderer change.
python3 tools/bench_lvd_render.py run --labels opengl,metal-baseline,metal-candidate
# Use --camera focused for a closer forest/river view with off-camera units.

Labels intentionally retain different source revisions. Each executable must
still match its successful build manifest; the scene and quality must match.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import re
import signal
import statistics
import subprocess
import sys
import time

import bench_backends as common
from bench_gota_throughput import clean_environment as base_environment
from bench_gota_throughput import dependencies, read_json, sha256

ROOT = common.ROOT
SOURCE = ROOT / "games/light_vs_dark/tests/bench_render.nim"
CAMERAS = {"wide": (62, [0, 0, -2]), "focused": (34, [-10, 0, -2])}
GRAPHICS_OVERRIDES = {
    # characters/lighting, shadow setup, capture camera and stats overlays.
    "TOON_HOUR", "TOON_LIGHT", "SUN_SHADOWS", "CAM_DIST", "CAM_X", "CAM_Z",
    "VIEW_MODE", "SHOW_TILES", "SIM_SECONDS", "SHOW_STATS", "SCREENSHOT_PATH",
}


def clean_environment() -> tuple[dict, list[str]]:
    """Uses default lighting/shadows and removes inherited capture/trace tuning."""
    environment, removed = base_environment()
    for key in list(environment):
        if key in GRAPHICS_OVERRIDES or key.startswith("LVD_BENCH_"):
            removed.append(key)
            del environment[key]
    return environment, sorted(removed)


def art_snapshot() -> dict:
    """Records the configured native art repository without scanning its parent."""
    source = (ROOT / "src/polyworld/common.nim").read_text()
    match = re.search(r'DataRoot\*.*?\belse:\s*"([^"]+)"', source, re.DOTALL)
    if not match:
        raise common.BenchmarkError("Cannot resolve the native DataRoot default")
    directory = (ROOT / match.group(1)).resolve()
    if not directory.is_relative_to(ROOT) and directory != ROOT.parent / "polyworld_art":
        raise common.BenchmarkError(f"Art path is outside the configured benchmark workspace: {directory}")

    def git(*arguments: str) -> bytes:
        return subprocess.check_output(["git", "-C", str(directory), *arguments])

    commit = git("rev-parse", "HEAD").decode().strip()
    index = git("ls-files", "--stage", "-z")
    changes = git("diff", "--binary", "--no-ext-diff", "HEAD", "--")
    status = git("status", "--porcelain=v1", "-z")
    untracked = sorted(name for name in git("ls-files", "--others", "--exclude-standard", "-z").split(b"\0") if name)
    digest = hashlib.sha256(index + b"\0" + changes + b"\0" + status)
    for name in untracked:
        path = directory / os.fsdecode(name)
        if path.is_symlink():
            content = os.fsencode(os.readlink(path))
        elif path.is_file():
            content = sha256(path).encode()
        else:
            raise common.BenchmarkError(f"Untracked art entry changed while fingerprinting: {path}")
        digest.update(b"\0" + name + b"\0" + content)
    return {"path": str(directory), "commit": commit,
            "worktreeHash": digest.hexdigest(), "clean": not status,
            "untrackedFiles": len(untracked),
            "hashScope": "Git index and tracked diff, plus untracked file contents; ignored files excluded"}


def logged_process(command: list[str], environment: dict, log: Path, timeout: float) -> dict:
    """Runs one child, always terminating and reaping an interrupted process group."""
    log.parent.mkdir(parents=True, exist_ok=True)
    started = time.time()
    with log.open("w") as output:
        output.write("Command: " + json.dumps(command) + "\n")
        output.flush()
        process = subprocess.Popen(command, cwd=ROOT, env=environment,
            stdout=output, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            code = process.wait(timeout=timeout)
        except BaseException as error:
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                process.wait()
            if isinstance(error, subprocess.TimeoutExpired):
                raise common.BenchmarkError(f"Timed out after {timeout:g}s: {log}") from error
            raise
    if code:
        tail = "\n".join(log.read_text(errors="replace").splitlines()[-20:])
        raise common.BenchmarkError(f"Command failed ({code}): {log}\n{tail}")
    return {"command": command, "exitCode": code, "log": str(log),
            "started": started, "wallSeconds": time.time() - started}


def label(value: str) -> str:
    """Keeps artifact labels to one safe directory component."""
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]*", value):
        raise argparse.ArgumentTypeError("Use a letter/number followed by letters, numbers, _ or -")
    return value


def names(value: str) -> list[str]:
    """Parses distinct treatment names in their requested order."""
    result = [label(item) for item in value.split(",")]
    if len(set(result)) != len(result):
        raise argparse.ArgumentTypeError("Labels must be distinct")
    return result


def counts(value: str) -> list[int]:
    """Parses positive, distinct crowd sizes."""
    try:
        result = [int(item) for item in value.split(",")]
    except ValueError as error:
        raise argparse.ArgumentTypeError("Use comma-separated unit counts") from error
    if not result or any(not 1 <= item <= 600 for item in result) or len(set(result)) != len(result):
        raise argparse.ArgumentTypeError("Unit counts must be distinct and between 1 and 600")
    return result


def snapshot() -> dict:
    """Fingerprints the project and its explicitly selected local dependencies."""
    dependency_names = [line.split()[0] for line in (ROOT / "nimby.lock").read_text().splitlines()
                        if line.strip()]
    overrides = [name for name in ["POLYWORLD_DEPS", *(name.upper() + "_PATH" for name in dependency_names)]
                 if os.environ.get(name)]
    if overrides or not (ROOT / ".deps").is_dir():
        raise common.BenchmarkError("Use the project's .deps without dependency path overrides for this benchmark")
    paths = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
        cwd=ROOT).decode().split("\0")
    digest = hashlib.sha256()
    for relative in sorted(set(paths)):
        path = ROOT / relative
        if path.is_file() and path.suffix in {".nim", ".nims", ".cfg", ".lock"}:
            digest.update(relative.encode() + b"\0" + path.read_bytes() + b"\0")
    return {"commit": common.repository_commit(), "sourceHash": digest.hexdigest(),
            "dependencies": dependencies(), "fixtureSourceSha256": sha256(SOURCE),
            "art": art_snapshot()}


def binary(path: Path) -> dict:
    """Identifies the exact executable, rejecting missing/non-executable files."""
    if not path.is_file() or not os.access(path, os.X_OK):
        raise common.BenchmarkError(f"Missing executable: {path}")
    return {"path": str(path), "sha256": sha256(path), "bytes": path.stat().st_size}


def build(args: argparse.Namespace) -> None:
    """Builds one label with its own binary, cache and verified provenance."""
    area = args.out / "builds" / args.label
    if (area / "build.json").exists():
        raise common.BenchmarkError(f"Preserve frozen builds; choose a new label: {args.label}")
    artifact = area / "bin/bench-render"
    artifact.parent.mkdir(parents=True, exist_ok=True)
    flags = ["--hints:off", "-d:release", "-d:backendBench", "-d:backendThroughput",
             "-d:BackendBenchSamples=1"]
    if args.backend == "metal":
        flags += ["-d:useMetal4", "-d:metalProfile"]
    command = [args.nim, "c", *flags, f"--nimcache:{area / 'cache'}",
               f"--out:{artifact}", str(SOURCE)]
    manifest = {"label": args.label, "backend": args.backend,
                "started": datetime.now(timezone.utc).isoformat(), "command": command,
                "nimVersion": subprocess.check_output([args.nim, "--version"], text=True).strip(),
                "start": snapshot(), "passed": False}
    common.write_json(area / "build.json", manifest)
    try:
        environment, removed = clean_environment()
        manifest["removedEnvironmentKeys"] = removed
        manifest["stage"] = logged_process(command, environment, area / "build.log", args.build_timeout)
        manifest["end"] = snapshot()
        manifest["binary"] = binary(artifact)
        if manifest["start"] != manifest["end"]:
            raise common.BenchmarkError("Sources or dependencies changed during the build")
        manifest["passed"] = True
    except Exception as error:
        manifest["error"] = str(error)
        raise
    finally:
        common.write_json(area / "build.json", manifest)
    print(f"Built {args.label}: {artifact}", flush=True)


def load_build(args: argparse.Namespace, name: str) -> dict:
    """Accepts historical sources but requires the original verified executable."""
    built = read_json(args.out / "builds" / name / "build.json")
    if (not built.get("passed") or built.get("label") != name or
            built.get("backend") not in ("opengl", "metal") or
            built.get("start") != built.get("end")):
        raise common.BenchmarkError(f"Incomplete or inconsistent build manifest: {name}")
    defines = {flag.split(":", 1)[1].lower().replace("_", "")
               for flag in built.get("command", []) if flag.startswith(("-d:", "--define:"))}
    required = {"release", "backendbench", "backendthroughput", "backendbenchsamples=1"}
    if built["backend"] == "metal":
        required.update(("usemetal4", "metalprofile"))
    if not required <= defines or "metalsynchronous" in defines:
        raise common.BenchmarkError(f"Build flags differ from the throughput/profile contract: {name}")
    if any(flag.startswith("dataroot=") for flag in defines):
        raise common.BenchmarkError("Custom DataRoot builds require a matching art-provenance implementation")
    if binary(Path(built["binary"]["path"])) != built["binary"]:
        raise common.BenchmarkError(f"Executable changed after its build: {name}")
    return built


def validate(payload: dict, fixture: dict, args: argparse.Namespace, backend: str, units: int) -> float:
    """Requires the intended frozen scene and every submitted frame to complete."""
    common.validate_payload(payload, args, "lvd", backend)
    distance, center = CAMERAS[args.camera]
    expected = {"fixtureVersion": 4, "camera": args.camera,
                "cameraDistance": distance, "cameraCenter": center,
                "unitCount": units, "requestedWorldSamples": args.aa, "captureSamples": 1,
                "width": 1280, "height": 800, "renderedFrames": args.warmup + args.frames,
                "treeLod": 2, "shadows": True, "simpleWater": False, "ambientOcclusion": True,
                "simulationTick": 0, "animationHz": 60, "screenshotOnly": False}
    for key, value in expected.items():
        if fixture.get(key) != value:
            raise common.BenchmarkError(f"Unexpected fixture {key}: {fixture.get(key)!r}; expected {value!r}")
    for key in ("treeTiles", "sceneryCount", "waterLayers", "waterTiles", "visibleUnitCenters"):
        if type(fixture.get(key)) is not int or fixture[key] <= 0:
            raise common.BenchmarkError(f"Fixture has no visible workload for {key}")
    if fixture["visibleUnitCenters"] > units:
        raise common.BenchmarkError("Visible unit centers exceed the requested population")
    if args.camera == "wide" and fixture["visibleUnitCenters"] != units:
        raise common.BenchmarkError("Some requested units are outside the wide camera")
    follow_lift = fixture.get("cameraFollowLift")
    if (not isinstance(follow_lift, (int, float)) or
            not math.isclose(follow_lift, 0.08, abs_tol=1e-7)):
        raise common.BenchmarkError("Camera follow lift differs from the fixture")
    # rtsFollowFrame at the fixed 0.92-radian pitch and 45-degree field of view.
    height = distance * math.sin(0.92)
    lift = height * (1 / math.tan(0.92 - math.pi / 8) -
                     1 / math.tan(0.92 + math.pi / 8)) * 0.08
    target = fixture.get("cameraTarget")
    expected_target = [center[0], center[1], center[2] + lift]
    if (not isinstance(target, list) or len(target) != 3 or
            any(not isinstance(value, (int, float)) or
                not math.isclose(value, expected_value, abs_tol=1e-5)
                for value, expected_value in zip(target, expected_target))):
        raise common.BenchmarkError("Camera target differs from the selected view")
    for key in ("scope", "treeLod", "shadows", "simpleWater", "ambientOcclusion", "cameraTarget", "cameraDistance"):
        if key not in fixture:
            raise common.BenchmarkError(f"Missing fixture setting: {key}")
    initial = fixture.get("initialStateHash")
    if initial is None or initial != fixture.get("verifiedUnchangedStateHash"):
        raise common.BenchmarkError("The frozen simulation state changed during rendering")
    if any(frame["tick"] != 0 for frame in payload["framesData"]):
        raise common.BenchmarkError("The render-only fixture advanced simulation ticks")
    if payload.get("capacity") != 3:
        raise common.BenchmarkError("Expected three bounded outstanding frames")
    if backend == "metal":
        profile = payload.get("metal")
        if not isinstance(profile, dict) or not profile.get("gpuTimedBuffers", 0):
            raise common.BenchmarkError("Metal results must include GPU timestamp profiling")
    return payload["elapsedMs"] / payload["completedFrames"]


def run(args: argparse.Namespace) -> None:
    """Runs one renderer at a time, preserving successful and failed attempts."""
    builds = {name: load_build(args, name) for name in args.labels}
    fixture_hashes = {item["end"]["fixtureSourceSha256"] for item in builds.values()}
    if len(fixture_hashes) != 1:
        raise common.BenchmarkError("Labels were built with different benchmark fixture sources")
    run_dir = args.run_dir or args.out / "runs" / datetime.now().strftime("%Y%m%d-%H%M%S")
    if run_dir.exists():
        raise common.BenchmarkError(f"Preserve prior measurements; choose a new run directory: {run_dir}")
    environment, removed = clean_environment()
    launch_arguments = ["-NSAppSleepDisabled", "YES"] if sys.platform == "darwin" else []
    initial = snapshot()
    for name, built in builds.items():
        built_art = built["end"].get("art")
        if built_art is not None and built_art["path"] != initial["art"]["path"]:
            raise common.BenchmarkError(f"Recorded build art path differs from this runtime workspace: {name}")
    manifest = {"started": datetime.now(timezone.utc).isoformat(), "start": initial,
                "builds": builds, "passed": False,
                "method": {"metric": "elapsedMs / completedFrames, including final GPU drain",
                           "scope": "Frozen simulation, deterministic animation and real game rendering",
                           "worldAa": args.aa, "captureSamples": 1, "units": args.units,
                           "camera": args.camera,
                           "width": 1280, "height": 800, "warmup": args.warmup,
                           "frames": args.frames, "trials": args.trials,
                           "timedConcurrency": 1, "cooldownSeconds": args.cooldown,
                           "order": "Rotate labels and crowd sizes each trial",
                           "lighting": "Default game lighting; TOON_HOUR, TOON_LIGHT and SUN_SHADOWS overrides removed",
                           "ambientOcclusionMeaning": "Configured preference only; LvD has no separate AO pass",
                           "artProvenance": "Runtime art revision and working tree checked before and after all trials",
                           "buildsWithoutArtProvenance": [name for name, item in builds.items()
                                                         if "art" not in item["end"]],
                           "appNap": {"processArguments": launch_arguments,
                                      "appliedToAllBackends": sys.platform == "darwin",
                                      "persistentSystemSettingsChanged": False},
                           "removedEnvironmentKeys": sorted(removed)}, "cases": []}
    common.write_json(run_dir / "run.json", manifest)
    references, groups, failures = {}, {}, []
    try:
        for trial in range(args.trials):
            sizes = args.units[trial % len(args.units):] + args.units[:trial % len(args.units)]
            for units in sizes:
                shift = (trial + args.units.index(units)) % len(args.labels)
                labels = args.labels[shift:] + args.labels[:shift]
                for name in labels:
                    stem = f"{name}-{units}-trial{trial + 1}"
                    raw = run_dir / "raw" / f"{stem}.json"
                    fixture_path = raw.with_suffix(".fixture.json")
                    record = {"label": name, "units": units, "trial": trial + 1,
                              "raw": str(raw), "fixture": str(fixture_path), "passed": False}
                    manifest["cases"].append(record)
                    common.write_json(run_dir / "run.json", manifest)
                    time.sleep(args.cooldown)
                    print(f"Measuring {stem}, camera {args.camera}, world AA {args.aa}x", flush=True)
                    settings = dict(environment, LVD_BENCH_UNITS=str(units), LVD_BENCH_AA=str(args.aa),
                                    LVD_BENCH_CAMERA=args.camera,
                                    LVD_BENCH_FIXTURE_OUTPUT=str(fixture_path),
                                    POLYWORLD_BENCH_OUTPUT=str(raw), POLYWORLD_BENCH_WARMUP=str(args.warmup),
                                    POLYWORLD_BENCH_FRAMES=str(args.frames))
                    try:
                        if load_build(args, name) != builds[name]:
                            raise common.BenchmarkError("Frozen build manifest changed during measurement")
                        record["process"] = logged_process([builds[name]["binary"]["path"], *launch_arguments],
                            settings, run_dir / "logs" / f"{stem}.log", args.timeout)
                        payload, fixture = read_json(raw), read_json(fixture_path)
                        record["msPerCompletedFrame"] = validate(payload, fixture, args, builds[name]["backend"], units)
                        if units in references and fixture != references[units]:
                            raise common.BenchmarkError("Fixture state, camera, counts or quality differs between treatments")
                        references[units] = fixture
                        groups.setdefault((name, units), []).append(record["msPerCompletedFrame"])
                        record["passed"] = True
                        print(f"  {record['msPerCompletedFrame']:.3f} ms/completed frame", flush=True)
                    except (common.BenchmarkError, OSError, ValueError, KeyError) as error:
                        record["error"] = str(error)
                        failures.append(stem)
                        print(f"  FAILED: {error}", file=sys.stderr, flush=True)
                    common.write_json(run_dir / "run.json", manifest)
        manifest["end"] = snapshot()
        for name in args.labels:
            if load_build(args, name) != builds[name]:
                raise common.BenchmarkError("Frozen build manifest changed during measurement")
        if manifest["start"] != manifest["end"]:
            raise common.BenchmarkError("Project or dependencies changed during measurement")
        if failures:
            raise common.BenchmarkError("Failed cases retained: " + ", ".join(failures))
        manifest["passed"] = True
        summary = [{"label": name, "units": units, "trialMs": values,
                    "medianMs": statistics.median(values), "minMs": min(values), "maxMs": max(values)}
                   for (name, units), values in groups.items()]
        common.write_json(run_dir / "summary.json", {"passed": True, "method": manifest["method"], "results": summary})
        print(json.dumps(summary, indent=2))
    except BaseException as error:
        manifest["error"] = str(error)
        raise
    finally:
        common.write_json(run_dir / "run.json", manifest)


def main() -> None:
    """Selects the build or sequential timing phase."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("build", "run"))
    parser.add_argument("--out", type=Path, default=ROOT / "tmp/lvd-render-bench")
    parser.add_argument("--label", type=label)
    parser.add_argument("--backend", choices=("opengl", "metal"))
    parser.add_argument("--labels", type=names, default=names("opengl,metal-baseline,metal-candidate"))
    parser.add_argument("--units", type=counts, default=counts("100,300,600"))
    parser.add_argument("--camera", choices=tuple(CAMERAS), default="wide")
    parser.add_argument("--aa", type=int, choices=(0, 4), default=4)
    parser.add_argument("--warmup", type=int, default=600)
    parser.add_argument("--frames", type=int, default=1800)
    parser.add_argument("--trials", type=int, default=3)
    parser.add_argument("--cooldown", type=float, default=2)
    parser.add_argument("--timeout", type=float, default=600)
    parser.add_argument("--build-timeout", type=float, default=1800)
    parser.add_argument("--nim", default="nim")
    parser.add_argument("--run-dir", type=Path)
    args = parser.parse_args()
    args.out = args.out.resolve()
    if args.run_dir:
        args.run_dir = args.run_dir.resolve()
    if not 0 <= args.warmup <= 100000 or not 1 <= args.frames <= 100000 or args.trials < 1:
        parser.error("Require 0..100000 warmup, 1..100000 frames, and positive trials")
    if any(not math.isfinite(value) or value <= 0 for value in (args.timeout, args.build_timeout)) or not math.isfinite(args.cooldown) or args.cooldown < 0:
        parser.error("Timeouts must be positive and cooldown nonnegative")
    args.mode, args.samples = "throughput", 1
    if args.phase == "build":
        if not args.label or not args.backend:
            parser.error("build requires --label and --backend")
        build(args)
    else:
        run(args)


if __name__ == "__main__":
    try:
        main()
    except (common.BenchmarkError, OSError, ValueError, KeyError) as error:
        sys.exit(str(error))

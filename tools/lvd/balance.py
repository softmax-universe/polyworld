#!/usr/bin/env python3
"""Unified Light vs Dark balance & scaling atlas driver.

Usage:
  python3 tools/lvd/balance.py                  # Incremental build + render report.html (<2s when cached)
  python3 tools/lvd/balance.py --full --jobs 4  # Full clean rebuild of mechanics-snapshot.json + report.html
  python3 tools/lvd/balance.py --render-only    # Render report.html & rules-table.html without simulation
  python3 tools/lvd/balance.py --check          # CI freshness check against live compiled rules
"""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parents[1]
DOCS_DIR = REPO_ROOT / "docs" / "lvd-balance"

if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import mechanics  # noqa: E402
import scaling_report  # noqa: E402


def render_docs(docs_dir: Path, snap_path: Path) -> None:
    snapshot = json.loads(snap_path.read_text(encoding="utf-8"))
    concrete_path = docs_dir / "report.json"
    concrete = json.loads(concrete_path.read_text(encoding="utf-8")) if concrete_path.exists() else None
    bo_path = docs_dir / "build-orders.json"
    build_orders = json.loads(bo_path.read_text(encoding="utf-8")) if bo_path.exists() else None

    html_text = scaling_report.render_scaling_atlas_html(snapshot, concrete, build_orders)
    (docs_dir / "report.html").write_text(html_text, encoding="utf-8")
    (docs_dir / "rules-table.html").write_text(scaling_report.render_rules_redirect(), encoding="utf-8")


def run_check(docs_dir: Path, nim_bin: str) -> int:
    snap_path = docs_dir / "mechanics-snapshot.json"
    if not snap_path.exists():
        print(f"ERROR: missing committed snapshot {snap_path}", file=sys.stderr)
        return 1

    committed = json.loads(snap_path.read_text(encoding="utf-8"))
    errs = mechanics.validate_snapshot(committed)
    if errs:
        for e in errs:
            print(f"ERROR: {e}", file=sys.stderr)
        return 1

    # Re-export compiled static rules & derived tables from current checkout and compare rules_hash.
    with tempfile.TemporaryDirectory(prefix="lvd-balance-check-") as td:
        fresh_snap_path, _ = mechanics.build_snapshot(
            engine_commit=None,
            suite="static",
            fast=True,
            out_dir=Path(td),
            jobs=1,
            nim_bin=nim_bin,
            clean_archive=False,
        )
        fresh = json.loads(fresh_snap_path.read_text(encoding="utf-8"))

    mismatches: list[str] = []
    if committed["game_ver"] != fresh["game_ver"]:
        mismatches.append(f"game_ver drifted: committed {committed['game_ver']} != live {fresh['game_ver']}")
    if committed["engine"]["content_hash"] != fresh["engine"]["content_hash"]:
        mismatches.append(
            f"content_hash drifted: committed {committed['engine']['content_hash']} != live {fresh['engine']['content_hash']}"
        )
    if committed["engine"]["nimby_lock_sha256"] != fresh["engine"]["nimby_lock_sha256"]:
        mismatches.append("nimby.lock sha256 drifted")
    if committed["rules_hash"] != fresh["rules_hash"]:
        mismatches.append(
            f"rules_hash drifted: committed {committed['rules_hash'][:12]} != live {fresh['rules_hash'][:12]}"
        )

    if mismatches:
        print("STALE MECHANICS SNAPSHOT DETECTED:", file=sys.stderr)
        for m in mismatches:
            print(f"  - {m}", file=sys.stderr)
        diff = mechanics.diff_snapshots(committed, fresh)
        print(mechanics.render_diff_markdown(diff), file=sys.stderr)
        print("Run `python3 tools/lvd/balance.py --full --jobs 4` to refresh.", file=sys.stderr)
        return 1

    # Check rendered report.html matches current snapshot & concrete report.
    concrete_path = docs_dir / "report.json"
    concrete = json.loads(concrete_path.read_text(encoding="utf-8")) if concrete_path.exists() else None
    bo_path = docs_dir / "build-orders.json"
    build_orders = json.loads(bo_path.read_text(encoding="utf-8")) if bo_path.exists() else None
    expected_html = scaling_report.render_scaling_atlas_html(committed, concrete, build_orders)
    actual_html = (docs_dir / "report.html").read_text(encoding="utf-8") if (docs_dir / "report.html").exists() else ""
    if actual_html != expected_html:
        print("ERROR: docs/lvd-balance/report.html is stale; run `python3 tools/lvd/balance.py --render-only`", file=sys.stderr)
        return 1

    print(
        f"OK: game_ver={committed['game_ver']} content_hash={committed['engine']['content_hash']} "
        f"rules_hash={committed['rules_hash'][:12]} cliffs={len(committed['cliffs'])} (report.html fresh)"
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Unified Light vs Dark balance & Scaling Atlas CLI")
    parser.add_argument("--full", action="store_true", help="Run full probe suite and re-render")
    parser.add_argument("--fast", action="store_true", help="Run fast probe suite and re-render")
    parser.add_argument("--render-only", action="store_true", help="Re-render HTML from saved snapshot without simulating")
    parser.add_argument("--check", action="store_true", help="Verify committed snapshot and report match live rules")
    parser.add_argument("--engine-commit", default=None, help="Optional git commit for clean-archive build")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--docs-dir", default=str(DOCS_DIR))
    parser.add_argument("--nim-bin", default=None)
    args = parser.parse_args(argv)

    docs_dir = Path(args.docs_dir)
    snap_path = docs_dir / "mechanics-snapshot.json"

    if args.render_only:
        render_docs(docs_dir, snap_path)
        print(f"Rendered {docs_dir / 'report.html'} and {docs_dir / 'rules-table.html'} (no simulation)")
        return 0

    nim_bin = mechanics.find_nim_bin(args.nim_bin)

    if args.check:
        return run_check(docs_dir, nim_bin)

    # Default incremental mode: skip simulation if snapshot is already valid and matches current content/nimby.
    if not args.full and not args.fast and snap_path.exists():
        committed = json.loads(snap_path.read_text(encoding="utf-8"))
        nimby_sha = mechanics.sha256_file(REPO_ROOT / "nimby.lock")
        if (
            not mechanics.validate_snapshot(committed)
            and committed["engine"]["nimby_lock_sha256"] == nimby_sha
        ):
            render_docs(docs_dir, snap_path)
            print(f"Cached snapshot valid (rules={committed['rules_hash'][:12]}); rendered report.html in no-op mode")
            return 0

    snap_path, prov_path = mechanics.build_snapshot(
        engine_commit=args.engine_commit,
        suite="all",
        fast=args.fast,
        out_dir=docs_dir,
        jobs=args.jobs,
        nim_bin=nim_bin,
        clean_archive=bool(args.engine_commit),
    )
    render_docs(docs_dir, snap_path)
    prov = json.loads(prov_path.read_text(encoding="utf-8"))
    print(
        f"Published {snap_path} & {docs_dir / 'report.html'} "
        f"(trials={sum(prov['trial_counts'].values())}, cliffs={prov['cliff_count']}, {prov['total_seconds']:.2f}s)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

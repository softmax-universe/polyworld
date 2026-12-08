"""Compile the LvD arena runner and check parallel CSV publication."""

import csv
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def main():
    root = Path(__file__).resolve().parents[1]
    with TemporaryDirectory(prefix="lvd parallel arena ") as path:
        directory = Path(path)
        engine = directory / ("lvd-rules.exe" if os.name == "nt" else "lvd-rules")
        subprocess.run(
            ["nim", "c", "-d:headless", f"--out:{engine}", "tools/lvd/balance_rules.nim"],
            cwd=root, check=True,
        )
        serial, parallel = directory / "serial.csv", directory / "parallel.csv"
        trials = ["2", "1", "5", "--seed-start=3"]
        for output, jobs in ((serial, 1), (parallel, 3)):
            subprocess.run([str(engine), "skeleton-packages", str(output), *trials, f"--jobs={jobs}"],
                           cwd=root, check=True, capture_output=True, text=True, timeout=60)
        previous = serial.read_bytes()
        assert previous == parallel.read_bytes()
        with parallel.open(newline="") as source:
            rows = list(csv.DictReader(source))
        assert len(rows) == 16
        assert rows[0]["label"] == "skeleton-package-soldiers-u1"
        assert [(row["seed"], row["mirror"]) for row in rows] == [
            (str(seed), str(mirror)) for _ in range(4) for seed in (3, 4) for mirror in (0, 1)
        ]

        # An invalid seed in an actual worker fails after the parent starts staging.
        result = subprocess.run([str(engine), "skeleton-packages", str(parallel), "1", "0", "2",
                                 "--seed-start=2147483648", "--jobs=3"],
                                cwd=root, capture_output=True, text=True, timeout=60)
        assert result.returncode != 0
        assert "Battle shard" in result.stderr
        assert parallel.read_bytes() == previous
        assert not list(directory.glob(".lvd-battles-*.csv"))

        result = subprocess.run([str(engine), "skeleton-packages", str(parallel), *trials, "--jobs=0"],
                                cwd=root, capture_output=True, text=True, timeout=60)
        assert result.returncode != 0
        assert "--jobs must be positive" in result.stderr
        assert parallel.read_bytes() == previous
    print("LvD serial and multi-worker arena results match byte-for-byte")


if __name__ == "__main__":
    main()

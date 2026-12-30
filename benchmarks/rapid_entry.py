#!/usr/bin/env python3
"""Time a single first open at four selection intervals in two local Rove builds."""
import argparse
import csv
import plistlib
import subprocess
import tempfile
from pathlib import Path

import report

ROOT = Path(__file__).resolve().parents[1]


def build(app):
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if info.get("CFBundleIdentifier") != "local.rove.desktop" or info.get("CFBundleExecutable") != "Rove":
        raise ValueError("Both inputs must be Rove app bundles")
    return int(info["CFBundleVersion"])


def sample(lines, expected):
    # Keep only verified numbers. Diagnostics can include local paths.
    prefix = "selection to open ms "
    intervals = [line[len(prefix):] for line in lines if line.startswith(prefix)]
    results = [line.split(",") for line in lines if line.startswith("rove,")]
    if len(intervals) != 1 or len(results) != 1 or results[0][:3] != ["rove", expected[2], "0"]:
        raise ValueError("Missing or unexpected first open")
    row = expected + intervals + results[0][3:]
    report.verify_entry(row, expected)
    return row


def completed(path, schedule):
    with path.open(newline="") as stream:
        reader = csv.reader(stream)
        if next(reader, None) != report.ENTRY_HEADER:
            raise ValueError("Invalid rapid entry results")
        rows = list(reader)
    if len(rows) > len(schedule):
        raise ValueError("Too many rapid entry trials")
    for row, expected in zip(rows, schedule):
        report.verify_entry(row, expected)
    return len(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("older", type=Path)
    parser.add_argument("newer", type=Path)
    parser.add_argument("--out", type=Path, default=Path(report.ENTRY_FILE))
    parser.add_argument("--resume", action="store_true", help="Verify existing samples and append missing trials")
    args = parser.parse_args()
    older, newer = build(args.older), build(args.newer)
    apps = {str(older): args.older.resolve(), str(newer): args.newer.resolve()}
    schedule = list(report.entry_schedule(older, newer))
    start = completed(args.out, schedule) if args.resume else 0
    with tempfile.TemporaryDirectory(prefix="RoveEntry-") as directory:
        tool = Path(directory) / "navigation"
        subprocess.run(["swiftc", "-O", "benchmarks/navigation.swift", "-o", tool], cwd=ROOT, check=True)
        with args.out.open("a" if args.resume else "x", newline="") as stream:
            writer = csv.writer(stream, lineterminator="\n")
            if not args.resume:
                writer.writerow(report.ENTRY_HEADER)
                stream.flush()
            for position, expected in enumerate(schedule[start:], start + 1):
                _, version, size, delay = expected
                result = subprocess.run(
                    [tool, "rove", size, "0", "--open-after", delay, apps[version]],
                    text=True, capture_output=True, cwd=ROOT)
                if result.returncode:
                    reason = result.stdout.strip().splitlines()[-1:] or ["No verified measurement"]
                    raise SystemExit(f"Stopped at {position} of {len(schedule)}. {reason[0]}")
                row = sample(result.stdout.splitlines(), expected)
                writer.writerow(row)
                stream.flush()
                print(f"{position}/{len(schedule)}  Build {version}  Interval {row[4]} ms  Open {row[5]} ms", flush=True)


if __name__ == "__main__":
    main()

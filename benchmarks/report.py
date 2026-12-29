#!/usr/bin/env python3
"""Verify the comparison logs and print Markdown tables. No dependencies."""
import argparse
import csv
import math
import re
from collections import defaultdict
from pathlib import Path
from statistics import median

APPS = {"rove": "Rove", "finder": "Finder", "fork": "ForkLift", "marta": "Marta"}
SIZES = (1000, 10000, 50000)
NAV = ["app", "items", "iteration", "open_ms", "up_ms", "changed_pixels", "min_band_pixels", "frames"]
LOOKUP = ["app", "items", "iteration", "target", "selected_ms", "changed_pixels"]
SCENARIOS = {"open": ("navigation.csv", NAV, tuple(APPS)),
             "lookup": ("selection.csv", LOOKUP, ("rove", "finder")),
             "plain": ("without-preload.csv", NAV, ("rove",))}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def export(logs, output):
    """Extract only the known numeric row formats. Discard local diagnostic output."""
    checked = {}
    for test, (filename, header, apps) in SCENARIOS.items():
        rows = []
        for n in SIZES:
            for app in apps:
                path = logs / f"release-{test}-{app}-{n}.log"
                text = path.read_text()
                require("benchmark failed" not in text, f"Incomplete recording in {path.name}")
                require(",".join(header) in text, f"Wrong column header in {path.name}")
                if test != "lookup":
                    require("repeat open median" in text, f"Missing completion in {path.name}")
                extracted = [row for row in csv.reader(text.splitlines())
                             if row and row[0] == app and len(row) == len(header)]
                for row in extracted:
                    require(row[1] == str(n), f"Wrong count in {path.name}")
                    for column, value in zip(header, row):
                        if column == "app":
                            continue
                        pattern = r"ledger-\d{5}" if column == "target" else r"\d+(?:\.\d{3})?"
                        require(re.fullmatch(pattern, value), f"Unexpected field in {path.name}")
                rows.extend(dict(zip(header, row)) for row in extracted)
        groups(test, rows)
        checked[filename] = (header, rows)
    output.mkdir(exist_ok=True, parents=True)
    for filename, (header, rows) in checked.items():
        with (output / filename).open("w", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=header, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)


def groups(test, rows):
    data = defaultdict(list)
    for row in rows:
        n, i = int(row["items"]), int(row["iteration"])
        if test == "lookup":
            target = ((n * 4 // 5 + 130 + i * 7910) % n) + 7
            require(row["target"] == f"ledger-{target:05d}", "Unexpected selection target")
            require(int(row["changed_pixels"]) >= 20, "Insufficient pixel change")
            metrics = ["selected_ms"]
        else:
            require(int(row["changed_pixels"]) >= 200 and int(row["min_band_pixels"]) >= 36,
                    "Insufficient coverage in a navigation sample")
            require(int(row["frames"]) > 0, "Missing frames")
            metrics = ["open_ms", "up_ms"]
        for metric in metrics:
            require(0 < float(row[metric]) < 45000, "Invalid elapsed time")
        data[n, row["app"]].append(row)
    expected = {(n, app) for n in SIZES for app in SCENARIOS[test][2]}
    require(set(data) == expected, f"Unexpected cohorts for {test}")
    runs = {len(a) - 1 for a in data.values()}
    require(len(runs) == 1 and min(runs) > 0, f"Unequal repeat counts for {test}")
    for key, samples in data.items():
        require([int(r["iteration"]) for r in samples] == list(range(len(samples))),
                f"Missing or duplicated sample for {key}")
    return data


def metric(samples, column):
    first = float(samples[0][column])
    values = sorted(float(record[column]) for record in samples[1:])
    return first, median(values), values[math.ceil(0.95 * len(values)) - 1]


def report(data, column, label):
    repeats = len(next(iter(data.values()))) - 1
    print(f"\n### {label}\n")
    print(f"Times in milliseconds. One initial sample and {repeats} repeats per app and size.\n")
    print("| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |")
    print("| ---: | :--- | ---: | ---: | ---: | ---: |")
    for size in SIZES:
        baseline = metric(data[size, "rove"], column)[1]
        for app, display in APPS.items():
            samples = data.get((size, app))
            if not samples:
                continue
            first, mid, tail = metric(samples, column)
            ratio = "—" if app == "rove" else f"{mid / baseline:.2f}×"
            print(f"| {size:,} | {display} | {first:.2f} | {mid:.2f} | {tail:.2f} | {ratio} |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--logs", type=Path, help="extract CSV files from complete runs in this directory")
    parser.add_argument("--results", type=Path, default=Path(__file__).parent / "results")
    args = parser.parse_args()
    if args.logs:
        export(args.logs, args.results)
    data = {}
    for test, (filename, header, _) in SCENARIOS.items():
        with (args.results / filename).open(newline="") as stream:
            reader = csv.DictReader(stream)
            require(reader.fieldnames == header, f"Bad header in {filename}")
            data[test] = groups(test, reader)
    print("# Rove 4.0.0 measurements")
    print("\nSee the [test method](README.md) for what each operation includes.")
    print("A ratio above 1 means Rove took less time. Values below 1 favor the other app.")
    report(data["open"], "open_ms", "Open the selected folder")
    report(data["open"], "up_ms", "Navigate back to the parent")
    report(data["lookup"], "selected_ms", "Type a unique filename prefix")
    print("\n### Control with inspector preloading disabled\n")
    print("Each row starts a new Rove process. The initial reading is a single sample.")
    print("The next two opens can use the normal history cache. Disk caches are left intact.\n")
    print("| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |")
    print("| ---: | ---: | ---: | ---: |")
    for size in SIZES:
        values = data["plain"][size, "rove"]
        require(len(values) == 3, "The control needs one initial visit and two repeats")
        print(f"| {size:,} | " + " | ".join(f"{float(r['open_ms']):.2f}" for r in values) + " |")


if __name__ == "__main__":
    main()

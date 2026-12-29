#!/usr/bin/env python3
"""Verify the comparison logs and print Markdown tables. No dependencies."""
import argparse
import csv
import json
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


def export(logs, output, scenarios):
    """Extract only the known numeric row formats. Discard local diagnostic output."""
    checked = {}
    for test, (filename, header, apps) in scenarios.items():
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
        groups(test, rows, apps)
        checked[filename] = (header, rows)
    output.mkdir(exist_ok=True, parents=True)
    for filename, (header, rows) in checked.items():
        with (output / filename).open("w", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=header, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)


def groups(test, rows, apps):
    data = defaultdict(list)
    for row in rows:
        require(set(row) == set(SCENARIOS[test][1]) and all(row.values()), "Incomplete timing row")
        n, i = int(row["items"]), int(row["iteration"])
        require(n in SIZES and row["app"] in apps, "Unexpected app or folder size")
        if test == "lookup":
            target = ((n * 4 // 5 + 130 + i * 7910) % n) + 7
            require(row["target"] == f"ledger-{target:05d}", "Unexpected selection target")
            require(int(row["changed_pixels"]) >= 20, "Insufficient pixel change")
            metrics = ["selected_ms"]
        else:
            changed, weakest = int(row["changed_pixels"]), int(row["min_band_pixels"])
            require(changed >= 200 and weakest >= 36 and 3 * weakest <= changed,
                    "Insufficient coverage in a navigation sample")
            require(int(row["frames"]) > 0, "Missing frames")
            metrics = ["open_ms", "up_ms"]
        for metric in metrics:
            require(0 < float(row[metric]) < 45000, "Invalid elapsed time")
        data[n, row["app"]].append(row)
    expected = {(n, app) for n in SIZES for app in apps}
    require(set(data) == expected, f"Unexpected cohorts for {test}")
    expected_count = 3 if test == "plain" else 21
    for key, samples in data.items():
        require(len(samples) == expected_count, f"Expected {expected_count} samples for {test} {key}")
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
            print(f"| {size:,} | {display} | {first:,.2f} | {mid:,.2f} | {tail:,.2f} | {ratio} |")


def palette(path):
    with path.open(newline="") as stream:
        reader = csv.DictReader(stream)
        require(reader.fieldnames == ["launch", "press", "visible_ms"], "Bad palette header")
        rows = list(reader)
    expected = [(launch, press) for launch in range(1, 4) for press in range(12)]
    require([(int(r["launch"]), int(r["press"])) for r in rows] == expected, "Incomplete palette run")
    timings = [float(r["visible_ms"]) for r in rows]
    require(all(0 < ms < 300 for ms in timings), "Palette time outside the capture interval")
    repeats = sorted(ms for i, ms in enumerate(timings) if i % 12)
    print("\n### Show the command palette\n")
    print("Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.\n")
    print("| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |")
    print("| --- | ---: | ---: | ---: |")
    first = ", ".join(f"{ms:.2f}" for ms in timings[::12])
    p95 = repeats[math.ceil(0.95 * len(repeats)) - 1]
    print(f"| {first} | {len(repeats)} | {median(repeats):.2f} | {p95:.2f} |")


def write_chart(path, data, published):
    """Make a local, offline view from the same validated numbers as the tables."""
    series = {}
    for operation, column in (("open", "open_ms"), ("open", "up_ms"), ("lookup", "selected_ms")):
        series[column] = {}
        for size in SIZES:
            baseline = metric(data[operation][size, "rove"], column)
            chart = {}
            for app, display in APPS.items():
                rows = data[operation].get((size, app))
                if rows:
                    summary = metric(rows, column)
                    chart[display] = {
                        "points": [float(row[column]) for row in rows],
                        "values": [f"{value:.2f}" for value in summary],
                        "ratios": [f"{v / r:.2f}" for v, r in zip(summary, baseline)],
                    }
            series[column][size] = chart
    series["control"] = {
        size: [f"{float(row['open_ms']):.2f}" for row in data["plain"][size, "rove"]]
        for size in SIZES
    }
    template = Path(__file__).with_name("comparison.html.in").read_text(encoding="utf-8")
    if published:
        template = template.replace("<!--SYSTEM-->", "4.0.0 · M3 Pro · 36 GiB · macOS 27.2.1")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(template.replace("/*TIMINGS*/{}", json.dumps(series)), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--logs", type=Path, help="extract CSV files from complete runs in this directory")
    parser.add_argument("--results", type=Path, help="CSV directory, required when importing new logs")
    parser.add_argument("--finder-only", action="store_true", help="compare Rove and Finder without other apps")
    parser.add_argument("--html", type=Path, help="also save a self-contained interactive comparison")
    args = parser.parse_args()
    scenarios = SCENARIOS.copy()
    if args.finder_only:
        scenarios["open"] = ("navigation.csv", NAV, ("rove", "finder"))
    if args.logs:
        if not args.results:
            parser.error("Choose a destination for the new CSV files with --results.")
        export(args.logs, args.results, scenarios)
    if not args.results:
        args.results = Path(__file__).parent / "results"
    data = {}
    for test, (filename, header, apps) in scenarios.items():
        with (args.results / filename).open(newline="") as stream:
            reader = csv.DictReader(stream)
            require(reader.fieldnames == header, f"Bad header in {filename}")
            rows = reader
            if args.finder_only and test == "open":
                rows = (r for r in reader if r["app"] not in ("fork", "marta"))
            data[test] = groups(test, rows, apps)
    print("# Rove 4.0.0 measurements")
    print("\nSee the [test method and raw samples](README.md) for what each operation includes.")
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
        print(f"| {size:,} | " + " | ".join(f"{float(r['open_ms']):.2f}" for r in values) + " |")
    if (args.results / "palette.csv").is_file():
        palette(args.results / "palette.csv")
    if args.html:
        write_chart(args.html, data, args.results.resolve() == Path(__file__).resolve().parent / "results")


if __name__ == "__main__":
    main()

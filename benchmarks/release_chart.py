#!/usr/bin/env python3
"""Make a tagged offline chart from a release with a paired command palette test."""
import argparse
import csv
import json
import math
import subprocess
import sys
import tempfile
from collections import defaultdict
from html import escape
from pathlib import Path
from statistics import median

import report

ROOT = Path(__file__).resolve().parent
HEADER = ["process", "build", "launch", "press", "arrival_ms", "focused_ms", "next_loop_ms", "visible_ms"]


def palette(results, older, newer):
    """Match the traces from both builds back to all 72 published key-to-screen times."""
    groups = defaultdict(list)
    latest = []
    order = [newer, older, older, newer, older, newer, newer, older, newer, older, older, newer]
    with (results / "palette-paired.csv").open(newline="") as stream:
        reader = csv.reader(stream)
        report.require(next(reader, None) == HEADER, "Bad paired palette header")
        for index, build in enumerate(order):
            launch = index // 2 + 1
            for press in range(12):
                row = next(reader, [])
                expected = list(map(str, (index + 1, build, launch, press)))
                report.require(len(row) == len(HEADER) and row[:4] == expected, "Unexpected palette press order")
                arrival, focused, loop, visible = map(float, row[4:])
                report.require(0 <= arrival <= focused <= loop and math.isfinite(loop)
                               and 0 < visible < 300, "Invalid palette timing")
                groups[press > 0, build].append((arrival, focused - arrival, focused, visible))
                if build == newer:
                    latest.append([*expected[2:], row[-1]])
        report.require(next(reader, None) is None, "Extra palette presses")
    with (results / "palette.csv").open(newline="") as stream:
        report.require(list(csv.reader(stream)) == [["launch", "press", "visible_ms"], *latest],
                       "Mismatched palette timings")
    rows = []
    for (repeat, build), times in sorted(groups.items()):
        delivery, handler, ready, visible = zip(*times)
        tail = f"{sorted(visible)[math.ceil(len(times) * .95) - 1]:.2f}" if repeat else "—"
        rows.append(["Repeat" if repeat else "First", build, len(times),
                     f"{median(delivery):.3f}", f"{median(handler):.3f}",
                     f"{median(ready):.3f}", f"{median(visible):.3f}", tail])
    return rows


def render(build):
    folder = ROOT / "archive" / f"build-{build}"
    starts = report.startup(folder)
    report.require(starts and starts[1][1] == build, "Wrong release build")
    commands = palette(folder, starts[0][1], build)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "comparison.html"
        subprocess.run([sys.executable, "-B", str(ROOT / "report.py"), "--results", str(folder), "--html", str(path)],
                       stdout=subprocess.DEVNULL, check=True)
        page = path.read_text(encoding="utf-8")
    machine = json.loads((folder / "build.json").read_text(encoding="utf-8"))
    label = f"0.1.0 beta · Build {build} · macOS {machine['macOS']} · {machine['arch']}"
    # Build 30 shipped a transfer fix before the full set of timings was ready.
    ref = "main" if build == 30 else f"v0.1.0-beta.{build}"
    substitutions = {
        "<title>Rove": f"<title>Rove · Build {build}",
        "<!--SYSTEM-->": escape(label),
        "/*COMMANDS*/null": json.dumps(commands),
        "v0.1.0-beta/benchmarks": f"{ref}/benchmarks/archive/build-{build}",
    }
    for key, value in substitutions.items():
        report.require(key in page, "Missing release field " + key)
        page = page.replace(key, value)
    return page


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=int)
    parser.add_argument("--html", type=Path, required=True)
    args = parser.parse_args()
    if args.html.suffix.lower() != ".html":
        parser.error("Choose an HTML output file")
    html = render(args.build)
    args.html.parent.mkdir(parents=True, exist_ok=True)
    args.html.write_text(html, encoding="utf-8")

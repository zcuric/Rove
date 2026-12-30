#!/usr/bin/env python3
"""Run the visible Finder comparison on demand. See README.md before starting."""
import argparse
import hashlib
import json
import os
import platform
import subprocess
import sys
import tempfile
from pathlib import Path

import report

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".build" / "Comparison"


def schedule():
    # Keep each comparison back to back. Alternate the first app across sizes.
    both = ("rove", "finder")
    for test, n, order in (
        ("lookup", 1000, both), ("open", 1000, both[::-1]),
        ("open", 10000, both), ("open", 50000, both[::-1]),
        *(("plain", n, ("rove",)) for n in report.SIZES),
        ("lookup", 10000, both[::-1]), ("lookup", 50000, both),
    ):
        for app in order:
            yield f"release-{test}-{app}-{n}.log", test, app, n
    for i, order in enumerate(report.RECHECK, 1):
        for app in order:
            yield f"Confirm/lookup-{i}-{app}.log", "lookup", app, 1000


def arguments(test, app, size):
    args = [app, str(size), "2" if test == "plain" else "20"]
    if app == "finder":
        args.append("--list")
    if test == "lookup":
        args.append("--search")
    if test == "plain":
        args.append("--no-preload")
    return args


def fingerprint():
    files = ("dist/Rove.app/Contents/MacOS/Rove", "dist/Rove.app/Contents/Info.plist",
             "benchmarks/navigation.swift", "benchmarks/fixtures.swift", "benchmarks/compare.py",
             "benchmarks/report.py", "benchmarks/check_lookup_targets.c",
             "Sources/CRove/Index.c", "Sources/CRove/include/CRove.h")
    hashes = {f: hashlib.sha256((ROOT / f).read_bytes()).hexdigest() for f in files}
    return {"macOS": platform.mac_ver()[0], "arch": platform.machine(), "sha256": hashes}


def run(folder, step):
    name, test, app, size = step
    log = folder / name
    if log.exists():
        report.groups(test, report.recording(log, test, app, size, strict=True), (app,), (size,))
        print(f"Keeping {name}", flush=True)
        return
    print(name, flush=True)
    log.parent.mkdir(exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=log.parent, prefix=log.name + ".partial-", delete=False) as stream:
        temp = Path(stream.name)
        command = [str(OUT / "navigation"), *arguments(test, app, size)]
        proc = subprocess.run(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT)
    if proc.returncode:
        raise SystemExit(f"Interrupted session. See {temp} for details.")
    rows = report.recording(temp, test, app, size, strict=True)
    report.groups(test, rows, (app,), (size,))
    temp.rename(log)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--resume", type=Path, help="continue an interrupted run in its original directory")
    parser.add_argument("--plan", action="store_true", help="print the order without running any applications")
    args = parser.parse_args()
    if args.plan:
        for name, test, app, size in schedule():
            print(name, *arguments(test, app, size))
        return
    if not (ROOT / "dist/Rove.app/Contents/MacOS/Rove").is_file():
        parser.error("Build dist/Rove.app first with ./script/build_and_run.sh --build-only")
    OUT.mkdir(parents=True, exist_ok=True)
    if args.resume:
        folder = args.resume.resolve()
        if folder.parent != OUT.resolve() or not folder.name.startswith("run-") or not folder.is_dir():
            parser.error("Pass the run directory printed by an earlier comparison.")
        if json.loads((folder / "build.json").read_text()) != fingerprint():
            parser.error("The apps or comparison changed. Start a fresh run.")
    else:
        folder = Path(tempfile.mkdtemp(prefix="run-", dir=OUT))
        (folder / "build.json").write_text(json.dumps(fingerprint(), indent=2) + "\n")
    print(f"Run directory {folder}", flush=True)
    for source, output in (("fixtures", "make-fixtures"), ("navigation", "navigation")):
        subprocess.run(["swiftc", "-O", f"benchmarks/{source}.swift", "-o", str(OUT / output)], cwd=ROOT, check=True)
    if "ROVE_BENCHMARK_INPUT" not in os.environ:
        os.environ["ROVE_BENCHMARK_INPUT"] = subprocess.check_output(
            [str(OUT / "navigation"), "--input-counts"], cwd=ROOT, text=True).strip()
    subprocess.run([str(OUT / "make-fixtures")], cwd=ROOT, check=True)
    check = OUT / "check-lookup-targets"
    subprocess.run(["xcrun", "clang", "-O2", "-I", "Sources/CRove/include", "benchmarks/check_lookup_targets.c",
                    "Sources/CRove/Index.c", "-framework", "CoreFoundation", "-o", str(check)], cwd=ROOT, check=True)
    subprocess.run([str(check)], cwd=ROOT, check=True)
    for step in schedule():
        run(folder, step)
    if json.loads((folder / "build.json").read_text()) != fingerprint():
        raise SystemExit("The build changed during measurement. Start a fresh comparison.")
    with (folder / "RESULTS.md").open("w") as stream:
        result = subprocess.run([sys.executable, "-B", "benchmarks/report.py", "--finder-only", "--check-finder",
                                 "--logs", str(folder), "--results", str(folder / "data"),
                                 "--html", str(folder / "comparison.html")], cwd=ROOT, stdout=stream)
    print(f"Tables, samples and interactive chart in {folder}")
    raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()

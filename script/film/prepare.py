#!/usr/bin/env python3
"""Stage timestamps and assets for render.cjs from verified local captures."""
import argparse
import csv
import json
from pathlib import Path
import shutil
import statistics
import subprocess


def timing(logs, app):
    with (logs / f"release-open-{app}-50000.log").open(encoding="utf-8") as file:
        rows = [r for r in csv.reader(file) if r[:2] == [app, "50000"]]
    if [int(r[2]) for r in rows] != list(range(21)):
        raise ValueError(f"{app} needs one initial and 20 complete repeat opens")
    samples = [float(r[3]) for r in rows]
    if min(samples) <= 0:
        raise ValueError("Invalid open time")
    return dict(first=samples[0], opens=samples[1:], median=statistics.median(samples[1:]))


def workflow(source, destination):
    meta = json.loads((source / "manifest.json").read_text())
    path = source / "workflow.mov"
    movie = json.loads(subprocess.check_output([
        "ffprobe", "-loglevel", "error", "-select_streams", "v:0", "-show_frames", "-show_format",
        "-show_entries", "frame=best_effort_timestamp_time:format=duration", "-of", "json", str(path),
    ]))
    stamps = [float(f["best_effort_timestamp_time"]) * 1000 for f in movie["frames"]]
    if len(stamps) < 10 or sorted(stamps) != stamps:
        raise ValueError("Broken movie presentation timestamps")
    if not any(event["event"] == "Image viewer" for event in meta["events"]):
        raise ValueError("Record the complete workflow with --split")
    destination.mkdir()
    subprocess.run([
        "ffmpeg", "-loglevel", "error", "-n", "-i", str(path), "-map", "0:v:0", "-fps_mode", "passthrough", "-enc_time_base", "1:60000",
        "-start_number", "0", "-compression_level", "3", str(destination / "%04d.png")
    ], check=True)
    names = [f"{i:04d}.png" for i in range(len(stamps))]
    if sorted(p.name for p in destination.glob("*.png")) != names:
        raise ValueError("Capture frame count does not match the movie")
    frames = [dict(ms=stamp, file=name) for stamp, name in zip(stamps, names, strict=True)]
    data = dict(frames=frames, duration=float(movie["format"]["duration"]), events=meta["events"])
    (destination / "manifest.json").write_text(json.dumps(data, indent=2) + "\n")


def comparison(root, destination, kind):
    for app in ("finder", "rove"):
        source = root / app
        meta = json.loads((source / "manifest.json").read_text())
        if not meta["frames"] or not meta["keys"] or abs(meta["keys"][0]["ms"]) > .01:
            raise ValueError("Recording must be aligned to its original keypress")
        if kind == "lookup":
            if meta["query"].lower() != "ledger-40138":
                raise ValueError("Unexpected search query")
        elif meta["target"] != "Records50000":
            raise ValueError("Wrong folder")
        (destination / app).mkdir(parents=True)
        for frame in meta["frames"]:
            name = frame["file"]
            if Path(name).name != name or Path(name).suffix != ".png":
                raise ValueError("Unexpected image path")
            shutil.copyfile(source / name, destination / app / name)
        shutil.copyfile(source / "manifest.json", destination / app / "manifest.json")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--logs", type=Path, help="Build 30 run from benchmarks/compare.py")
    parser.add_argument("--open", type=Path, help="record_lookup.swift --open output")
    parser.add_argument("--lookup", type=Path, help="record_lookup.swift output")
    parser.add_argument("--workflow", type=Path, help="record_workflow.swift --split output")
    opts = parser.parse_args()
    out = opts.destination
    out.mkdir(parents=True, exist_ok=True)
    if opts.logs:
        data = dict(build=30, count=50000)
        for app in ("finder", "rove"):
            data[app] = timing(opts.logs, app)
        if round(data["finder"]["median"]) != 298 or round(data["rove"]["median"]) != 15:
            raise ValueError("This voice-over only applies to the published run")
        with (out / "facts.json").open("x", encoding="utf-8") as file:
            file.write(json.dumps(data, indent=2) + "\n")
    if opts.workflow:
        workflow(opts.workflow, out / "workflow")
    if opts.open:
        for iteration in ("first", "repeat"):
            comparison(opts.open / iteration, out / "open" / iteration, iteration)
    if opts.lookup:
        comparison(opts.lookup, out / "lookup", "lookup")


if __name__ == "__main__":
    main()

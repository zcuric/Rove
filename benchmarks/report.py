#!/usr/bin/env python3
"""Verify the comparison logs and print Markdown tables. No dependencies."""
import argparse
import csv
import json
import math
import re
import sys
from collections import defaultdict
from pathlib import Path
from statistics import median

APPS = {"rove": "Rove", "finder": "Finder", "fork": "ForkLift", "marta": "Marta"}
SIZES = (1000, 10000, 50000)
NAV = ["app", "items", "iteration", "open_ms", "up_ms", "changed_pixels", "min_band_pixels", "frames"]
LOOKUP = ["app", "items", "iteration", "target", "selected_ms", "changed_pixels"]
LOOKUP_DIGIT = 8
LEGACY_LOOKUP_DIGIT = 7
RETURN_FILE = "returns.csv"
RETURN_HEADER = ["session", "app", "items", "iteration", "cleared_ms", "name_ms", "name_pixels"]
RECHECK = [("rove", "finder"), ("finder", "rove")]
STARTUP_FILES = ("startup.csv", "reopen.csv")
TAB_FILES = ("tabs.csv", "vertical.csv")
ENTRY_FILE = "rapid-entry.csv"
ENTRY_HEADER = ["trial", "build", "items", "pause_ms", "selection_to_open_ms", *NAV[3:]]
PICKER_FILES = ("quick-open-visible.csv", "quick-open-matcher.csv")
PICKER_QUERIES = [("ledger-40137", 1), ("ldgr40137", 1), ("ldgr", 50000), ("ldg nr", 6252),
                  ("^ledger-4 !inbox", 8749), ("nrt .txt$", 2084)]
OPERATIONS = (("open", "open_ms"), ("open", "up_ms"), ("lookup", "selected_ms"))
SCENARIOS = {"open": ("navigation.csv", NAV, tuple(APPS)),
             "lookup": ("selection.csv", LOOKUP, ("rove", "finder")),
             "plain": ("without-preload.csv", NAV, ("rove",))}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_return(details, test, sample):
    require(set(details) == set(RETURN_HEADER) and details["session"] == test
            and all(sample[k] == details[k] for k in ("app", "items", "iteration")),
            "Missing or misordered parent timing")
    fields = [details[key] for key in ("cleared_ms", "name_ms")]
    require(all(re.fullmatch(r"\d+\.\d{3}", value or "") and 0 < float(value) < 45000 for value in fields),
            "Invalid parent timing")
    pixels = details["name_pixels"]
    require(re.fullmatch(r"\d+", pixels or "") and int(pixels) >= 20, "Insufficient parent filename pixels")
    require(max(map(float, fields)) == float(sample["up_ms"]), "Return counted before both conditions were met")


def recording(path, test, app, n, *, returns=None, strict=False):
    header = SCENARIOS[test][1]
    text = path.read_text()
    require("benchmark failed" not in text, f"Incomplete recording in {path.name}")
    require(",".join(header) in text, f"Wrong column header in {path.name}")
    if test != "lookup":
        require("repeat open median" in text, f"Missing completion in {path.name}")
    extracted = [row for row in csv.reader(text.splitlines()) if row and row[0] == app]
    for row in extracted:
        require(len(row) == len(header), f"Partial sample in {path.name}")
        require(row[1] == str(n), f"Wrong count in {path.name}")
        for column, value in zip(header, row):
            if column == "app":
                continue
            pattern = r"ledger-\d{5}" if column == "target" else r"\d+(?:\.\d{3})?"
            require(re.fullmatch(pattern, value), f"Unexpected field in {path.name}")
    samples = [dict(zip(header, row)) for row in extracted]
    if test == "lookup" and strict:
        require(all(r["target"].endswith(str(LOOKUP_DIGIT)) for r in samples), "Wrong lookup series")
    if test != "lookup" and (strict or "return_timing," in text or "Parent name area" in text):
        parts = [row for row in csv.reader(text.splitlines()) if row and row[0] == "return_timing"]
        require(len(parts) == len(samples), f"Incomplete parent timing in {path.name}")
        for sample, row in zip(samples, parts):
            require(len(row) == len(RETURN_HEADER), f"Partial parent timing in {path.name}")
            item = dict(zip(RETURN_HEADER, [test, *row[1:]]))
            check_return(item, test, sample)
            if returns is not None:
                returns.append(item)
    return samples


def verify_returns(path, data, finder_only=False):
    if not path.exists():
        return  # Build 27 and earlier recorded the middle bands only.
    with path.open(newline="") as stream:
        reader = csv.DictReader(stream)
        require(reader.fieldnames == RETURN_HEADER, "Bad return timing header")
        rows = [r for r in reader if not finder_only or r["app"] not in ("fork", "marta")]
    expected = [(test, sample) for test in ("open", "plain")
                for group in data[test].values() for sample in group]
    require(len(rows) == len(expected), "Incomplete parent timing table")
    for details, (test, sample) in zip(rows, expected):
        check_return(details, test, sample)


def export(logs, output, scenarios):
    """Extract only the known numeric row formats. Discard local diagnostic output."""
    for optional in (RETURN_FILE, "palette.csv", "recheck.csv", ENTRY_FILE, *PICKER_FILES, *STARTUP_FILES, *TAB_FILES):
        if optional == "recheck.csv" and (logs / "Confirm").is_dir():
            continue
        require(not (output / optional).exists(),
                f"Choose a fresh CSV directory to avoid mixing new timings with {optional}")
    checked = {}
    returns = []
    for test, (filename, header, apps) in scenarios.items():
        rows = []
        for n in SIZES:
            for app in apps:
                path = logs / f"release-{test}-{app}-{n}.log"
                rows.extend(recording(path, test, app, n, returns=returns))
        groups(test, rows, apps)
        checked[filename] = (header, rows)
    if returns:
        expected = sum(len(checked[scenarios[t][0]][1]) for t in ("open", "plain"))
        require(len(returns) == expected, "Cannot mix current and earlier parent timing methods")
        checked[RETURN_FILE] = (RETURN_HEADER, returns)
    if (logs / "Confirm").is_dir():
        rows = []
        for trial, order in enumerate(RECHECK, 1):
            for app in order:
                path = logs / "Confirm" / f"lookup-{trial}-{app}.log"
                rows.extend({"session": str(trial), **r} for r in recording(path, "lookup", app, 1000))
        validate_recheck(rows, lookup_digit(checked["selection.csv"][1][0]))
        checked["recheck.csv"] = (["session", *LOOKUP], rows)
    output.mkdir(exist_ok=True, parents=True)
    for filename, (header, rows) in checked.items():
        with (output / filename).open("w", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=header, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)


def lookup_digit(row):
    """Recognize archived series without allowing mixed targets in one comparison."""
    digit = row["target"][-1:]
    require(digit in (str(LEGACY_LOOKUP_DIGIT), str(LOOKUP_DIGIT)), "Invalid lookup series")
    return int(digit)


def groups(test, rows, apps, sizes=SIZES, *, digit=None):
    data = defaultdict(list)
    for row in rows:
        require(set(row) == set(SCENARIOS[test][1]) and all(row.values()), "Incomplete timing row")
        n, i = int(row["items"]), int(row["iteration"])
        require(n in sizes and row["app"] in apps, "Unexpected app or folder size")
        if test == "lookup":
            if digit is None:
                digit = lookup_digit(row)
            target = ((n * 4 // 5 + 130 + i * 7910) % n) + digit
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
    expected = {(n, app) for n in sizes for app in apps}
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


def validate_recheck(rows, digit=None):
    expected = [(str(i), app) for i, order in enumerate(RECHECK, 1) for app in order for _ in range(21)]
    require([(r["session"], r["app"]) for r in rows] == expected, "Wrong recheck order or missing session")
    if digit is None:
        digit = lookup_digit(rows[0])
    result = []
    for trial, order in enumerate(RECHECK, 1):
        block = [{k: v for k, v in r.items() if k != "session"} for r in rows if r["session"] == str(trial)]
        samples = groups("lookup", block, order, sizes=(1000,), digit=digit)
        result.append({app: metric(samples[1000, app], "selected_ms") for app in order})
    return result


def recheck_table(path, digit):
    with path.open(newline="") as stream:
        reader = csv.DictReader(stream)
        require(reader.fieldnames == ["session", *LOOKUP], "Bad recheck header")
        sessions = validate_recheck(list(reader), digit)
    print("\n### Repeat the 1,000-file lookup in both orders\n")
    print("Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.")
    print("Rows follow test order. These samples are separate from the main tables.\n")
    print("| Session | App | Initial | Repeat median | Repeat p95 |")
    print("| ---: | :--- | ---: | ---: | ---: |")
    for trial, values in enumerate(sessions, 1):
        for app, (first, mid, tail) in values.items():
            print(f"| {trial} | {APPS[app]} | {first:.2f} | {mid:.2f} | {tail:.2f} |")
    return sessions


def finder_pairs(data):
    for operation, column in OPERATIONS:
        for size in SIZES:
            rove = metric(data[operation][size, "rove"], column)
            finder = metric(data[operation][size, "finder"], column)
            yield column, size, rove, finder


def finder_score(data):
    total = wins = target = 0
    for _, _, rove, finder in finder_pairs(data):
        for ours, theirs in zip(rove, finder):
            total += 1
            wins += ours < theirs
            target += ours * 3 <= theirs or math.isclose(ours * 3, theirs, rel_tol=1e-14)
    return {"total": total, "wins": wins, "target": target}


def finder_table(data):
    names = {"open_ms": "Open folder", "up_ms": "Go to parent", "selected_ms": "Find by name"}
    print("\n### Finder time divided by Rove time\n")
    print("The 3× target means Rove took at most one third of Finder’s time.")
    print("The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.\n")
    print("| Action | Files | Initial | Repeat median | Repeat p95 |")
    print("| :--- | ---: | ---: | ---: | ---: |")
    for column, size, rove, finder in finder_pairs(data):
        cells = [f"{theirs / ours:.2f}×" for ours, theirs in zip(rove, finder)]
        print(f"| {names[column]} | {size:,} | " + " | ".join(cells) + " |")
    print("\nRove was faster in **{wins} of {total}** comparisons and reached 3× in **{target} of {total}**."
          .format(**finder_score(data)))
    print("Counts use the recorded values before rounding.")


def check_finder(data, rechecks=()):
    """Compare unrounded statistics without averaging away slower workloads."""
    failures = []
    stats = ("initial", "median", "p95")

    def compare(name, rove, finder):
        for label, ours, theirs in zip(stats, rove, finder):
            if ours >= theirs:
                failures.append(f"{name} {label}  Rove {ours:g} ms, Finder {theirs:g} ms")

    for column, size, rove, finder in finder_pairs(data):
        compare(f"{column} {size:,}", rove, finder)
    total = len(OPERATIONS) * len(SIZES) * len(stats)
    print(f"Rove beat Finder in {total - len(failures)} of {total} timing comparisons.", file=sys.stderr)
    if rechecks:
        prior = len(failures)
        for trial, values in enumerate(rechecks, 1):
            compare(f"Recheck {trial}", values["rove"], values["finder"])
        extra = len(rechecks) * len(stats)
        wins = extra - (len(failures) - prior)
        print(f"Rove beat Finder in {wins} of {extra} recheck comparisons.", file=sys.stderr)
    if failures:
        raise SystemExit("\n".join(failures))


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


def startup(results):
    """Check the alternating two-build comparison and the independent reopen runs."""
    launch, reopen = (results / filename for filename in STARTUP_FILES)
    tabs = [results / filename for filename in TAB_FILES]
    if not any(path.exists() for path in [launch, reopen, *tabs]):
        return None
    require(launch.is_file() and reopen.is_file(), "Missing launch or reopen run")
    samples = defaultdict(list)
    labels = ("First process", "Subsequent processes", "Reopen without an addition", "Reopen after adding a file")

    def verify(path, expected, builds, offset=0):
        with path.open(newline="") as stream:
            reader = csv.reader(stream)
            require(next(reader, None) == ["event", "variant", "build", "trial", "reopen", "window_ms", "file_list_ms"],
                    "Bad startup header")
            rows = list(reader)
        require(len(rows) == len(expected), "Incomplete startup run")
        for row, (position, trial, attempt) in zip(rows, expected):
            require(len(row) == 7 and row[0] == "ready" and row[1] == str(position)
                    and row[3:5] == [str(trial), str(attempt)], "Unexpected startup order")
            build = int(row[2])
            require(build > 0 and build == builds.setdefault(position, build), "Mismatched startup build")
            window, listing = map(float, row[5:])
            require(0 < window <= listing < 6100, "Invalid startup time")
            if path != reopen:
                group = offset + (0 if trial == 1 else 1)
            elif attempt:
                group = 3 if attempt % 2 == 0 else 2
            else:
                continue  # Setup for the same-process measurements.
            samples[group, build].append((window, listing))

    versions = {}
    new_processes = [((trial + i - 1) % 2, trial, 0) for trial in range(1, 12) for i in range(2)]
    verify(launch, new_processes, versions)
    require(versions[1] > versions[0], "Compare an earlier and a later build")
    verify(reopen, [(0, trial, attempt) for trial in (1, 2) for attempt in range(7)], {0: versions[1]})
    if any(path.exists() for path in tabs):
        require(all(path.is_file() for path in tabs), "Missing horizontal or vertical tabs run")
        for path, layout in zip(tabs, ("horizontal", "vertical")):
            verify(path, new_processes, versions, len(labels))
            labels += (f"48 {layout} tabs · first", f"48 {layout} tabs · repeats")
    summary = []
    for (group, build), times in sorted(samples.items()):
        summary.append([labels[group], build, len(times), *(f"{median(column):.2f}" for column in zip(*times))])
    return summary


def startup_table(summary):
    print("\n### Open a window and verify the first filename\n")
    print("Medians in milliseconds for the same 14-file folder. Each build starts once in a newly signed test copy,")
    print("then starts ten new processes. The two builds alternate order. Disk caches are left intact.")
    print("Reopenings use two separate processes and verify the file count and first filename after each change.\n")
    if len(summary) > 6:
        print("The 48-tab sessions restore the final folder. The tab hit test runs after timing.\n")
    print("| Action | Build | Runs | Window (ms) | Files ready (ms) |")
    print("| --- | ---: | ---: | ---: | ---: |")
    for row in summary:
        print("| " + " | ".join(map(str, row)) + " |")


def entry_schedule(older, newer):
    """Each pause runs four times in either build order, rotating which pause starts a trial."""
    require(0 < older < newer, "Compare two ordered Rove builds")
    pauses = (0, 50, 100, 250)
    for trial in range(1, 9):
        for offset in range(len(pauses)):
            position = (offset + trial - 1) % len(pauses)
            for build in ((older, newer) if (trial + position) % 2 else (newer, older)):
                yield [str(trial), str(build), "50000", str(pauses[position])]


def verify_entry(row, expected):
    require(len(row) == len(ENTRY_HEADER) and row[:4] == expected, "Wrong rapid entry trial, build, size or pause")
    require(all(re.fullmatch(r"\d+\.\d{3}", value) for value in row[4:7]), "Invalid rapid entry timestamp")
    interval, opened, returned = map(float, row[4:7])
    require(0 < interval and interval >= int(row[3]) - 1 and 0 < opened < 45000 and 0 < returned < 45000,
            "Invalid rapid entry time")
    pixels, weakest, frames = map(int, row[7:])
    require(pixels >= 200 and 36 <= weakest <= pixels // 3 and frames > 0, "Incomplete rapid entry frame")


def rapid_entry(results, launches):
    path = results / ENTRY_FILE
    if not path.exists():
        return None
    require(launches, "Rapid entry must use the same builds as the launch tests")
    schedule = list(entry_schedule(launches[0][1], launches[1][1]))
    with path.open(newline="") as stream:
        reader = csv.reader(stream)
        require(next(reader, None) == ENTRY_HEADER, "Bad rapid entry header")
        rows = list(reader)
    require(len(rows) == len(schedule), "Missing rapid entry trials")
    groups = defaultdict(list)
    for row, expected in zip(rows, schedule):
        verify_entry(row, expected)
        groups[int(row[3]), int(row[1])].append(tuple(map(float, row[4:6])))
    return [[pause, build, len(times), *(f"{median(col):.2f}" for col in zip(*times))]
            for (pause, build), times in sorted(groups.items())]


def entry_table(entries):
    print("\n### Open a folder shortly after selecting it\n")
    print("Each sample opens the 50,000-file folder once in a new Rove process with the inspector enabled.")
    print("The actual interval includes the foreground window check. Open time starts at the Open shortcut.")
    print("Both times are medians in milliseconds. These runs are separate from the Finder comparison.\n")
    print("| Requested pause (ms) | Build | Runs | Selection to open (ms) | Open to visible rows (ms) |")
    print("| ---: | ---: | ---: | ---: | ---: |")
    for row in entries:
        print("| " + " | ".join(map(str, row)) + " |")


def palette(path):
    with path.open(newline="") as stream:
        reader = csv.DictReader(stream)
        require(reader.fieldnames == ["launch", "press", "visible_ms"], "Bad palette header")
        rows = list(reader)
    require(len(rows) in (36, 72) and all(len(r) == 3 and all(r.values()) for r in rows), "Incomplete palette run")
    expected = [(launch, press) for launch in range(1, len(rows) // 12 + 1) for press in range(12)]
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


def quick_open(results):
    """Keep the pickers separate from the Finder score and verify both sides of each lookup."""
    visible, matcher = (results / filename for filename in PICKER_FILES)
    if not visible.exists() and not matcher.exists():
        return None
    require(visible.is_file() and matcher.is_file(), "Missing Quick Open comparison")
    with visible.open(newline="") as stream:
        reader = csv.DictReader(stream)
        require(reader.fieldnames == ["session", *LOOKUP], "Bad picker header")
        rows = list(reader)
    require(len(rows) == 84, "Expected 21 queries per picker per session")
    sessions = []
    for trial, order in enumerate((("rove", "fzf"), ("fzf", "rove")), 1):
        for app in order:
            samples = [r for r in rows if r["session"] == str(trial) and r["app"] == app]
            require(len(samples) == 21, "Missing picker trial")
            for i, row in enumerate(samples):
                target = ((40130 + i * 7910) % 50000) + 8
                require(len(row) == len(reader.fieldnames) and all(row.values()), "Partial picker sample")
                require(row["iteration"] == str(i) and row["items"] == "50000"
                        and row["target"] == f"ldgr{target:05d}", "Unexpected picker target")
                require(int(row["changed_pixels"]) >= 20 and 0 < float(row["selected_ms"]) < 650,
                        "Unverified picker transition")
            label = "Rove" if app == "rove" else "fzf"
            sessions.append([trial, label, *(f"{v:.2f}" for v in metric(samples, "selected_ms"))])
    with matcher.open(newline="") as stream:
        table = list(csv.reader(stream))
    require(len(table) == len(PICKER_QUERIES) + 1 and table[0] == [
        "query", "matches", "rove_iterations", "rove_mean_ms", "fzf_iterations", "fzf_mean_ms"
    ], "Unexpected matcher rows")
    timings = []
    for row, (query, count) in zip(table[1:], PICKER_QUERIES):
        require(len(row) == 6 and row[:2] == [query, str(count)], "Wrong query or count")
        for index in (2, 4):
            elapsed = float(row[index + 1])
            require(int(row[index]) > 0 and math.isfinite(elapsed) and elapsed > 0, "Invalid matcher timing")
        timings.append([query, f"{count:,}", f"{float(row[3]):.5f}", f"{float(row[5]):.2f}"])
    return {"visible": sessions, "matcher": timings}


def picker_table(picker):
    print("\n### Quick Open and fzf on 50,000 names\n")
    print("Both pickers were open. Times run from the final key to a stable, verified selection in ms.")
    print("Each session has 20 repeats per app. [Method, limits and raw samples](QUICK_OPEN.md)\n")
    print("| Session | App | Initial | Repeat median | Repeat p95 |")
    print("| ---: | :--- | ---: | ---: | ---: |")
    for row in picker["visible"]:
        print("| " + " | ".join(map(str, row)) + " |")
    print("\nMean in-memory query times in ms. Rove counts all matches and returns the best 200.")
    print("fzf uses its own ranking and benchmark mode. These timings exclude the UI.\n")
    print("| Query | Matches | Rove | fzf |")
    print("| :--- | ---: | ---: | ---: |")
    for query, count, rove, fzf in picker["matcher"]:
        print(f"| `{query}` | {count} | {rove} | {fzf} |")


def write_chart(path, data, published, rechecks=(), picker=None, launches=None, entries=None, checks_name=False):
    """Make a local, offline view from the same validated numbers as the tables."""
    series = {}
    for operation, column in OPERATIONS:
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
    series["checksName"] = checks_name
    series["score"] = finder_score(data)
    series["picker"] = picker
    series["startup"] = launches
    series["entry"] = entries
    series["control"] = {
        size: [f"{float(row['open_ms']):.2f}" for row in data["plain"][size, "rove"]]
        for size in SIZES
    }
    series["rechecks"] = [
        {APPS[app]: [f"{value:.2f}" for value in values] for app, values in session.items()}
        for session in rechecks
    ]
    template = Path(__file__).with_name("comparison.html.in").read_text(encoding="utf-8")
    if published:
        template = template.replace("<!--SYSTEM-->", "0.1.0 beta · M3 Pro · 36 GiB · macOS 27.2.1")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(template.replace("/*TIMINGS*/{}", json.dumps(series)), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--logs", type=Path, help="extract CSV files from complete runs in this directory")
    parser.add_argument("--results", type=Path, help="CSV directory, required when importing new logs")
    parser.add_argument("--finder-only", action="store_true", help="compare Rove and Finder without other apps")
    parser.add_argument("--check-finder", action="store_true",
                        help="fail if any initial, median or p95 time ties or exceeds Finder")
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
    verify_returns(args.results / RETURN_FILE, data, args.finder_only)
    print("# Rove 0.1.0 beta measurements")
    print("\nSee the [test method and raw samples](README.md) for what each operation includes.")
    print("A ratio above 1 means Rove took less time. Values below 1 favor the other app.")
    finder_table(data)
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
    rechecks = ()
    if (args.results / "recheck.csv").is_file():
        digit = lookup_digit(data["lookup"][1000, "rove"][0])
        rechecks = recheck_table(args.results / "recheck.csv", digit)
    launches = startup(args.results)
    if launches:
        startup_table(launches)
    entries = rapid_entry(args.results, launches)
    if entries:
        entry_table(entries)
    if (args.results / "palette.csv").is_file():
        palette(args.results / "palette.csv")
    picker = quick_open(args.results)
    if picker:
        picker_table(picker)
    if args.html:
        published = args.results.resolve() == Path(__file__).resolve().parent / "results"
        write_chart(args.html, data, published, rechecks, picker, launches, entries,
                    checks_name=(args.results / RETURN_FILE).is_file())
    if args.check_finder:
        check_finder(data, rechecks)


if __name__ == "__main__":
    main()

"""Check the published numbers and failure modes using the captured timing rows."""
import contextlib
import csv
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import compare
import rapid_entry
import report

ROOT = Path(__file__).parent


def read(test):
    filename = report.SCENARIOS[test][0]
    with (ROOT / "results" / filename).open(newline="") as stream:
        return list(csv.DictReader(stream))


def replay_rows(test):
    rows = read(test)
    if test == "lookup":
        for row in rows:
            row["target"] = row["target"][:-1] + str(report.LOOKUP_DIGIT)
    return rows


def render(*flags):
    out = io.StringIO()
    with patch("sys.argv", ["report.py", *flags]), contextlib.redirect_stdout(out):
        report.main()
    return out.getvalue()


class MeasurementTests(unittest.TestCase):
    def test_short_selection_intervals_are_balanced_and_complete(self):
        launches = [["First process", 20], ["First process", 21]]
        schedule = list(report.entry_schedule(20, 21))
        self.assertEqual(len(schedule), 64)
        for pause in ("0", "50", "100", "250"):
            first = [row[1] for row in schedule[::2] if row[3] == pause]
            self.assertEqual(sorted(first), ["20"] * 4 + ["21"] * 4)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / report.ENTRY_FILE
            self.assertIsNone(report.rapid_entry(root, launches))
            samples = [row + [f"{int(row[3]) + 3}.000", "45.000", "20.000", "820", "210", "12"]
                       for row in schedule]

            def save(rows):
                with path.open("w", newline="") as stream:
                    writer = csv.writer(stream)
                    writer.writerow(report.ENTRY_HEADER)
                    writer.writerows(rows)

            save(samples)
            result = report.rapid_entry(root, launches)
            self.assertEqual(len(result), 8)
            self.assertEqual(result[-1], [250, 21, 8, "253.00", "45.00"])
            save(samples[:3])
            self.assertEqual(rapid_entry.completed(path, schedule), 3)
            with self.assertRaises(ValueError):
                report.rapid_entry(root, launches)
            save(samples[::-1])
            with self.assertRaises(ValueError):
                rapid_entry.completed(path, schedule)

    def test_rapid_entry_uses_only_the_initial_open_and_checks_all_three_bands(self):
        expected = ["1", "22", "50000", "50"]
        row = "rove,50000,0,80.100,16.600,1400,364,42"
        delay = "selection to open ms 63.500"
        self.assertEqual(rapid_entry.sample(["diagnostic", delay, row], expected)[4:7],
                         ["63.500", "80.100", "16.600"])
        for invalid in [[delay], [row], [delay, row, row], [delay, row.replace("364", "30")],
                        [delay, row.replace("50000,0", "50000,1")], [delay.replace("63", "23"), row]]:
            with self.assertRaises(ValueError):
                rapid_entry.sample(invalid, expected)

    def test_schedule_covers_the_same_workloads_and_reverses_the_extra_pair(self):
        steps = list(compare.schedule())
        expected = {(test, app, n) for test, (_, _, apps) in report.SCENARIOS.items()
                    for app in apps if app in ("rove", "finder") for n in report.SIZES}
        self.assertEqual(len(set(name for name, *_ in steps)), 19)
        self.assertEqual({step[1:] for step in steps[:15]}, expected)
        self.assertEqual([app for _, _, app, _ in steps[15:]], ["rove", "finder", "finder", "rove"])
        for _, test, app, n in steps:
            args = compare.arguments(test, app, n)
            self.assertEqual(args[:3], [app, str(n), "2" if test == "plain" else "20"])
            self.assertEqual("--search" in args, test == "lookup")
            self.assertEqual("--list" in args, app == "finder")
            self.assertEqual("--no-preload" in args, test == "plain")

    def test_runner_can_write_and_resume_all_sessions_in_an_empty_directory(self):
        sessions = list(compare.schedule())
        archive = {test: replay_rows(test) for test in report.SCENARIOS}

        def replay(command, cwd, stdout, stderr):
            app, n = command[1:3]
            test = "lookup" if "--search" in command else "plain" if "--no-preload" in command else "open"
            rows = [r for r in archive[test] if r["app"] == app and r["items"] == n]
            raw = io.StringIO()
            writer = csv.DictWriter(raw, fieldnames=report.SCENARIOS[test][1])
            writer.writeheader()
            writer.writerows(rows)
            if test != "lookup":
                # The old sample files predate the separate parent timing.
                # Exercise the new importer with both signals on the same frame.
                for r in rows:
                    raw.write(f"return_timing,{app},{n},{r['iteration']},{r['up_ms']},{r['up_ms']},125\n")
                raw.write("repeat open median " + str(report.metric(rows, "open_ms")[1]))
            stdout.write(raw.getvalue().encode())
            return compare.subprocess.CompletedProcess(command, 0)

        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            destination = Path(folder)
            with patch.object(compare.subprocess, "run", side_effect=replay) as process:
                for _ in range(2):
                    for step in sessions:
                        compare.run(destination, step)
                self.assertEqual(process.call_count, len(sessions))
            self.assertEqual({p.relative_to(destination).as_posix() for p in destination.rglob("*") if p.is_file()},
                             {name for name, *_ in sessions})
            data = destination / "data"
            render("--finder-only", "--logs", str(destination), "--results", str(data))
            self.assertEqual(len((data / report.RETURN_FILE).read_text().splitlines()), 1 + 6 * 21 + 3 * 3)
            self.assertIn("Repeat the 1,000-file lookup", render("--finder-only", "--results", str(data)))

    def test_interrupted_recordings_never_replace_a_complete_comparison(self):
        step = next(compare.schedule())
        name, test, app, n = step
        samples = [row for row in replay_rows(test) if row["app"] == app and row["items"] == str(n)]
        raw = io.StringIO()
        writer = csv.DictWriter(raw, fieldnames=report.LOOKUP)
        writer.writeheader()
        writer.writerows(samples)

        def replay(_command, cwd, stdout, stderr):
            stdout.write(raw.getvalue().encode())
            return compare.subprocess.CompletedProcess(_command, 0)

        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            destination = Path(folder)
            with patch.object(compare.subprocess, "run") as process:
                process.return_value.returncode = 1
                with self.assertRaises(SystemExit):
                    compare.run(destination, step)
                self.assertFalse((destination / name).exists())
                self.assertEqual(len(list(destination.glob("*.partial-*"))), 1)
                process.side_effect = replay
                compare.run(destination, step)
                compare.run(destination, step)
                self.assertEqual(process.call_count, 2)
                self.assertEqual(report.recording(destination / name, test, app, n), samples)

    def test_returns_wait_for_both_the_filename_and_cleared_list(self):
        for cleared, label in [("14.000", "40.000"), ("40.000", "14.000"), ("40.000", "40.000")]:
            sample = dict(zip(report.NAV, "rove,1000,0,9.000,40.000,250,51,2".split(",")))
            details = dict(zip(report.RETURN_HEADER, ["open", "rove", "1000", "0", cleared, label, "128"]))
            report.check_return(details, "open", sample)
            with self.assertRaises(ValueError):
                report.check_return(details, "open", {**sample, "up_ms": "13.000"})
            for field, value in [("name_pixels", "19"), ("name_pixels", "20.5"), ("name_ms", "nan"),
                                 ("name_ms", "0.000"), ("cleared_ms", "0.000"), ("cleared_ms", "-1.0"),
                                 ("app", "finder"), ("session", "plain"), ("items", "10000"), ("iteration", "3")]:
                with self.assertRaises(ValueError):
                    report.check_return({**details, field: value}, "open", sample)

    def test_missing_or_unexpected_parent_timing_fails_before_publication(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "session.log"
            sample = "rove,1000,0,10.000,41.000,250,51,2"
            detail = "return_timing,rove,1000,0,14.000,41.000,127"
            base = ",".join(report.NAV) + "\n" + sample + "\nrepeat open median 10.0\n"
            log.write_text(base)
            self.assertEqual(len(report.recording(log, "open", "rove", 1000)), 1)  # legacy
            with self.assertRaises(ValueError):
                report.recording(log, "open", "rove", 1000, strict=True)
            for broken in ["Parent name area", detail + "\n" + detail, detail + ",extra", detail[:-4],
                           detail.replace("41.000", "44.000"), detail.replace("rove", "marta")]:
                log.write_text(base + broken)
                with self.assertRaises(ValueError):
                    report.recording(log, "open", "rove", 1000)
            log.write_text(base + detail)
            returns = []
            samples = report.recording(log, "open", "rove", 1000, returns=returns, strict=True)
            table = Path(folder) / report.RETURN_FILE
            data = {"open": {(1000, "rove"): samples}, "plain": {}}
            with table.open("w", newline="") as out:
                writer = csv.DictWriter(out, fieldnames=report.RETURN_HEADER)
                writer.writeheader()
                writer.writerows(returns)
            report.verify_returns(table, data)
            table.write_text(table.read_text().replace("41.000", "40.000"))
            with self.assertRaises(ValueError):
                report.verify_returns(table, data)

    def test_import_never_combines_new_recordings_with_old_optional_samples(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in (report.RETURN_FILE, "palette.csv", "recheck.csv", *report.PICKER_FILES, *report.STARTUP_FILES, *report.TAB_FILES):
                stale = root / name
                stale.write_text("stale")
                with self.assertRaisesRegex(ValueError, "fresh CSV directory"):
                    report.export(root, root, report.SCENARIOS)
                self.assertEqual(stale.read_text(), "stale")
                stale.unlink()

    def test_import_rejects_an_extra_partial_measurement(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "incomplete.log"
            path.write_text(",".join(report.LOOKUP) + "\nrove,1000,0,ledger-00937,25.322,340\nrove,1000,1,\n")
            with self.assertRaisesRegex(ValueError, "Partial sample"):
                report.recording(path, "lookup", "rove", 1000)

    def test_three_times_target_uses_unrounded_data_and_counts_every_statistic(self):
        data = {}
        for kind, column in report.OPERATIONS:
            if kind not in data:
                data[kind] = report.groups(kind, read(kind), report.SCENARIOS[kind][2])
            for (_, app), rows in data[kind].items():
                for row in rows:
                    row[column] = "10" if app == "rove" else "30"
        # This displays as 3.00× but misses the target by 0.001 ms.
        data["open"][1000, "finder"][0]["up_ms"] = "29.999"
        data["lookup"][50000, "finder"][0]["selected_ms"] = "9"
        with contextlib.redirect_stdout(io.StringIO()) as stream:
            report.finder_table(data)
        rendered = stream.getvalue()
        self.assertIn("faster in **26 of 27**", rendered)
        self.assertIn("reached 3× in **25 of 27**", rendered)
        self.assertIn("| Go to parent | 1,000 | 3.00× | 3.00× | 3.00× |", rendered)
        self.assertIn("| Find by name | 50,000 | 0.90× | 3.00× | 3.00× |", rendered)

    def test_strict_finder_check_catches_a_tie_or_a_single_slow_tail(self):
        data = {}
        for test in ("open", "lookup"):
            groups = report.groups(test, read(test), report.SCENARIOS[test][2])
            data[test] = groups
            for (_, app), rows in groups.items():
                for row in rows:
                    for column in ("open_ms", "up_ms", "selected_ms"):
                        if column in row:
                            row[column] = "1" if app == "rove" else "2"
        with contextlib.redirect_stderr(io.StringIO()) as stream:
            report.check_finder(data)
            self.assertIn("27 of 27", stream.getvalue())
            data["open"][10000, "rove"][0]["up_ms"] = "2"
            for row in data["lookup"][1000, "rove"][-2:]:
                row["selected_ms"] = "2.001"
            with self.assertRaises(SystemExit) as result:
                report.check_finder(data)
            self.assertIn("25 of 27", stream.getvalue())
            self.assertIn("up_ms 10,000 initial", str(result.exception))
            self.assertIn("selected_ms 1,000 p95", str(result.exception))
            self.assertNotIn("median", str(result.exception))
            extra = [{"rove": (9, 1, 15), "finder": (8, 2, 15)}]
            with self.assertRaises(SystemExit) as result:
                report.check_finder(data, extra)
            self.assertIn("1 of 3 recheck", stream.getvalue())
            self.assertIn("Recheck 1 initial", str(result.exception))
            self.assertIn("Recheck 1 p95", str(result.exception))

    def test_recheck_requires_two_complete_sessions_in_opposite_orders(self):
        samples = read("lookup")
        rows = [{"session": str(i), **row} for i, order in enumerate(report.RECHECK, 1)
                for app in order for row in samples if row["items"] == "1000" and row["app"] == app]
        sessions = report.validate_recheck(rows)
        self.assertEqual(list(sessions[0]), ["rove", "finder"])
        self.assertEqual(list(sessions[1]), ["finder", "rove"])
        self.assertEqual(sessions[0]["rove"], sessions[1]["rove"])
        for invalid in [rows[:-1], rows[21:42] + rows[:21] + rows[42:]]:
            with self.assertRaises(ValueError):
                report.validate_recheck(invalid)
        rows[-1]["target"] = "ledger-00000"
        with self.assertRaises(ValueError):
            report.validate_recheck(rows)

    def test_startup_preserves_launch_order_and_separates_reopens(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            header = "event,variant,build,trial,reopen,window_ms,file_list_ms\n"
            launch, reopen = (root / name for name in report.STARTUP_FILES)
            self.assertIsNone(report.startup(root))
            launches = [f"ready,{i},{i + 1},{trial},0,75,{100 + trial}\n"
                        for trial in range(1, 12) for i in ((trial - 1) % 2, trial % 2)]
            returns = [f"ready,0,2,{trial},{attempt},10,{90 if not attempt else 30 + attempt}\n"
                       for trial in (1, 2) for attempt in range(7)]
            launch.write_text(header + "".join(launches))
            with self.assertRaisesRegex(ValueError, "Missing launch"):
                report.startup(root)
            reopen.write_text(header + "".join(returns))
            rows = report.startup(root)
            self.assertEqual([row[2] for row in rows], [1, 1, 10, 10, 6, 6])
            self.assertEqual([row[-1] for row in rows], ["101.00", "101.00", "106.50", "106.50", "33.00", "34.00"])
            for edit in (returns[:-1], returns[::-1], [returns[0].replace(",2,", ",1,")] + returns[1:],
                         [returns[0].replace("10,90", "91,90")] + returns[1:]):
                reopen.write_text(header + "".join(edit))
                with self.assertRaises(ValueError):
                    report.startup(root)
            reopen.write_text(header + "".join(returns))
            across, vertical = (root / name for name in report.TAB_FILES)
            across.write_text(header + "".join(launches))
            with self.assertRaisesRegex(ValueError, "Missing horizontal"):
                report.startup(root)
            vertical.write_text(header + "".join(launches).replace(",1,2,", ",1,3,"))
            with self.assertRaisesRegex(ValueError, "Mismatched"):
                report.startup(root)
            vertical.write_text(header + "".join(launches))
            tabs = report.startup(root)
            self.assertEqual(tabs[:6], rows)
            self.assertEqual([r[2] for r in tabs[6:]], [1, 1, 10, 10] * 2)
            self.assertEqual(tabs[-1], ["48 vertical tabs · repeats", 2, 10, "75.00", "106.50"])
            launch.write_text(header + "".join(launches[::-1]))
            with self.assertRaisesRegex(ValueError, "order"):
                report.startup(root)

    def test_palette_checks_each_keypress_across_three_or_six_processes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "palette.csv"
            header = "launch,press,visible_ms\n"
            rows = [f"{i},{j},{80 if j == 0 else 25}\n" for i in range(1, 7) for j in range(12)]
            for count in (36, 72):
                path.write_text(header + "".join(rows[:count]))
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    report.palette(path)
                self.assertIn(f"| {count * 11 // 12} | 25.00 | 25.00 |", out.getvalue())
            for invalid in (rows[:-1], rows[:48], rows[::-1], rows[:-1] + ["6,11,nan\n"]):
                path.write_text(header + "".join(invalid))
                with self.assertRaises(ValueError):
                    report.palette(path)

    def test_published_tables_match_recordings(self):
        self.assertEqual(render(), (ROOT / "RESULTS.md").read_text())
        two_apps = render("--finder-only")
        self.assertIn("| Finder |", two_apps)
        self.assertIn("| Rove |", two_apps)
        self.assertNotIn("| ForkLift |", two_apps)
        self.assertNotIn("| Marta |", two_apps)

    def test_release_archives_reproduce_every_published_table(self):
        # A build's introduction and source links are written separately.
        # Require the tables and counts to agree with its own samples.
        archives = sorted((ROOT / "archive").glob("build-*/build.json"))
        self.assertTrue(archives)
        heading = "### Finder time divided by Rove time"
        for fingerprint in archives:
            folder = fingerprint.parent
            with self.subTest(build=folder.name):
                with (folder / "navigation.csv").open(newline="") as stream:
                    apps = {row["app"] for row in csv.DictReader(stream)}
                flags = ["--finder-only"] if apps == {"rove", "finder"} else []
                generated = render("--results", str(folder), *flags)
                published = (folder / "README.md").read_text()
                self.assertIn(heading, published)
                self.assertIn(heading, generated)
                self.assertEqual(published.split(heading, 1)[1], generated.split(heading, 1)[1])

    def test_first_sample_is_separate_and_p95_is_nearest_rank(self):
        data = report.groups("open", read("open"), tuple(report.APPS))
        for rows in data.values():
            first, median, p95 = report.metric(rows, "open_ms")
            times = sorted(float(r["open_ms"]) for r in rows if r["iteration"] != "0")
            self.assertEqual(first, float(rows[0]["open_ms"]))
            self.assertEqual(median, (times[9] + times[10]) / 2)
            self.assertEqual(p95, times[18])

    def test_chart_contains_the_same_21_values_as_each_table_cell(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "comparison.html"
            render("--html", str(path))
            script = path.read_text(encoding="utf-8").split("const data = ", 1)[1]
            chart, _ = json.JSONDecoder().raw_decode(script)
        scores = {
            kind: report.groups(kind, read(kind), report.SCENARIOS[kind][2])
            for kind in ("open", "lookup")
        }
        self.assertEqual(chart["score"], report.finder_score(scores))
        for scenario, column in (("open", "open_ms"), ("open", "up_ms"), ("lookup", "selected_ms")):
            rows = report.groups(scenario, read(scenario), report.SCENARIOS[scenario][2])
            for (size, app), samples in rows.items():
                series = chart[column][str(size)][report.APPS[app]]
                self.assertEqual(series["points"], [float(r[column]) for r in samples])
                self.assertEqual(series["values"], [f"{v:.2f}" for v in report.metric(samples, column)])

    def test_chart_keeps_both_rechecks_separate_and_in_recording_order(self):
        with (ROOT / "results" / "recheck.csv").open(newline="") as stream:
            sessions = report.validate_recheck(list(csv.DictReader(stream)))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "comparison.html"
            render("--html", str(path))
            script = path.read_text(encoding="utf-8").split("const data = ", 1)[1]
            chart, _ = json.JSONDecoder().raw_decode(script)
        self.assertEqual(len(chart["rechecks"]), len(report.RECHECK))
        for series, values in zip(chart["rechecks"], sessions):
            self.assertEqual(list(series), [report.APPS[app] for app in values])
            for app, times in values.items():
                self.assertEqual(series[report.APPS[app]], [f"{v:.2f}" for v in times])

    def test_quick_open_agrees_with_both_recordings_and_keeps_each_session_separate(self):
        source = ROOT / "results"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "comparison.html"
            tables = render("--html", str(path))
            script = path.read_text(encoding="utf-8").split("const data = ", 1)[1]
            chart, _ = json.JSONDecoder().raw_decode(script)
        picker = chart["picker"]
        with (source / "quick-open-visible.csv").open(newline="") as stream:
            raw = list(csv.DictReader(stream))
        order = [(1, "Rove"), (1, "fzf"), (2, "fzf"), (2, "Rove")]
        self.assertEqual([(i, a) for i, a, *_ in picker["visible"]], order)
        for i, name, *times in picker["visible"]:
            group = [r for r in raw if r["session"] == str(i) and r["app"] == name.lower()]
            self.assertEqual(times, [f"{v:.2f}" for v in report.metric(group, "selected_ms")])
            self.assertIn(f"| {i} | {name} | " + " | ".join(times) + " |", tables)
        with (source / "quick-open-matcher.csv").open(newline="") as stream:
            rows = list(csv.DictReader(stream))
        self.assertEqual(picker["matcher"], [[r["query"], f"{int(r['matches']):,}", r["rove_mean_ms"],
                                              r["fzf_mean_ms"]] for r in rows])

    def test_quick_open_rejects_mismatched_names_partial_runs_and_invalid_timings(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.assertIsNone(report.quick_open(root))
            visible, matcher = [root / name for name in report.PICKER_FILES]
            for dest in (visible, matcher):
                dest.write_bytes((ROOT / "results" / dest.name).read_bytes())
            for file, field, value in [(visible, 4, "ldgr00000"), (visible, 6, "19"), (visible, 5, "nan"),
                                       (matcher, 1, "0"), (matcher, 2, "0"), (matcher, 5, "inf")]:
                with self.subTest(field=field, value=value):
                    with file.open(newline="") as stream:
                        rows = list(csv.reader(stream))
                    rows[1][field] = value
                    with file.open("w", newline="") as stream:
                        csv.writer(stream).writerows(rows)
                    with self.assertRaises(ValueError):
                        report.quick_open(root)
                    file.write_bytes((ROOT / "results" / file.name).read_bytes())
            visible.write_text("\n".join(visible.read_text().splitlines()[:-1]))
            with self.assertRaises(ValueError):
                report.quick_open(root)
            visible.unlink()
            with self.assertRaises(ValueError):
                report.quick_open(root)

    def test_invalid_transitions_and_partial_runs_are_rejected(self):
        for field, value in [("min_band_pixels", "35"), ("frames", "0"), ("up_ms", "nan"),
                             ("changed_pixels", "199"), ("iteration", "0"), ("open_ms", "-1")]:
            with self.subTest(field=field):
                rows = read("open")
                rows[1][field] = value
                with self.assertRaises(ValueError):
                    report.groups("open", rows, tuple(report.APPS))
        for rows in [read("open")[:-1], [r for r in read("open") if r["iteration"] != "20"]]:
            with self.assertRaises(ValueError):
                report.groups("open", rows, tuple(report.APPS))

    def test_lookup_series_must_stay_consistent(self):
        apps = ("rove", "finder")
        rows = replay_rows("lookup")
        report.groups("lookup", rows, apps)
        rows[-1]["target"] = read("lookup")[-1]["target"]
        with self.assertRaises(ValueError):
            report.groups("lookup", rows, apps)
        with (ROOT / "results" / "recheck.csv").open(newline="") as stream:
            extra = list(csv.DictReader(stream))
        with self.assertRaises(ValueError):
            report.validate_recheck(extra, report.LOOKUP_DIGIT)
        for row in extra:
            if row["session"] == "1":
                row["target"] = row["target"][:-1] + str(report.LOOKUP_DIGIT)
        with self.assertRaises(ValueError):
            report.validate_recheck(extra)

    def test_new_comparisons_reject_legacy_targets(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "legacy.log"
            log.write_text(",".join(report.LOOKUP) + "\nrove,1000,0,ledger-00937,25.322,340\n")
            self.assertEqual(len(report.recording(log, "lookup", "rove", 1000)), 1)
            with self.assertRaises(ValueError):
                report.recording(log, "lookup", "rove", 1000, strict=True)

    def test_both_apps_must_reach_the_same_selection(self):
        rows = read("lookup")
        data = report.groups("lookup", rows, ("rove", "finder"))
        for size in report.SIZES:
            names = [r["target"] for r in data[size, "rove"]]
            self.assertEqual(len(set(names)), len(names))
            self.assertEqual(names, [r["target"] for r in data[size, "finder"]])
        rows[0]["target"] = rows[1]["target"]
        with self.assertRaises(ValueError):
            report.groups("lookup", rows, ("rove", "finder"))


if __name__ == "__main__":
    unittest.main()

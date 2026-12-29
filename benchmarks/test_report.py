"""Check the published numbers and failure modes using the captured timing rows."""
import contextlib
import csv
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import report

ROOT = Path(__file__).parent


def read(test):
    filename = report.SCENARIOS[test][0]
    with (ROOT / "results" / filename).open(newline="") as stream:
        return list(csv.DictReader(stream))


def render(*flags):
    out = io.StringIO()
    with patch("sys.argv", ["report.py", *flags]), contextlib.redirect_stdout(out):
        report.main()
    return out.getvalue()


class MeasurementTests(unittest.TestCase):
    def test_published_tables_match_recordings(self):
        self.assertEqual(render(), (ROOT / "RESULTS.md").read_text())
        two_apps = render("--finder-only")
        self.assertIn("| Finder |", two_apps)
        self.assertIn("| Rove |", two_apps)
        self.assertNotIn("| ForkLift |", two_apps)
        self.assertNotIn("| Marta |", two_apps)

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
        for scenario, column in (("open", "open_ms"), ("open", "up_ms"), ("lookup", "selected_ms")):
            rows = report.groups(scenario, read(scenario), report.SCENARIOS[scenario][2])
            for (size, app), samples in rows.items():
                series = chart[column][str(size)][report.APPS[app]]
                self.assertEqual(series["points"], [float(r[column]) for r in samples])
                self.assertEqual(series["values"], [f"{v:.2f}" for v in report.metric(samples, column)])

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

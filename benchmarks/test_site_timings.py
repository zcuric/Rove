"""Cross-check the public benchmark groups against each recorded session."""
import csv
import json
from pathlib import Path
from statistics import median
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]


class SiteTimingsTests(unittest.TestCase):
    def test_published_runs_have_their_own_samples_and_scores(self):
        subprocess.run([sys.executable, "-B", "script/site_timings.py", "--check"], cwd=ROOT, check=True)
        text = (ROOT / "site/timings.js").read_text(encoding="utf-8")
        runs = json.loads(text.split("window.roveRuns = ", 1)[1].strip().removesuffix(";"))
        self.assertEqual(list(runs), ["39", "38", "30"])
        for build, expected in (
            ("39", ["Rove", "Finder"]),
            ("38", ["Rove", "Finder"]),
            ("30", ["Rove", "Finder", "ForkLift", "Marta"]),
        ):
            with self.subTest(build=build):
                result = runs[build]
                self.assertEqual(result["build"], int(build))
                folder = ROOT / "benchmarks/archive" / ("build-" + build)
                wins = target = 0
                labels = {"rove": "Rove", "finder": "Finder", "fork": "ForkLift", "marta": "Marta"}
                for action, column in (("open", "open_ms"), ("up", "up_ms"), ("lookup", "selected_ms")):
                    file = "selection.csv" if action == "lookup" else "navigation.csv"
                    with (folder / file).open(newline="", encoding="utf-8") as stream:
                        samples = list(csv.DictReader(stream))
                    for size in ("1000", "10000", "50000"):
                        values = result["series"][action][size]
                        self.assertEqual(list(values), expected[:2] if action == "lookup" else expected)
                        for app, times in values.items():
                            group = [float(r[column]) for r in samples if r["items"] == size and labels[r["app"]] == app]
                            self.assertEqual(len(group), 21)
                            self.assertEqual(times, [group[0], median(group[1:]), sorted(group[1:])[-2]])
                        for ours, theirs in zip(values["Rove"], values["Finder"], strict=True):
                            wins += ours < theirs
                            target += ours * 3 <= theirs
                self.assertEqual(result["score"], {"total": 27, "wins": wins, "target": target})

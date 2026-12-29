"""Check the published build 23 measurements without requiring a Mac or compilers."""
import csv
import math
import statistics
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent


def read(name):
    with (HERE / "results" / name).open(newline="", encoding="utf-8") as file:
        return list(csv.DictReader(file))


class ScoringTests(unittest.TestCase):
    def test_scoring_runs_and_summary(self):
        rows = read("name-scoring.csv")
        keys = {(int(row["session"]), row["term"], row["language"]) for row in rows}
        terms = {row["term"] for row in rows}
        languages = ("Rove", "Rust", "Blood")
        self.assertIn("total", terms)
        self.assertEqual(len(terms), 11)
        self.assertEqual(len(keys), len(rows))
        self.assertEqual(keys, {(n, term, lang)
                                for n in range(1, 4) for term in terms for lang in languages})
        for row in rows:
            median, p95 = float(row["median_us"]), float(row["p95_us"])
            self.assertTrue(0 < median <= p95 and math.isfinite(p95))
        summary = (HERE / "SCORING.md").read_text(encoding="utf-8")
        for term in terms:
            label = "**Ten queries**" if term == "total" else f"`{term}`"
            cells = [label]
            for lang in languages:
                ms = statistics.median(float(row["median_us"]) for row in rows
                                       if row["term"] == term and row["language"] == lang) / 1000
                cells.append(f"**{ms:.3f}**" if term == "total" else f"{ms:.3f}")
            self.assertIn("| " + " | ".join(cells) + " |", summary)

    def test_picker_counts_and_summary(self):
        earlier = {row["query"]: row for row in read("quick-open-matcher.csv")}
        latest = read("quick-open-build-23.csv")
        self.assertEqual(len(latest), 6)
        self.assertEqual({row["query"] for row in latest}, set(earlier))
        summary = (HERE / "SCORING.md").read_text(encoding="utf-8")
        for row in latest:
            query = row["query"]
            self.assertEqual(row["matches"], earlier[query]["matches"])
            self.assertGreater(int(row["rove_iterations"]), 0)
            self.assertGreater(int(row["fzf_iterations"]), 0)
            self.assertIn(f"| `{query}` | {int(row['matches']):,} | {earlier[query]['rove_mean_ms']} | "
                          f"{row['rove_mean_ms']} | {row['fzf_mean_ms']} |", summary)

    def test_cache_runs(self):
        rows = read("folder-cache-build-23.csv")
        self.assertEqual([row["session"] for row in rows],
                         ["suite", "standalone_1", "standalone_2", "standalone_3"])
        for row in rows:
            self.assertLessEqual(float(row["first_24_ms"]), float(row["all_1000_ms"]))
            for key, value in row.items():
                if key != "session":
                    self.assertTrue(0 < float(value) < math.inf)


if __name__ == "__main__":
    unittest.main()

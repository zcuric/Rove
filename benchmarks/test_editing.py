"""Verify the paired editing samples and the public time tables without AppKit."""
import csv
from itertools import product
from math import ceil
from pathlib import Path
from statistics import median
import unittest

HERE = Path(__file__).resolve().parent
BUILDS = (38, 39)
SCROLLERS = ("legacy", "overlay")
SIZES = (1000, 10000, 50000)


class EditingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with (HERE / "archive/build-39/edits.csv").open(newline="", encoding="utf-8") as file:
            cls.rows = list(csv.DictReader(file))

    def test_same_queries_and_results_in_both_orders(self):
        expected = set(product(BUILDS, SCROLLERS, SIZES, (1, 2), range(1, 21), range(1, 13)))
        counts = {}
        order = {}
        for row in self.rows:
            build, size, trial, query, key, matches = (
                int(row[name]) for name in ("build", "files", "round", "query", "key", "matches")
            )
            style = row["scroller"]
            expected.remove((build, style, size, trial, query, key))
            order.setdefault((style, size, trial), build)
            self.assertTrue(0 < matches <= min(size, 10000))
            self.assertEqual(counts.setdefault((size, query, key), matches), matches)
            if key == 1:
                self.assertEqual(matches, min(size, 10000))
            self.assertGreater(int(row["commit_us"]), 0)
            self.assertIn(row["immediate"], ("0", "1"))
            self.assertGreater(float(row["width_before_pt"]), 0)
            self.assertEqual(row["width_before_pt"], row["width_after_pt"])
        self.assertFalse(expected)
        for style, size in product(SCROLLERS, SIZES):
            self.assertNotEqual(order[style, size, 1], order[style, size, 2])

    def test_tables_match_the_archive(self):
        article = (HERE / "TYPING.md").read_text(encoding="utf-8")
        for heading, keys in (
            ("First character", (1,)),
            ("Characters 2 through 11", range(2, 12)),
            ("Last character", (12,)),
            ("All characters", range(1, 13)),
        ):
            section = article.split("## " + heading + "\n", 1)[1].split("\n## ", 1)[0]
            for style, size in product(SCROLLERS, SIZES):
                with self.subTest(heading=heading, style=style, files=size):
                    medians, tails = [], []
                    for build in BUILDS:
                        times = sorted(
                            int(r["commit_us"]) * 0.001 for r in self.rows
                            if int(r["build"]) == build and int(r["files"]) == size
                            and r["scroller"] == style and int(r["key"]) in keys
                        )
                        self.assertEqual(len(times), 40 * len(keys))
                        medians.append(median(times))
                        tails.append(times[ceil(len(times) * 0.95) - 1])
                    timings = " | ".join(f"{time:.3f}" for time in medians + tails)
                    self.assertIn(f"| {style.title()} | {size:,} | {timings} |", section)

    def test_summed_edits_per_query(self):
        article = (HERE / "TYPING.md").read_text(encoding="utf-8")
        total = 0
        for style, size in product(SCROLLERS, SIZES):
            samples = {b: {} for b in BUILDS}
            for row in self.rows:
                if row["scroller"] != style or int(row["files"]) != size:
                    continue
                totals = samples[int(row["build"])]
                pair = row["round"], row["query"]
                totals[pair] = totals.get(pair, 0) + int(row["commit_us"])
            old, new = samples.values()
            self.assertEqual(len(old), 40)
            self.assertEqual(old.keys(), new.keys())
            wins = sum(new[pair] < old[pair] for pair in old)
            total += wins
            before, after = (sorted(t * 0.001 for t in s.values()) for s in (old, new))
            line = (f"| {style.title()} | {size:,} | {median(before):.3f} | {median(after):.3f} | "
                    f"{before[-3]:.3f} | {after[-3]:.3f} | {wins} |")
            self.assertIn(line, article)
        self.assertIn(f"**{total} of 240**", article)

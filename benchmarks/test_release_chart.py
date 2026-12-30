"""Check the downloadable chart against the raw paired command palette trials."""
import json
import tempfile
import unittest
from pathlib import Path

import release_chart


class ReleaseChartTests(unittest.TestCase):
    def test_release_links_and_both_builds_match_the_archive(self):
        page = release_chart.render(26)
        rows, _ = json.JSONDecoder().raw_decode(page.split("const commands = ", 1)[1])
        self.assertEqual(rows, [
            ["First", 24, 6, "13.220", "4.795", "17.980", "71.765", "—"],
            ["First", 26, 6, "11.700", "4.670", "16.755", "72.675", "—"],
            ["Repeat", 24, 66, "0.500", "2.260", "3.045", "30.415", "42.87"],
            ["Repeat", 26, 66, "0.400", "2.070", "2.595", "28.430", "47.85"],
        ])
        self.assertIn("v0.1.0-beta.26/benchmarks/archive/build-26/QUICK_OPEN.md", page)
        self.assertNotIn("v0.1.0-beta/benchmarks", page)
        self.assertIn("Build 26 · macOS 27.2.1 · arm64", page)

    def test_incomplete_or_reordered_traces_and_wrong_visible_times_fail(self):
        folder = release_chart.ROOT / "archive" / "build-26"
        lines = (folder / "palette-paired.csv").read_text().splitlines()
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / "palette.csv").write_bytes((folder / "palette.csv").read_bytes())
            for rows in (lines[:-1], lines + lines[-1:], [lines[0], lines[2], lines[1], *lines[3:]],
                         [lines[0], lines[1].replace("82.46", "82.45"), *lines[2:]],
                         [lines[0], lines[1].replace("23.48", "nan"), *lines[2:]]):
                (path / "palette-paired.csv").write_text("\n".join(rows) + "\n")
                with self.assertRaises(ValueError):
                    release_chart.palette(path, 24, 26)

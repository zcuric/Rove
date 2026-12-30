# Quick Open and fzf

[Build 30 comparison](archive/build-30/QUICK_OPEN.md) · [Build 30 raw timings](archive/build-30/quick-open-visible.csv)

[Build 29 comparison](archive/build-29/QUICK_OPEN.md) · [Build 29 raw timings](archive/build-29/quick-open-visible.csv)

[Build 27 comparison](archive/build-27/QUICK_OPEN.md) · [Build 27 raw timings](archive/build-27/quick-open-visible.csv)

[Build 26 comparison](archive/build-26/QUICK_OPEN.md) · [Build 26 raw timings](archive/build-26/quick-open-visible.csv)

## Build 20 results

In a folder with **50,000 filenames**, the median time from the final key to a stable selected row was **19.19 ms in Rove** and **19.25 ms in fzf** running in Ghostty. Both pickers were open. Rove led the first session and fzf led the second.

These results cover Rove 0.1.0 beta build 20, fzf 0.74.4 and Ghostty 1.4.0, measured on 29 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The files are generated locally. A faster match can still appear in a later frame, so the two tests below measure different things.

## Typing in the picker

Each session uses the same queries and swaps the app order. Times in milliseconds include keyboard event delivery, matching, drawing and display. The first lookup is a single sample. Each median and p95 in the table comes from the next 20 lookups.

| Session | Picker | First | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 28.21 | 18.98 | 24.95 |
| 1 | fzf | 20.43 | 19.50 | 26.02 |
| 2 | fzf | 25.48 | 19.03 | 22.52 |
| 2 | Rove | 13.52 | 19.96 | 29.75 |

The median gap was **0.06 ms**. Each picker led one session, so treat the typical visible times as tied. The 95th percentile across 40 repeats was **28.115 ms for Rove** and **23.498 ms for fzf**. The slowest repeat was 37.16 ms in Rove and 30.87 ms in fzf.

Comparing the same queries within each session, Rove showed the new selection sooner in 19 of 40 pairs. The apps ran separately, so a pair can span several minutes. Display timing, terminal settings, background activity and the capture itself affect individual results.

[All 84 observations](results/quick-open-visible.csv) · [Window and keyboard driver](quick_open_ui.swift) · [Frame verification](navigation.swift)

### What the timer sees

1. Open a separate copy of the packaged Rove app in a 1,200 × 720 point window and press **Control-P**. If Quick Open starts on **This Mac**, press **Tab** once to select **Here**. Older builds already open on **Here**. The driver checks that the first generated filename is selected before typing, so the benchmark stays in the fixture folder. For fzf, start a dedicated Ghostty instance with its configuration files disabled and the same window size. Feed the same 50,000 sorted names into `fzf --sync -i --scheme=path`. Both tools have the names before typing starts.
2. Type a fuzzy abbreviation such as `ldgr40138`, with 55 ms between characters. Time the final keystroke through the first frame where the verified first row settles. Earlier work can overlap that keystroke. The query sequence ends in 8 because the last digit must actually replace the top result in both pickers. This was checked before timing.
3. Sample only the target window with ScreenCaptureKit, requesting up to 120 frames per second. Inspect a 340-point-wide strip in the selected row. Identify the row through Accessibility in Rove. In fzf, use Control-N and Control-P to verify each selection. The original run moved one row down and back. Starting with build 26’s comparison, move two rows down and back to locate the first boundary even when two rows span an odd number of capture pixels. Both transitions must match in reverse. Exclude the input and rows below.
4. Require at least 20 pixels to change by 45 or more green-channel levels. At least 98% of these pixels must be within 26 levels of the final image and stay there through the end of observation. Then verify the focused query and exact filename through Accessibility in Rove. If the result includes a file size, verify it against the test file’s localized byte count. For fzf, a private Control-Y binding writes the selected name to the test directory **after** sampling. A different filename, a weak transition or a missing frame fails the run.
5. Clear the query between trials. Keep the two sessions separate and exclude the first observation of each app in each session from pooled repeats. The p95 is the 19th fastest of 20 or the 38th fastest of 40.

Starting the app, opening a picker, indexing a new directory, building a recursive file list and typing the rest of the query are outside this time. The fixture has short ASCII filenames and six extensions. These observations cannot predict performance on a cold network volume or a deep source tree.

## Matching in memory

These are **mean milliseconds per query**, excluding window updates. Both programs already have the names. The same six searches gave the same match counts and every result returned by Rove was among fzf’s matches. Ranking and the amount of output differ.

| Query | Matches | Rove | fzf |
| :--- | ---: | ---: | ---: |
| `ledger-40137` | 1 | 0.03671 | 0.63 |
| `ldgr40137` | 1 | 0.03632 | 0.45 |
| `ldgr` | 50,000 | 1.50947 | 2.25 |
| `ldg nr` | 6,252 | 1.50529 | 2.37 |
| `^ledger-4 !inbox` | 8,749 | 0.78138 | 1.27 |
| `nrt .txt$` | 2,084 | 0.33635 | 0.88 |

- **Rove** calls the release version of `FileIndex.quickOpen` with the current folder index, including query parsing, ranking, counting and construction of up to 200 entries. It alternates two queries that cannot narrow one another until both have accumulated at least two seconds. All 50,000 names are in scope for each request. The index can reject a candidate from precomputed masks.
- **fzf** uses its own `--bench=2s` mode with `--sync -i --scheme=path --filter=<query>`, its own ranking and thread count, with user options cleared. A separate untimed invocation collects every matching name. The fzf times are reported at its native precision.

Rove’s matcher was faster on these six in-memory queries. The largest change from [build 19](archive/build-19/quick-open-matcher.csv) came from the two-word query `ldg nr`, down from 2.45 to 1.51 ms for the same 6,252 hits. When a word rules out a file, Rove checks it earlier on the next file. The matcher also reuses the position where a literal search found the first letter. Neither change alters the ranking.

The visible timings above include the extra work of showing the selected file on screen. Use those to compare how the pickers feel while typing.

[Iterations and timings](results/quick-open-matcher.csv) · [Matcher driver](quick_open.swift) · [Fixture generator](fixtures.swift)

## Reproduce

Use the repository root on macOS with Xcode selected, a recent fzf with `--bench` support on your PATH, and Ghostty installed for the window test. The comparison scripts use a generated folder under `BenchmarkScratch`. They leave the source files and results on disk. Neither fzf nor Ghostty is required to use Quick Open in Rove.

~~~sh
ROVE_UNIVERSAL=1 ./script/build_and_run.sh --build-only
./benchmarks/quick_open.sh
./benchmarks/quick_open.sh --ui
~~~

Each invocation prints its own results directory under `.build/QuickOpen`. The window test needs a logged-in desktop with Accessibility, Screen Recording and event-posting access for the runner. Leave those test windows undisturbed. A failed trial stops the run before the combined CSV is written.

Use `python3 -B benchmarks/test_report.py` to check the published samples. The [Finder comparison](README.md) uses a separate workload. It does not include either of these tests in its score.

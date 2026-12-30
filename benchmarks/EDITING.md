# Column stability while filtering a folder

For the next comparison, see [typing in builds 38 and 39](TYPING.md).

A long list can lose its vertical scroll bar when the results fit in the window. With a space-reserving scroll bar, AppKit then gives the Name column more room. That moves the dates and sizes just as the user is trying to read them.

Starting with build 38, a search that begins in a scrolling list keeps its existing margin until the search ends. If a single different file remains, Rove can update that row in place. A short list starts without an extra margin. Overlay scroll bars take no column space.

## Last character of a filename search

Each row gives the **median and p95 in milliseconds** across 40 edits per build. The last column counts changes in the width of the file area during those 40 edits. The [raw data](archive/build-38/edits.csv) contains all 5,760 edits, including the first character and the ten intervening characters.

| Scroll bars | Files | Median 37 | Median 38 | p95 37 | p95 38 | Width changes 37 → 38 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 4.111 | 2.769 | 11.308 | 10.262 | 40 → 0 |
| Legacy | 10,000 | 4.643 | 2.662 | 16.441 | 4.929 | 40 → 0 |
| Legacy | 50,000 | 4.635 | 2.889 | 14.911 | 5.325 | 40 → 0 |
| Overlay | 1,000 | 3.104 | 2.962 | 9.313 | 14.995 | 0 → 0 |
| Overlay | 10,000 | 2.872 | 2.763 | 6.656 | 5.199 | 0 → 0 |
| Overlay | 50,000 | 2.947 | 2.939 | 4.429 | 10.177 | 0 → 0 |

With space-reserving (legacy) scroll bars, all 120 final keystrokes in build 37 moved the column layout by 17 points. None did in build 38. Median time on that keystroke fell by **33% to 43%**. The overlay style already had a stable width. Its medians were close, and its slowest edits were mixed. At 1,000 and 50,000 files the overlay p95 went up. With 40 observations per cell, the p95 is the third slowest observation.

The target file was selected in every trial. The two builds returned the same number of matches at each step. Fuzzy matching can leave more than one file after the final digit. The final result count ranged from 1 to 15.

## Earlier characters

The first character changes the row layout to show parent paths. The middle characters often match thousands of files. They use a different execution path from a last character that refines an already narrow set.

**First character** · 40 observations per build and row, in milliseconds.

| Scroll bars | Files | Median 37 | Median 38 | p95 37 | p95 38 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 7.816 | 8.280 | 10.823 | 13.014 |
| Legacy | 10,000 | 10.298 | 10.153 | 73.232 | 39.625 |
| Legacy | 50,000 | 11.803 | 11.763 | 46.031 | 40.422 |
| Overlay | 1,000 | 8.134 | 8.678 | 11.114 | 20.293 |
| Overlay | 10,000 | 9.915 | 9.982 | 41.450 | 40.083 |
| Overlay | 50,000 | 11.946 | 12.288 | 50.110 | 54.730 |

**Characters 2 through 11** · 400 observations per build and row, in milliseconds.

| Scroll bars | Files | Median 37 | Median 38 | p95 37 | p95 38 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 0.325 | 0.338 | 8.376 | 9.829 |
| Legacy | 10,000 | 3.762 | 3.159 | 16.012 | 14.004 |
| Legacy | 50,000 | 6.412 | 6.388 | 21.510 | 19.006 |
| Overlay | 1,000 | 0.334 | 0.369 | 9.093 | 15.146 |
| Overlay | 10,000 | 3.006 | 2.905 | 12.112 | 13.237 |
| Overlay | 50,000 | 5.569 | 6.272 | 16.652 | 20.453 |

The cost of the first character remains visible in both versions. Median changes were under 0.6 ms for every first character comparison. Subsequent broad matches had mixed results. In the 50,000-file overlay case, median time for characters 2–11 rose from 5.57 to 6.27 ms. In the 10,000-file legacy case it fell from 3.76 to 3.16 ms. Improvements on the last keystroke do not describe the entire query.

## What the timer includes

We ran the same [XCTest](../Tests/RoveAppTests/EditingBenchmark.swift) in release mode on an Apple M3 Pro running macOS 27.2.1, with an offscreen 1,200 × 720 point Rove window and a loaded folder. The timer starts in the editor change handler and stops after the table receives the result, including waiting for background work. The test samples the clip width before the edit and after `displayIfNeeded()`. It excludes the key event, subsequent drawing and screen refresh. For a key-to-visible-frame comparison with Finder, use the [screen benchmark](README.md).

The test enters 20 generated 12-character queries per process after a warm-up. It requests a 16 ms pause between letters, checks the selected target, clears the query and pauses after restoring the full listing. Each combination ran twice with the order reversed in the second round. The p95 is the nearest-rank value. These measurements reflect one computer under normal load. Small differences and the slowest few samples can vary substantially between runs.

## Reproduce

Use the [build 37](https://github.com/zcuric/Rove/tree/v0.1.0-beta.37) and [build 38](https://github.com/zcuric/Rove/tree/v0.1.0-beta.38) sources in separate directories. Copy only `Tests/RoveAppTests/EditingBenchmark.swift` from build 38 into the build 37 test tree. Generate the shared [fixtures](fixtures.swift) once with `xcrun swift benchmarks/fixtures.swift`. Save the absolute path of that checkout's `BenchmarkScratch` directory as `FIXTURES`. In each checkout build the tests with `./script/swift_macos.sh test -c release --filter SearchRowTests`.

Run one combination at a time. This example uses 10,000 files with a space-reserving scroll bar.

```sh
n=10000
ROVE_BENCHMARK=1 ROVE_EDIT_SAMPLES=1 ROVE_EDIT_SCROLLER=legacy \
  ROVE_PRESSURE_FIXTURE="$FIXTURES/RoveFixture$n/Records$n" \
  ./script/swift_macos.sh test -c release --skip-build --filter EditingBenchmark
```

Use `legacy` and `overlay` with `1000`, `10000` and `50000`. The process checks the actual scroller style on each measured edit. It leaves the Mac’s settings alone. The 240 `rove_edit` lines per successful process contain the CSV fields in order, omitting `build` and `round` and prefixed by `rove_edit`. The `immediate` flag records whether results were ready on the first attempt to deliver them.

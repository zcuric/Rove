# Typing in the current folder

After the first character, Rove updated the table in **3.770 ms**, down from **7.789 ms** for 1,000 files. For 10,000 files the time fell from **9.779 to 5.517 ms**. These are medians across both scroll bar styles. With 50,000 files the first character took about 11.35 ms on both builds. For characters 2 through 11 in that larger folder, the median fell from 6.280 to 4.449 ms.

The last character changed little at the median. With 10,000 files its combined p95 rose from 8.487 to 11.242 ms. At 50,000 files the first character’s combined p95 rose from 41.800 to 47.709 ms. Some pauses therefore lasted longer even as typical edits got faster.

## Time spent updating the table for a 12-character query

We added the 12 edit times for each query. This sum leaves out pauses between characters. Build 39 spent less time on **202 of 240** paired queries. Each pair uses the same folder, prefix, scroll bar style and round. The median fell in all six groups. The p95 rose in the largest folder with legacy scroll bars.

| Scroll bars | Files | Median 38 | Median 39 | p95 38 | p95 39 | Faster in 39 out of 40 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 32.325 | 17.822 | 45.263 | 30.938 | 38 |
| Overlay | 1,000 | 28.613 | 17.065 | 53.163 | 36.664 | 38 |
| Legacy | 10,000 | 68.906 | 46.003 | 110.509 | 81.195 | 34 |
| Overlay | 10,000 | 65.957 | 50.071 | 119.587 | 80.169 | 32 |
| Legacy | 50,000 | 87.832 | 76.698 | 120.861 | 132.305 | 26 |
| Overlay | 50,000 | 86.361 | 73.427 | 152.805 | 106.864 | 34 |

## What changed

When a name search starts in a compatible list, Rove can update the cells AppKit already has on screen. As the query narrows, a row that points to another file gets that file’s name, icon, tags, dates and size. Unchanged rows can stay in place. The [AppKit test](../Tests/RoveAppTests/SearchScrollerTests.swift) checks the accessibility value, folder disclosure button, tooltip and size as well as cell identity and column positions.

There are two important limits. With more than 10,000 files, the first query can shrink a full listing to a capped result set. Rove still uses the full table update on that first edit. When a later edit narrows the list to a single changed result, Rove reloads just that row. Searches that show the parent path or an excerpt on a second line keep their own layout.

## How to read the times

All times are in **milliseconds** on one M3 Pro with 36 GiB memory and macOS 27.2.1. The [test](../Tests/RoveAppTests/EditingBenchmark.swift) runs the native search and list in an offscreen 1,200 × 720 point window. Each edit starts at the editor’s change handler and stops after delivery of the matching rows to the table. The test then asks the window to draw, checks the query and row count, and pauses for 16 ms. It checks the selected filename after every completed query. The timer excludes keyboard input delivery, drawing and display refresh. See the [separate comparison with Finder](archive/build-39) for visible results.

Legacy scroll bars reserve space. Overlay scroll bars float over the list. There are 40 queries per combination of build, scroll bar style and folder size. That gives 40 first characters, 400 intervening characters and 40 last characters. Each p95 is the nearest-rank 95th percentile. A pair of unusually slow edits can affect a p95 based on 40 observations.

The [5,760 recorded edits](archive/build-39/edits.csv) had identical match counts for each corresponding query and character position across builds and scroll bar styles. The file area kept its width throughout each edit in both builds. A completed filename prefix can have several fuzzy matches. The test checks that the intended file ranks first.

## First character

| Scroll bars | Files | Median 38 | Median 39 | p95 38 | p95 39 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 8.233 | 3.840 | 10.320 | 7.266 |
| Legacy | 10,000 | 10.179 | 5.499 | 42.286 | 35.243 |
| Legacy | 50,000 | 11.362 | 11.504 | 41.800 | 51.093 |
| Overlay | 1,000 | 7.667 | 3.675 | 12.171 | 5.403 |
| Overlay | 10,000 | 9.491 | 5.629 | 44.973 | 37.550 |
| Overlay | 50,000 | 11.354 | 11.267 | 41.550 | 42.443 |

## Characters 2 through 11

| Scroll bars | Files | Median 38 | Median 39 | p95 38 | p95 39 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 0.317 | 0.313 | 9.720 | 4.758 |
| Legacy | 10,000 | 3.317 | 2.688 | 16.570 | 10.928 |
| Legacy | 50,000 | 6.248 | 4.423 | 15.874 | 13.700 |
| Overlay | 1,000 | 0.319 | 0.324 | 8.446 | 4.578 |
| Overlay | 10,000 | 3.466 | 2.665 | 13.453 | 8.783 |
| Overlay | 50,000 | 6.331 | 4.494 | 18.582 | 14.137 |

## Last character

| Scroll bars | Files | Median 38 | Median 39 | p95 38 | p95 39 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 2.744 | 2.605 | 8.010 | 6.828 |
| Legacy | 10,000 | 2.710 | 2.728 | 12.142 | 12.405 |
| Legacy | 50,000 | 2.771 | 2.674 | 7.526 | 5.931 |
| Overlay | 1,000 | 2.529 | 2.669 | 5.396 | 6.613 |
| Overlay | 10,000 | 2.585 | 2.666 | 5.556 | 7.053 |
| Overlay | 50,000 | 2.767 | 2.649 | 7.352 | 5.869 |

## All characters

| Scroll bars | Files | Median 38 | Median 39 | p95 38 | p95 39 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Legacy | 1,000 | 0.337 | 0.334 | 9.826 | 4.822 |
| Legacy | 10,000 | 3.587 | 2.852 | 18.320 | 11.753 |
| Legacy | 50,000 | 6.315 | 4.438 | 16.697 | 16.395 |
| Overlay | 1,000 | 0.341 | 0.342 | 8.460 | 4.700 |
| Overlay | 10,000 | 3.616 | 2.886 | 15.526 | 11.935 |
| Overlay | 50,000 | 6.441 | 4.558 | 18.772 | 14.371 |

## Reproduce

Use the [build 38](https://github.com/zcuric/Rove/tree/v0.1.0-beta.38) and [build 39](https://github.com/zcuric/Rove/tree/v0.1.0-beta.39) sources in separate directories. Both contain the same editing benchmark. Generate the shared data once with `xcrun swift benchmarks/fixtures.swift`. Set `FIXTURES` to the absolute path of that checkout’s `BenchmarkScratch` directory. In each checkout, build the release tests with `./script/swift_macos.sh test -c release --filter SearchScrollerTests`.

Run one combination in one process. This example uses a folder of 10,000 files with legacy scroll bars.

```sh
n=10000
ROVE_BENCHMARK=1 ROVE_EDIT_SAMPLES=1 ROVE_EDIT_SCROLLER=legacy \
  ROVE_PRESSURE_FIXTURE="$FIXTURES/RoveFixture$n/Records$n" \
  xcrun xctest -XCTest RoveAppTests.EditingBenchmark/testFolderEditToTableCommit \
  .build/release/RoveAppTests.xctest
```

Each process excludes a warm-up query and then types twenty 12-character prefixes. Each successful process prints 240 lines beginning with `rove_edit`. The output follows the CSV column order after removing the prefix and adding the build and round. The `immediate` flag records whether results were ready on the first attempt to deliver them. The style change applies only to the test process.

Run the two builds back to back for each combination. The first round used these pairs in order.

| Scroll bars | Files | First build | Second build |
| :--- | ---: | ---: | ---: |
| Legacy | 1,000 | 38 | 39 |
| Overlay | 10,000 | 39 | 38 |
| Legacy | 50,000 | 38 | 39 |
| Overlay | 1,000 | 39 | 38 |
| Overlay | 50,000 | 39 | 38 |
| Legacy | 10,000 | 38 | 39 |

The second round reversed the full sequence of twelve processes. To verify the saved data and all five timing tables from the repository root, run `python3 -B -m unittest discover -s benchmarks -p test_editing.py`.

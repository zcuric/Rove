# Background tabs under memory pressure

A busy folder stays ready when you switch tabs. When macOS sends a memory warning, Rove releases listings in inactive tabs and refreshes them on demand. The current tab, including both sides of a split, stays available. A search keeps its query, results and folder monitor. A tab with a large selection can keep its rows so the main thread does not have to build a full list of URLs. Terminal sessions stay open.

## Measure the effect

From the repository root, make a local 10,000-file fixture and run the [measurement](../Tests/RoveAppTests/InactiveTabBenchmark.swift) in isolation.

~~~sh
mkdir -p .build/Comparison
xcrun swiftc -O benchmarks/fixtures.swift -o .build/Comparison/make-fixtures
.build/Comparison/make-fixtures 10000
ROVE_PRESSURE_FIXTURE="$PWD/BenchmarkScratch/RoveFixture10000/Records10000" \
  ./script/swift_macos.sh test -c release --filter BrowserTests.testInactiveTabFootprint
~~~

The test visits the same generated folder in 18 tabs and selects a different filename in each. After 650 ms it calls the same [workspace cleanup](../Sources/Rove/Workspace.swift) used on memory warnings. It waits 950 ms for background releases, then revisits the first 17 tabs in order. It checks every selection by file path. The test never asks macOS to generate systemwide memory pressure.

**What the numbers mean.** Each `Pressure` line with a stage reports a stage, the number of tabs, the number of rows held by those tabs and the test process’s physical footprint in bytes. Files and rows are counted separately. The test has 10,000 files total. The memory reading includes the test runtime, shared caches and allocator behavior. It excludes drawing a browser window. The request time measures scheduling the cleanup. Restore times include waiting for a model update, sampled at roughly 1 ms intervals. Neither time measures display latency.

## Build 30 on an M3 Pro

In an isolated run on 30 December 2026, the [test process](archive/build-30/background-tabs.csv) used 41.5 MiB less memory after cleanup. The request took 0.44 ms. [Reloading a tab](archive/build-30/restore-times.csv) took 30.4 ms at the median over 17 returns. Every tab restored the expected selection.

| Stage | Tabs | Retained rows | Physical footprint (MiB) |
| --- | ---: | ---: | ---: |
| First tab | 1 | 10,000 | 12.5 |
| All tabs visited | 18 | 180,000 | 92.0 |
| After cleanup | 18 | 10,000 | 50.5 |
| After revisiting all tabs | 18 | 180,000 | 56.1 |

## Build 29 on an M3 Pro

One isolated run on 30 December 2026 gave these [process readings](archive/build-29/background-tabs.csv).

| Stage | Tabs | Retained rows | Physical footprint (MiB) |
| --- | ---: | ---: | ---: |
| First tab | 1 | 10,000 | 12.5 |
| All tabs visited | 18 | 180,000 | 91.3 |
| After cleanup | 18 | 10,000 | 49.4 |
| After revisiting all tabs | 18 | 180,000 | 80.2 |

The [cleanup request](archive/build-29/restore-times.csv) took **1.02 ms**. Reloading an inactive tab took **17.8 ms** at the median. All 17 tabs restored the expected selected file. Memory use depends on the files in each folder, other work in the process and when the system reclaims allocations.

[Regression tests](../Tests/RoveAppTests/InactiveTabPressureTests.swift) cover split tabs, an interrupted reload, search results, a large selection, copied files, renames and undo.

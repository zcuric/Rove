# Folder-size updates

Moving a file changes the total for at least two folders. The Size column, sort order and inspector share the same in-memory totals. After a successful operation Rove now tells that cache which paths changed, including the source and destination of a move. It can start counting immediately. The filesystem watcher stays active for external changes.

## Build 30

In [ten paired measurements](archive/build-30/committed-moves.csv) on 30 December 2026, both folder totals were correct after 0.98 ms at the median when Rove reported its move or undo directly. Waiting for file events alone took 103.63 ms. The direct update finished first in 10 of 10 pairs. A separate set of five external writes took 12.66 ms at the median, including the write. These figures measure the cache before display refresh.

## Build 29

In [ten paired measurements](archive/build-29/committed-moves.csv) on 30 December 2026, both folder totals were correct after 1.10 ms at the median when Rove reported its move or undo directly. Waiting for file events alone took 112.05 ms. The direct update finished first in all ten pairs. A separate set of five external writes took 12.54 ms at the median, including the write. These figures measure the cache before display refresh.

## Build 27

On 30 December 2026, the full release test repeated the paired check below. Across [five moves and five undos](archive/build-27/committed-moves.csv), the cache that received the operation finished first each time. The medians were 1.01 ms with the operation and 108.93 ms with file events alone. In a separate test, the median for five external writes was 12.24 ms. These measurements end when the cached totals are correct, before the next screen refresh.

## Build 24 on the same workload

On an M3 Pro with 36 GiB of memory running macOS 27.2.1, the cache that also heard from the file operation finished first on all [40 paired measurements](results/committed-moves-build-24.csv). These are times to correct cached totals. The timing excludes rendering and any subsequent sort.

| Run | Pairs | File events only, median | File events plus commit, median |
| --- | ---: | ---: | ---: |
| Full test suite | 10 | 108.76 ms | 1.07 ms |
| Separate run 1 | 10 | 108.80 ms | 0.92 ms |
| Separate run 2 | 10 | 105.83 ms | 0.87 ms |
| Separate run 3 | 10 | 106.64 ms | 0.65 ms |
| All four combined | 40 | 107.56 ms | 0.92 ms |

The combined p95 was **153.00 ms** with events alone and **1.71 ms** with the additional signal. The largest observed times were 164.47 and 2.04 ms. Larger trees still require a count. The improvement here comes from starting sooner on two tiny folders.

The [test](../Tests/RoveAppTests/PerformanceTests.swift) tracks two visible folders in two live caches in the same process, each with a real macOS file event stream. One folder starts empty and the other contains one 4 KiB file. Each run alternates five moves with five undos. The clock starts just before asking the file operation actor to execute. The second cache receives the committed operation as well as file events. Each clock stops in the callback where **both** totals are correct. The test checks the inspector meters, waits 100 ms and repeats. It ran on 29 December 2026.

### Changes from other apps in build 24

A separate test writes directly to a visible folder in a set of 1,000, so Rove has to wait for the filesystem event. Five writes 500 ms apart had a median refresh of **7.38 ms** in the full test suite and **11.32 ms** in a separate run. Both include the write, macOS delivery and the recount. Timing can vary considerably, particularly during other disk activity. [Build 23 measurements](results/folder-cache-build-23.csv) include a run with a 1,568 ms median.

For a burst of writes Rove uses the last successful count to choose a short delay for visible rows. Slow scans and repeatedly interrupted scans back off. The queue prioritizes the inspector and visible rows over background requests.

## Reproduce

From the repository root on macOS, run the two release tests. The move test prints a row for each observation with the iteration number, event-only time and combined time in milliseconds. Use a fresh process for each separate run.

```sh
ROVE_BENCHMARK=1 ./script/swift_macos.sh test -c release --filter PerformanceTests.testCommittedMoveRefreshBenchmark
ROVE_BENCHMARK=1 ./script/swift_macos.sh test -c release --filter PerformanceTests.testFolderSchedulingBenchmark
```

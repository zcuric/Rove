# Updates in a busy folder

When a download grows, Rove should update its size without restarting the preview of the folder next to it. When a batch of new files arrives, users should see the import progress before the last file lands.

## How we tested

We used the same [release-mode XCTest](../Tests/RoveAppTests/LiveFolderBenchmark.swift) on both versions, on an Apple M3 Pro running macOS 27.2.1. Each process created a fresh local folder with the stated number of visible items and one hidden work file. The selected folder stayed the same throughout. Before starting the timer, the test wrote eight bytes to the visible log, waited for the listing to reflect the change, emptied it, checked the result and waited 1.2 seconds. No file names or paths from the Mac appear in the samples.

Each process ran three phases, each with 40 writes and a requested 50 ms pause after each write. First it rewrote a hidden file with hidden files off, then a visible log, then it created 40 new files. Each phase had a 1.2 second grace period after the writes. We checked the final list against disk, the log size, the selection and hidden file visibility. Each pair ran in both orders.

These measurements include the test writer and Rove’s pane model in the XCTest process. They exclude fixture creation, window rendering and work in system daemons. We measured user and system CPU time with `getrusage`. A table revision means that Rove published a new set of rows. A preview version change asks an active preview to reload. It does not count image decodes or frames. Each refresh count is a completed direct index check. The same signal fires for a full read and for a successful single-file update.

## Results

The columns give the mean across two runs per version. CPU time is in milliseconds per phase. The [individual observations](archive/build-38/folder-updates.csv) include elapsed time, the number of completed checks and the sample when a change first became visible to the model.

| Activity | Files | CPU 37 | CPU 38 | Table revisions 37 → 38 | Preview updates 37 → 38 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Hidden file | 1,000 | 55 | 27 | 7 → 0 | 7 → 0 |
| Hidden file | 10,000 | 143.5 | 41.5 | 6.5 → 0 | 6.5 → 0 |
| Hidden file | 50,000 | 590.5 | 233 | 7 → 0 | 7 → 0 |
| Growing log | 1,000 | 51.5 | 39 | 7 → 9 | 7 → 0 |
| Growing log | 10,000 | 137.5 | 49.5 | 7 → 7.5 | 7 → 0 |
| Growing log | 50,000 | 532.5 | 156 | 7 → 4.5 | 7 → 0 |
| New files | 1,000 | 48.5 | 79.5 | 1.5 → 10 | 1.5 → 0 |
| New files | 10,000 | 67.5 | 222.5 | 1 → 9.5 | 1 → 0 |
| New files | 50,000 | 186.5 | 432.5 | 1.5 → 4.5 | 1.5 → 0 |

In the 50,000-item folder, the growing log took **71% less process CPU time** on average. Neither log writes nor changes to the hidden work file restarted the neighboring preview in build 38. Across all 18 phases per build, the preview version advanced 91 times in build 37 and zero times in build 38. Some hidden-file runs still caused checks. macOS can send mixed or delayed events, so the reader cannot assume that every batch is safe to skip.

Creating files cost more CPU in all three sizes. In the 50,000-item folder it rose from 186.5 to 432.5 ms per phase. Build 37 published the new names only after the write loop, while build 38 showed 33 and 39 of them during the loop. The numbers describe responsiveness and work done in the browser model. They cannot establish disk copy throughput.

### How quickly did new files appear?

Each row gives counts for the two runs, sampled immediately after the final 50 ms pause. The directory eventually contained all 40 arrivals in both builds.

| Starting items | Build 37, out of 40 | Build 38, out of 40 | First new file, build 38 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 0 / 0 | 40 / 37 | 266 / 214 |
| 10,000 | 0 / 0 | 38 / 40 | 269 / 266 |
| 50,000 | 0 / 0 | 33 / 39 | 321 / 313 |

### When did a changed file size first appear?

The log grows from one byte to 40 bytes. The two observations in each cell are in run order. First detection is measured in milliseconds, at roughly 50 ms intervals. The last two columns give the number of bytes shown immediately after the final write pause. Both builds ended with the correct 40 bytes.

| Starting items | First detection 37 | First detection 38 | Bytes shown 37 | Bytes shown 38 |
| ---: | ---: | ---: | ---: | ---: |
| 1,000 | 213 / 317 | 55 / 161 | 38 / 38 | 38 / 40 |
| 10,000 | 266 / 267 | 53 / 437 | 37 / 22 | 38 / 35 |
| 50,000 | 322 / 323 | 104 / 106 | 38 / 22 | 33 / 30 |

At 50,000 items the first observed update took about 105 ms in build 38 versus 323 ms in build 37. There was no consistent win at 10,000 items. The second build 38 run took 437 ms, the slowest of the four for that size. The last visible size also varied. Batched filesystem events and a deliberately limited refresh rate can leave the model a few writes behind. These are two observations per condition on a working Mac, so small differences are uncertain.

### Active subfolder searches

We kept the query `signal` open across 100,000 files in 100 subfolders. In each [run](archive/build-38/tree-updates.csv), the writer updated a log 150 times with a requested 200 ms pause between writes, introducing one additional matching filename on write 75. The clock stops at the end of the loop, after roughly 31 seconds. We checked the two result paths and the original selection. A check can validate the existing index or perform a fresh walk. The last column is the first observation of the new match, sampled about every 200 ms.

| Build | Run | Process CPU (ms) | Completed checks | Table revisions | Preview updates | New match (ms) |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 37 | 1 | 3,883 | 32 | 1 | 0 | 1,045 |
| 38 | 1 | 678 | 38 | 1 | 0 | 620 |
| 37 | 2 | 4,588 | 38 | 1 | 0 | 624 |
| 38 | 2 | 710 | 38 | 1 | 0 | 617 |

Build 38 used **84% less process CPU time** on average (694 ms vs 4,235.5 ms) while serving 38 checks in each run. The new match appeared earlier in the first pair and within the same sampling interval in the second. Both versions published just one change to the result list in each run. We measured the whole process, so these numbers do not isolate the cost of a single filesystem call.

## What changed

- A stream of writes starts one timer. Later writes do not restart it. A scan that is already running finishes and leaves at most one follow-up. Explicit refresh and completed file operations can still reload immediately.
- Repeated checks run less often after a slow read. A single known file can trigger an immediate check after an idle period. A batch in a direct folder waits 200 ms. The interval between repeated checks can rise to one second for a direct folder or from 650 ms to three seconds for recursive search. The extra delay expires when the folder goes quiet. The reader can take additional time and macOS can delay filesystem events.
- A write to a hidden dotfile directly under the open folder can be ignored while hidden files are off. Directory events, lost notifications and ambiguous changes still get checked.
- When the name order and directory identity are stable, the reader can update a single regular file. It checks the directory timestamps, name, file type, visibility and creation time, refreshes the indexed metadata and invalidates cached text and tags for the affected content. It also adjusts the direct byte count by the difference in file size. Links, reordered views, unavailable metadata and multiple changed names fall back to a normal read.
- A recursive search can check the same bounded directory records that Quick Open uses. The first live read establishes these records. On a subsequent single-file change Rove checks every recorded folder before using the existing tree. A new file, a changed directory, an incomplete scan or a tree outside the memory and directory limits requires another walk. Validation and the file read run on the worker.
- Identical listings keep the current table and selection. If ordering changes, the worker maps the selection by path. A user selection made during the scan takes precedence.

## Reproduce

Use the sources for builds [37](https://github.com/zcuric/Rove/tree/v0.1.0-beta.37) and [38](https://github.com/zcuric/Rove/tree/v0.1.0-beta.38) in separate directories. Copy only `Tests/RoveAppTests/LiveFolderBenchmark.swift` from build 38 into the build 37 test tree. Run these commands from each checkout, one at a time.

```sh
for n in 1000 10000 50000
do
  ROVE_BENCHMARK=1 ROVE_LIVE_FILES="$n" ROVE_LIVE_WRITES=40 \
    ./script/swift_macos.sh test -c release --filter LiveFolderBenchmark.testSustainedChanges
done
ROVE_BENCHMARK=1 ROVE_TREE_FILES=100000 ROVE_TREE_WRITES=150 \
  ./script/swift_macos.sh test -c release --filter LiveFolderBenchmark.testChangingSubfolders
```

The `rove_watch` and `rove_tree` lines follow the CSV column order after the build and round. A first observation of `-1` means the change was not seen during the write loop.

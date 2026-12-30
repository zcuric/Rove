# Rove 0.1.0 beta · Build 27

[Interactive chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.27/Rove-0.1.0-beta-27-Benchmarks.html) · [Navigation samples](navigation.csv) · [Filename lookup](selection.csv) · [Extra sessions](recheck.csv) · [Preloading off](without-preload.csv) · [Build fingerprint](build.json)

The [build 27 release](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.27) and Finder 27.2 ran on 30 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The [method](../../README.md) covers the test files, window sizes, timing and selection checks. We also ran [ForkLift 4.7.9](https://binarynights.com/versionhistory) and [Marta 0.8.2](https://marta.sh/download/) on the same folders. The disk cache remained warm.

## Folder navigation and selection

Build 27 was faster than Finder in **27 of 27 main comparisons** on this Mac. Rove reached **3× in 21**, including all 18 measurements for opening folders and returning to their parents with the inspector enabled. The smallest navigation lead was 3.78×. The 50,000-file lookup also cleared 3× on all three measures. With preloading disabled, opening the 50,000-file folder for the first time took **110.835 ms** in a separate run. Finder’s first open took 306.532 ms. Those are single samples.

Rove filters and ranks the current folder. Finder uses type-to-select. We timed the last character of a unique prefix through the first stable frame showing the verified selection. The two apps took 22.61 ms and 28.44 ms at the median on 1,000 files, 22.71 ms and 49.53 ms on 10,000 files, and 22.53 ms and 767.48 ms on 50,000 files. Rove showed the new selection sooner in 15 of 20 repeat pairs at 1,000 files, 20 of 20 at 10,000 files and 20 of 20 at 50,000 files. Each app ran separately.

On the two [extra 1,000-file sessions](recheck.csv), Rove led on five of six measures. With Rove first, the repeat medians were 20.93 ms for Rove and 28.79 ms for Finder. After reversing the order, those medians were 23.52 ms and 24.27 ms. Finder led on the second session’s initial lookup, taking 28.461 ms to Rove’s 32.313 ms. Rove led 16 of 20 repeat pairs in the first session and 11 of 20 in the second. The strict comparison command returned a nonzero exit status because of the one loss.

Rove led on 18 of 18 navigation measures against ForkLift and 18 of 18 against Marta. Rove reached 3× on 18 against ForkLift and 9 against Marta. We compared opening folders and going back in their active panes. The filename lookup comparison covers Rove and Finder only.

All 19 main, control and extra sessions for Rove and Finder ran to completion. The tables include the initial samples, every repeat, and the separate control runs with preloading off.

## Opening a folder immediately

The [short-interval test](rapid-entry.csv) used 64 new Rove processes across two builds and four requested pauses. With no requested pause, the median interval from selecting the folder to pressing Open was 15.83 ms in build 27. From Open to visible files took 179.65 ms in build 27 and 210.22 ms in build 26. With a 50 ms pause, the files appeared 108.98 ms after Open in build 27 and 136.30 ms after Open in build 26. The complete table gives the actual intervals. The disk cache stayed warm. With a 100 ms requested pause, build 27 took 81.12 ms and build 26 took 130.41 ms. With 250 ms, build 26 led by 3.82 ms at 32.96 ms. Each cell has eight measurements. Both builds could prepare the folder between selection and opening. They differ in other ways, so these changes measure their combined effect.

## Starting, reopening and typing

For each [newly signed test copy](startup.csv), the first launch took 1.04 s in build 27 and 1.03 s in build 26. Across ten more starts per build, the verified file list arrived in 532 ms for build 27 and 519 ms for build 26 at the median. Each run checked the folder name, first file and exact row count through Accessibility. Reopening the last window in a running process took **62 ms** at the median across [12 returns](reopen.csv). Six returns involved a file added while the window was closed.

The [⌘K test](palette-paired.csv) has six new processes of each build. In build 27, Rove received the event after 13.335 ms on the first press and 0.370 ms on repeats at the median. Handling the shortcut, focusing the field and requesting the first draw took a further 5.095 ms and 2.080 ms respectively. The first stable frame appeared after 80.695 ms and 28.445 ms. The corresponding visible times in build 26 were 74.875 ms and 28.120 ms. The repeat p95 was 42.58 ms in build 27 and 45.00 ms in build 26. [All 144 presses](palette-paired.csv) include elapsed times from the input timestamp through arrival, focus and a main queue callback. The final column measures the visible frame separately from just before the event was posted. The [downloadable chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.27/Rove-0.1.0-beta-27-Benchmarks.html) shows the first presses and repeats for each build.

[Quick Open and fzf](QUICK_OPEN.md) used the same 50,000 filenames in memory. Rove took **23.39 ms** from the final key to the selected filename. fzf in Ghostty took **23.61 ms**. Both figures are medians across 40 repeats per app.

After [five moves and five undos](committed-moves.csv), the folder cache updated both totals in a median of 1.01 ms when it heard directly from Rove’s file operations. A parallel cache waiting for macOS file events took 108.93 ms. The [test](../../FOLDER_SIZES.md) stops when both cached totals are correct, before the next screen refresh.

## Reproduce the tables

Run `python3 -B benchmarks/report.py --results benchmarks/archive/build-27` from the repository root. Add `--check-finder` to check every main and additional measurement against Finder. It exits with an error on any tie or loss. Run `python3 -B benchmarks/release_chart.py 27 --html .build/Comparison/build-27.html` to reproduce the complete offline chart.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 4.41× | 9.42× | 7.24× |
| Open folder | 10,000 | 3.88× | 9.92× | 7.26× |
| Open folder | 50,000 | 9.29× | 21.69× | 17.56× |
| Go to parent | 1,000 | 9.17× | 7.83× | 4.82× |
| Go to parent | 10,000 | 7.35× | 5.81× | 5.05× |
| Go to parent | 50,000 | 3.78× | 6.55× | 4.64× |
| Find by name | 1,000 | 1.44× | 1.26× | 1.11× |
| Find by name | 10,000 | 2.07× | 2.18× | 1.46× |
| Find by name | 50,000 | 26.33× | 34.06× | 24.93× |

Rove was faster in **27 of 27** comparisons and reached 3× in **21 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 37.35 | 16.65 | 24.88 | — |
| 1,000 | Finder | 164.61 | 156.81 | 180.18 | 9.42× |
| 1,000 | ForkLift | 241.56 | 147.69 | 173.16 | 8.87× |
| 1,000 | Marta | 261.69 | 222.39 | 230.98 | 13.36× |
| 10,000 | Rove | 42.74 | 17.52 | 27.68 | — |
| 10,000 | Finder | 165.89 | 173.69 | 201.07 | 9.92× |
| 10,000 | ForkLift | 786.34 | 432.42 | 446.66 | 24.69× |
| 10,000 | Marta | 1,928.22 | 1,850.56 | 1,872.33 | 105.66× |
| 50,000 | Rove | 32.98 | 13.39 | 20.35 | — |
| 50,000 | Finder | 306.53 | 290.34 | 357.32 | 21.69× |
| 50,000 | ForkLift | 3,688.81 | 2,187.41 | 2,238.60 | 163.40× |
| 50,000 | Marta | 10,721.58 | 10,682.49 | 10,808.60 | 798.00× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 10.46 | 12.32 | 23.45 | — |
| 1,000 | Finder | 95.97 | 96.41 | 112.94 | 7.83× |
| 1,000 | ForkLift | 81.47 | 87.47 | 103.60 | 7.10× |
| 1,000 | Marta | 29.68 | 26.62 | 35.80 | 2.16× |
| 10,000 | Rove | 13.63 | 15.63 | 22.68 | — |
| 10,000 | Finder | 100.11 | 90.72 | 114.55 | 5.81× |
| 10,000 | ForkLift | 276.08 | 253.67 | 275.60 | 16.23× |
| 10,000 | Marta | 31.77 | 24.88 | 38.04 | 1.59× |
| 50,000 | Rove | 24.36 | 15.08 | 25.38 | — |
| 50,000 | Finder | 92.04 | 98.87 | 117.69 | 6.55× |
| 50,000 | ForkLift | 1,497.93 | 1,420.53 | 1,463.75 | 94.18× |
| 50,000 | Marta | 32.88 | 29.75 | 35.96 | 1.97× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 17.47 | 22.61 | 32.91 | — |
| 1,000 | Finder | 25.17 | 28.44 | 36.47 | 1.26× |
| 10,000 | Rove | 24.34 | 22.71 | 39.15 | — |
| 10,000 | Finder | 50.30 | 49.53 | 57.28 | 2.18× |
| 50,000 | Rove | 30.59 | 22.53 | 32.51 | — |
| 50,000 | Finder | 805.57 | 767.48 | 810.31 | 34.06× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 55.35 | 10.34 | 7.31 |
| 10,000 | 60.41 | 3.78 | 21.54 |
| 50,000 | 110.83 | 4.37 | 6.09 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 25.00 | 20.93 | 28.78 |
| 1 | Finder | 26.48 | 28.79 | 36.49 |
| 2 | Finder | 28.46 | 24.27 | 41.18 |
| 2 | Rove | 32.31 | 23.52 | 32.57 |

### Open a window and verify the first filename

Medians in milliseconds for the same 14-file folder. Each build starts once in a newly signed test copy,
then starts ten new processes. The two builds alternate order. Disk caches are left intact.
Reopenings use two separate processes and verify the file count and first filename after each change.

| Action | Build | Runs | Window (ms) | Files ready (ms) |
| --- | ---: | ---: | ---: | ---: |
| First process | 26 | 1 | 899.64 | 1034.83 |
| First process | 27 | 1 | 918.09 | 1035.84 |
| Subsequent processes | 26 | 10 | 419.60 | 519.36 |
| Subsequent processes | 27 | 10 | 430.06 | 531.80 |
| Reopen without an addition | 27 | 6 | 55.80 | 58.93 |
| Reopen after adding a file | 27 | 6 | 62.27 | 68.28 |

### Open a folder shortly after selecting it

Each sample opens the 50,000-file folder once in a new Rove process with the inspector enabled.
The actual interval includes the foreground window check. Open time starts at the Open shortcut.
Both times are medians in milliseconds. These runs are separate from the Finder comparison.

| Requested pause (ms) | Build | Runs | Selection to open (ms) | Open to visible rows (ms) |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 26 | 8 | 15.69 | 210.22 |
| 0 | 27 | 8 | 15.83 | 179.65 |
| 50 | 26 | 8 | 85.04 | 136.30 |
| 50 | 27 | 8 | 86.93 | 108.98 |
| 100 | 26 | 8 | 120.02 | 130.41 |
| 100 | 27 | 8 | 118.29 | 81.12 |
| 250 | 26 | 8 | 275.68 | 32.96 |
| 250 | 27 | 8 | 274.41 | 36.78 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 119.56, 66.63, 92.93, 78.57, 82.82, 73.57 | 66 | 28.45 | 42.58 |

### Quick Open and fzf on 50,000 names

Both pickers were open. Times run from the final key to a stable, verified selection in ms.
Each session has 20 repeats per app. [Method, limits and raw samples](QUICK_OPEN.md)

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 14.20 | 22.08 | 29.45 |
| 1 | fzf | 27.89 | 23.70 | 31.12 |
| 2 | fzf | 30.78 | 23.47 | 34.43 |
| 2 | Rove | 19.71 | 23.87 | 33.32 |

Mean in-memory query times in ms. Rove counts all matches and returns the best 200.
fzf uses its own ranking and benchmark mode. These timings exclude the UI.

| Query | Matches | Rove | fzf |
| :--- | ---: | ---: | ---: |
| `ledger-40137` | 1 | 0.03562 | 0.66 |
| `ldgr40137` | 1 | 0.03522 | 0.51 |
| `ldgr` | 50,000 | 1.02694 | 2.33 |
| `ldg nr` | 6,252 | 1.31272 | 2.49 |
| `^ledger-4 !inbox` | 8,749 | 0.60636 | 1.25 |
| `nrt .txt$` | 2,084 | 0.31451 | 1.02 |

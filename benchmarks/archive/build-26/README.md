# Rove 0.1.0 beta · Build 26

[Interactive chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.26/Rove-0.1.0-beta-26-Benchmarks.html) · [Navigation samples](navigation.csv) · [Filename lookup](selection.csv) · [Extra sessions](recheck.csv) · [Preloading off](without-preload.csv) · [Build fingerprint](build.json)

The [build 26 release](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.26) and Finder 27.2 ran on 30 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The [method](../../README.md) covers the test files, window sizes, timing and selection checks. We also ran [ForkLift 4.7.9](https://binarynights.com/versionhistory) and [Marta 0.8.2](https://marta.sh/download/) on the same folders. The disk cache remained warm.

## Folder navigation and selection

Rove beat Finder in **26 of 27** main comparisons and reached **3× in 21**. All three 50,000-file lookup measures cleared 3×. The median was 23.07 ms for Rove and 782.87 ms for Finder. At 1,000 files, the repeat p95 took 35.48 ms in Rove and 34.28 ms in Finder. Rove showed the new selection sooner in 13 of 20 repeat pairs at 1,000 files, 19 of 20 at 10,000 files and 20 of 20 at 50,000 files. Each app ran separately.

Rove reached the 3× target on all 18 navigation measures. The inspector can prepare a selected folder. With preloading disabled, opening the 50,000-file folder for the first time took 115.63 ms versus Finder’s 315.36 ms. That control is a separate, single observation.

In two more 1,000-file sessions, Rove won four of six measures. Finder won the first lookup of the first session by 10.537 ms and the p95 of the second by 0.282 ms. Rove showed the new selection first in 14 of 20 and 11 of 20 repeat pairs respectively. The measurements at this size vary from run to run.

Rove led on all 18 navigation measures against both ForkLift and Marta. It reached 3× on all 18 against ForkLift and nine against Marta. These are folder opens and returns. In the 50,000-file folder, repeat opens took 12.60 ms in Rove, 292.76 ms in Finder, 2,201.92 ms in ForkLift and 10,688.49 ms in Marta at the median. The measurement includes the time to display a settled list. We did not compare the other two apps’ search modes.

All 19 Finder and Rove sessions completed without interruptions. Four Marta setup attempts stopped at a nonmodal donation window before any timing. We closed that notice using its standard window close button before starting the three Marta sessions. All six sessions with the other file managers completed, and we kept every timed sample.

## Starting, reopening and typing

The [startup samples](startup.csv) include two newly signed test copies. The first launch for build 26 took 1.13 s, compared with 1.09 s in build 24. Across the next ten starts per build, the verified file list arrived in 548 ms for build 26 compared with 660 ms for build 24. Reopening the window in a running process took 59 ms across [12 returns](reopen.csv), including six with a new file. These are medians after the first launch. Each run checked the folder name, first file and exact row count through Accessibility.

For [⌘K](palette.csv), the median time through the first visible frame was 72.68 ms on the first press and 28.43 ms on repeats. The matched build 24 run took 71.77 ms and 30.42 ms. The repeat p95 in build 26 was 47.85 ms, compared with 42.87 ms in build 24. [All 144 presses](palette-paired.csv) include time from the supplied event timestamp through handling, field focus, the next main queue callback and the first visible frame. The first three measurements use the app clock. The fourth comes from the test window’s capture.

[Quick Open and fzf](QUICK_OPEN.md) compared fuzzy search in a loaded picker on 50,000 filenames. Rove’s in-memory matcher led in six queries. Time from the last keystroke through the visible selection was essentially tied at 23.22 ms in Rove and 23.18 ms in Ghostty with fzf.

## Reproduce the tables

Run `python3 -B benchmarks/report.py --results benchmarks/archive/build-26` from the project root. Add `--check-finder` to see the cases that missed the target of beating Finder on every measure. It returns a nonzero exit status for a tie or a loss. The interactive download uses the same samples with the build number, hardware and source links in the header.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 5.32× | 9.50× | 8.16× |
| Open folder | 10,000 | 5.05× | 12.74× | 8.56× |
| Open folder | 50,000 | 7.38× | 23.24× | 15.80× |
| Go to parent | 1,000 | 5.51× | 6.36× | 5.23× |
| Go to parent | 10,000 | 5.13× | 4.99× | 4.71× |
| Go to parent | 50,000 | 6.95× | 6.26× | 4.25× |
| Find by name | 1,000 | 1.33× | 1.16× | 0.97× |
| Find by name | 10,000 | 1.37× | 2.03× | 1.79× |
| Find by name | 50,000 | 35.52× | 33.94× | 19.47× |

Rove was faster in **26 of 27** comparisons and reached 3× in **21 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 32.32 | 15.93 | 21.72 | — |
| 1,000 | Finder | 171.84 | 151.34 | 177.21 | 9.50× |
| 1,000 | ForkLift | 245.09 | 145.86 | 163.42 | 9.16× |
| 1,000 | Marta | 258.08 | 220.14 | 234.75 | 13.82× |
| 10,000 | Rove | 34.76 | 14.19 | 22.62 | — |
| 10,000 | Finder | 175.65 | 180.81 | 193.76 | 12.74× |
| 10,000 | ForkLift | 771.14 | 436.27 | 456.37 | 30.74× |
| 10,000 | Marta | 1,899.53 | 1,854.83 | 1,904.19 | 130.70× |
| 50,000 | Rove | 42.73 | 12.60 | 23.07 | — |
| 50,000 | Finder | 315.36 | 292.76 | 364.50 | 23.24× |
| 50,000 | ForkLift | 4,080.21 | 2,201.92 | 2,247.49 | 174.78× |
| 50,000 | Marta | 10,781.53 | 10,688.49 | 10,778.62 | 848.39× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 17.97 | 14.62 | 22.21 | — |
| 1,000 | Finder | 98.95 | 92.94 | 116.14 | 6.36× |
| 1,000 | ForkLift | 86.00 | 88.12 | 103.15 | 6.03× |
| 1,000 | Marta | 36.46 | 28.45 | 35.64 | 1.95× |
| 10,000 | Rove | 17.75 | 18.29 | 24.03 | — |
| 10,000 | Finder | 91.00 | 91.25 | 113.26 | 4.99× |
| 10,000 | ForkLift | 268.31 | 261.89 | 289.42 | 14.32× |
| 10,000 | Marta | 31.98 | 24.62 | 33.83 | 1.35× |
| 50,000 | Rove | 12.98 | 15.69 | 25.15 | — |
| 50,000 | Finder | 90.30 | 98.22 | 106.83 | 6.26× |
| 50,000 | ForkLift | 1,449.34 | 1,393.48 | 1,446.47 | 88.80× |
| 50,000 | Marta | 26.93 | 29.61 | 37.47 | 1.89× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 21.82 | 23.15 | 35.48 | — |
| 1,000 | Finder | 29.12 | 26.87 | 34.28 | 1.16× |
| 10,000 | Rove | 39.21 | 23.60 | 32.44 | — |
| 10,000 | Finder | 53.84 | 47.86 | 58.20 | 2.03× |
| 50,000 | Rove | 22.54 | 23.07 | 41.63 | — |
| 50,000 | Finder | 800.71 | 782.87 | 810.51 | 33.94× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 75.86 | 15.82 | 24.82 |
| 10,000 | 76.77 | 11.38 | 22.99 |
| 50,000 | 115.63 | 23.86 | 10.76 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 30.27 | 18.21 | 29.71 |
| 1 | Finder | 19.73 | 25.34 | 35.96 |
| 2 | Finder | 28.59 | 24.05 | 29.34 |
| 2 | Rove | 28.18 | 22.63 | 29.62 |

### Open a window and verify the first filename

Medians in milliseconds for the same 14-file folder. Each build starts once in a newly signed test copy,
then starts ten new processes. The two builds alternate order. Disk caches are left intact.
Reopenings use two separate processes and verify the file count and first filename after each change.

| Action | Build | Runs | Window (ms) | Files ready (ms) |
| --- | ---: | ---: | ---: | ---: |
| First process | 24 | 1 | 885.74 | 1090.76 |
| First process | 26 | 1 | 1005.73 | 1133.03 |
| Subsequent processes | 24 | 10 | 478.47 | 659.58 |
| Subsequent processes | 26 | 10 | 457.12 | 548.24 |
| Reopen without an addition | 26 | 6 | 52.66 | 53.77 |
| Reopen after adding a file | 26 | 6 | 56.88 | 65.08 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 82.46, 64.49, 65.61, 66.54, 78.81, 111.44 | 66 | 28.43 | 47.85 |

### Quick Open and fzf on 50,000 names

Both pickers were open. Times run from the final key to a stable, verified selection in ms.
Each session has 20 repeats per app. [Method, limits and raw samples](QUICK_OPEN.md)

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 17.81 | 22.63 | 34.18 |
| 1 | fzf | 18.27 | 21.05 | 35.56 |
| 2 | fzf | 23.00 | 24.51 | 33.12 |
| 2 | Rove | 15.45 | 23.72 | 38.70 |

Mean in-memory query times in ms. Rove counts all matches and returns the best 200.
fzf uses its own ranking and benchmark mode. These timings exclude the UI.

| Query | Matches | Rove | fzf |
| :--- | ---: | ---: | ---: |
| `ledger-40137` | 1 | 0.03804 | 0.63 |
| `ldgr40137` | 1 | 0.03748 | 0.51 |
| `ldgr` | 50,000 | 1.03456 | 2.44 |
| `ldg nr` | 6,252 | 1.31836 | 2.45 |
| `^ledger-4 !inbox` | 8,749 | 0.61981 | 1.37 |
| `nrt .txt$` | 2,084 | 0.32780 | 0.92 |

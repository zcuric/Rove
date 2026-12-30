# Rove 0.1.0 beta · Build 29

[Interactive chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.29/Rove-0.1.0-beta-29-Benchmarks.html) · [Navigation samples](navigation.csv) · [Return frames](returns.csv) · [Filename lookup](selection.csv) · [Extra sessions](recheck.csv) · [Preloading off](without-preload.csv) · [Build fingerprint](build.json)

The [build 29 release](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.29) and Finder 27.2 ran on 30 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The [method](../../README.md) covers the test files, window sizes, timing and selection checks. We also ran [ForkLift 4.7.9](https://binarynights.com/versionhistory) and [Marta 0.8.2](https://marta.sh/download/) on the same fixtures.

## Folder navigation and selection

Build 29 was faster than Finder in **26 of 27 main comparisons** on this Mac. Rove reached **3× in 21**, including 18 of 18 measurements for opening folders and returning to their parents with the inspector enabled. The smallest ratio of Finder time to Rove time across the 18 navigation comparisons was 4.31×. With preloading disabled, opening the 50,000-file folder for the first time took **124.024 ms** in a separate run. Finder’s first open took 325.700 ms. Those are single samples.

On [all 261 returns](returns.csv) across the four apps and the control, the timer waited for the child filenames to clear and the parent folder’s name to reappear. Both events landed in the same captured frame on 253 returns. The name came later on 8 returns and earlier on 0. Earlier Rove benchmarks timed the child rows clearing and checked the parent separately.

Rove filters and ranks the current folder. Finder uses type-to-select. We verified all 63 lookup prefixes against the Rove matcher before timing to ensure that the final key changes the top filename. We timed the last character of a unique prefix through the first stable frame showing the selected file. At 1,000 files, the median lookup took 19.55 ms for Rove and 28.20 ms for Finder. At 50,000 it took 19.67 ms and 766.15 ms respectively. Rove showed the new selection sooner in 12 of 20 repeat pairs at 1,000 files, 18 of 20 at 10,000 files and 20 of 20 at 50,000 files. Each app ran separately.

The 1,000-file p95 lookup took 42.367 ms for Rove and 38.041 ms for Finder.

In the [two extra sessions](recheck.csv), Rove won 5 of 6 comparisons. With Rove first, the repeat medians were 23.85 ms for Rove and 26.31 ms for Finder. Rove led in 12 of 20 repeat pairs. With Finder first, the repeat medians were 24.69 ms for Rove and 32.49 ms for Finder. Rove led in 15 of 20 repeat pairs. The strict Finder check returned a nonzero exit status.

In session 2, the initial lookup took 25.180 ms for Rove and 19.376 ms for Finder.

Rove led on 18 of 18 navigation measures against ForkLift and 18 of 18 against Marta. Rove reached 3× on 18 against ForkLift and 9 against Marta. We compared opening folders and going back in their active panes. The filename lookup comparison covers Rove and Finder only.

All 19 Rove and Finder sessions for build 29 finished on the first attempt. The strict check failed on two timings. The [earlier run with build 28](earlier) is separate. Its extra session stopped when a filename was already selected before the timed key arrived. We changed the targets in both apps and reran the entire comparison with build 29.

## Opening a folder immediately

The [short-interval test](rapid-entry.csv) used 64 new Rove processes across two builds and four requested pauses. With no requested pause, the median interval from selecting the folder to pressing Open was 11.41 ms in build 29. From Open to visible files took 164.49 ms in build 29 and 163.53 ms in build 27. With a 50 ms pause, the files appeared 103.12 ms after Open in build 29 and 104.01 ms after Open in build 27. The complete table gives the actual intervals. The disk cache stayed warm. With a 100 ms requested pause, build 29 took 71.84 ms after Open and build 27 took 62.95 ms. With 250 ms, the respective times were 34.97 ms and 37.52 ms. Each cell has eight measurements. Both builds could prepare the folder between selection and opening. Other changes between builds also affect these times.

## Starting, reopening and typing

For each [newly signed test copy](startup.csv), the first launch took 1.06 s in build 29 and 1.28 s in build 27. Across ten more starts per build, the verified file list arrived in 561 ms for build 29 and 536 ms for build 27 at the median. Timing ends when Accessibility returns the expected folder name, file count and first filename. The helper also checks every filename after timing.

With 48 folders and the last tab selected, the median time to the file list was **601 ms** for [horizontal tabs](tabs.csv) and **579 ms** for [vertical tabs](vertical.csv). Build 27 took 619 ms and 608 ms respectively. Each median covers ten new processes after the first launch. After timing, the helper checks that the selected tab is visible and receives a hit at its center. We checked the neighboring tab and both close buttons in a separate run.

Reopening the last window in a running process took **70 ms** at the median across [12 returns](reopen.csv). Six returns involved a file added while the window was closed. The median was 70 ms with an unchanged folder and 69 ms after an addition.

The [⌘K test](palette-paired.csv) has six new processes of each build. In build 29, the event reached the shortcut handler after 11.795 ms on the first press after the window settled and 0.400 ms on repeats at the median. Handling the shortcut, focusing the field and requesting the first draw took a further 4.960 ms and 2.080 ms respectively. The first stable frame appeared after 70.160 ms and 26.965 ms. The corresponding visible times in build 27 were 66.245 ms and 28.475 ms. The repeat p95 was 44.50 ms in build 29 and 44.38 ms in build 27.

[Quick Open and fzf](QUICK_OPEN.md) used the same 50,000 filenames in memory. Rove took **23.61 ms** from the final key to the selected filename. fzf in Ghostty took **21.51 ms**. Both figures are medians across 40 repeats per app.

After [five moves and five undos](committed-moves.csv), the folder cache updated both totals in a median of 1.10 ms when it heard directly from Rove’s file operations. A parallel cache waiting for macOS file events took 112.05 ms. The [test](../../FOLDER_SIZES.md) stops when both cached totals are correct, before the next screen refresh.

## Memory in background tabs

In a [separate, isolated model test](../../INACTIVE_TABS.md), 18 tabs each visited a folder of 10,000 files. Triggering the cleanup handler reduced [retained rows](background-tabs.csv) from 180,000 to 10,000. The test process used 41.9 MiB less memory after 950 ms. [Reloading a tab](restore-times.csv) took 17.8 ms at the median. All 17 tabs restored the selected filename. This measures a test process with no window.

## Reproduce the tables

Run `python3 -B benchmarks/report.py --results benchmarks/archive/build-29` from the repository root. Add `--check-finder` to check every main and additional measurement against Finder. It exits with an error on any tie or loss. Run `python3 -B benchmarks/release_chart.py 29 --html .build/Comparison/build-29.html` to reproduce the complete offline chart.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 4.31× | 10.18× | 7.90× |
| Open folder | 10,000 | 4.51× | 13.05× | 8.03× |
| Open folder | 50,000 | 8.18× | 19.39× | 14.92× |
| Go to parent | 1,000 | 6.86× | 7.09× | 4.83× |
| Go to parent | 10,000 | 5.31× | 6.67× | 6.51× |
| Go to parent | 50,000 | 6.89× | 6.04× | 4.72× |
| Find by name | 1,000 | 1.11× | 1.44× | 0.90× |
| Find by name | 10,000 | 2.18× | 1.77× | 1.49× |
| Find by name | 50,000 | 64.21× | 38.94× | 27.13× |

Rove was faster in **26 of 27** comparisons and reached 3× in **21 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 40.47 | 15.42 | 22.64 | — |
| 1,000 | Finder | 174.29 | 156.95 | 178.85 | 10.18× |
| 1,000 | ForkLift | 230.68 | 143.57 | 157.27 | 9.31× |
| 1,000 | Marta | 270.97 | 216.73 | 228.29 | 14.05× |
| 10,000 | Rove | 42.13 | 13.57 | 24.95 | — |
| 10,000 | Finder | 189.87 | 177.18 | 200.28 | 13.05× |
| 10,000 | ForkLift | 872.13 | 437.84 | 454.78 | 32.26× |
| 10,000 | Marta | 1,884.71 | 1,835.70 | 1,884.99 | 135.24× |
| 50,000 | Rove | 39.82 | 15.19 | 24.53 | — |
| 50,000 | Finder | 325.70 | 294.39 | 366.12 | 19.39× |
| 50,000 | ForkLift | 3,777.16 | 2,177.54 | 2,213.34 | 143.40× |
| 50,000 | Marta | 10,832.41 | 10,676.41 | 10,714.92 | 703.07× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 14.11 | 13.66 | 24.26 | — |
| 1,000 | Finder | 96.87 | 96.92 | 117.09 | 7.09× |
| 1,000 | ForkLift | 89.21 | 88.16 | 102.84 | 6.45× |
| 1,000 | Marta | 34.84 | 24.74 | 33.33 | 1.81× |
| 10,000 | Rove | 19.28 | 14.15 | 18.56 | — |
| 10,000 | Finder | 102.34 | 94.34 | 120.84 | 6.67× |
| 10,000 | ForkLift | 323.10 | 257.10 | 278.07 | 18.17× |
| 10,000 | Marta | 26.99 | 26.41 | 39.05 | 1.87× |
| 50,000 | Rove | 13.78 | 16.18 | 24.97 | — |
| 50,000 | Finder | 95.01 | 97.83 | 117.80 | 6.04× |
| 50,000 | ForkLift | 1,518.37 | 1,389.80 | 1,461.39 | 85.87× |
| 50,000 | Marta | 31.28 | 30.76 | 38.52 | 1.90× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 24.73 | 19.55 | 42.37 | — |
| 1,000 | Finder | 27.44 | 28.20 | 38.04 | 1.44× |
| 10,000 | Rove | 26.56 | 26.92 | 39.37 | — |
| 10,000 | Finder | 57.81 | 47.52 | 58.55 | 1.77× |
| 50,000 | Rove | 13.50 | 19.67 | 29.83 | — |
| 50,000 | Finder | 867.11 | 766.15 | 809.33 | 38.94× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 53.91 | 16.44 | 5.06 |
| 10,000 | 58.77 | 9.46 | 10.75 |
| 50,000 | 124.02 | 25.79 | 10.99 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 22.01 | 23.85 | 33.30 |
| 1 | Finder | 24.34 | 26.31 | 44.24 |
| 2 | Finder | 19.38 | 32.49 | 44.90 |
| 2 | Rove | 25.18 | 24.69 | 29.17 |

### Open a window and verify the first filename

Medians in milliseconds for the same 14-file folder. Each build starts once in a newly signed test copy,
then starts ten new processes. The two builds alternate order. Disk caches are left intact.
Reopenings use two separate processes and verify the file count and first filename after each change.

The 48-tab sessions restore the final folder. The tab hit test runs after timing.

| Action | Build | Runs | Window (ms) | Files ready (ms) |
| --- | ---: | ---: | ---: | ---: |
| First process | 27 | 1 | 1176.20 | 1279.46 |
| First process | 29 | 1 | 934.72 | 1064.00 |
| Subsequent processes | 27 | 10 | 438.85 | 536.33 |
| Subsequent processes | 29 | 10 | 468.25 | 561.16 |
| Reopen without an addition | 29 | 6 | 68.52 | 69.73 |
| Reopen after adding a file | 29 | 6 | 62.39 | 68.89 |
| 48 horizontal tabs · first | 27 | 1 | 1842.66 | 1956.80 |
| 48 horizontal tabs · first | 29 | 1 | 945.33 | 1077.55 |
| 48 horizontal tabs · repeats | 27 | 10 | 514.89 | 618.77 |
| 48 horizontal tabs · repeats | 29 | 10 | 496.77 | 600.85 |
| 48 vertical tabs · first | 27 | 1 | 911.21 | 1039.97 |
| 48 vertical tabs · first | 29 | 1 | 932.05 | 1056.24 |
| 48 vertical tabs · repeats | 27 | 10 | 489.94 | 607.64 |
| 48 vertical tabs · repeats | 29 | 10 | 472.67 | 579.00 |

### Open a folder shortly after selecting it

Each sample opens the 50,000-file folder once in a new Rove process with the inspector enabled.
The actual interval includes the foreground window check. Open time starts at the Open shortcut.
Both times are medians in milliseconds. These runs are separate from the Finder comparison.

| Requested pause (ms) | Build | Runs | Selection to open (ms) | Open to visible rows (ms) |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 27 | 8 | 15.54 | 163.53 |
| 0 | 29 | 8 | 11.41 | 164.49 |
| 50 | 27 | 8 | 81.46 | 104.01 |
| 50 | 29 | 8 | 83.15 | 103.12 |
| 100 | 27 | 8 | 118.58 | 62.95 |
| 100 | 29 | 8 | 119.06 | 71.84 |
| 250 | 27 | 8 | 270.98 | 37.52 |
| 250 | 29 | 8 | 275.57 | 34.97 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 81.90, 61.33, 89.91, 65.90, 74.42, 65.76 | 66 | 26.96 | 44.50 |

### Quick Open and fzf on 50,000 names

Both pickers were open. Times run from the final key to a stable, verified selection in ms.
Each session has 20 repeats per app. [Method, limits and raw samples](QUICK_OPEN.md)

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 27.18 | 24.61 | 34.16 |
| 1 | fzf | 31.07 | 21.42 | 30.07 |
| 2 | fzf | 29.12 | 21.60 | 28.44 |
| 2 | Rove | 16.49 | 21.66 | 31.38 |

Mean in-memory query times in ms. Rove counts all matches and returns the best 200.
fzf uses its own ranking and benchmark mode. These timings exclude the UI.

| Query | Matches | Rove | fzf |
| :--- | ---: | ---: | ---: |
| `ledger-40137` | 1 | 0.03804 | 0.78 |
| `ldgr40137` | 1 | 0.03754 | 0.47 |
| `ldgr` | 50,000 | 1.01571 | 2.56 |
| `ldg nr` | 6,252 | 1.29536 | 2.65 |
| `^ledger-4 !inbox` | 8,749 | 0.62798 | 1.36 |
| `nrt .txt$` | 2,084 | 0.32782 | 0.98 |

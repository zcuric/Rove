# Rove 0.1.0 beta · Build 30

[Interactive chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.30/Rove-0.1.0-beta-30-Benchmarks.html) · [Navigation samples](navigation.csv) · [Return frames](returns.csv) · [Filename lookup](selection.csv) · [Extra sessions](recheck.csv) · [Preloading off](without-preload.csv) · [Build fingerprint](build.json)

The [build 30 release](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.30) and Finder 27.2 ran on 30 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The [method](../../README.md) covers the test files, window sizes, timing and selection checks. We also ran [ForkLift 4.7.9](https://binarynights.com/versionhistory) and [Marta 0.8.2](https://marta.sh/download/) on the same fixtures.

## Folder navigation and selection

Build 30 was faster than Finder in **26 of 27 main comparisons** on this Mac. Rove reached **at least 3× in 20**, including 17 of 18 measurements for opening folders and returning to their parents with the inspector enabled. The smallest ratio of Finder time to Rove time across the 18 navigation comparisons was 2.63×. With preloading disabled, opening the 50,000-file folder for the first time took **94.772 ms** in a separate run. Finder’s first open took 299.610 ms. Those are single samples.

On [all 261 returns](returns.csv) across the four apps and the control, the timer waited for the child filenames to clear and the parent folder’s name to reappear. Both events landed in the same captured frame on 257 returns. The name came later on 4 returns and earlier on 0. Rove benchmarks before build 29 timed the child rows clearing and checked the parent separately.

Rove filters and ranks the current folder. Finder uses type-to-select. We verified all 63 lookup prefixes against the Rove matcher before timing to ensure that the final key changes the top filename. We timed the last character of a unique prefix through the first stable frame showing the selected file. At 1,000 files, the median lookup took 25.14 ms for Rove and 29.31 ms for Finder. At 50,000 it took 46.64 ms and 770.52 ms respectively. Rove showed the new selection sooner in 14 of 20 repeat pairs at 1,000 files, 18 of 20 at 10,000 files and 20 of 20 at 50,000 files. Each app ran separately.

The 10,000-file initial lookup took 64.416 ms for Rove and 51.258 ms for Finder.

In the [two extra sessions](recheck.csv), Rove won 5 of 6 comparisons. With Rove first, the repeat medians were 17.67 ms for Rove and 24.52 ms for Finder. Rove led in 15 of 20 repeat pairs. With Finder first, the repeat medians were 18.68 ms for Rove and 27.30 ms for Finder. Rove led in 17 of 20 repeat pairs. The strict Finder check returned a nonzero exit status.

In session 1, the initial lookup took 41.076 ms for Rove and 23.496 ms for Finder.

Rove led on 18 of 18 navigation measures against ForkLift and 18 of 18 against Marta. Rove reached 3× on 18 against ForkLift and 9 against Marta. We compared opening folders and going back in their active panes. The filename lookup comparison covers Rove and Finder only.

Window verification stopped three incomplete Finder lookup sessions at 10,000 files after 9, 4 and 9 observations and two sessions at 50,000 after 17 observations each. The driver requires a complete 21-observation session. It kept the previously completed sessions and restarted each incomplete session from its first query. No incomplete session contributes to these statistics.

The 1× display exposed a calibration issue before the ForkLift and Marta comparisons. The capture used to locate the generated folder label requested a 2× image. The label check failed in Marta and the region failed the return check in ForkLift. Neither attempt produced a complete timing pair. In the four-app comparison, only ForkLift and Marta used the [one-line patch](parent-label.patch) for that still image. It fills the requested image size before text recognition. The timed stream, target region in points, input sequence and scoring code are unchanged. To reproduce these two runs, check out the [tag](https://github.com/zcuric/Rove/tree/v0.1.0-beta.30), apply the patch from the repository root and verify the [source checksum](parent-label.sha256). The original hashes in `build.json` cover the Finder and Rove runs.

The first 48-tab vertical startup session stopped when the selected tab was no longer visible to the driver after nine successful observations. It was discarded in full and repeated from trial one. No timings from the interrupted run are included.

In the separate short-interval test of builds 29 and 30, the initial 1× attempt stopped before collecting a sample. Both builds then used the same parent-label patch as the alternative file managers. The window check stopped trial 15. The driver retained completed rows, checked their order and repeated each interrupted trial from the start.

## Opening a folder immediately

The [short-interval test](rapid-entry.csv) used 64 new Rove processes across two builds and four requested pauses. With no requested pause, the median interval from selecting the folder to pressing Open was 14.37 ms in build 30. From Open to visible files took 283.46 ms in build 30 and 259.48 ms in build 29. With a 50 ms pause, the files appeared 240.37 ms after Open in build 30 and 239.95 ms after Open in build 29. The complete table gives the actual intervals. The disk cache stayed warm. With a 100 ms requested pause, build 30 took 178.14 ms after Open and build 29 took 193.71 ms. With 250 ms, the respective times were 30.62 ms and 33.19 ms. Each cell has eight measurements. Both builds could prepare the folder between selection and opening. Other changes between builds also affect these times.

## Starting, reopening and typing

For each [newly signed test copy](startup.csv), the first launch took 0.98 s in build 30 and 1.01 s in build 29. Across ten more starts per build, the verified file list arrived in 564 ms for build 30 and 539 ms for build 29 at the median. Timing ends when Accessibility returns the expected folder name, file count and first filename. The helper also checks every filename after timing.

With 48 folders and the last tab selected, the median time to the file list was **619 ms** for [horizontal tabs](tabs.csv) and **637 ms** for [vertical tabs](vertical.csv). Build 29 took 594 ms and 610 ms respectively. Each median covers ten new processes after the first launch. After timing, the helper checks that the selected tab is visible and receives a hit at its center. Separate checks on build 29 covered neighboring tabs and both close buttons.

Reopening the last window in a running process took **71 ms** at the median across [12 returns](reopen.csv). Six returns involved a file added while the window was closed. The median was 71 ms with an unchanged folder and 75 ms after an addition.

The [⌘K test](palette-paired.csv) has six new processes of each build. In build 30, the event reached the shortcut handler after 10.020 ms on the first press after the window settled and 0.430 ms on repeats at the median. Handling the shortcut, focusing the field and requesting the first draw took a further 4.945 ms and 2.095 ms respectively. The first frame showing the palette appeared after 65.270 ms and 24.465 ms. The corresponding visible times in build 29 were 88.265 ms and 22.235 ms. The repeat p95 was 38.27 ms in build 30 and 35.00 ms in build 29.

[Quick Open and fzf](QUICK_OPEN.md) used the same 50,000 filenames. Rove took **19.71 ms** from the final key to the selected filename. fzf in Ghostty took **21.05 ms**. Both figures are medians across 40 repeats per app.

After [five moves and five undos](committed-moves.csv), the folder cache updated both totals in a median of 0.98 ms when it heard directly from Rove’s file operations. A parallel cache waiting for macOS file events took 103.63 ms. The [test](../../FOLDER_SIZES.md) stops when both cached totals are correct, before the next screen refresh.

## Memory in background tabs

In a [separate, isolated model test](../../INACTIVE_TABS.md), 18 tabs each visited a folder of 10,000 files. Triggering the cleanup handler reduced [retained rows](background-tabs.csv) from 180,000 to 10,000. The test process used 41.5 MiB less memory after 950 ms. [Reloading a tab](restore-times.csv) took 30.4 ms at the median. All 17 tabs restored the selected filename. This measures a test process with no window.

## Transfer safety

In build 29 a transfer could finish after you selected a different file in the other pane. The refresh could then replace your selection with the incoming file. Pressing F6 could move that file back.

The [transfer check](../../../script/verify_transfer.swift) confirmed this in build 29 and verified the fix in build 30. After a move into a 15,002-item folder, macOS confirmed the new selection while the old destination row count was still visible. The test read the highlighted filename twice after the refresh, pressed F6 without changing the selection, and verified the name and contents of both files.

| Executable | Split | Highlight after refresh | File moved back |
| --- | --- | --- | --- |
| Build 29, Apple silicon | Side by side | 02 Payload.txt | 02 Payload.txt |
| Build 30, Apple silicon | Side by side | 01 Candidate.txt | 01 Candidate.txt |
| Build 30, Intel under Rosetta | Stacked | 01 Candidate.txt | 01 Candidate.txt |

For the Rosetta test we increased the destination to 60,002 items with varied filenames, giving macOS more time to confirm the selection. Attempts that finished before macOS could verify the overlap were inconclusive. The [automated selection tests](../../../Tests/RoveAppTests/SelectionContinuityTests.swift) cover both timing orders and stale highlights without relying on scan speed.

## Verification on macOS 27.2.1

- The final optimized suite passed 311 Swift tests and 30 checks of the benchmark tools.
- On both Apple silicon and Rosetta, the [live checks](../../../script/verify_folder_opening.swift) covered opening folders, both split layouts, hidden rows, adjacent columns, previews in all four views, two window reopens, F5 and F6, and inspector totals. We verified the default folder handler after each run.
- In an additional search test, we selected file 141 of 150 and filtered it out. After Escape, Space had to show a line unique to that file. We repeated this with an empty search. An early Rosetta run timed out at the restore check. The next run and four further launches across both architectures passed all eight checks each.
- The Intel tests used Rosetta on an M3 Pro. We did not test a physical Intel Mac.

## Reproduce the tables

Run `python3 -B benchmarks/report.py --results benchmarks/archive/build-30` from the repository root. Add `--check-finder` to check every main and additional measurement against Finder. It exits with an error on any tie or loss. Run `python3 -B benchmarks/release_chart.py 30 --html .build/Comparison/build-30.html` to reproduce the complete offline chart.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 2.63× | 8.18× | 7.60× |
| Open folder | 10,000 | 4.32× | 12.26× | 8.14× |
| Open folder | 50,000 | 8.20× | 19.27× | 16.42× |
| Go to parent | 1,000 | 5.37× | 6.79× | 5.31× |
| Go to parent | 10,000 | 5.71× | 4.93× | 4.90× |
| Go to parent | 50,000 | 4.05× | 7.08× | 4.96× |
| Find by name | 1,000 | 1.02× | 1.17× | 1.12× |
| Find by name | 10,000 | 0.80× | 1.22× | 1.34× |
| Find by name | 50,000 | 20.94× | 16.52× | 13.57× |

Rove was faster in **26 of 27** comparisons and reached 3× in **20 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 57.47 | 19.85 | 25.46 | — |
| 1,000 | Finder | 150.92 | 162.32 | 193.50 | 8.18× |
| 1,000 | ForkLift | 223.01 | 144.52 | 167.75 | 7.28× |
| 1,000 | Marta | 253.03 | 217.27 | 242.48 | 10.95× |
| 10,000 | Rove | 40.63 | 14.65 | 25.04 | — |
| 10,000 | Finder | 175.50 | 179.61 | 203.84 | 12.26× |
| 10,000 | ForkLift | 830.62 | 423.96 | 465.47 | 28.95× |
| 10,000 | Marta | 1,930.79 | 1,838.47 | 1,924.52 | 125.52× |
| 50,000 | Rove | 36.53 | 15.48 | 22.65 | — |
| 50,000 | Finder | 299.61 | 298.29 | 371.91 | 19.27× |
| 50,000 | ForkLift | 4,148.28 | 2,176.81 | 2,239.29 | 140.66× |
| 50,000 | Marta | 11,001.79 | 10,811.64 | 10,938.57 | 698.63× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 20.29 | 15.13 | 23.86 | — |
| 1,000 | Finder | 108.89 | 102.73 | 126.74 | 6.79× |
| 1,000 | ForkLift | 78.63 | 80.51 | 96.17 | 5.32× |
| 1,000 | Marta | 35.89 | 28.19 | 36.39 | 1.86× |
| 10,000 | Rove | 21.36 | 19.70 | 26.02 | — |
| 10,000 | Finder | 121.98 | 97.10 | 127.37 | 4.93× |
| 10,000 | ForkLift | 275.04 | 256.64 | 283.13 | 13.03× |
| 10,000 | Marta | 34.11 | 24.75 | 31.16 | 1.26× |
| 50,000 | Rove | 25.48 | 15.12 | 25.48 | — |
| 50,000 | Finder | 103.24 | 107.13 | 126.43 | 7.08× |
| 50,000 | ForkLift | 1,432.53 | 1,376.63 | 1,446.18 | 91.04× |
| 50,000 | Marta | 26.64 | 26.45 | 36.57 | 1.75× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 29.34 | 25.14 | 36.14 | — |
| 1,000 | Finder | 29.97 | 29.31 | 40.44 | 1.17× |
| 10,000 | Rove | 64.42 | 48.15 | 64.70 | — |
| 10,000 | Finder | 51.26 | 58.53 | 86.83 | 1.22× |
| 50,000 | Rove | 40.33 | 46.64 | 65.38 | — |
| 50,000 | Finder | 844.67 | 770.52 | 887.48 | 16.52× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 57.19 | 20.87 | 24.60 |
| 10,000 | 58.96 | 19.32 | 13.85 |
| 50,000 | 94.77 | 9.79 | 13.06 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 41.08 | 17.67 | 27.17 |
| 1 | Finder | 23.50 | 24.52 | 29.68 |
| 2 | Finder | 26.02 | 27.30 | 40.29 |
| 2 | Rove | 22.02 | 18.68 | 29.97 |

### Open a window and verify the first filename

Medians in milliseconds for the same 14-file folder. Each build starts once in a newly signed test copy,
then starts ten new processes. The two builds alternate order. Disk caches are left intact.
Reopenings use two separate processes and verify the file count and first filename after each change.

The 48-tab sessions restore the final folder. The tab hit test runs after timing.

| Action | Build | Runs | Window (ms) | Files ready (ms) |
| --- | ---: | ---: | ---: | ---: |
| First process | 29 | 1 | 837.24 | 1006.39 |
| First process | 30 | 1 | 810.12 | 978.85 |
| Subsequent processes | 29 | 10 | 435.32 | 538.76 |
| Subsequent processes | 30 | 10 | 444.24 | 564.45 |
| Reopen without an addition | 30 | 6 | 69.18 | 70.59 |
| Reopen after adding a file | 30 | 6 | 67.97 | 75.40 |
| 48 horizontal tabs · first | 29 | 1 | 831.94 | 968.09 |
| 48 horizontal tabs · first | 30 | 1 | 817.27 | 941.19 |
| 48 horizontal tabs · repeats | 29 | 10 | 483.52 | 594.20 |
| 48 horizontal tabs · repeats | 30 | 10 | 518.77 | 618.80 |
| 48 vertical tabs · first | 29 | 1 | 871.92 | 1004.94 |
| 48 vertical tabs · first | 30 | 1 | 934.29 | 1127.53 |
| 48 vertical tabs · repeats | 29 | 10 | 485.71 | 610.47 |
| 48 vertical tabs · repeats | 30 | 10 | 507.57 | 637.20 |

### Open a folder shortly after selecting it

Each sample opens the 50,000-file folder once in a new Rove process with the inspector enabled.
The actual interval includes the foreground window check. Open time starts at the Open shortcut.
Both times are medians in milliseconds. These runs are separate from the Finder comparison.

| Requested pause (ms) | Build | Runs | Selection to open (ms) | Open to visible rows (ms) |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 29 | 8 | 13.31 | 259.48 |
| 0 | 30 | 8 | 14.37 | 283.46 |
| 50 | 29 | 8 | 82.12 | 239.95 |
| 50 | 30 | 8 | 81.90 | 240.37 |
| 100 | 29 | 8 | 119.03 | 193.71 |
| 100 | 30 | 8 | 119.32 | 178.14 |
| 250 | 29 | 8 | 275.27 | 33.19 |
| 250 | 30 | 8 | 272.62 | 30.62 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 58.79, 65.62, 84.02, 64.92, 95.34, 61.67 | 66 | 24.47 | 38.27 |

### Quick Open and fzf on 50,000 names

Both pickers were open. Times run from the final key to a stable, verified selection in ms.
Each session has 20 repeats per app. [Method, limits and raw samples](QUICK_OPEN.md)

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 34.72 | 21.17 | 28.89 |
| 1 | fzf | 23.11 | 20.50 | 27.71 |
| 2 | fzf | 20.66 | 23.03 | 27.75 |
| 2 | Rove | 17.42 | 18.20 | 31.36 |

Mean in-memory query times in ms. Rove counts all matches and returns the best 200.
fzf uses its own ranking and benchmark mode. These timings exclude the UI.

| Query | Matches | Rove | fzf |
| :--- | ---: | ---: | ---: |
| `ledger-40137` | 1 | 0.03823 | 1.20 |
| `ldgr40137` | 1 | 0.03801 | 0.71 |
| `ldgr` | 50,000 | 1.07728 | 2.91 |
| `ldg nr` | 6,252 | 1.37964 | 3.20 |
| `^ledger-4 !inbox` | 8,749 | 0.70326 | 2.70 |
| `nrt .txt$` | 2,084 | 0.39681 | 1.92 |

# Rove 0.1.0 beta · Build 30

[Installer and checksums](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.30) · [Test instructions](../../README.md) · [Benchmark archive](https://github.com/zcuric/Rove/tree/main/benchmarks/archive/build-30) · [Build fingerprint](build.json)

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

## Local measurements

[Timings inside Rove](internal-timings.txt) exclude keyboard and screen latency. The [paired folder tests](committed-moves.csv) measured a median of 0.98 ms to correct both totals after Rove reported a move or undo and 103.63 ms waiting for file events alone. See the [method](../../FOLDER_SIZES.md).

In an [isolated memory test](../../INACTIVE_TABS.md), the process used 41.5 MiB less memory after [releasing inactive listings](background-tabs.csv). [Reopening those tabs](restore-times.csv) took 30.4 ms at the median across 17 returns. Each tab restored its selected file.

## On-screen comparisons

The [build 30 release](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.30) and Finder 27.2 ran on 30 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The [method](../../README.md) covers the test files, window sizes, timing and selection checks. We also ran [ForkLift 4.7.9](https://binarynights.com/versionhistory) and [Marta 0.8.2](https://marta.sh/download/) on the same fixtures.

[Open and go back](navigation.csv) · [Return checks](returns.csv) · [Type a filename](selection.csv) · [Additional lookups](recheck.csv) · [Without preloading](without-preload.csv) · [Input fingerprint](build.json)

The file list was visible and the disk cache was warm. The selected folder stayed highlighted for at least 420 ms. That gives Rove’s inspector time to start reading it. The initial result describes a first visit in this session. We measured the time from the final keystroke through the frame with the expected rows or selection. Match times cover a local filename lookup. Finder selects an item while Rove filters the list.

Window verification stopped three incomplete Finder lookup sessions at 10,000 files after 9, 4 and 9 observations and two sessions at 50,000 after 17 observations each. The driver requires a complete 21-observation session. It kept the previously completed sessions and restarted each incomplete session from its first query. No incomplete session contributes to these statistics.

The 1× display exposed a calibration issue before the ForkLift and Marta comparisons. The capture used to locate the generated folder label requested a 2× image. The label check failed in Marta and the region failed the return check in ForkLift. Neither attempt produced a complete timing pair. Only these two apps used the [one-line patch](parent-label.patch) for that still image. It fills the requested image size before text recognition. The timed stream, target region in points, input sequence and scoring code are unchanged. To reproduce these two runs, check out the [tag](https://github.com/zcuric/Rove/tree/v0.1.0-beta.30), apply the patch from the repository root and verify the [source checksum](parent-label.sha256). The original hashes in `build.json` cover the Finder and Rove runs.

Reproduce the tables from the repository root with `python3 -B benchmarks/report.py --results benchmarks/archive/build-30`. Add `--check-finder` for the strict 3× check. It fails on this run. Both the initial lookup at 10,000 files and one of the additional initial lookups at 1,000 files were faster in Finder.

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

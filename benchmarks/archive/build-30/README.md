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

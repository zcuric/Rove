# Rove 0.1.0 beta · Build 24

[Interactive chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.24/Rove-0.1.0-beta-24-Benchmarks.html) · [Navigation samples](navigation.csv) · [Name lookup](selection.csv) · [Extra sessions](recheck.csv) · [Preloading off](without-preload.csv) · [Command palette](palette.csv) · [Build fingerprint](build.json)

The [build 24 release](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.24) and Finder 27.2 ran on 29 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The [test method](../../README.md) covers the fixture, capture, timing and selection checks. The navigation comparison used fresh runs of [ForkLift 4.7.9](https://binarynights.com/versionhistory) and [Marta 0.8.2](https://marta.sh/download/) on the same fixtures, one application at a time.

Rove led on all 27 main measures. That includes 18 measurements for opening a selected folder and returning to its parent, plus nine for filename lookup. All 18 navigation comparisons and the three 50,000-file lookups cleared 3×. The smaller lookups improved by 1.08× to 2.92×. For individual repeat prefixes, Rove won 15 of 20 pairs at 1,000 files and 20 of 20 at both larger sizes. The apps ran separately. In the extra 1,000-file sessions, Finder led all three measures when Rove ran first. With the order reversed, Rove led the repeat median and p95. Finder led the initial lookup again.

Four attempts to open a Rove test window stopped before recording a sample. The fixture check failed once each before the 1,000- and 50,000-file navigation runs and twice before the 1,000-file control. The runner resumed from the first unfinished session with the same build and helper fingerprints. All 19 Rove and Finder sessions produced complete data. A separate helper verified the generated parent and child in each third-party app before timing. The first ForkLift check encountered two windows. The helper isolated the one showing the generated folder. A label check for Marta at 10,000 files succeeded at the benchmark’s normal capture scale after a double-resolution preview missed the name. No timed actions ran during these checks. All six sessions completed with 21 visits each.

In the separate [in-memory Quick Open test](matcher-only.csv), Rove was faster on all six queries than fzf 0.74.4. The on-screen picker comparison stopped after [ten verified Rove samples](picker-interrupted.csv). A diagnostic run found that Rove had lost foreground focus. The ⌘A shortcut failed to select the query and Delete removed only its last character. The helper now checks foreground status and verifies that the field clears. There is no paired on-screen fzf score for this build.

To recalculate the tables, run `python3 -B benchmarks/report.py --results benchmarks/archive/build-24`. Add `--check-finder` to reproduce the nonzero exit status for the four losses in the extra sessions. The interactive download uses the same samples with the build, machine and source links added to the header.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 3.47× | 7.27× | 6.80× |
| Open folder | 10,000 | 3.27× | 10.59× | 8.24× |
| Open folder | 50,000 | 8.74× | 21.68× | 20.89× |
| Go to parent | 1,000 | 6.07× | 6.92× | 6.94× |
| Go to parent | 10,000 | 5.94× | 5.46× | 4.87× |
| Go to parent | 50,000 | 15.17× | 6.30× | 6.19× |
| Find by name | 1,000 | 1.08× | 1.26× | 1.28× |
| Find by name | 10,000 | 2.92× | 2.44× | 1.66× |
| Find by name | 50,000 | 25.07× | 29.81× | 21.18× |

Rove was faster in **27 of 27** comparisons and reached 3× in **21 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 45.90 | 22.04 | 28.70 | — |
| 1,000 | Finder | 159.36 | 160.26 | 195.02 | 7.27× |
| 1,000 | ForkLift | 276.19 | 167.35 | 192.77 | 7.59× |
| 1,000 | Marta | 308.82 | 231.88 | 286.49 | 10.52× |
| 10,000 | Rove | 61.01 | 18.70 | 26.90 | — |
| 10,000 | Finder | 199.79 | 198.00 | 221.80 | 10.59× |
| 10,000 | ForkLift | 1,118.09 | 452.21 | 491.45 | 24.19× |
| 10,000 | Marta | 2,025.06 | 1,902.75 | 1,985.31 | 101.76× |
| 50,000 | Rove | 39.34 | 15.74 | 23.71 | — |
| 50,000 | Finder | 343.62 | 341.25 | 495.27 | 21.68× |
| 50,000 | ForkLift | 4,411.65 | 2,245.94 | 2,322.34 | 142.70× |
| 50,000 | Marta | 11,579.32 | 11,216.61 | 11,320.82 | 712.66× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 17.05 | 17.08 | 21.26 | — |
| 1,000 | Finder | 103.50 | 118.16 | 147.51 | 6.92× |
| 1,000 | ForkLift | 102.46 | 88.57 | 109.28 | 5.19× |
| 1,000 | Marta | 28.28 | 19.19 | 27.04 | 1.12× |
| 10,000 | Rove | 27.17 | 23.63 | 29.67 | — |
| 10,000 | Finder | 161.53 | 129.11 | 144.38 | 5.46× |
| 10,000 | ForkLift | 322.12 | 276.75 | 295.49 | 11.71× |
| 10,000 | Marta | 11.50 | 25.49 | 31.24 | 1.08× |
| 50,000 | Rove | 10.79 | 19.94 | 26.26 | — |
| 50,000 | Finder | 163.66 | 125.70 | 162.43 | 6.30× |
| 50,000 | ForkLift | 1,503.59 | 1,424.90 | 1,497.66 | 71.47× |
| 50,000 | Marta | 36.41 | 27.10 | 37.13 | 1.36× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 20.14 | 28.56 | 33.02 | — |
| 1,000 | Finder | 21.78 | 35.90 | 42.31 | 1.26× |
| 10,000 | Rove | 20.74 | 22.01 | 41.22 | — |
| 10,000 | Finder | 60.62 | 53.59 | 68.23 | 2.44× |
| 50,000 | Rove | 36.95 | 29.92 | 46.85 | — |
| 50,000 | Finder | 926.28 | 891.87 | 992.29 | 29.81× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 92.65 | 12.36 | 9.88 |
| 10,000 | 122.92 | 13.16 | 21.04 |
| 50,000 | 214.24 | 21.06 | 24.20 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 40.76 | 33.77 | 41.70 |
| 1 | Finder | 18.37 | 29.06 | 37.25 |
| 2 | Finder | 26.10 | 31.84 | 42.01 |
| 2 | Rove | 31.79 | 31.01 | 40.05 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 88.79, 71.79, 72.23 | 33 | 37.32 | 43.87 |

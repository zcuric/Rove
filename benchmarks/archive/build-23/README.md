# Rove 0.1.0 beta · Build 23

[Interactive chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.23/Rove-0.1.0-beta-23-Benchmarks.html) · [Navigation samples](navigation.csv) · [Name lookup](selection.csv) · [Extra sessions](recheck.csv) · [Preloading off](without-preload.csv) · [Build fingerprint](build.json)

The [build 23 release](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.23) and Finder 27.2 ran on 29 December 2026 on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The [test method](../../README.md) covers the fixture, capture, timing and selection checks. Each of the 19 sessions completed on its first attempt.

The automatic check for a clean sweep failed. Finder led the first 1,000-file lookup by 0.395 ms (33.552 vs 33.947 ms) and the first extra session’s repeat p95 by 2.150 ms (40.084 vs 42.234 ms). Rove led 26 of 27 main measures and five of six extra measures. Comparing the medians alone would miss both losses.

To recalculate the tables, run `python3 -B benchmarks/report.py --finder-only --results benchmarks/archive/build-23`. Adding `--check-finder` reproduces the nonzero exit status. The interactive download uses the same data with the build, machine and source links added to the header.

A ratio above 1 means Rove took less time. Values below 1 favor the other app.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 3.72× | 11.29× | 6.24× |
| Open folder | 10,000 | 3.79× | 12.11× | 7.62× |
| Open folder | 50,000 | 8.50× | 19.16× | 13.70× |
| Go to parent | 1,000 | 5.26× | 5.38× | 4.60× |
| Go to parent | 10,000 | 5.07× | 8.97× | 4.49× |
| Go to parent | 50,000 | 9.50× | 5.63× | 4.23× |
| Find by name | 1,000 | 0.99× | 1.28× | 1.36× |
| Find by name | 10,000 | 2.64× | 2.21× | 2.09× |
| Find by name | 50,000 | 31.33× | 31.15× | 25.01× |

Rove was faster in **26 of 27** comparisons and reached 3× in **21 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 37.55 | 13.41 | 25.48 | — |
| 1,000 | Finder | 139.81 | 151.42 | 158.90 | 11.29× |
| 10,000 | Rove | 45.71 | 12.64 | 22.47 | — |
| 10,000 | Finder | 173.27 | 153.06 | 171.22 | 12.11× |
| 50,000 | Rove | 30.03 | 13.83 | 21.99 | — |
| 50,000 | Finder | 255.08 | 265.07 | 301.30 | 19.16× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 18.07 | 16.35 | 23.77 | — |
| 1,000 | Finder | 95.12 | 87.98 | 109.41 | 5.38× |
| 10,000 | Rove | 18.27 | 9.69 | 24.77 | — |
| 10,000 | Finder | 92.59 | 86.86 | 111.24 | 8.97× |
| 50,000 | Rove | 12.24 | 16.31 | 26.87 | — |
| 50,000 | Finder | 116.33 | 91.83 | 113.74 | 5.63× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 33.95 | 22.87 | 29.61 | — |
| 1,000 | Finder | 33.55 | 29.24 | 40.14 | 1.28× |
| 10,000 | Rove | 19.95 | 23.30 | 32.96 | — |
| 10,000 | Finder | 52.66 | 51.47 | 68.84 | 2.21× |
| 50,000 | Rove | 25.95 | 26.73 | 36.45 | — |
| 50,000 | Finder | 812.87 | 832.85 | 911.43 | 31.15× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 62.06 | 15.80 | 12.60 |
| 10,000 | 96.95 | 5.07 | 17.73 |
| 50,000 | 193.65 | 11.76 | 20.50 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 15.60 | 25.61 | 42.23 |
| 1 | Finder | 26.62 | 28.75 | 40.08 |
| 2 | Finder | 29.61 | 28.40 | 36.37 |
| 2 | Rove | 14.72 | 25.90 | 35.26 |

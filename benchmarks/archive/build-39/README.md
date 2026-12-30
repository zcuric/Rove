# Rove 0.1.0 beta · Build 39

[Interactive comparison](https://zcuric.github.io/Rove/?build=39#speed) · [Offline chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.39/Rove-0.1.0-beta-39-Benchmarks.html) · [Test method](../../README.md) · [Application](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.39) · [Build fingerprint](build.json)

Build 39 was faster than Finder in **25 of 27 main comparisons**. It took at most a third as long in **20 of 27**. Rove led on all 18 measures of opening folders and returning to the parent. It reached 3× on **17 of 18**. The smallest navigation advantage was 2.88× on the first return from 10,000 files.

We used Finder 27.2 and Rove on one M3 Pro with 36 GiB memory, local storage and macOS 27.2.1. Each application ran on the same display with its own 1,200 × 720 point window, generated files and a warm disk cache. We alternated which app ran first across sizes. The [runner](../../compare.py) schedules 19 sessions. Each of the 27 main comparisons uses an initial time, a median or a 95th percentile. A single initial observation can vary substantially. The p95 is the second slowest of 20 repeats.

## Opening a folder and going back

Rove’s inspector can read a selected folder before it opens. With that preloading disabled, opening the 50,000-file folder for the first time took **116.059 ms** in a separate run. Finder’s first timed open took 288.237 ms. Both are single observations. The [navigation samples](navigation.csv) include a pause after selection with the inspector enabled in Rove. The [control](without-preload.csv) repeats the same operation in separate Rove processes with preloading off.

The [return measurements](returns.csv) include the control. For each of the 135 returns we waited until both the child filenames disappeared and the parent folder name returned. Both events landed in the same captured frame every time.

## Finding a filename

Rove filters the open folder and ranks matches. Finder selects an item as you type. We timed the last character until the selected filename appeared on screen. Rove reached it first in **9 of 20** repeat pairs at 1,000 files, **19 of 20** at 10,000 and **20 of 20** at 50,000. Each app ran separately. In two extra 1,000-file sessions, Finder led on **5 of 6** measures. The [main lookup samples](selection.csv) and [two extra sessions](recheck.csv) use the same verified filename prefixes. [The target check](../../check_lookup_targets.c) confirms that the last character changes the winning filename before measurement. This test excludes Spotlight and content search. The folder was open before typing.

Across the three 1,000-file sessions, the pooled median of 60 repeats was 29.89 ms for Rove and 26.32 ms for Finder. Rove reached the target sooner in 26 of 60 paired repeats. Both apps used the same target order. These figures describe the sessions and do not replace the main comparison.

## Where Finder matched or beat Rove

| Files | Action | Measure | Rove (ms) | Finder (ms) |
| ---: | :--- | :--- | ---: | ---: |
| 1,000 | Filename lookup | Repeat median | 28.9875 | 26.7365 |
| 1,000 | Filename lookup | Repeat p95 | 43.829 | 42.433 |

## Other measurements

[Editing a search in builds 38 and 39](../../TYPING.md) · [Previous Finder comparison](../build-38) · [Four-app comparison](../build-30)

The [editing samples](edits.csv) cover the work between a change in the search field and an updated table. The timing stops before drawing. The Finder comparisons on this page include the time to see the result on screen.

## Reproduce the tables

Run this from the checkout root to validate the saved measurements and generate a local chart.

```sh
python3 -B benchmarks/report.py --finder-only --results benchmarks/archive/build-39 --html .build/Comparison/39.html
```

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 5.08× | 8.81× | 6.25× |
| Open folder | 10,000 | 4.72× | 7.32× | 6.37× |
| Open folder | 50,000 | 4.83× | 15.56× | 16.58× |
| Go to parent | 1,000 | 4.28× | 5.01× | 4.82× |
| Go to parent | 10,000 | 2.88× | 5.13× | 4.36× |
| Go to parent | 50,000 | 6.40× | 6.77× | 4.17× |
| Find by name | 1,000 | 1.27× | 0.92× | 0.97× |
| Find by name | 10,000 | 2.09× | 1.93× | 1.66× |
| Find by name | 50,000 | 16.65× | 34.14× | 26.88× |

Rove was faster in **25 of 27** comparisons and reached 3× in **20 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 30.97 | 17.23 | 26.98 | — |
| 1,000 | Finder | 157.29 | 151.84 | 168.63 | 8.81× |
| 10,000 | Rove | 38.07 | 22.88 | 29.09 | — |
| 10,000 | Finder | 179.75 | 167.51 | 185.19 | 7.32× |
| 50,000 | Rove | 59.72 | 18.50 | 23.64 | — |
| 50,000 | Finder | 288.24 | 287.82 | 392.01 | 15.56× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 26.24 | 18.79 | 23.87 | — |
| 1,000 | Finder | 112.37 | 94.22 | 114.94 | 5.01× |
| 10,000 | Rove | 27.21 | 17.15 | 25.17 | — |
| 10,000 | Finder | 78.28 | 88.02 | 109.65 | 5.13× |
| 50,000 | Rove | 15.73 | 15.32 | 27.42 | — |
| 50,000 | Finder | 100.68 | 103.79 | 114.32 | 6.77× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 24.14 | 28.99 | 43.83 | — |
| 1,000 | Finder | 30.69 | 26.74 | 42.43 | 0.92× |
| 10,000 | Rove | 22.42 | 23.28 | 36.08 | — |
| 10,000 | Finder | 46.89 | 44.83 | 59.80 | 1.93× |
| 50,000 | Rove | 47.86 | 22.99 | 30.94 | — |
| 50,000 | Finder | 796.74 | 784.95 | 831.64 | 34.14× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 47.70 | 16.52 | 26.14 |
| 10,000 | 61.24 | 23.12 | 13.75 |
| 50,000 | 116.06 | 16.84 | 20.74 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 28.16 | 29.51 | 45.74 |
| 1 | Finder | 27.58 | 23.40 | 43.05 |
| 2 | Finder | 44.35 | 28.86 | 42.55 |
| 2 | Rove | 40.32 | 31.71 | 51.56 |

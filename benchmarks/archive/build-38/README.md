# Rove 0.1.0 beta · Build 38

[Interactive comparison](https://zcuric.github.io/Rove/?build=38#speed) · [Offline chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.38/Rove-0.1.0-beta-38-Benchmarks.html) · [Test method](../../README.md) · [Application](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.38) · [Build fingerprint](build.json)

Build 38 was faster than Finder in **26 of 27 main comparisons**. It took at most a third as long in **21 of 27**. For opening folders and returning to the parent it reached 3× in **18 of 18**. Across the 18 navigation comparisons, the smallest ratio of Finder time to Rove time was 3.98×.

We used Finder 27.2 and Rove on one M3 Pro with 36 GiB memory, local storage and macOS 27.2.1. Each application ran on the same display with its own 1,200 × 720 point window, generated files and a warm disk cache. We alternated which app ran first across sizes. All 19 sessions in the [runner](../../compare.py) completed on the first attempt. The strict check failed on one main measure and five extra measures. Each of the 27 main comparisons uses an initial time, a median or a 95th percentile. A single initial observation can vary substantially. The p95 is the second slowest of 20 repeats.

## Opening a folder and going back

Rove’s inspector can read a selected folder before it opens. With that preloading disabled, opening the 50,000-file folder for the first time took **198.657 ms** in a separate run. Finder’s first timed open took 286.584 ms. Both are single observations. The [navigation samples](navigation.csv) include a pause after selection with the inspector enabled in Rove. Finder visited each folder to set list view before its first timed visit. The [control](without-preload.csv) repeats the same operation in separate Rove processes with preloading off.

The [return measurements](returns.csv) include the control. For each of the 135 returns we waited until both the child filenames disappeared and the parent folder name returned. Both events landed in the same captured frame on 134 returns. On the remaining return, the parent name appeared later.

## Finding a filename

Rove filters the open folder and ranks matches. Finder selects an item as you type. We timed the last character until the selected filename appeared on screen. Rove reached it first in **10 of 20** repeat pairs at 1,000 files, **20 of 20** at 10,000 and **20 of 20** at 50,000. Each app ran separately. Two extra 1,000-file sessions gave Rove **1 of 6** comparisons. The [main lookup samples](selection.csv) and [two extra sessions](recheck.csv) use the same verified filename prefixes. [The target check](../../check_lookup_targets.c) confirms that the last character changes the winning filename before measurement. This test excludes Spotlight and content search. The folder was open before typing.

Across the three 1,000-file sessions, the pooled median of 60 repeats was 23.41 ms for Rove and 26.56 ms for Finder. Rove reached the target sooner in 33 of 60 paired repeats. Both apps used the same target order. Across those repeats, p95 was 43.45 ms in Rove and 39.67 ms in Finder. We report the three sessions separately below.

## Where Finder matched or beat Rove

| Files | Action | Measure | Rove (ms) | Finder (ms) |
| ---: | :--- | :--- | ---: | ---: |
| 1,000 | Filename lookup | Repeat p95 | 46.818 | 34.847 |

## Other measurements

[Column layout and editing](../../EDITING.md) · [Background folder updates](../../LIVE_FOLDERS.md) · [Previous four-app comparison](../build-30)

The [editing samples](edits.csv) measure work inside the app. The [folder tests](folder-updates.csv) and [subfolder tests](tree-updates.csv) measure live updates and CPU time. All three are independent of these Finder comparisons.

## Reproduce the tables

Run this from the checkout root to validate the saved measurements and generate a local chart.

```sh
python3 -B benchmarks/report.py --finder-only --results benchmarks/archive/build-38 --html .build/Comparison/38.html
```

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 3.98× | 6.98× | 6.30× |
| Open folder | 10,000 | 5.03× | 8.96× | 7.74× |
| Open folder | 50,000 | 6.82× | 15.99× | 14.23× |
| Go to parent | 1,000 | 5.86× | 6.74× | 4.89× |
| Go to parent | 10,000 | 8.04× | 4.54× | 5.38× |
| Go to parent | 50,000 | 4.55× | 5.50× | 4.58× |
| Find by name | 1,000 | 1.51× | 1.13× | 0.74× |
| Find by name | 10,000 | 1.08× | 2.13× | 1.54× |
| Find by name | 50,000 | 30.70× | 29.58× | 23.94× |

Rove was faster in **26 of 27** comparisons and reached 3× in **21 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 37.79 | 22.21 | 27.57 | — |
| 1,000 | Finder | 150.41 | 155.12 | 173.77 | 6.98× |
| 10,000 | Rove | 36.70 | 19.61 | 27.03 | — |
| 10,000 | Finder | 184.76 | 175.72 | 209.22 | 8.96× |
| 50,000 | Rove | 42.00 | 18.94 | 27.16 | — |
| 50,000 | Finder | 286.58 | 302.87 | 386.54 | 15.99× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 18.77 | 14.12 | 27.22 | — |
| 1,000 | Finder | 109.94 | 95.17 | 133.22 | 6.74× |
| 10,000 | Rove | 16.49 | 20.98 | 26.89 | — |
| 10,000 | Finder | 132.69 | 95.28 | 144.73 | 4.54× |
| 50,000 | Rove | 23.00 | 18.58 | 26.60 | — |
| 50,000 | Finder | 104.57 | 102.20 | 121.81 | 5.50× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 23.38 | 24.64 | 46.82 | — |
| 1,000 | Finder | 35.37 | 27.72 | 34.85 | 1.13× |
| 10,000 | Rove | 30.24 | 24.45 | 37.83 | — |
| 10,000 | Finder | 32.73 | 52.08 | 58.30 | 2.13× |
| 50,000 | Rove | 30.86 | 27.14 | 39.89 | — |
| 50,000 | Finder | 947.14 | 802.92 | 955.07 | 29.58× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 53.99 | 20.05 | 15.35 |
| 10,000 | 87.01 | 26.42 | 18.05 |
| 50,000 | 198.66 | 26.56 | 19.19 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 39.26 | 27.24 | 41.79 |
| 1 | Finder | 23.22 | 26.58 | 40.71 |
| 2 | Finder | 24.40 | 26.37 | 38.78 |
| 2 | Rove | 30.31 | 22.88 | 41.85 |

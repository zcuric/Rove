# Filename lookup in a folder with 50,000 files

On 31 December 2026, we timed [Rove 0.1.0 beta build 41](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.41) and Finder 27.2 on an Apple M3 Pro with 36 GiB of memory running macOS 27.2.1. Both apps used the same generated local folder, a warm disk cache and a 1,200 × 720 point window.

| Workflow | First lookup | Median of 20 | 95th percentile |
| --- | ---: | ---: | ---: |
| Rove, filter the current folder | 25.0 ms | 24.9 ms | 38.9 ms |
| Finder, type to select in list view | 816.7 ms | 742.7 ms | 803.9 ms |

Rove reached the selected file sooner on all 20 paired lookups. Finder’s median was 29.8 times Rove’s median in this test. The ratio uses the unrounded medians of 742.659 ms and 24.921 ms. For other tasks and smaller folders, see the [build 39 comparison](../build-39/), which includes Finder’s wins.

## What the timer measured

The [test](../../navigation.swift) reentered the folder before each query and allowed the view to settle. It sent the same lowercase filename prefixes to both apps, with about 55 ms between characters. Timing began on the last keystroke. It stopped at the first frame where the correct selection matched the final row and stayed stable. The helper used ScreenCaptureKit timestamps and verified the selected filename using macOS Accessibility.

The results cover the visible response to the final key in an open folder. Earlier keystrokes may leave work in progress. This excludes the time to type a full query, recursive searches, Spotlight, file contents and app launch. Build 42’s signing update came after this measurement.

## How to read the data

[Raw timings](selection.csv) include a separate first lookup (iteration 0) and 20 distinct measured prefixes (iterations 1 through 20) per app. Pair rows by target. For each app, the median averages the two middle measurements, and the 95th percentile is the 19th sorted value. The [target check](../../check_lookup_targets.c) confirms the final character changes Rove’s top match.

We ran Rove first. One incomplete Rove session and two incomplete Finder sessions stopped when the test could no longer verify the expected window. We used the first complete, validated session from each app. We discarded every incomplete session in full.

[Timing method](../../README.md#how-to-interpret-the-results) · [Run the comparison](../../README.md#run-the-finder-comparison)

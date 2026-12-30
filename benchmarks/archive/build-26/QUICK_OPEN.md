# Quick Open in build 26

[All 84 on-screen observations](quick-open-visible.csv) · [In-memory timings](quick-open-matcher.csv) · [Complete method](../../QUICK_OPEN.md#what-the-timer-sees)

Each picker had the same 50,000 generated filenames. We used Rove 0.1.0 beta build 26, fzf 0.74.4 and Ghostty 1.4.0 on an M3 Pro running macOS 27.2.1. We reversed the order in the second session.

## Time to see the selected file

The two pickers finished within **0.05 ms** of each other at the median. Across 40 repeats per app the median was **23.22 ms** in Rove and **23.18 ms** in fzf. Each picker led one session. At the 95th percentile we measured 35.545 ms and 35.564 ms. Rove showed the new file sooner in 15 of 40 same-query pairs. The apps ran separately, so a pair can span several minutes. Display timing, terminal settings, capture and other activity affect each sample. The [session table](README.md#quick-open-and-fzf-on-50000-names) reports each app’s initial observation separately.

The timer starts at the last character and stops when the correct first row settles. Opening the picker, indexing and typing the rest of the query happen before this interval. Both apps must change at least 20 pixels in the selected row. At least 98% of those pixels must match the final image within the same tolerance through the end of observation. We also verified every selected name.

## Locating the terminal row

Four attempts to locate the first row in Ghostty stopped before the first timed fzf query. The original helper expected two highlighted rows to cover an even number of pixels. They covered 37 here. The revised helper verifies three consecutive filenames with Control-N and Control-P. Moving down and returning must produce the same two overlapping bands. Comparing the first and third selections also has to confirm two separate bands. Only the part exclusive to the first row is timed. The pixel thresholds and stability rules are unchanged.

We kept all 21 completed Rove trials in the first session, resumed with fzf and ran the second session in reverse order. Both fzf sessions verified the same 340 × 17 point area with a top edge 49 points below the top of the test window. The [window driver](../../quick_open_ui.swift) stops on a focus change and uses a separate Ghostty instance.

## Matching in memory

Rove averaged **1.03 ms** for `ldgr` and fzf averaged **2.44 ms**. All 50,000 filenames matched. Rove led on all six queries. Both engines use their own ranking and output limits. These times exclude rendering. The [matcher test](../../quick_open.swift) checks match counts and returned names.

Use `./benchmarks/quick_open.sh` for the matcher and `./benchmarks/quick_open.sh --ui` for the visible result. The latter requires an otherwise idle desktop and permission to observe the test windows and post keys.

# Quick Open in build 27

[All 84 on-screen observations](quick-open-visible.csv) · [In-memory timings](quick-open-matcher.csv) · [Complete method](../../QUICK_OPEN.md#what-the-timer-sees)

Both pickers had the same 50,000 generated filenames. We used Rove 0.1.0 beta build 27, fzf 0.74.4 and Ghostty 1.4.0 on an M3 Pro running macOS 27.2.1. The second session reversed the test order.

## Time to see the selected file

Rove took **23.39 ms** from the final key to the selected filename. fzf in Ghostty took **23.61 ms**. Both figures are medians across 40 repeats per app. At the 95th percentile, those times were 33.317 ms and 34.431 ms respectively. Rove showed the new file sooner in 20 of 40 same-query pairs. The apps ran separately, so a pair can span several minutes. Display timing, terminal settings, capture and other activity affect each sample. The [session table](README.md#quick-open-and-fzf-on-50000-names) reports the initial observations separately.

The timer starts at the last character and stops when the correct first row settles. Opening the picker, indexing and typing the rest of the query happen before this interval. Both apps must change at least 20 pixels in the selected row. At least 98% of those pixels must match the final image within the same tolerance through the end of observation. The [window test](../../quick_open_ui.swift) also verifies every selected name. A setup attempt stopped before any timed queries because build 27 includes the file size in the accessibility label. The check now verifies the exact name and, when present, the localized size against the test file. The timer and pixel thresholds are unchanged.

## Matching in memory

Rove’s matcher averaged **1.03 ms** for `ldgr`. fzf averaged **2.33 ms**. All 50,000 filenames matched. Rove led on 6 of 6 queries. These times exclude rendering. The two engines use different ranking and output limits. The [matcher test](../../quick_open.swift) checks match counts and reports the mean time per query.

Run `./benchmarks/quick_open.sh` for the matcher and `./benchmarks/quick_open.sh --ui` for visible results. The latter requires an otherwise idle desktop and permission to observe the test windows and post keys.

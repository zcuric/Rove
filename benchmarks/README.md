# macOS file manager comparison

These tests use real application windows on a single Mac. They time the actions that matter when moving through a folder tree. Internal search, sort, thumbnail and size timings are [reported separately](../README.md#performance).

**[Build 41 filename lookup](archive/build-41)** · [Paired timings for 50,000 files](archive/build-41/selection.csv)

**[Build 39 vs Finder](archive/build-39)** · [Open and return](archive/build-39/navigation.csv) · [Filename lookup](archive/build-39/selection.csv) · [Extra sessions](archive/build-39/recheck.csv) · [Typing in the search field](TYPING.md)

**[Build 38 vs Finder](archive/build-38)** · [Open and return](archive/build-38/navigation.csv) · [Filename lookup](archive/build-38/selection.csv) · [Extra sessions](archive/build-38/recheck.csv)

**[Build 38 folder updates](LIVE_FOLDERS.md)** · [Search edits and column widths](EDITING.md)

**[Build 34 indexed filename search](SPOTLIGHT.md)** · [Stability during subfolder search](../docs/BETA_REVIEW.md#searching-while-files-change)

**[Build 30 vs Finder, ForkLift and Marta](archive/build-30)** · [Startup](archive/build-30/startup.csv) · [48 tabs across the top](archive/build-30/tabs.csv) · [48 vertical tabs](archive/build-30/vertical.csv) · [Reopening](archive/build-30/reopen.csv) · [Command palette](archive/build-30/palette-paired.csv) · [Open after selection](archive/build-30/rapid-entry.csv) · [Quick Open and fzf](archive/build-30/QUICK_OPEN.md)

**[Build 29 vs Finder, ForkLift and Marta](archive/build-29)** · [Startup](archive/build-29/startup.csv) · [48 tabs across the top](archive/build-29/tabs.csv) · [48 vertical tabs](archive/build-29/vertical.csv) · [Reopening](archive/build-29/reopen.csv) · [Command palette](archive/build-29/palette-paired.csv) · [Open after selection](archive/build-29/rapid-entry.csv) · [Quick Open and fzf](archive/build-29/QUICK_OPEN.md)

**[Build 27 vs Finder, ForkLift and Marta](archive/build-27)** · [Startup](archive/build-27/startup.csv) · [Reopening](archive/build-27/reopen.csv) · [Command palette](archive/build-27/palette-paired.csv) · [Open after selection](archive/build-27/rapid-entry.csv) · [Quick Open and fzf](archive/build-27/QUICK_OPEN.md)

**[Build 26 vs Finder, ForkLift and Marta](archive/build-26)** · [Startup](archive/build-26/startup.csv) · [Reopening](archive/build-26/reopen.csv) · [Command palette](archive/build-26/palette-paired.csv) · [Quick Open and fzf](archive/build-26/QUICK_OPEN.md)

**[Build 24 vs Finder, ForkLift and Marta](archive/build-24)** · [Quick Open matcher](archive/build-24/matcher-only.csv) · [Folder sizes after file operations](FOLDER_SIZES.md)

**[Build 23 vs Finder](archive/build-23)** · [Build 23 filename scoring](SCORING.md)

**[Build 20 vs Finder, ForkLift and Marta](RESULTS.md)** · [Open and return samples](results/navigation.csv) · [Filename selection](results/selection.csv) · [Repeat sessions](results/recheck.csv) · [Control without preloading](results/without-preload.csv) · [Command palette](results/palette.csv)

The [Quick Open comparison](archive/build-30/QUICK_OPEN.md) measures the separate Control-P file picker and fzf in Ghostty. Those trials use fuzzy abbreviations and are excluded from the Finder scores.

## Test system

- 29–30 December 2026, Apple M3 Pro, 36 GiB memory, local storage, macOS 27.2.1. All four applications ran natively on Apple silicon.
- Rove 0.1.0 beta builds 20, 23, 24, 26, 27, 29, 30, 38 and 39, Finder 27.2, [ForkLift 4.7.9](https://binarynights.com/) and [Marta 0.8.2](https://marta.sh/). Build 23 repeated the Finder comparison. Each comparison app uses its native list or table view. ForkLift and Marta use the active left pane.
- [Nimble Commander](https://magnumbytes.com/) did not produce a usable test window here. There is no score for it.
- A 1,200 × 720 point window, no pointer in the capture, a single app under test at a time. Rove has its inspector open. Finder uses list view. App-specific sidebar widths, row sizes, secondary columns, animations and thumbnail policies can differ.
- Each generated parent contains a single visible child. The children contain 1,000, 10,000 and 50,000 documents. Names and creation order are deterministic. Files have six extensions and payloads of 24–2,024 bytes. These small synthetic files do not model network drives, cloud-only documents or large media libraries.

## How to interpret the results

**Reading the ratios.** The [summary table](archive/build-39#finder-time-divided-by-rove-time) compares each operation at all three sizes. A 3× result means Rove took at most a third as long as Finder. Both win counts and the 3× counts use the values before display rounding. The first run is a single sample and is more sensitive to display timing than the repeat median.

**Open a selected folder.** The helper selects the fixture in its parent and allows the window to settle. It submits the app’s normal open-selection key. This is ⌘↓ in Rove, Finder and ForkLift, and Return in Marta. The timer stops at the first qualifying frame showing the new filenames. The return action uses ⌘↑ or Backspace in Marta.

A session records an initial open followed by 20 repeat opens of the same folder and 20 returns. The first pair is reported separately. Sorting and selection occur in the application. We do not wait for unrelated thumbnail work or the recursive size queue to finish.

The selected-folder pause matters. Rove can use the inspector’s directory scan to populate its index before the first keypress. Repeated opens can also use its bounded history. Finder visits the child once to set list view before its initial timed open. The system disk cache remains warm for every app. No figure here measures cold boot or first-ever access to storage. A separate control turns off Rove’s inspector preloading and records an initial visit and two repeats.

**Open immediately after selection.** A separate Rove test lets the parent folder settle, presses ↓ to select the 50,000-file folder, then requests a pause of 0, 50, 100 or 250 ms before opening it. Checking the foreground window takes time, so each sample records the actual interval between the two keypresses. The open timer starts at ⌘↓. Each sample starts a new process and uses the same three-band visibility test as the main comparison. The [runner](rapid_entry.py) rotates the pauses and alternates build order across eight trials. This measures the combined effect of all changes in a release.

**Select a file by name.** This compares two user workflows. Finder performs type-to-select. Rove filters and ranks the current folder. The helper sends a distinct lowercase prefix such as **ledger-00938**, with 55 ms between characters. It times the final keystroke through the first stable frame of the selected row. Time spent processing earlier keys can carry over. It verifies the actual filename and row geometry through Accessibility after sampling. A lookup misses the test if a different file is selected. This test does not measure Spotlight search, recursive search or time to type a whole query. In this environment Spotlight did not return the generated filenames, so no Spotlight time is reported.

**Final-key check from build 29.** Before timing either app, [check_lookup_targets.c](check_lookup_targets.c) checks all 63 prefixes against Rove’s production ranking code. The last digit must change the leading selection to the expected file. Both apps receive the same prefixes. [The earlier build 28 run](archive/build-29/earlier) used targets ending in 7. A selection could already be correct before the timed key arrived. The new targets end in 8. The required visible change and the frame thresholds are unchanged. Interpret earlier filename timings separately.

**On-screen timing.** The [Swift helper](navigation.swift) uses the same monotonic timebase for posting keys and ScreenCaptureKit frame timestamps. It samples just the benchmark window and retains green-channel values in memory. It never writes screenshots or audio. A Finder or ForkLift title must identify the fixture. The helper checks the Rove window title too. For Marta, which uses a custom pane, on-device text recognition checks the fixture in the breadcrumb before the run, the first child and the parent at the end.

For navigation the helper compares the filename area at 36–74% of window height with the settled frame. It requires a change of at least 45 intensity levels in at least 200 pixels spread over three bands. Each band must have 36 changed pixels. At least 90% of these pixels in each band must be within 26 levels of the final image and stay there through the end of sampling. For filename selection it checks the verified row, requires at least 20 changed pixels and uses a 98% match. Weak or incomplete transitions fail. A slow navigation can extend the observation window up to 45 seconds. The settling wait is outside the measured interval.

**Returning to the parent.** From build 29, [the return check](archive/build-39/returns.csv) waits for both the child filenames to clear and the parent’s single folder name to reappear. Before the timed action, Vision locates the generated filename in the upper left of the isolated window. This extra setup can add time for preloading. The helper keeps a mask of the original lettering and requires at least 70% of its high-contrast pixels in the final row. At least 20 matching letter pixels must change from the child view. At least 90% of these must reach the final values within 26 levels and stay there. Each return time is the later of the two measurements. Builds before 29 timed the disappearance of child rows and verified the parent separately. Their times can miss a delay in drawing the first row.

Frame delivery, display refresh, other system activity and the capture itself affect the numbers. Runs are grouped by app and size. The build 20 tables include the original ForkLift and Marta sessions from the build 11 comparison. Build 23 measured Finder and Rove again. Builds 38 and 39 compared Rove and Finder on the same three folder sizes. Builds 24, 26, 27, 29 and 30 repeated the full navigation comparison using fresh measurements from all four apps. The comparison ran Rove and Finder first. In builds 24, 26 and 29 Marta ran before ForkLift at 1,000 and 50,000 files and after ForkLift at 10,000. Builds 27 and 30 reversed that order at each size. The tables use one complete set per app. No OS caches were purged and no app was patched to skip work. The Rove helper copies the packaged app, gives the copy a temporary bundle ID and settings, removes its document and Services registrations and signs it locally. All comparisons include the UI. A ratio is the other app’s median divided by Rove’s median for that operation. The p95 is the nearest-rank 95th percentile of repeats. With 20 repeats, that’s the second-slowest observation. Two delayed frames can change the result. There is no combined speed score.

**Startup.** The [launch test](../script/measure_startup.swift) signs temporary copies with separate preferences. It watches only the new process for a browser window, then checks the exact file count and first filename through Accessibility. The fixture has 14 small files. The first process of each copy is reported separately. Both builds then launch ten times in alternating order. Reopening measures two further processes, six returns each. A new file appears before every second reopen and is removed afterwards. The app must keep its process ID and show the expected row count and first filename on every return. After stopping the clock, the test also checks every filename and rejects stale rows. With 48 tabs it also waits 120 ms and checks that the final tab is selected and its center responds to an Accessibility hit test. Both checks run outside the timed interval. The timer measures the accessible file list. It does not record when every control finishes drawing. A new process can still use a warm disk cache. Polling and the initial Accessibility queries count toward the time.

```sh
swift script/measure_startup.swift --repeat 11 /path/to/previous/Rove.app dist/Rove.app > startup.csv
swift script/measure_startup.swift --repeat 11 --tabs 48 /path/to/previous/Rove.app dist/Rove.app > tabs.csv
swift script/measure_startup.swift --repeat 11 --tabs 48 --vertical /path/to/previous/Rove.app dist/Rove.app > vertical.csv
swift script/measure_startup.swift --repeat 2 --reopen 6 dist/Rove.app > reopen.csv
```

For a separate accessibility check, run `swift script/measure_startup.swift --repeat 1 --tabs 48 --check-tab-targets dist/Rove.app` and repeat with `--vertical`. Use a window wide enough to show at least two complete tabs. After the launch timer stops, the check tests the center, top and bottom of the last two tabs and their close buttons. Rove must expose each button to macOS as a distinct target, including the inactive tab. This extra check is separate from the timings used to compare builds.

**Command palette.** A separate [Rove-only test](../script/measure_palette.swift) presses ⌘K and Escape 12 times in a new process. It looks for the palette’s selection highlight and light pixels in the center of the upper part of the window. From build 27, the detector looks for a continuous selection band at least 16 pixels tall. This lets a different macOS accent work without relying on blue pixels. In a check of 48 openings on this Mac, both detectors agreed on every sampled frame. It uses complete frames only and checks that the palette starts closed, stays visible until Escape and closes before the next press. The time is the first frame of that continuous visible interval. A missing transition fails the run. The helper waits at least 1.45 seconds after finding the window. Rove can prepare the palette during this time. The first press after startup settles is reported separately. The [build 30 test](archive/build-30/palette-paired.csv) compares 29 and 30 across six launches per build, running each build first in three pairs. The [build 29 test](archive/build-29/palette-paired.csv) covers six launches per build and 12 presses per launch for builds 27 and 29. The [build 27 test](archive/build-27/palette-paired.csv) alternates six launches each of builds 26 and 27 for 144 visible transitions. The [build 26 test](archive/build-26/palette-paired.csv) used the same design with builds 24 and 26. Each median and p95 for repeats uses 66 more presses per build. Earlier reports had three launches and 33 repeats. The chart reports the interval from the key event to the shortcut handler, including routing in the app, the time from that point through field focus and the first draw request, and the total time from posting the key to a stable frame. It computes the median of each interval independently.

**Rechecking the closest comparison.** Build 11 trailed Finder on the repeat median and p95 for 1,000-file lookup. The [additional samples](results/recheck.csv) repeat that same test with Rove first, then with Finder first. Each session has a new initial observation and 20 repeats per app. We report each session separately from the main comparison so that a slower session stays visible.

Early test builds illustrate that variation. Build 12 trailed Finder on the 1,000-file lookup p95 (45.51 versus 43.92 ms). Build 13 trailed on the first attempt (26.72 versus 22.72 ms), then won both additional sessions at that size. Build 14 finished ahead for all 27 main and six extra comparisons. Its narrowest lead was 0.615 ms. Build 15 stopped at the first Finder window check after recording Rove’s 1,000-file lookup. Its Rove median was 21.21 ms. That incomplete comparison is excluded. The published beta uses fresh Rove and Finder sessions throughout.

### What changed during beta testing

[Build 39](archive/build-39) led on 25 of 27 measures and reached 3× on 20 of them. Rove led on one of six measures in the two extra 1,000-file lookup sessions. [Separate typing tests](TYPING.md) cover the first character and the remaining edits as well as the final selection.

[Build 38](archive/build-38) led on 26 of 27 measures and reached 3× on 21 of them. The two extra 1,000-file lookup sessions gave Rove one win in six measures. This build keeps the Name column stable when a folder search shrinks to a few results. [Separate tests](LIVE_FOLDERS.md) cover updates while files change.

[Build 30](archive/build-30) led in 26 of 27 main comparisons and reached 3× on 20. Rove won 5 of 6 additional 1,000-file lookup comparisons. This build keeps the latest selection across a transfer and restores selection on Escape. [The split-transfer test](#checking-a-transfer-during-refresh) checks the files on disk. A new process took **564 ms** to reach the expected file list after warmup. Build 29 took **539 ms** in the same test. Both figures are medians across ten launches. Reopening the last window in a running process took **71 ms** across 12 attempts at the median.

[Build 29](archive/build-29) led in 26 of 27 main comparisons and reached 3× on 21. Rove won 5 of 6 additional 1,000-file lookup comparisons. This run checks the actual [parent name on return](archive/build-29/returns.csv), adds 48-tab startup tests in both orientations, and measures the native search field in the command palette. A new process took **561 ms** to reach the expected file list after warmup. Build 27 took **536 ms** in the same test. Both figures are medians across ten launches. With Rove still running, the median time to reopen the last window was **70 ms** over 12 attempts.

[Build 27](archive/build-27) led in all 27 main comparisons and reached 3× on 21. Rove led on five of six extra 1,000-file lookup measures, including both medians. Finder won the first lookup in the second session by 3.85 ms. Build 27 can finish an inspector scan when you enter the folder and prepare large lists in parallel. The [first-open samples](archive/build-27/rapid-entry.csv) show what happens when you enter a folder shortly after selecting it. The navigation and name lookup tests use the same timing and frame thresholds as build 26.

[Build 26](archive/build-26) won 26 of 27 main comparisons with Finder and reached 3× on 21. Finder’s repeat p95 for a 1,000-file name lookup was 34.28 ms. Rove took 35.48 ms. Rove led on four of six extra measures at that size, including both medians. The benchmark now waits for the correct foreground test window at startup. The timed operations and thresholds stayed the same.

Build 24 compared Rove with Finder across 27 measures of navigation and filename lookup. Rove won all 27, including all 18 navigation comparisons by at least 3×. The extra 1,000-file lookups were less consistent. Finder led on four of six measures. The [archive](archive/build-24) includes every completed session, the three runs without preloading and a record of setup interruptions.

Internal build 16 led Finder on 26 of 27 measures, including all 18 for folder navigation, and reached 3× on 21. Finder led the 1,000-file lookup median by 1.012 ms. Each app led three of the six extra comparisons. Rove’s lookup medians across the three sizes were 25.42, 21.85 and 25.04 ms.

Build 17 added reuse of all the hits from a narrow name query when typing more letters. It also started presenting matches that were ready at the end of the keyboard event. The lookup helper and frame checks stayed the same. The build 16 trials remain available separately for [navigation](archive/build-16/navigation.csv), [lookup](archive/build-16/selection.csv), [rechecks](archive/build-16/recheck.csv), [no preloading](archive/build-16/without-preload.csv) and [the palette](archive/build-16/palette.csv). Run `python3 -B benchmarks/report.py --results benchmarks/archive/build-16` to read them as tables.

The 27 main comparisons count the initial visit, median and p95 of each workload. Individual trials can cross over. In build 17, Rove reached the selected row sooner for 15 of 20 repeat prefixes at 1,000 files, 19 of 20 at 10,000 files and 20 of 20 at 50,000 files. These counts pair the same filenames across separately timed sessions. The extra sessions are reported separately.

Build 17 led Finder on all 27 main measures and the six extra comparisons. It reached 3× on 21 main measures. One repeat check was separated by less than 0.02 ms, well within normal run-to-run variation. Its samples remain available for [navigation](archive/build-17/navigation.csv), [lookup](archive/build-17/selection.csv), [rechecks](archive/build-17/recheck.csv), [no preloading](archive/build-17/without-preload.csv) and [the palette](archive/build-17/palette.csv). To check them together, run `python3 -B benchmarks/report.py --results benchmarks/archive/build-17`.

Build 18 adds Quick Open and records possible word initials in the existing index row. The Finder sessions use the same search field, prefixes and row timing rules as builds 16 and 17. The optional picker has a [separate comparison](QUICK_OPEN.md). Its first complete run led Finder in all 27 main comparisons, including a 0.150 ms margin on the 1,000-file lookup p95. It reached 3× in 21. Rove led all six extra comparisons with the app order reversed. The two additional medians were 18.59 and 16.98 ms in Rove, 27.75 and 26.77 ms in Finder. In the main session Rove reached the selected row sooner in 13 of 20 repeat pairs at 1,000 files, and all 20 at both larger sizes.

The [build 18 recordings](archive/build-18) include the first full comparison with fzf. Rove’s median across the 40 repeat queries was 20.34 ms. The fzf median was 18.41 ms. Each app led one of the two session medians. To regenerate all of the build 18 tables, run `python3 -B benchmarks/report.py --results benchmarks/archive/build-18`.

Build 19 focused on repeated project lookups. It added a short-lived subfolder index with background validation and started sharing the score for a leading folder term among sibling paths. Its [on-screen picker trials](archive/build-19/quick-open-visible.csv) measured a repeat median of 19.29 ms for Rove and 19.10 ms for fzf. Each led one session. In the [in-memory comparison](archive/build-19/quick-open-matcher.csv), the two-word query `ldg nr` took 2.45 ms in Rove and 2.34 ms in fzf. The [command palette presses](archive/build-19/palette.csv) are separate. We did not run another Finder comparison on this intermediate build.

Build 20 tries terms that reject a filename earlier on the next file. It can reuse a shared folder score regardless of where the path appears in the query. A failed literal match also gives the fuzzy matcher a starting position, saving a second scan of the same prefix. The search syntax, ranking rules, test queries and frame checks stayed the same.

The median across 33 repeated ⌘K presses went from 26.73 ms in [build 18](archive/build-18/palette.csv) to 20.34 ms in [build 19](archive/build-19/palette.csv) and 18.65 ms in [build 20](results/palette.csv). The three initial presses in build 20 took 49.98, 54.66 and 53.63 ms. These are separate runs and include the time taken by macOS and the display.

During the build 20 run, Finder’s first 10,000-file lookup session stopped after [four verified selections](archive/build-20/lookup-finder-10000-incomplete-1.csv). The fourth selection took 331.353 ms. On the way back the helper could not confirm the expected parent folder in the window title. We kept the first 11 completed sessions, checked the build fingerprint and restarted that lookup session. Only complete 21-query sessions contribute to lookup statistics.

Build 23 repeated all 19 Finder and Rove sessions. The [complete results](archive/build-23) show 26 of 27 main comparisons ahead of Finder and five of six extra checks. The first 1,000-file lookup took 0.395 ms longer in Rove, and the p95 in the first extra session took 2.150 ms longer. The strict comparison command correctly returned a nonzero status.

## Reproduce

Use the repository root on a Mac with a logged-in desktop, enough room for the test window and an Xcode toolchain. The comparison helper needs existing Accessibility, input-posting and Screen Recording access. These permissions are for the benchmark and are separate from everyday use of Rove. The helper targets the fixture windows. Leave them undisturbed during a run. It fails on an unexpected window or dataset.

### Rebuild the release chart

To see the archived results without running other apps, generate and open the self-contained HTML file. The release chart includes all command palette sessions and links to the source files for that build.

~~~sh
python3 -B benchmarks/release_chart.py 30 --html .build/Comparison/build-30.html
~~~

The [chart generator](release_chart.py) checks that the two builds match the startup comparison, each press appears in the planned order and every visible time in the new build also appears in the main report. App time ends when the palette finishes requesting focus and drawing. Visible time ends at the first stable frame. The two timers use the event timestamp and the clock immediately before posting the key, respectively. Neither timing is a fixed animation delay.

### Check the frame timing without opening any windows

The [frame tests](check_frames.swift) simulate a delayed filename, delayed clearing, a flicker, a blank row, a different name and an incomplete frame. The Python tests check that the imported rows agree with both signals.

~~~sh
mkdir -p .build/Comparison/frames
cp benchmarks/navigation.swift .build/Comparison/frames/main.swift
swiftc -O -D CHECK_FRAMES .build/Comparison/frames/main.swift benchmarks/check_frames.swift -o .build/Comparison/frames/verify
.build/Comparison/frames/verify
python3 -B -m unittest discover -s benchmarks
~~~

### Checking a transfer during refresh

The [split-transfer test](../script/verify_transfer.swift) checks which file actually moves. It needs Accessibility and keyboard event access. It verifies the app signature and runs a temporary copy with a separate bundle identifier, preferences and two generated folders. Leave the keyboard and pointer alone while it runs.

~~~sh
swift script/verify_transfer.swift dist/Rove.app
swift script/verify_transfer.swift --stacked dist/Rove.app
~~~

Add `--intel` to test the Intel executable from a universal build under Rosetta.

1. F6 moves **02 Payload.txt** into a folder with 15,002 items.
2. The test waits for the move on disk and an empty source list. It selects **01 Candidate.txt** and confirms that the destination still shows the old row count.
3. When the destination shows 15,003 items, the test reads the selected filename twice. It leaves that selection untouched and presses F6 to move the highlighted file back.
4. The test checks the names and bytes on both sides. **01 Candidate.txt** must move back. **02 Payload.txt** must remain in the destination.

Exit code 0 means the test verified the overlap and both files. Code 2 means the refresh was too fast to confirm the overlap. Repeat that run. Code 1 requires checking the reported error. The [automated selection tests](../Tests/RoveAppTests/SelectionContinuityTests.swift) also exercise the ordering directly, independent of how fast the folder loads.

### Run the Finder comparison

After building the app, the [comparison runner](compare.py) runs each pair back to back with the same files, includes both extra sessions and writes the CSVs, Markdown tables and offline chart to a new directory under **.build/Comparison**. Allow about 25 minutes. The generated inputs occupy 61,000 filesystem entries under **BenchmarkScratch**.

~~~sh
ROVE_UNIVERSAL=1 ./script/build_and_run.sh --build-only
python3 -B benchmarks/compare.py
~~~

Leave the keyboard and pointer idle. Once the helpers are compiled, keyboard or pointer activity interrupts the comparison before the next test keystroke. The helper checks event counts without recording the keys or pointer location.

Use **--plan** to print the order without opening windows. To resume an interrupted run, pass **--resume** followed by the printed run directory. The runner checks the build and helper fingerprints, keeps complete recordings and starts the interrupted session again. A tie or loss against Finder returns a nonzero exit code after the report is written. Published samples include the build fingerprint. Raw diagnostic logs stay local.

### Compare two Rove builds at short selection intervals

Use the generated fixtures from the main comparison and two trusted local builds. Leave the keyboard and pointer idle during the 64 runs.

~~~sh
python3 -B benchmarks/rapid_entry.py /path/to/previous/Rove.app dist/Rove.app \
  --out .build/Comparison/rapid-entry.csv
~~~

If interrupted, repeat the command with **--resume** and the same two apps. To include this table in a report, put the CSV beside the startup and reopening samples for that pair of builds. A single trial can also be run with the compiled helper and a delay in milliseconds.

~~~sh
.build/Comparison/navigation rove 50000 0 --open-after 100 dist/Rove.app
~~~

### Run individual sessions

~~~sh
ROVE_UNIVERSAL=1 ./script/build_and_run.sh --build-only
mkdir -p .build/Comparison
swiftc -O benchmarks/fixtures.swift -o .build/Comparison/make-fixtures
swiftc -O benchmarks/navigation.swift -o .build/Comparison/navigation
.build/Comparison/make-fixtures
~~~

The generator skips existing fixture folders. It writes only to **BenchmarkScratch** at the repository root. The benchmark logs can contain temporary paths. Publish only validated CSV output.

~~~sh
set -e
b=.build/Comparison
for n in 1000 10000 50000; do
  "$b/navigation" rove "$n" 20 > "$b/release-open-rove-$n.log"
  "$b/navigation" finder "$n" 20 --list > "$b/release-open-finder-$n.log"
  "$b/navigation" rove "$n" 20 --search > "$b/release-lookup-rove-$n.log"
  "$b/navigation" finder "$n" 20 --list --search > "$b/release-lookup-finder-$n.log"
  "$b/navigation" rove "$n" 2 --no-preload > "$b/release-plain-rove-$n.log"
done
~~~

To compare just Rove and Finder with those recordings, run the following command. It needs Python 3 and uses only the standard library.

~~~sh
python3 benchmarks/report.py --finder-only --logs .build/Comparison --results .build/MyFinderResults
~~~

For the optional two additional sessions, keep the same fixtures, then rerun the report command after these four runs.

~~~sh
set -e
b=.build/Comparison
mkdir -p "$b/Confirm"
"$b/navigation" rove 1000 20 --search > "$b/Confirm/lookup-1-rove.log"
"$b/navigation" finder 1000 20 --list --search > "$b/Confirm/lookup-1-finder.log"
"$b/navigation" finder 1000 20 --list --search > "$b/Confirm/lookup-2-finder.log"
"$b/navigation" rove 1000 20 --search > "$b/Confirm/lookup-2-rove.log"
~~~

For each additional app, open **BenchmarkScratch/RoveFixture1000** in a dedicated window, use the left pane and select **Records1000**. Keep the parent path visible. Use the actual process ID of that test app. The helper verifies its bundle identifier. Repeat at 10,000 and 50,000 files with matching paths. When the initial selection is one row above the folder, append **--down**. No third-party apps are included in this repository.

~~~sh
b=.build/Comparison
n=1000
"$b/navigation" fork "$n" 20 "$FORKLIFT_PID" > "$b/release-open-fork-$n.log"
"$b/navigation" marta "$n" 20 "$MARTA_PID" > "$b/release-open-marta-$n.log"
~~~

To validate the complete set and calculate Markdown tables, use the standard Python library. Save new runs separately from the checked-in samples.

~~~sh
python3 benchmarks/report.py --html .build/Comparison/benchmarks.html
python3 benchmarks/report.py --results benchmarks/archive/build-30 --html .build/Comparison/build-30.html
python3 benchmarks/report.py --logs .build/Comparison --results .build/MyResults
python3 benchmarks/report.py --results .build/MyResults
~~~

The first command reproduces the build 20 tables and creates an offline chart. Open **.build/Comparison/benchmarks.html** to explore all 21 trials by action and folder size. Switch between the initial run, median and p95. Open **All 27 comparisons with Finder** and choose any ratio to see that recording. Select **Find by name** and **1,000 files** to see both extra sessions for the current measurement. The second command reproduces [build 27](archive/build-27) including startup, the picker and the interval between selecting and opening a folder. The last two commands process a new comparison. The validator requires an initial sample plus 20 repeats per app and size, or two repeats for the preloading control. It rejects missing iterations, invalid timing ranges, missing transitions and unexpected filename targets.

Use `python3 benchmarks/report.py --check-finder` to compare Rove against Finder on each action and size. The check compares the unrounded initial time, repeat median and repeat p95 separately for all nine workloads. If **recheck.csv** is present, it checks the six additional measurements as well. It exits with an error on any tie or loss and lists every failed comparison. Add `--finder-only --results .build/MyFinderResults` to check your own two-app run.

Run `python3 -B benchmarks/test_report.py` to check the published tables against the recordings and test the validator on damaged copies of the data in memory.

To include the optional palette table in a new run, run `swift script/measure_palette.swift` three or six times from the repository root. Save each launch’s 12 **Visible frame ms** values in **.build/MyResults/palette.csv**, in the [same format](results/palette.csv), then rerun the last command.

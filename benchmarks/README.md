# macOS file manager comparison

These tests use real application windows on a single Mac. They time the actions that matter when moving through a folder tree. Internal search, sort, thumbnail and size timings are [reported separately](../README.md#performance).

**[Results for Rove 4.0.0](RESULTS.md)** · [Open and return samples](results/navigation.csv) · [Filename selection](results/selection.csv) · [Control without preloading](results/without-preload.csv) · [Command palette](results/palette.csv)

## Test system

- 29 December 2026, Apple M3 Pro, 36 GiB memory, local storage, macOS 27.2.1. All four applications ran natively on Apple silicon.
- Rove 4.0.0 build 11, Finder 27.2, [ForkLift 4.7.9](https://binarynights.com/) and [Marta 0.8.2](https://marta.sh/). Each comparison app uses its native list or table view. ForkLift and Marta use the active left pane.
- [Nimble Commander](https://magnumbytes.com/) did not produce a usable test window here. There is no score for it.
- A 1,200 × 720 point window, no pointer in the capture, a single app under test at a time. Rove has its inspector open. Finder uses list view. App-specific sidebar widths, row sizes, secondary columns, animations and thumbnail policies can differ.
- Each generated parent contains a single visible child. The children contain 1,000, 10,000 and 50,000 documents. Names and creation order are deterministic. Files have six extensions and payloads of 24–2,024 bytes. These small synthetic files do not model network drives, cloud-only documents or large media libraries.

## How to interpret the results

**Open a selected folder.** The helper selects the fixture in its parent and allows the window to settle. It submits the app’s normal open-selection key. This is ⌘↓ in Rove, Finder and ForkLift, and Return in Marta. The timer stops at the first qualifying frame showing the new filenames. The return action uses ⌘↑ or Backspace in Marta.

A session records an initial open followed by 20 repeat opens of the same folder and 20 returns. The first pair is reported separately. Sorting and selection occur in the application. We do not wait for unrelated thumbnail work or the recursive size queue to finish.

The selected-folder pause matters. Rove can use the inspector’s directory scan to populate its index before the first keypress. Repeated opens can also use its bounded history. Finder visits the child once to set list view before its initial timed open. The system disk cache remains warm for every app. No figure here measures cold boot or first-ever access to storage. A separate control turns off Rove’s inspector preloading and records an initial visit and two repeats.

**Select a file by name.** This compares two user workflows. Finder performs type-to-select. Rove filters and ranks the current folder. The helper sends a distinct lowercase prefix such as **ledger-00937**, with 55 ms between characters. It times the final keystroke through the first stable frame of the selected row. Time spent processing earlier keys can carry over. It verifies the actual filename and row geometry through Accessibility after sampling. A lookup misses the test if a different file is selected. This test does not measure Spotlight search, recursive search or time to type a whole query. In this environment Spotlight did not return the generated filenames, so no Spotlight time is reported.

**On-screen timing.** The [Swift helper](navigation.swift) uses the same monotonic timebase for posting keys and ScreenCaptureKit frame timestamps. It samples just the benchmark window and retains green-channel values in memory. It never writes screenshots or audio. A Finder or ForkLift title must identify the fixture. The helper checks the Rove window title too. For Marta, which uses a custom pane, on-device text recognition checks the fixture in the breadcrumb before the run, the first child and the parent at the end.

For navigation the helper compares the filename area at 36–74% of window height with the settled frame. It requires a change of at least 45 intensity levels in at least 200 pixels spread over three bands. Each band must have 36 changed pixels. At least 90% of these pixels in each band must be within 26 levels of the final image and stay there through the end of sampling. For filename selection it checks the verified row, requires at least 20 changed pixels and uses a 98% match. Weak or incomplete transitions fail. A slow navigation can extend the observation window up to 45 seconds. The settling wait is outside the measured interval.

Frame delivery, display refresh, other system activity and the capture itself affect the numbers. Runs are grouped by app and size. After optimizing the inspector, we repeated every Rove run using build 11 and kept the original comparison app recordings. The tables use one complete set per app. No OS caches were purged and no app was patched to skip work. The Rove helper copies the packaged app, gives the copy a temporary bundle ID and settings, removes its document and Services registrations and signs it locally. All comparisons include the UI. A ratio is the other app’s median divided by Rove’s median for that operation. The p95 is the nearest-rank 95th percentile of repeats. There is no combined speed score.

**Command palette.** A separate [Rove-only test](../script/measure_palette.swift) presses ⌘K and Escape 12 times in a new process. It looks for the palette’s selection highlight and light pixels in the center of the upper part of the window. It measures the first frame to cross both thresholds after each press. The first press from each of three launches is reported separately. The median and p95 use all 33 remaining presses. The app’s own drawing time excludes event delivery and display latency.

## Reproduce

Use the repository root on a Mac with a logged-in desktop, enough room for the test window and an Xcode toolchain. The comparison helper needs existing Accessibility, input-posting and Screen Recording access. These permissions are for the benchmark and are separate from everyday use of Rove. The helper targets the fixture windows. Leave them undisturbed during a run. It fails on an unexpected window or dataset.

~~~sh
ROVE_UNIVERSAL=1 ./script/build_and_run.sh --build-only
mkdir -p .build/Comparison
swiftc -O benchmarks/fixtures.swift -o .build/Comparison/make-fixtures
swiftc -O benchmarks/navigation.swift -o .build/Comparison/navigation
.build/Comparison/make-fixtures
~~~

The generator skips existing fixture folders. It writes only to **BenchmarkScratch** at the repository root. Allow space for 61,000 filesystem entries. The benchmark logs are local and can contain temporary paths. Publish only validated CSV output.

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
python3 benchmarks/report.py --logs .build/Comparison --results .build/MyResults
python3 benchmarks/report.py --results .build/MyResults
~~~

The first command reproduces the published tables and creates an offline chart. Open **.build/Comparison/benchmarks.html** to explore all 21 trials by action and folder size. Switch between the initial run, median and p95. The other commands process a new comparison. The validator requires an initial sample plus 20 repeats per app and size, or two repeats for the preloading control. It rejects missing iterations, invalid timing ranges, missing transitions and unexpected filename targets.

Run `python3 -B benchmarks/test_report.py` to check the published tables against the recordings and test the validator on damaged copies of the data in memory.

To include the optional palette table in a new run, run `swift script/measure_palette.swift` three times from the repository root. Save each launch’s 12 **Visible frame ms** values in **.build/MyResults/palette.csv**, in the [same format](results/palette.csv), then rerun the last command.

# Time to the first visible Spotlight result

With **This Mac** open, entering `TextEdit.app` took a median **32.64 ms** to highlight the correct result in build 34. An earlier, unpublished version of the same picker took **157.05 ms**. That is a 4.8× change for one warm, exact-name lookup on one Mac.

[All 32 trials](spotlight-34.csv) · [Test program](spotlight.swift) · [Search implementation](../Sources/Rove/SpotlightFiles.swift) · [Separate toolbar flicker test](../docs/BETA_REVIEW.md#searching-while-files-change)

| Query strategy | First trial per launch, ms | Warm median, ms | Warm range, ms | Warm trials |
| --- | ---: | ---: | ---: | ---: |
| Substring only, development baseline | 175.86, 154.72 | 157.05 | 139.40–231.28 | 14 |
| Prefix first, build 34 | 59.27, 43.45 | 32.64 | 29.48–43.81 | 14 |

On an Apple M3 Pro running macOS 27.2.1, we ran four sessions in this order — prefix, substring, substring, prefix. Each session used a fresh app process and eight identical lookups. We report the first trial separately. The OS caches and the Spotlight index stayed in place across launches. We pooled the remaining seven trials per session for each strategy.

## What changed

The baseline used a single Spotlight search for words anywhere in the filename. Build 34 can first ask Spotlight for names beginning with the first word, then expand the search to other positions. It skips that first pass for words under three characters. An exact filename can appear while the rest of the results are still being ranked.

This query favors the prefix strategy. A fragment in the middle of a name may take longer. The test stops timing at the first correct visible selection. It excludes opening the picker, subsequent ranking and opening the file. It does not measure index coverage, incremental typing speed or other apps. [Finder comparisons](README.md) use separate tasks and fixtures.

## Reproduce the build 34 measurement

Use a trusted copy of Rove on a Mac where Spotlight lists the built-in TextEdit app under `/System/Applications`. The test needs Accessibility, permission to post key events and Screen Recording access for the invoking tool. Leave the keyboard and pointer idle while it runs.

```sh
xcrun swift -O benchmarks/spotlight.swift dist/Rove.app
```

The program copies the app, removes file associations and services from the copy, assigns a temporary bundle ID and signs it locally. It opens a generated folder in an isolated profile. In each trial it opens **This Mac** with ⌥⌘F, verifies that the blank picker has focus and posts the full filename as one Unicode key event. Escape closes the picker. It never presses Return.

The timer starts just before that filename event. ScreenCaptureKit supplies display timestamps for the test window. The probe samples a 120 × 12 point strip inside the selected row. It finds the first frame in the final continuous sequence whose color differs from the settled highlight by less than half the distance from blank to highlighted. Accessibility independently checks the exact selected name and parent and confirms the strip is inside the row. The probe keeps aggregate colors and timestamps without saving screenshots.

`visible_ms` is the frame measurement. `selected_ax_ms` records when the separate Accessibility check first observed the row. Accessibility polling can lead or lag display. Use `--ax-only` before the app path to skip capture and obtain only that second metric.

The baseline was a development build. The published test can repeat the release measurement. The CSV includes both strategies for inspection. SHA-256 values refer to the executables before the harness re-signed its temporary copies.

| Source executable | SHA-256 |
| --- | --- |
| Substring only | `229389eec0544e34d1758e4ac64fc863c2b11456907dc9064095c5a27d5525ac` |
| Build 34 | `a802ceb53f5f5b753688fd8a594e3e2290dee1c67780a96ae435bc0c11021027` |

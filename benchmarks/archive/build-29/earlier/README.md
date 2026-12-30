# Earlier measurement with build 28

The first comparison used [Rove build 28](https://github.com/zcuric/Rove/tree/55f3b1fb33d04fa2235c8b1233b247bf6dceac1d). We kept these results separate when we found that a filename could be selected before the timed key arrived. Build 28 ran locally and was never a public download.

Rove led in **24 of the 27** main comparisons, including **21 at 3×**. All three losses were in the 1,000-file lookup. The median difference was about 0.04 ms.

| 1,000-file lookup | Rove (ms) | Finder (ms) |
| --- | ---: | ---: |
| First | 39.772 | 33.049 |
| Median of 20 repeats | 25.246 | 25.2045 |
| Repeat p95 | 35.148 | 34.798 |

An extra session stopped at its tenth lookup because the selected row showed no measurable change. Retrying stopped at the first lookup. In a separate check, typing `ledger-0093` could already select `Ledger-00937-north.md`. Checking the 21 prefixes in that folder found six for which the expected file could rank first before the last digit.

The [lookup log](initial-selection.csv) includes all 126 main observations and nine completed observations from the interrupted session. Missing observations have no assigned time. The [navigation](navigation.csv), [return](returns.csv) and [inspector-off](without-preload.csv) samples and [build fingerprint](build.json) belong to the same run.

For [build 29](../README.md), we started over. Both apps now receive targets ending in 8. The [preflight check](../../../check_lookup_targets.c) verifies all 63 prefixes with Rove’s ranking code before measuring either app. The benchmark still requires a visible change and the correct selected filename.

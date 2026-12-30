# Filename search in build 23

For the latest picker measurements, see [build 30 with fzf](archive/build-30/QUICK_OPEN.md). The language comparison below uses the build 23 scoring rules.

Rove scores filenames in C and uses Swift for query handling, the index cache and the interface. In this build, Quick Open finds all 50,000 matches for `ldgr`, ranks them and returns the best 200 in **1.01 ms on average**. The previous [build 20 measurement](QUICK_OPEN.md#matching-in-memory) took 1.51 ms.

The measurements below are from an Apple M3 Pro with 36 GiB of memory running macOS 27.2.1 on 29 December 2026. They exclude window drawing, display latency and the initial directory scan.

## Quick Open and fzf

The [same six searches](quick_open.swift) ran on 50,000 generated names. All six counts agreed, and every result Rove returned was in the corresponding fzf result set. Both tools used their own ranking rules. Each column gives mean milliseconds per query.

| Query | Matches | Rove build 20 | Rove build 23 | fzf 0.74.4 |
| --- | ---: | ---: | ---: | ---: |
| `ledger-40137` | 1 | 0.03671 | 0.03656 | 0.70 |
| `ldgr40137` | 1 | 0.03632 | 0.03599 | 0.48 |
| `ldgr` | 50,000 | 1.50947 | 1.00942 | 2.63 |
| `ldg nr` | 6,252 | 1.50529 | 1.32804 | 2.59 |
| `^ledger-4 !inbox` | 8,749 | 0.78138 | 0.62748 | 1.35 |
| `nrt .txt$` | 2,084 | 0.33635 | 0.32529 | 0.99 |

[Build 23 samples and iteration counts](results/quick-open-build-23.csv) · [Earlier run](results/quick-open-matcher.csv) · [Reproduction and timing details](QUICK_OPEN.md#matching-in-memory)

The biggest improvements came on common terms. The [matcher](../Sources/CRove/Index.c) stores folded names up to 63 bytes long with their length in spare bits in the existing 72-byte row. Longer names use a length scan. Both paths use the folded UTF-8 byte length, which can differ from the original spelling. Knowing the last possible start position bounds the work for both literal and fuzzy queries. The matcher still checks later occurrences for a better contiguous match.

Build 20 and build 23 ran in separate sessions. Timing noise can exceed the tiny differences on the two one-result searches. The fzf column is from the build 23 session. The [earlier on-screen comparison](QUICK_OPEN.md#typing-in-the-picker) includes input and rendering.

## Would Rust or Blood help?

To find out which costs a language change might affect, we compiled the [production C scoring function](../Sources/CRove/Index.c), a [Rust implementation](scoring/scores.rs) and a [Blood implementation](scoring/src/probe.blood) into one executable. The comparison uses the same pre-folded ASCII filenames and query bytes in all three implementations. Each call writes all 50,000 scores to a preallocated output buffer. The [driver](scoring/compare.c) verifies every score against Rove after stopping the clock and aborts on a mismatch or runtime trap.

The table reports median times in milliseconds per 50,000 scores. The last row measures all ten queries in one round.

| Query | Rove C | Rust | Blood |
| --- | ---: | ---: | ---: |
| `l` | 0.117 | 0.084 | 0.070 |
| `ledger` | 0.291 | 0.249 | 0.170 |
| `north` | 0.621 | 0.607 | 0.357 |
| `end` | 1.252 | 1.180 | 0.801 |
| `ldgr` | 0.690 | 1.087 | 0.454 |
| `lnt` | 0.902 | 1.209 | 0.431 |
| `ldgr40137` | 1.190 | 1.312 | 1.556 |
| `998` | 0.832 | 0.802 | 0.478 |
| `zzz` | 0.296 | 0.445 | 0.080 |
| `ledger-00000-north.txt` | 0.878 | 0.721 | 1.590 |
| **Ten queries** | **7.091** | **7.754** | **6.040** |

Blood saved 1.05 ms across the ten calls. Rove was quickest on `ldgr40137`, and Rust was quickest on the complete filename. These are three implementations with different standard libraries and optimizations. Rove also supports Unicode inside the measured function. The prototypes only handle ASCII. The test deliberately runs every name through the scorer, bypassing Rove’s usual candidate rejection, index reuse and top-result selection. This is why a sparse query can take longer here than in the complete Quick Open benchmark.

These results support keeping the native UI and the current search implementation. A replacement would need to demonstrate a benefit on mixed-language directories and the whole user interaction. [Blood’s project documentation](https://github.com/anomalyco/blood) also describes its early development status and compatibility limits. Neither Rust nor Blood is an app dependency.

### Reproduce

On Apple silicon with Xcode selected, fzf, rustc and Blood on PATH, run the commands below from the repository root. The tools used here were Apple Clang 21.0.0, rustc 1.95.0 and Blood 0.0.25.

```sh
./benchmarks/quick_open.sh
./benchmarks/scoring/run.sh
```

The second script prints the location of the compiled binary. Run it twice more to collect three sessions. Each session warms up for six rounds, measures 75 rounds, and rotates both query order and implementation order. The table gives the median of the three session medians. Each total is computed from full rounds before taking the median. [All 99 rows of medians and p95s](results/name-scoring.csv) are available for inspection.

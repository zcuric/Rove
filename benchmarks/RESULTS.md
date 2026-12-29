# Rove 0.1.0 beta measurements

See the [test method and raw samples](README.md) for what each operation includes.
A ratio above 1 means Rove took less time. Values below 1 favor the other app.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 6.90× | 13.37× | 7.39× |
| Open folder | 10,000 | 6.23× | 15.29× | 8.42× |
| Open folder | 50,000 | 6.57× | 20.75× | 15.99× |
| Go to parent | 1,000 | 9.78× | 6.28× | 5.15× |
| Go to parent | 10,000 | 9.42× | 6.79× | 5.61× |
| Go to parent | 50,000 | 5.27× | 5.98× | 4.66× |
| Find by name | 1,000 | 1.34× | 1.45× | 1.54× |
| Find by name | 10,000 | 2.34× | 2.17× | 1.94× |
| Find by name | 50,000 | 23.28× | 45.31× | 36.66× |

Rove was faster in **27 of 27** comparisons and reached 3× in **21 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 19.98 | 10.65 | 20.34 | — |
| 1,000 | Finder | 137.85 | 142.39 | 150.29 | 13.37× |
| 1,000 | ForkLift | 291.66 | 153.07 | 184.38 | 14.37× |
| 1,000 | Marta | 241.85 | 219.34 | 236.55 | 20.59× |
| 10,000 | Rove | 25.56 | 10.78 | 20.37 | — |
| 10,000 | Finder | 159.14 | 164.82 | 171.63 | 15.29× |
| 10,000 | ForkLift | 712.69 | 431.71 | 458.88 | 40.05× |
| 10,000 | Marta | 1,915.84 | 1,852.00 | 1,916.73 | 171.83× |
| 50,000 | Rove | 42.09 | 12.71 | 20.07 | — |
| 50,000 | Finder | 276.63 | 263.72 | 320.91 | 20.75× |
| 50,000 | ForkLift | 4,267.13 | 2,203.24 | 2,303.08 | 173.38× |
| 50,000 | Marta | 10,786.49 | 10,782.29 | 10,878.71 | 848.50× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 8.43 | 13.77 | 19.61 | — |
| 1,000 | Finder | 82.45 | 86.41 | 101.07 | 6.28× |
| 1,000 | ForkLift | 85.97 | 89.67 | 112.21 | 6.51× |
| 1,000 | Marta | 31.05 | 22.46 | 31.91 | 1.63× |
| 10,000 | Rove | 10.66 | 12.37 | 16.55 | — |
| 10,000 | Finder | 100.41 | 83.95 | 92.88 | 6.79× |
| 10,000 | ForkLift | 283.68 | 263.73 | 282.44 | 21.33× |
| 10,000 | Marta | 34.94 | 24.14 | 28.67 | 1.95× |
| 50,000 | Rove | 16.59 | 14.83 | 23.40 | — |
| 50,000 | Finder | 87.43 | 88.75 | 109.13 | 5.98× |
| 50,000 | ForkLift | 1,505.29 | 1,430.68 | 1,517.56 | 96.46× |
| 50,000 | Marta | 41.30 | 30.47 | 38.42 | 2.05× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 16.09 | 17.99 | 19.83 | — |
| 1,000 | Finder | 21.62 | 26.09 | 30.48 | 1.45× |
| 10,000 | Rove | 16.62 | 19.98 | 28.17 | — |
| 10,000 | Finder | 38.95 | 43.45 | 54.54 | 2.17× |
| 50,000 | Rove | 32.12 | 22.01 | 33.17 | — |
| 50,000 | Finder | 747.92 | 997.07 | 1,216.08 | 45.31× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 63.63 | 20.73 | 11.00 |
| 10,000 | 55.51 | 10.90 | 5.21 |
| 50,000 | 162.88 | 6.54 | 14.73 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 24.16 | 21.38 | 29.46 |
| 1 | Finder | 30.04 | 26.68 | 31.43 |
| 2 | Finder | 25.36 | 28.14 | 37.14 |
| 2 | Rove | 16.66 | 20.32 | 32.79 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 49.98, 54.66, 53.63 | 33 | 18.65 | 32.98 |

### Quick Open and fzf on 50,000 names

Both pickers were open. Times run from the final key to a stable, verified selection in ms.
Each session has 20 repeats per app. [Method, limits and raw samples](QUICK_OPEN.md)

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 28.21 | 18.98 | 24.95 |
| 1 | fzf | 20.43 | 19.50 | 26.02 |
| 2 | fzf | 25.48 | 19.03 | 22.52 |
| 2 | Rove | 13.52 | 19.96 | 29.75 |

Mean in-memory query times in ms. Rove counts all matches and returns the best 200.
fzf uses its own ranking and benchmark mode. These timings exclude the UI.

| Query | Matches | Rove | fzf |
| :--- | ---: | ---: | ---: |
| `ledger-40137` | 1 | 0.03671 | 0.63 |
| `ldgr40137` | 1 | 0.03632 | 0.45 |
| `ldgr` | 50,000 | 1.50947 | 2.25 |
| `ldg nr` | 6,252 | 1.50529 | 2.37 |
| `^ledger-4 !inbox` | 8,749 | 0.78138 | 1.27 |
| `nrt .txt$` | 2,084 | 0.33635 | 0.88 |

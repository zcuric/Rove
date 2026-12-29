# Rove 4.0.0 measurements

See the [test method and raw samples](README.md) for what each operation includes.
A ratio above 1 means Rove took less time. Values below 1 favor the other app.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 38.72 | 33.49 | 47.39 | — |
| 1,000 | Finder | 148.95 | 148.57 | 167.50 | 4.44× |
| 1,000 | ForkLift | 291.66 | 153.07 | 184.38 | 4.57× |
| 1,000 | Marta | 241.85 | 219.34 | 236.55 | 6.55× |
| 10,000 | Rove | 27.33 | 36.85 | 41.92 | — |
| 10,000 | Finder | 197.32 | 146.17 | 170.34 | 3.97× |
| 10,000 | ForkLift | 712.69 | 431.71 | 458.88 | 11.71× |
| 10,000 | Marta | 1915.84 | 1852.00 | 1916.73 | 50.26× |
| 50,000 | Rove | 35.88 | 33.48 | 45.27 | — |
| 50,000 | Finder | 352.04 | 272.70 | 389.98 | 8.15× |
| 50,000 | ForkLift | 4267.13 | 2203.24 | 2303.08 | 65.81× |
| 50,000 | Marta | 10786.49 | 10782.29 | 10878.71 | 322.05× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 32.83 | 22.85 | 38.48 | — |
| 1,000 | Finder | 90.97 | 95.06 | 125.11 | 4.16× |
| 1,000 | ForkLift | 85.97 | 89.67 | 112.21 | 3.92× |
| 1,000 | Marta | 31.05 | 22.46 | 31.91 | 0.98× |
| 10,000 | Rove | 30.49 | 25.26 | 34.15 | — |
| 10,000 | Finder | 95.50 | 86.55 | 116.55 | 3.43× |
| 10,000 | ForkLift | 283.68 | 263.73 | 282.44 | 10.44× |
| 10,000 | Marta | 34.94 | 24.14 | 28.67 | 0.96× |
| 50,000 | Rove | 29.01 | 23.90 | 40.15 | — |
| 50,000 | Finder | 92.29 | 105.41 | 128.05 | 4.41× |
| 50,000 | ForkLift | 1505.29 | 1430.68 | 1517.56 | 59.85× |
| 50,000 | Marta | 41.30 | 30.47 | 38.42 | 1.27× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 70.43 | 52.35 | 86.74 | — |
| 1,000 | Finder | 36.29 | 27.21 | 41.78 | 0.52× |
| 10,000 | Rove | 25.02 | 50.33 | 102.50 | — |
| 10,000 | Finder | 54.78 | 48.87 | 77.12 | 0.97× |
| 50,000 | Rove | 111.05 | 56.97 | 107.51 | — |
| 50,000 | Finder | 864.56 | 776.20 | 873.98 | 13.62× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 83.01 | 31.84 | 35.59 |
| 10,000 | 86.62 | 42.14 | 29.89 |
| 50,000 | 162.91 | 29.81 | 30.18 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 62.42, 59.13, 59.46 | 33 | 29.97 | 41.58 |

# Rove 4.0.0 measurements

See the [test method and raw samples](README.md) for what each operation includes.
A ratio above 1 means Rove took less time. Values below 1 favor the other app.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 46.00 | 38.69 | 47.70 | — |
| 1,000 | Finder | 148.95 | 148.57 | 167.50 | 3.84× |
| 1,000 | ForkLift | 291.66 | 153.07 | 184.38 | 3.96× |
| 1,000 | Marta | 241.85 | 219.34 | 236.55 | 5.67× |
| 10,000 | Rove | 45.18 | 38.39 | 46.55 | — |
| 10,000 | Finder | 197.32 | 146.17 | 170.34 | 3.81× |
| 10,000 | ForkLift | 712.69 | 431.71 | 458.88 | 11.25× |
| 10,000 | Marta | 1,915.84 | 1,852.00 | 1,916.73 | 48.24× |
| 50,000 | Rove | 41.26 | 36.94 | 47.12 | — |
| 50,000 | Finder | 352.04 | 272.70 | 389.98 | 7.38× |
| 50,000 | ForkLift | 4,267.13 | 2,203.24 | 2,303.08 | 59.64× |
| 50,000 | Marta | 10,786.49 | 10,782.29 | 10,878.71 | 291.87× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 25.21 | 23.19 | 33.78 | — |
| 1,000 | Finder | 90.97 | 95.06 | 125.11 | 4.10× |
| 1,000 | ForkLift | 85.97 | 89.67 | 112.21 | 3.87× |
| 1,000 | Marta | 31.05 | 22.46 | 31.91 | 0.97× |
| 10,000 | Rove | 30.02 | 28.18 | 34.59 | — |
| 10,000 | Finder | 95.50 | 86.55 | 116.55 | 3.07× |
| 10,000 | ForkLift | 283.68 | 263.73 | 282.44 | 9.36× |
| 10,000 | Marta | 34.94 | 24.14 | 28.67 | 0.86× |
| 50,000 | Rove | 41.78 | 24.67 | 38.57 | — |
| 50,000 | Finder | 92.29 | 105.41 | 128.05 | 4.27× |
| 50,000 | ForkLift | 1,505.29 | 1,430.68 | 1,517.56 | 57.99× |
| 50,000 | Marta | 41.30 | 30.47 | 38.42 | 1.24× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 32.13 | 33.43 | 64.23 | — |
| 1,000 | Finder | 36.29 | 27.21 | 41.78 | 0.81× |
| 10,000 | Rove | 34.23 | 31.50 | 43.63 | — |
| 10,000 | Finder | 54.78 | 48.87 | 77.12 | 1.55× |
| 50,000 | Rove | 38.70 | 29.80 | 48.48 | — |
| 50,000 | Finder | 864.56 | 776.20 | 873.98 | 26.05× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 83.83 | 45.78 | 30.01 |
| 10,000 | 93.01 | 41.69 | 33.95 |
| 50,000 | 172.70 | 30.86 | 46.00 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 74.02, 77.39, 67.44 | 33 | 32.91 | 46.11 |

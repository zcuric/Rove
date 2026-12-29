# Rove 4.0.1 measurements

See the [test method and raw samples](README.md) for what each operation includes.
A ratio above 1 means Rove took less time. Values below 1 favor the other app.

### Finder time divided by Rove time

The 3× target means Rove took at most one third of Finder’s time.
The initial run, median and p95 are counted separately. Any extra lookup sessions are separate.

| Action | Files | Initial | Repeat median | Repeat p95 |
| :--- | ---: | ---: | ---: | ---: |
| Open folder | 1,000 | 5.42× | 7.55× | 5.36× |
| Open folder | 10,000 | 5.68× | 8.24× | 5.02× |
| Open folder | 50,000 | 11.61× | 7.13× | 6.59× |
| Go to parent | 1,000 | 4.64× | 4.87× | 4.42× |
| Go to parent | 10,000 | 2.15× | 4.20× | 2.23× |
| Go to parent | 50,000 | 2.26× | 2.23× | 2.00× |
| Find by name | 1,000 | 1.03× | 1.38× | 1.38× |
| Find by name | 10,000 | 2.25× | 2.34× | 1.77× |
| Find by name | 50,000 | 30.75× | 34.67× | 28.86× |

Rove was faster in **27 of 27** comparisons and reached 3× in **16 of 27**.
Counts use the recorded values before rounding.

### Open the selected folder

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 24.22 | 18.45 | 27.95 | — |
| 1,000 | Finder | 131.30 | 139.32 | 149.85 | 7.55× |
| 1,000 | ForkLift | 291.66 | 153.07 | 184.38 | 8.30× |
| 1,000 | Marta | 241.85 | 219.34 | 236.55 | 11.89× |
| 10,000 | Rove | 29.07 | 21.00 | 35.62 | — |
| 10,000 | Finder | 165.10 | 173.07 | 178.88 | 8.24× |
| 10,000 | ForkLift | 712.69 | 431.71 | 458.88 | 20.56× |
| 10,000 | Marta | 1,915.84 | 1,852.00 | 1,916.73 | 88.19× |
| 50,000 | Rove | 23.97 | 38.41 | 46.06 | — |
| 50,000 | Finder | 278.27 | 273.67 | 303.61 | 7.13× |
| 50,000 | ForkLift | 4,267.13 | 2,203.24 | 2,303.08 | 57.37× |
| 50,000 | Marta | 10,786.49 | 10,782.29 | 10,878.71 | 280.74× |

### Navigate back to the parent

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 16.13 | 17.78 | 21.90 | — |
| 1,000 | Finder | 74.83 | 86.55 | 96.88 | 4.87× |
| 1,000 | ForkLift | 85.97 | 89.67 | 112.21 | 5.04× |
| 1,000 | Marta | 31.05 | 22.46 | 31.91 | 1.26× |
| 10,000 | Rove | 42.12 | 18.74 | 41.82 | — |
| 10,000 | Finder | 90.56 | 78.62 | 93.34 | 4.20× |
| 10,000 | ForkLift | 283.68 | 263.73 | 282.44 | 14.07× |
| 10,000 | Marta | 34.94 | 24.14 | 28.67 | 1.29× |
| 50,000 | Rove | 36.20 | 38.23 | 45.73 | — |
| 50,000 | Finder | 81.78 | 85.28 | 91.44 | 2.23× |
| 50,000 | ForkLift | 1,505.29 | 1,430.68 | 1,517.56 | 37.42× |
| 50,000 | Marta | 41.30 | 30.47 | 38.42 | 0.80× |

### Type a unique filename prefix

Times in milliseconds. One initial sample and 20 repeats per app and size.

| Files | App | Initial | Repeat median | Repeat p95 | App median ÷ Rove median |
| ---: | :--- | ---: | ---: | ---: | ---: |
| 1,000 | Rove | 17.73 | 18.07 | 22.41 | — |
| 1,000 | Finder | 18.34 | 25.02 | 30.94 | 1.38× |
| 10,000 | Rove | 20.30 | 18.11 | 26.68 | — |
| 10,000 | Finder | 45.72 | 42.32 | 47.20 | 2.34× |
| 50,000 | Rove | 20.54 | 18.95 | 23.89 | — |
| 50,000 | Finder | 631.75 | 656.81 | 689.43 | 34.67× |

### Control with inspector preloading disabled

Each row starts a new Rove process. The initial reading is a single sample.
The next two opens can use the normal history cache. Disk caches are left intact.

| Files | First open (ms) | Repeat 1 (ms) | Repeat 2 (ms) |
| ---: | ---: | ---: | ---: |
| 1,000 | 79.18 | 17.81 | 41.91 |
| 10,000 | 57.15 | 34.80 | 19.55 |
| 50,000 | 129.13 | 22.27 | 23.64 |

### Repeat the 1,000-file lookup in both orders

Two additional sessions in milliseconds. Each app has one initial lookup and 20 repeats per session.
Rows follow test order. These samples are separate from the main tables.

| Session | App | Initial | Repeat median | Repeat p95 |
| ---: | :--- | ---: | ---: | ---: |
| 1 | Rove | 20.22 | 19.77 | 27.86 |
| 1 | Finder | 24.69 | 27.18 | 37.65 |
| 2 | Finder | 20.40 | 27.19 | 37.24 |
| 2 | Rove | 13.11 | 18.26 | 22.62 |

### Show the command palette

Elapsed time from ⌘K to the first visible frame. Each launch starts a new Rove process.

| First press by launch (ms) | Further presses | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| 74.59, 51.95, 66.11 | 33 | 17.34 | 26.05 |

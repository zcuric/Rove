#ifndef ROVE_SIZES_H
#define ROVE_SIZES_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    int64_t bytes;
    int64_t files;
    int64_t skipped;
} RoveSizeStats;

// Called synchronously between reads. Return false to cancel the walk.
typedef bool (*RoveSizeTick)(void *context, RoveSizeStats totals, bool directComplete);
// Optional, synchronous lookup of an already counted direct child.
typedef bool (*RoveSizeReuse)(void *context, const char *name, RoveSizeStats *cached);
int rove_measure(const char *root, RoveSizeStats *totals, RoveSizeTick tick, RoveSizeReuse reuse, void *context);

#endif

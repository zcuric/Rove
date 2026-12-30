// Make sure the final character actually changes the selected filename.
// Run outside the timed sessions on the same fixtures, with Rove's matcher.
#include "CRove.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

static int firstMatch(const RoveIndex *index, const char *term, char path[MAXPATHLEN]) {
    RoveQuery *query = rove_query_create(1, true, true, 0, INT64_MAX, -INFINITY, INFINITY);
    if (!query) return -1;
    int count = -1;
    if (rove_query_add(query, RoveFuzzy, term)) {
        rove_evaluate(query, index, 0, rove_count(index));
        count = (int)rove_match_count(query);
        if (count > 0) {
            RoveHit first;
            rove_ranked(query, &first);
            rove_read(index, first.row, path);
        }
    }
    rove_query_destroy(query);
    return count;
}

static bool checkFolder(const RoveIndex *index, int count) {
    for (int i = 0; i <= 20; i++) {
        const int number = ((count * 4 / 5 + 130 + i * 7910) % count) + 8;
        char prefix[32], term[32], before[MAXPATHLEN], after[MAXPATHLEN];
        snprintf(prefix, sizeof(prefix), "ledger-%04d", number / 10);
        snprintf(term, sizeof(term), "ledger-%05d", number);
        const int prior = firstMatch(index, prefix, before);
        const int matches = firstMatch(index, term, after);
        // A suffix can also match fuzzily. The first result must have the unique literal prefix.
        if (matches < 1 || prior <= matches) {
            fprintf(stderr, "Unexpected match counts for %s in %d files (%d, %d)\n", term, count, prior, matches);
            return false;
        }
        const char *name = strrchr(after, '/');
        if (!name || strncasecmp(name + 1, term, strlen(term)) != 0 || !strcmp(before, after)) {
            fprintf(stderr, "No verified selection change for %s in %d files\n", term, count);
            return false;
        }
    }
    return true;
}

int main(void) {
    int sizes[] = {1000, 10000, 50000};
    for (size_t s = 0; s < sizeof(sizes) / sizeof(sizes[0]); s++) {
        int count = sizes[s];
        char folder[MAXPATHLEN], root[MAXPATHLEN];
        snprintf(folder, sizeof(folder), "BenchmarkScratch/RoveFixture%d/Records%d", count, count);
        if (!realpath(folder, root)) return 1;
        RoveIndex *index = rove_create(root, false, false);
        if (!index) return 1;
        int progress;
        do {
            progress = rove_step(index);
        } while (progress > 0);
        bool valid = progress == 0 && rove_count(index) == (uint32_t)count && !rove_skipped(index)
                     && checkFolder(index, count);
        if (!valid) fprintf(stderr, "Invalid %d-file fixture (%d, %u, %u)\n",
                             count, progress, rove_count(index), rove_skipped(index));
        rove_destroy(index);
        if (!valid) return 1;
    }
    puts("Verified 63 changes of selected filename before timing.");
    return 0;
}

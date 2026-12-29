#include "CRove.h"
#include <stdlib.h>
#include <string.h>

// The Swift side packs the folded UTF-8 once. Sorting moves small offsets,
// keeping URL construction and string allocation out of the comparison loop.
typedef struct {
    const unsigned char *names;
    bool ascending, group;
} SortContext;

static inline bool digit(unsigned char c) { return c >= '0' && c <= '9'; }
static inline unsigned char lower(unsigned char c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }

static int natural(const unsigned char *a, const unsigned char *b) {
    int tiebreaker = 0;
    while (*a && *b) {
        if (digit(*a) && digit(*b)) {
            const unsigned char *l = a, *r = b;
            while (*a == '0') ++a;
            while (*b == '0') ++b;
            const unsigned char *x = a, *y = b;
            while (digit(*a)) ++a;
            while (digit(*b)) ++b;
            // Compare as decimal strings, so even 100-digit runs cannot overflow.
            if (a - x != b - y) return (a - x < b - y) ? -1 : 1;
            int diff = memcmp(x, y, (size_t)(a - x));
            if (diff) return diff < 0 ? -1 : 1;
            if (!tiebreaker && (a - l) != (b - r)) tiebreaker = a - l < b - r ? -1 : 1;
        } else {
            int diff = (int)lower(*a) - lower(*b);
            if (diff) return diff;
            if (!tiebreaker) tiebreaker = (int)*a - *b;
            ++a;
            ++b;
        }
    }
    return *a == *b ? tiebreaker : (int)*a - *b;
}

static int compareNames(void *context, const void *left, const void *right) {
    const SortContext *sort = context;
    const RoveNameRow *a = left, *b = right;
    if (sort->group && a->directory != b->directory) return a->directory ? -1 : 1;
    int order = natural(sort->names + a->name, sort->names + b->name);
    if (!order) return (a->index > b->index) - (a->index < b->index);
    return sort->ascending ? order : -order;
}

void rove_name_order(RoveNameRow *rows, size_t count, const uint8_t *names, bool ascending, bool foldersFirst) {
    SortContext context = {names, ascending, foldersFirst};
    qsort_r(rows, count, sizeof(RoveNameRow), &context, compareNames);
}

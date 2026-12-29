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

// Build only the leading bytes needed for a quick comparison.
// Numbers share a marker between '/' and ':', followed by their significant
// length and digits. Ties still use the full natural comparison, including
// case and leading zeros. Very long runs share a key and fall back too.
static void nameKey(RoveNameRow *row, const unsigned char *p) {
    unsigned char *key = row->key;
    memset(key, 0, sizeof(row->key));
    unsigned i = 0;
    while (i < sizeof(row->key) && *p) {
        if (!digit(*p)) {
            key[i++] = lower(*p++);
            continue;
        }
        key[i++] = '0';
        if (i == sizeof(row->key)) break;
        while (*p == '0') ++p;
        const unsigned char *start = p;
        while (digit(*p)) ++p;
        size_t count = (size_t)(p - start);
        key[i++] = count < UINT8_MAX ? (uint8_t)count : UINT8_MAX;
        if (count >= UINT8_MAX) break;
        while (i < sizeof(row->key) && start < p) key[i++] = *start++;
    }
}

// Use the key space for the parts that vary across the directory. Only
// skip identical bytes. Back up over digits so 123 and 1234 are compared
// as complete numbers and the fallback can still break ties on padding.
static size_t commonStart(const RoveNameRow *rows, size_t count, const uint8_t *names) {
    const uint8_t *first = names + rows[0].name;
    size_t shared = strlen((const char *)first);
    for (size_t i = 1; i < count && shared; ++i) {
        const uint8_t *p = names + rows[i].name;
        size_t n = 0;
        while (n < shared && first[n] == p[n]) ++n;
        shared = n;
    }
    while (shared && digit(first[shared - 1])) --shared;
    return shared;
}

static int compareNames(void *context, const void *left, const void *right) {
    const SortContext *sort = context;
    const RoveNameRow *a = left, *b = right;
    if (sort->group && a->directory != b->directory) return a->directory ? -1 : 1;
    int order = memcmp(a->key, b->key, sizeof(a->key));
    if (!order) order = natural(sort->names + a->name, sort->names + b->name);
    if (!order) return (a->index > b->index) - (a->index < b->index);
    return sort->ascending ? order : -order;
}

void rove_name_order(RoveNameRow *rows, size_t count, const uint8_t *names, bool ascending, bool foldersFirst) {
    if (count < 2) return;
    size_t start = commonStart(rows, count, names);
    for (size_t i = 0; i < count; ++i) nameKey(&rows[i], names + rows[i].name + start);
    SortContext context = {names, ascending, foldersFirst};
    qsort_r(rows, count, sizeof(RoveNameRow), &context, compareNames);
}

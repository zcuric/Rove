#include "CRove.h"
#include <stdlib.h>
#include <string.h>

// Both the index and Swift's standalone sort provide offsets into packed UTF-8.
// Sorting moves those offsets instead of entire file records.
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

// Directory grouping precedes the name and stays ascending in both directions.
static inline uint8_t prefixByte(const SortContext *sort, const RoveNameRow *row, int depth) {
    if (depth < 0) return !row->directory;
    return sort->ascending ? row->key[depth] : (uint8_t)~row->key[depth];
}

// Most-significant-byte radix sort over the existing natural keys. Each
// level partitions one differing byte. All groups share a single scratch
// buffer, and recursion is bounded by the key length plus the folder flag.
static void orderBuckets(RoveNameRow *rows, size_t count, SortContext *sort, int depth, RoveNameRow *spare) {
    if (count < 2) return;
    if (count < 20) {
        for (size_t i = 1; i < count; ++i) {
            RoveNameRow moving = rows[i];
            size_t j = i;
            while (j && compareNames(sort, &moving, &rows[j - 1]) < 0) {
                rows[j] = rows[j - 1];
                --j;
            }
            rows[j] = moving;
        }
        return;
    }
    for (; depth < (int)sizeof(rows->key); ++depth) {
        uint8_t firstByte = prefixByte(sort, rows, depth);
        size_t same = 1;
        while (same < count && prefixByte(sort, &rows[same], depth) == firstByte) ++same;
        if (same == count) continue;
        uint32_t end[256] = {0}, next[256];
        end[firstByte] = (uint32_t)same;
        for (size_t i = same; i < count; ++i) ++end[prefixByte(sort, &rows[i], depth)];
        uint32_t total = 0;
        for (unsigned i = 0; i < 256; ++i) {
            next[i] = total;
            total += end[i];
            end[i] = total;
        }
        for (size_t i = 0; i < count; ++i) {
            uint8_t byte = prefixByte(sort, &rows[i], depth);
            spare[next[byte]++] = rows[i];
        }
        memcpy(rows, spare, count * sizeof(*rows));
        for (unsigned i = 0; i < 256; ++i) {
            uint32_t first = i ? end[i - 1] : 0;
            size_t length = end[i] - first;
            if (length > 1) orderBuckets(rows + first, length, sort, depth + 1, spare);
        }
        return;
    }
    // A series can share all 20 key bytes even when another series in the
    // same folder has a different prefix. Build one local key before falling
    // back to the full comparator for long numbers, case and padding.
    size_t shared = commonStart(rows, count, sort->names);
    if (shared) {
        for (size_t i = 0; i < count; ++i) nameKey(&rows[i], sort->names + rows[i].name + shared);
    }
    qsort_r(rows, count, sizeof(*rows), sort, compareNames);
}

void rove_name_order(RoveNameRow *rows, size_t count, const uint8_t *names, bool ascending, bool foldersFirst) {
    if (count < 2) return;
    size_t start = commonStart(rows, count, names);
    for (size_t i = 0; i < count; ++i) nameKey(&rows[i], names + rows[i].name + start);
    SortContext context = {names, ascending, foldersFirst};
    // Bound temporary memory even for very large flat folders. The original
    // comparator also handles small lists and allocation failure.
    RoveNameRow *spare = NULL;
    if (count >= 512 && count <= (8 * 1024 * 1024) / sizeof(*rows)) {
        spare = malloc(count * sizeof(*rows));
    }
    if (!spare) {
        qsort_r(rows, count, sizeof(*rows), &context, compareNames);
        return;
    }
    orderBuckets(rows, count, &context, foldersFirst ? -1 : 0, spare);
    free(spare);
}

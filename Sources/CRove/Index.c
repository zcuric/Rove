#include "CRove.h"

#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>

// Keep names once per component. Full paths and Foundation objects are only
// assembled for rows displayed by the caller.
typedef struct {
    uint64_t nameMask;
    double modified;
    int64_t size;
    double created, accessed, added;
    uint32_t owner;
    uint16_t permissions;
    uint16_t length; // total relative path length in bytes
    uint32_t parent, name, folded;
    bool directory, link, package, dataless;
} Row;

struct RoveIndex {
    Row *rows;
    char *names;
    size_t rowCapacity, nameCapacity, nameCount;
    uint32_t count, parent, skipped;
    uint32_t previewLimit;
    RovePreview preview;
    int rootFD, fd;
    bool hidden, recursive, done;
    size_t prefix;
    char root[MAXPATHLEN];
    uint64_t buffer[8192];
};

#define ROOT UINT32_MAX

RoveIndex *rove_create(const char *root, bool hidden, bool recursive) {
    RoveIndex *index = calloc(1, sizeof(*index));
    if (!index) return NULL;
    size_t length = strlcpy(index->root, root, MAXPATHLEN);
    if (!length || length >= MAXPATHLEN - 1) {
        free(index);
        errno = length ? ENAMETOOLONG : ENOENT;
        return NULL;
    }
    if (root[length - 1] != '/') index->root[length++] = '/';
    index->prefix = length;
    index->fd = index->rootFD = open(root, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (index->fd == -1) {
        int error = errno;
        free(index);
        errno = error;
        return NULL;
    }
    index->parent = ROOT;
    index->hidden = hidden;
    index->recursive = recursive;
    return index;
}

void rove_destroy(RoveIndex *index) {
    if (index->fd >= 0 && index->fd != index->rootFD) close(index->fd);
    if (index->rootFD >= 0) close(index->rootFD);
    free(index->rows);
    free(index->names);
    free(index);
}

static void relativePath(const RoveIndex *index, uint32_t row, char *out) {
    out[index->rows[row].length] = 0;
    for (; row != ROOT; row = index->rows[row].parent) {
        const Row *item = &index->rows[row];
        size_t start = 0;
        if (item->parent != ROOT) {
            start = index->rows[item->parent].length;
            out[start++] = '/';
        }
        memcpy(out + start, index->names + item->name, item->length - start);
    }
}

uint32_t rove_count(const RoveIndex *index) { return index->count; }
uint32_t rove_skipped(const RoveIndex *index) { return index->skipped; }
void rove_limit_preview(RoveIndex *index, uint32_t rows) {
    if (!index->recursive && !index->count) index->previewLimit = rows;
}
RovePreview rove_preview(const RoveIndex *index) { return index->preview; }

RoveMetadata rove_read(const RoveIndex *index, uint32_t row, char path[MAXPATHLEN]) {
    const Row *item = &index->rows[row];
    memcpy(path, index->root, index->prefix);
    relativePath(index, row, path + index->prefix);
    return (RoveMetadata){item->modified, item->size, item->created, item->accessed, item->added,
                          item->owner, item->permissions, item->directory, item->link, item->package, item->dataless,
                          index->names + item->name};
}

// Fast ASCII path; the same Unicode fold is used for filenames and queries.
static const char *fold(const char *text, char *out, size_t capacity) {
    bool changed = false;
    size_t i = 0;
    for (; text[i]; i++) {
        unsigned char c = text[i];
        if (c >= 128) {
            CFStringRef source = CFStringCreateWithCString(NULL, text, kCFStringEncodingUTF8);
            if (!source) return NULL;
            CFMutableStringRef value = CFStringCreateMutableCopy(NULL, 0, source);
            CFRelease(source);
            if (!value) return NULL;
            CFStringFold(value, kCFCompareCaseInsensitive | kCFCompareDiacriticInsensitive |
                         kCFCompareWidthInsensitive, NULL);
            bool ok = CFStringGetCString(value, out, capacity, kCFStringEncodingUTF8);
            CFRelease(value);
            return ok && out[0] ? out : text;
        }
        if (c >= 'A' && c <= 'Z') { c += 'a' - 'A'; changed = true; }
        out[i] = c;
    }
    out[i] = 0;
    return changed ? out : text;
}

static bool package(const char *name) {
    const char *ext = strrchr(name, '.');
    if (!ext) return false;
    static const char *const packages[] = {
        ".app", ".bundle", ".framework", ".plugin", ".appex", ".xpc", ".kext",
        ".photoslibrary", ".rtfd", ".pages", ".numbers", ".key", ".xcodeproj",
        ".xcworkspace", ".pkg", ".saver", ".playground", ".musiclibrary"
    };
    for (size_t i = 0; i < sizeof(packages)/sizeof(*packages); i++)
        if (!strcmp(ext, packages[i])) return true;
    return false;
}

// Darwin packs the common fields to 4 bytes. ATTR_FILE_DATALENGTH follows
// these fields on files but is omitted entirely on directories.
#pragma pack(push, 4)
typedef struct {
    uint32_t length;
    attribute_set_t returned;
    uint32_t error;
    attrreference_t name;
    fsobj_type_t type;
    struct timespec created, modified, accessed;
    uint32_t owner, permissions, flags;
    struct timespec added;
} Attributes;
#pragma pack(pop)

// Every byte of a positive name term must occur in the folded filename.
// Keep ASCII letters apart from digits and punctuation. Collisions can only
// admit extra candidates, which still go through the full matcher below.
static uint64_t byteMask(const char *text) {
    uint64_t seen = 0;
    for (; *text; text++) {
        unsigned char c = *text;
        seen |= UINT64_C(1) << ((c >= 'a' ? c - 'a' : c) & 63);
    }
    return seen;
}

static int append(RoveIndex *index, const Attributes *a) {
    attrgroup_t common = a->returned.commonattr;
    if ((common & ATTR_CMN_ERROR && a->error) || !(common & ATTR_CMN_NAME) ||
        !(common & ATTR_CMN_OBJTYPE)) {
        index->skipped++;
        return 0;
    }
    // Validate the packed variable-length reference before touching the name.
    int64_t offset = (int64_t)offsetof(Attributes, name) + a->name.attr_dataoffset;
    bool hasSize = a->returned.fileattr & ATTR_FILE_DATALENGTH;
    size_t minimum = sizeof(Attributes) + (hasSize ? sizeof(off_t) : 0);
    if (offset < (int64_t)minimum || !a->name.attr_length || offset + a->name.attr_length > a->length) {
        index->skipped++;
        return 0;
    }
    const char *name = (const char *)a + offset;
    if (name[a->name.attr_length - 1] || !strcmp(name, ".") || !strcmp(name, "..") || strchr(name, '/')) {
        index->skipped++;
        return 0;
    }
    if (!index->hidden && (name[0] == '.' || (common & ATTR_CMN_FLAGS && a->flags & UF_HIDDEN)))
        return 0;
    size_t length = strlen(name);
    size_t pathLength = length + (index->parent == ROOT ? 0 : index->rows[index->parent].length + 1);
    if (!length || pathLength + index->prefix >= MAXPATHLEN) {
        index->skipped++;
        return 0;
    }
    // The inspector needs the count and immediate bytes, but only shows a
    // handful of names. Retain a bounded sample instead of building a full index.
    if (index->previewLimit) {
        index->preview.count++;
        if (hasSize && a->type == VREG) {
            off_t bytes;
            memcpy(&bytes, (const char *)a + sizeof(*a), sizeof(bytes));
            if (bytes > 0 && bytes <= INT64_MAX - index->preview.bytes) index->preview.bytes += bytes;
        }
        if (index->count >= index->previewLimit) return 0;
    }
    if (index->count == index->rowCapacity) {
        size_t cap = index->rowCapacity ? index->rowCapacity + index->rowCapacity / 2 : 256;
        Row *rows = realloc(index->rows, cap * sizeof(Row));
        if (!rows) return -ENOMEM;
        index->rows = rows;
        index->rowCapacity = cap;
    }
    char lower[MAXPATHLEN * 3];
    const char *folded = fold(name, lower, sizeof(lower));
    if (!folded) { index->skipped++; return 0; }
    size_t extra = folded == name ? 0 : strlen(folded) + 1;
    size_t required = index->nameCount + length + 1 + extra;
    if (required > UINT32_MAX) return -EOVERFLOW;
    if (required > index->nameCapacity) {
        size_t cap = required + required / 2 + 4096;
        char *names = realloc(index->names, cap);
        if (!names) return -ENOMEM;
        index->names = names;
        index->nameCapacity = cap;
    }
    Row *item = &index->rows[index->count++];
    item->nameMask = byteMask(folded);
    item->parent = index->parent;
    item->length = (uint16_t)pathLength;
    item->name = item->folded = (uint32_t)index->nameCount;
    memcpy(index->names + item->name, name, length + 1);
    if (extra) {
        item->folded += length + 1;
        memcpy(index->names + item->folded, folded, extra);
    }
    index->nameCount = required;
    item->directory = a->type == VDIR && !package(folded);
    item->package = a->type == VDIR && !item->directory;
    item->link = a->type == VLNK;
    item->dataless = (common & ATTR_CMN_FLAGS) && (a->flags & SF_DATALESS);
    item->size = 0;
    if (hasSize) memcpy(&item->size, (const char *)a + sizeof(*a), sizeof(off_t));
    item->modified = common & ATTR_CMN_MODTIME ? a->modified.tv_sec + a->modified.tv_nsec * 1e-9 : 0;
    item->created = common & ATTR_CMN_CRTIME ? a->created.tv_sec + a->created.tv_nsec * 1e-9 : 0;
    item->accessed = common & ATTR_CMN_ACCTIME ? a->accessed.tv_sec + a->accessed.tv_nsec * 1e-9 : 0;
    item->added = common & ATTR_CMN_ADDEDTIME ? a->added.tv_sec + a->added.tv_nsec * 1e-9 : 0;
    item->owner = common & ATTR_CMN_OWNERID ? a->owner : UINT32_MAX;
    item->permissions = common & ATTR_CMN_ACCESSMASK ? a->permissions & 07777 : UINT16_MAX;
    return 0;
}

// Broad scans leave system, mount and per-user library trees out. An explicit
// search rooted in one of them still works, as do ordinary folder listings.
static bool omitSubtree(const RoveIndex *index, const char *path) {
    char full[MAXPATHLEN];
    memcpy(full, index->root, index->prefix);
    strcpy(full + index->prefix, path);
    if (!strncmp(full, "/Users/", 7)) {
        const char *tail = strchr(full + 7, '/');
        return tail && !strcmp(tail, "/Library");
    }
    return !strcmp(full, "/System") || !strcmp(full, "/Library") ||
           !strcmp(full, "/Volumes") || !strcmp(full, "/dev") ||
           !strcmp(full, "/private") || !strcmp(full, "/Network") ||
           !strcmp(full, "/cores");
}

// A breadth-first cursor doubles as the pending-directory queue. Each call
// performs at most one bulk read, so a newer query can resume a cancelled scan.
int rove_step(RoveIndex *index) {
    if (index->done) return 0;
    if (index->fd == -1) {
        uint32_t next = index->parent == ROOT ? 0 : index->parent + 1;
        if (index->recursive) {
            while (next < index->count && !index->rows[next].directory) next++;
        }
        if (!index->recursive || next >= index->count) {
            close(index->rootFD);
            index->rootFD = -1;
            index->done = true;
            return 0;
        }
        index->parent = next;
        char path[MAXPATHLEN];
        relativePath(index, next, path);
        if (omitSubtree(index, path)) { index->skipped++; return 1; }
        index->fd = openat(index->rootFD, path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW_ANY);
        if (index->fd == -1) { index->skipped++; return 1; }
    }

    struct attrlist attrs = {
        .bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_ERROR | ATTR_CMN_NAME |
                      ATTR_CMN_OBJTYPE | ATTR_CMN_CRTIME | ATTR_CMN_MODTIME | ATTR_CMN_ACCTIME |
                      ATTR_CMN_OWNERID | ATTR_CMN_ACCESSMASK | ATTR_CMN_FLAGS | ATTR_CMN_ADDEDTIME,
        .fileattr = ATTR_FILE_DATALENGTH
    };
    int count = getattrlistbulk(index->fd, &attrs, index->buffer, sizeof(index->buffer), FSOPT_PACK_INVAL_ATTRS);
    if (count < 0 && errno == EINTR) return 1;
    if (count <= 0) {
        if (count < 0 && index->parent == ROOT) return -errno;
        if (count < 0) index->skipped++;
        if (index->fd != index->rootFD) close(index->fd);
        index->fd = -1;
        return 1;
    }
    const char *cursor = (const char *)index->buffer;
    size_t remaining = sizeof(index->buffer);
    for (int i = 0; i < count; i++) {
        const Attributes *attrs = (const Attributes *)cursor;
        if (remaining < sizeof(Attributes) || attrs->length < sizeof(Attributes) ||
            attrs->length > remaining) return -EIO;
        int result = append(index, attrs);
        if (result) return result;
        remaining -= attrs->length;
        cursor += attrs->length;
    }
    return 1;
}

typedef struct {
    char *text;
    RoveTerm type;
    size_t length;
} Term;

struct RoveQuery {
    Term *terms;
    size_t count;
    bool files, directories;
    int64_t minimum, maximum;
    double modifiedAfter, modifiedBefore;
    struct { double after, before; } dates[3];
    unsigned dateMask;
    uint64_t requiredMask;
    uint32_t limit, matched;
    bool unordered, heapified;
    RoveHit heap[];
};

RoveQuery *rove_query_create(uint32_t limit, bool files, bool directories, int64_t minimum, int64_t maximum,
                             double modifiedAfter, double modifiedBefore) {
    RoveQuery *query = calloc(1, sizeof(*query) + (size_t)limit * sizeof(RoveHit));
    if (query) {
        query->limit = limit;
        query->files = files;
        query->directories = directories;
        query->minimum = minimum;
        query->maximum = maximum;
        query->modifiedAfter = modifiedAfter;
        query->modifiedBefore = modifiedBefore;
    }
    return query;
}

void rove_query_destroy(RoveQuery *query) {
    for (size_t i = 0; i < query->count; i++) free(query->terms[i].text);
    free(query->terms);
    free(query);
}

bool rove_query_add(RoveQuery *query, RoveTerm type, const char *text) {
    Term *terms = realloc(query->terms, (query->count + 1) * sizeof(*terms));
    if (!terms) return false;
    query->terms = terms;
    size_t capacity = strlen(text) * 3 + 1;
    char *scratch = malloc(capacity);
    if (!scratch) return false;
    const char *normalized = fold(text, scratch, capacity);
    char *value = normalized ? strdup(normalized) : NULL;
    free(scratch);
    if (!value) return false;
    if (type == RoveFuzzy || type == RoveLiteral) query->requiredMask |= byteMask(value);
    query->terms[query->count++] = (Term){value, type, strlen(value)};
    return true;
}

void rove_query_date(RoveQuery *query, RoveDateField field, double after, double before) {
    if ((unsigned)field > RoveAdded) return;
    unsigned bit = 1U << field;
    if (!(query->dateMask & bit) || after > query->dates[field].after) query->dates[field].after = after;
    if (!(query->dateMask & bit) || before < query->dates[field].before) query->dates[field].before = before;
    query->dateMask |= bit;
}

static bool dateMatches(const RoveQuery *q, const Row *row) {
    double values[] = { row->created, row->accessed, row->added };
    for (unsigned i = 0; i < 3; i++) {
        if ((q->dateMask & (1U << i)) &&
            (!values[i] || values[i] <= q->dates[i].after || values[i] >= q->dates[i].before)) return false;
    }
    return true;
}

static const char *nextScalar(const char *p) {
    if (!*p) return p;
    do { ++p; } while (((unsigned char)*p & 0xC0) == 0x80);
    return p;
}

// Full-name globs. Never backtrack through a stack of stars or split a
// folded UTF-8 scalar with '?'.
static bool globMatches(const char *name, const char *pattern) {
    const char *star = NULL, *retry = NULL;
    while (*name) {
        if (*pattern == '*') {
            star = ++pattern;
            retry = name;
        } else if (*pattern == '?') {
            ++pattern;
            name = nextScalar(name);
        } else if (*name == *pattern) {
            ++name;
            ++pattern;
        } else if (star && *retry) {
            name = retry = nextScalar(retry);
            pattern = star;
        } else return false;
    }
    while (*pattern == '*') ++pattern;
    return !*pattern;
}

static bool extensionMatches(const char *name, const char *extensions) {
    const char *dot = strrchr(name, '.');
    if (!dot || dot == name || !dot[1] || strchr(dot, ',')) return false;
    size_t n = strlen(dot + 1);
    // Extensions are comma-delimited, without dots.
    const char *p = extensions;
    while ((p = strstr(p, dot + 1))) {
        if ((p == extensions || p[-1] == ',') && (!p[n] || p[n] == ',')) return true;
        p++;
    }
    return false;
}

static bool wordStart(const char *name, const char *original, size_t position) {
    if (!position) return true;
    switch (name[position - 1]) {
        case ' ': case '-': case '_': case '.': case '(': case '[': case '+':
            return true;
    }
    // A Unicode fold can change the byte length. Check the original offset
    // before recognizing camel case boundaries.
    return original != name && position < strlen(original) &&
           original[position - 1] >= 'a' && original[position - 1] <= 'z' &&
           original[position] >= 'A' && original[position] <= 'Z';
}

// Check word initials independently from greedy subsequence matching: "pts"
// should still prefer "Project Test Suite" when there is a t in "Project".
static bool initials(const char *name, const char *original, const char *query) {
    const char *p = name;
    for (const char *q = query; *q; q++) {
        if (*q < 'a' || *q > 'z') return false;
        while ((p = strchr(p, *q)) && !wordStart(name, original, p - name)) p++;
        if (!p) return false;
        p++;
    }
    return true;
}

// Prefer exact names, prefixes and contiguous words. Subsequence matching
// advances a full UTF-8 scalar so bytes from separate characters can't combine.
static int scoreName(const char *name, const char *original, const Term *term) {
    if (!strncmp(name, term->text, term->length)) return name[term->length] ? 10000 : 12000;
    const char *p = strstr(name + 1, term->text);
    if (p) {
        int position = (int)(p - name);
        return (wordStart(name, original, position) ? 8000 : 6000) - position;
    }
    if (term->type == RoveLiteral) return -1;
    p = name;
    int gap = 0;
    for (const char *q = term->text; *q;) {
        unsigned char c = *q;
        size_t width = c < 128 ? 1 : c < 224 ? 2 : c < 240 ? 3 : 4;
        const char *match = strchr(p, c);
        while (match && width > 1 && strncmp(match, q, width)) match = strchr(match + 1, c);
        if (!match) return -1;
        gap += (int)(match - p);
        p = match + width;
        q += width;
    }
    int bonus = *name == *term->text ? 300 : 0;
    if (initials(name, original, term->text)) bonus += 1000;
    return 4000 + bonus - gap;
}

// The root is the least relevant retained hit. A broad query counts all hits
// without allocating or sorting a result for every row in the index.
static bool better(RoveHit a, RoveHit b) {
    return a.score > b.score || (a.score == b.score && a.row < b.row);
}

// Restore a worst-first heap after replacing a node. Each child
// subtree is already a heap, so only one path needs updating.
static void sinkHit(RoveHit *heap, uint32_t count, uint32_t i, RoveHit hit) {
    while (i < count / 2) {
        uint32_t child = 2 * i + 1;
        if (child + 1 < count && better(heap[child], heap[child + 1])) child++;
        if (!better(hit, heap[child])) break;
        heap[i] = heap[child];
        i = child;
    }
    heap[i] = hit;
}

static void retainHit(RoveQuery *query, RoveHit hit) {
    RoveHit *heap = query->heap;
    uint32_t i = query->matched++, count = query->limit;
    // Until the limit, no hit can displace another. Append in scan order
    // and remember whether the results are already ranked.
    if (i < count) {
        if (i && better(hit, heap[i - 1])) query->unordered = true;
        heap[i] = hit;
        return;
    }
    if (!count) return;
    if (!query->heapified) {
        if (!query->unordered && !better(hit, heap[count - 1])) return;
        for (uint32_t j = count / 2; j > 0; j--) sinkHit(heap, count, j - 1, heap[j - 1]);
        query->heapified = query->unordered = true;
    }
    if (better(hit, heap[0])) sinkHit(heap, count, 0, hit);
}

void rove_evaluate_filtered(RoveQuery *query, const RoveIndex *index, uint32_t begin, uint32_t end,
                            RovePredicate predicate, void *context) {
    for (uint32_t i = begin; i < end; i++) {
        const Row *row = &index->rows[i];
        if (query->requiredMask & ~row->nameMask) continue;
        if (row->directory ? !query->directories : !query->files) continue;
        if (row->size < query->minimum || row->size > query->maximum) continue;
        if (row->modified <= query->modifiedAfter || row->modified >= query->modifiedBefore) continue;
        if (query->dateMask && !dateMatches(query, row)) continue;
        const char *name = index->names + row->folded;
        int64_t score = 0;
        size_t t = 0;
        for (; t < query->count; t++) {
            const Term *term = &query->terms[t];
            if (term->type == RoveExtension || term->type == RoveExcludeExtension) {
                if (extensionMatches(name, term->text) != (term->type == RoveExtension)) break;
            } else if (term->type == RoveExclude) {
                if (strstr(name, term->text)) break;
            } else if (term->type == RoveGlob || term->type == RoveExcludeGlob) {
                if (globMatches(name, term->text) != (term->type == RoveGlob)) break;
            } else {
                int value = scoreName(name, index->names + row->name, term);
                if (value < 0) break;
                score += value;
            }
        }
        if (t == query->count && (!predicate || predicate(i, context))) {
            if (score) score -= strlen(name);
            retainHit(query, (RoveHit){i, score > INT32_MAX ? INT32_MAX : (int32_t)score});
        }
    }
}

void rove_evaluate(RoveQuery *query, const RoveIndex *index, uint32_t begin, uint32_t end) {
    rove_evaluate_filtered(query, index, begin, end, NULL, NULL);
}

const char *rove_plain_name(const RoveQuery *query) {
    if (query->count != 1 || query->terms[0].type != RoveFuzzy ||
        !query->files || !query->directories || query->dateMask ||
        query->minimum != 0 || query->maximum != INT64_MAX ||
        query->modifiedAfter != -INFINITY || query->modifiedBefore != INFINITY) return NULL;
    return query->terms[0].text;
}

void rove_evaluate_hits(RoveQuery *query, const RoveIndex *index, const RoveHit *hits, uint32_t count) {
    // Recompute each score and break ties with the original scan position.
    for (uint32_t i = 0; i < count; i++) {
        uint32_t row = hits[i].row;
        if (row < index->count) rove_evaluate(query, index, row, row + 1);
    }
}

uint32_t rove_match_count(const RoveQuery *query) { return query->matched; }

static int compareHit(const void *a, const void *b) {
    RoveHit lhs = *(const RoveHit *)a, rhs = *(const RoveHit *)b;
    return better(rhs, lhs) - better(lhs, rhs);
}

void rove_ranked(const RoveQuery *query, RoveHit *out) {
    size_t count = query->matched < query->limit ? query->matched : query->limit;
    if (!count) return;
    memcpy(out, query->heap, count * sizeof(*out));
    if (query->unordered) qsort(out, count, sizeof(*out), compareHit);
}

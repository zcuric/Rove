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
#include <sys/mount.h>
#include <sys/vnode.h>
#include <unistd.h>

_Static_assert(MAXPATHLEN <= 1024, "Row length requires a 10-bit relative path");

// Keep names once per component. Full paths and Foundation objects are only
// assembled for rows displayed by the caller.
typedef struct {
    uint64_t nameMask;
    double modified;
    int64_t size;
    double created, accessed, added;
    uint32_t owner;
    uint16_t permissions;
    // The relative path fits in 10 bits. Cache the length of short folded
    // names without enlarging the row. Zero means to use strlen instead.
    uint16_t length:10, foldedBytes:6;
    uint32_t parent, name, folded;
    // Keep the initial-letter filter and file flags in the same word.
    uint32_t directory:1, link:1, package:1, dataless:1, hidden:1;
    uint32_t initialsMask:26, alignedCase:1;
} Row;
_Static_assert(sizeof(Row) == 72, "Keep index rows compact");

typedef struct {
    uint32_t row;
    dev_t device;
    ino_t inode;
    struct timespec modified, changed;
} FolderStamp;

struct RoveIndex {
    FolderStamp *stamps;
    uint32_t stampCount, stampCapacity;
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
    free(index->stamps);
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

// Record a directory once, just before its first read. Keep these records
// separate from file rows so ordinary listings pay no per-file cost.
static void rememberFolder(RoveIndex *index) {
    struct stat s;
    if (fstat(index->fd, &s) || (index->stampCount && s.st_dev != index->stamps[0].device)) goto discard;
    if (index->stampCapacity == index->stampCount) {
        if (index->stampCapacity >= 4096) goto discard;
        uint32_t cap = index->stampCapacity ? index->stampCapacity * 2 : 32;
        FolderStamp *more = realloc(index->stamps, cap * sizeof(*more));
        if (!more) goto discard;
        index->stamps = more;
        index->stampCapacity = cap;
    }
    index->stamps[index->stampCount++] =
        (FolderStamp){index->parent, s.st_dev, s.st_ino, s.st_mtimespec, s.st_ctimespec};
    return;
discard:
    free(index->stamps);
    index->stamps = NULL;
    index->stampCount = index->stampCapacity = 0;
}

void rove_track_picker(RoveIndex *index) {
    struct statfs fs;
    if (index->recursive && index->parent == ROOT && !index->count && !index->stamps &&
        !fstatfs(index->rootFD, &fs) && (fs.f_flags & MNT_LOCAL)) rememberFolder(index);
}

uint32_t rove_picker_folders(const RoveIndex *index) {
    if (!index->done || index->skipped || !index->stamps) return 0;
    size_t bytes = sizeof(*index) + index->rowCapacity * sizeof(Row) + index->nameCapacity +
                   index->stampCapacity * sizeof(FolderStamp);
    return bytes <= 16 * 1024 * 1024 ? index->stampCount : 0;
}

// Check a short batch between cancellation points. A directory can be
// replaced or renamed before the filesystem event reaches the browser.
bool rove_picker_unchanged(const RoveIndex *index, uint32_t first, uint32_t limit) {
    if (first >= limit || limit > rove_picker_folders(index)) return false;
    int root = open(index->root, O_RDONLY | O_CLOEXEC | O_DIRECTORY);
    if (root == -1) return false;
    bool ok = true;
    for (uint32_t i = first; i < limit && ok; ++i) {
        const FolderStamp *stamp = &index->stamps[i];
        int fd = root;
        if (stamp->row != ROOT) {
            char path[MAXPATHLEN];
            relativePath(index, stamp->row, path);
            fd = openat(root, path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW_ANY);
        }
        struct stat s;
        ok = fd != -1 && !fstat(fd, &s) && s.st_dev == stamp->device && s.st_ino == stamp->inode &&
             s.st_mtimespec.tv_sec == stamp->modified.tv_sec && s.st_mtimespec.tv_nsec == stamp->modified.tv_nsec &&
             s.st_ctimespec.tv_sec == stamp->changed.tv_sec && s.st_ctimespec.tv_nsec == stamp->changed.tv_nsec;
        if (fd != -1 && fd != root) close(fd);
    }
    close(root);
    return ok;
}

uint32_t rove_count(const RoveIndex *index) { return index->count; }
uint32_t rove_skipped(const RoveIndex *index) { return index->skipped; }

const uint8_t *rove_name_keys(const RoveIndex *index, RoveNameRow *rows, uint32_t count) {
    if (!index->done || index->recursive || count != index->count || !rows) return NULL;
    const uint8_t *bytes = (const uint8_t *)index->names;
    for (uint32_t i = 0; i < count; ++i) {
        const Row *item = &index->rows[i];
        // Natural order uses original case to break ASCII ties. Unicode
        // uses the same case, width and diacritic fold as the index.
        uint32_t name = item->name;
        for (const uint8_t *p = bytes + name; *p; ++p) {
            if (*p < 128) continue;
            if (item->folded == name) return NULL; // Empty or oversized fold.
            name = item->folded;
            break;
        }
        rows[i].index = i;
        rows[i].name = name;
        rows[i].directory = item->directory;
    }
    return bytes;
}

void rove_limit_preview(RoveIndex *index, uint32_t rows) {
    if (!index->recursive && !index->count) index->previewLimit = rows;
}
// Only the scan thread changes the limit. Once a row has been skipped
// the inspector's cursor can no longer become a complete listing.
bool rove_promote_preview(RoveIndex *index) {
    if (!index->previewLimit || index->preview.count != index->count) return false;
    index->previewLimit = UINT32_MAX;
    return true;
}
RovePreview rove_preview(const RoveIndex *index) { return index->preview; }

RoveMetadata rove_read(const RoveIndex *index, uint32_t row, char path[MAXPATHLEN]) {
    const Row *item = &index->rows[row];
    memcpy(path, index->root, index->prefix);
    relativePath(index, row, path + index->prefix);
    return (RoveMetadata){item->modified, item->size, item->created, item->accessed, item->added,
                          item->owner, item->permissions, item->directory, item->link, item->package, item->dataless,
                          item->hidden, index->names + item->name};
}

// Every byte of a positive name term must occur in the folded filename.
// Keep ASCII letters apart from digits and punctuation. Collisions can only
// admit extra candidates, which still go through the full matcher below.
static uint64_t byteBit(unsigned char c) {
    return UINT64_C(1) << ((c >= 'a' ? c - 'a' : c) & 63);
}

static uint64_t byteMask(const char *text) {
    uint64_t seen = 0;
    for (; *text; text++) seen |= byteBit(*text);
    return seen;
}

// -1 signals invalid input or failed allocation. If the folded spelling
// does not fit, callers can retain the original valid UTF-8 instead.
static int foldUnicode(const char *text, char *out, size_t capacity, CFStringCompareFlags extra) {
    CFStringRef source = CFStringCreateWithCString(NULL, text, kCFStringEncodingUTF8);
    if (!source) return -1;
    CFMutableStringRef value = CFStringCreateMutableCopy(NULL, 0, source);
    CFRelease(source);
    if (!value) return -1;
    CFStringFold(value, kCFCompareDiacriticInsensitive | kCFCompareWidthInsensitive | extra, NULL);
    bool ok = CFStringGetCString(value, out, capacity, kCFStringEncodingUTF8);
    CFRelease(value);
    return ok;
}

// Fast ASCII path; the same Unicode fold is used for filenames and queries.
// An ASCII initial must be at the start, after a separator, or uppercase.
// Extra bits just fall through to the exact word-boundary check. For Unicode
// folding offsets can change, so keep every possible initial eligible.
static const char *fold(const char *text, char *out, size_t capacity, Row *item) {
    uint64_t mask = 0;
    uint32_t starts = 0;
    bool boundary = true;
    bool changed = false;
    size_t i = 0;
    for (; text[i]; i++) {
        unsigned char c = text[i];
        if (c >= 128) {
            int ok = foldUnicode(text, out, capacity, kCFCompareCaseInsensitive);
            if (ok < 0) return NULL;
            const char *result = ok && out[0] ? out : text;
            if (item) {
                item->nameMask = byteMask(result);
                item->initialsMask = (1U << 26) - 1;
            }
            return result;
        }
        bool upper = c >= 'A' && c <= 'Z';
        if (upper) { c += 'a' - 'A'; changed = true; }
        if (item) {
            mask |= byteBit(c);
            bool letter = c >= 'a' && c <= 'z';
            if (letter && (boundary || upper)) starts |= 1U << (c - 'a');
            boundary = !letter;
        }
        out[i] = c;
    }
    if (item) {
        item->nameMask = mask;
        item->initialsMask = starts;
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
    fsobj_type_t type;
    struct timespec created, modified, accessed;
    uint32_t owner, permissions, flags;
    struct timespec added;
} FileInfo;

typedef struct {
    uint32_t length;
    attribute_set_t returned;
    uint32_t error;
    attrreference_t name;
    FileInfo info;
} Attributes;

typedef struct {
    uint32_t length;
    attribute_set_t returned;
    FileInfo info;
    uint32_t links;
    off_t size;
} FileAttributes;
#pragma pack(pop)

static const attrgroup_t metadataFields =
    ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_OBJTYPE | ATTR_CMN_CRTIME | ATTR_CMN_MODTIME |
    ATTR_CMN_ACCTIME | ATTR_CMN_OWNERID | ATTR_CMN_ACCESSMASK | ATTR_CMN_FLAGS | ATTR_CMN_ADDEDTIME;

static void setMetadata(Row *item, attrgroup_t common, const FileInfo *a, off_t size) {
    item->dataless = (common & ATTR_CMN_FLAGS) && (a->flags & SF_DATALESS);
    item->size = size;
    item->modified = common & ATTR_CMN_MODTIME ? a->modified.tv_sec + a->modified.tv_nsec * 1e-9 : 0;
    item->created = common & ATTR_CMN_CRTIME ? a->created.tv_sec + a->created.tv_nsec * 1e-9 : 0;
    item->accessed = common & ATTR_CMN_ACCTIME ? a->accessed.tv_sec + a->accessed.tv_nsec * 1e-9 : 0;
    item->added = common & ATTR_CMN_ADDEDTIME ? a->added.tv_sec + a->added.tv_nsec * 1e-9 : 0;
    item->owner = common & ATTR_CMN_OWNERID ? a->owner : UINT32_MAX;
    item->permissions = common & ATTR_CMN_ACCESSMASK ? a->permissions & 07777 : UINT16_MAX;
}

// Only an exact path in a finished index can trigger a read. Updates
// involving links, visibility, replacement or incomplete data need a full scan.
uint32_t rove_refresh_file(RoveIndex *index, const char *path) {
    if (!index || !index->done || !path || strncmp(index->root, path, index->prefix) ||
        (index->recursive && !rove_picker_folders(index))) return UINT32_MAX;
    const char *relative = path + index->prefix;
    size_t length = strlen(relative);
    if (!length || length + index->prefix >= MAXPATHLEN) return UINT32_MAX;
    const char *slash = strrchr(relative, '/');
    if (slash && !index->recursive) return UINT32_MAX;
    const char *name = slash ? slash + 1 : relative;
    for (uint32_t i = 0; i < index->count; i++) {
        Row *row = &index->rows[i];
        if (row->length != length || strcmp(index->names + row->name, name)) continue;
        if (slash) {
            char candidate[MAXPATHLEN];
            relativePath(index, i, candidate);
            if (strcmp(candidate, relative)) continue;
        }
        if (row->directory || row->package || row->link || row->dataless) return UINT32_MAX;
        struct attrlist attrs = {
            .bitmapcount = ATTR_BIT_MAP_COUNT,
            .commonattr = metadataFields,
            .fileattr = ATTR_FILE_LINKCOUNT | ATTR_FILE_DATALENGTH
        };
        FileAttributes a;
        int status;
        if (slash) {
            // Keep the same no-follow rule as the tree walker, including
            // intermediate directories replaced after the stamp check.
            int root = open(index->root, O_RDONLY | O_CLOEXEC | O_DIRECTORY);
            if (root < 0) return UINT32_MAX;
            status = getattrlistat(root, relative, &attrs, &a, sizeof(a),
                                   FSOPT_NOFOLLOW_ANY | FSOPT_PACK_INVAL_ATTRS);
            close(root);
        } else {
            status = getattrlist(path, &attrs, &a, sizeof(a), FSOPT_NOFOLLOW | FSOPT_PACK_INVAL_ATTRS);
        }
        if (status || a.length != sizeof(a) || a.returned.commonattr != attrs.commonattr ||
            a.returned.fileattr != attrs.fileattr || a.info.type != VREG || a.links != 1 ||
            (a.info.flags & SF_DATALESS) || row->hidden != (name[0] == '.' || (a.info.flags & UF_HIDDEN)))
            return UINT32_MAX;
        Row updated = *row;
        setMetadata(&updated, a.returned.commonattr, &a.info, a.size);
        if (updated.created != row->created) return UINT32_MAX;
        *row = updated;
        return i;
    }
    return UINT32_MAX;
}

// Removing accents can move a capital relative to its original UTF-8 byte
// position. Keep a case-preserving key only for mixed-case names that need
// realignment. Ordinary ASCII names use the existing spelling at no cost.
static bool alignCase(const char *text, char *out, size_t capacity) {
    const unsigned char *p = (const unsigned char *)text;
    while (*p && *p < 128) p++;
    while (*p && !(*p >= 'A' && *p <= 'Z')) p++;
    return *p && foldUnicode(text, out, capacity, 0) > 0 && strlen(out) + 1 == capacity;
}

static size_t foldedLength(const Row *row, const char *name) {
    return row->foldedBytes ? row->foldedBytes : strlen(name);
}

static const char *caseName(const RoveIndex *index, const Row *row) {
    const char *name = index->names + row->name;
    return row->alignedCase ? name + strlen(name) + 1 : name;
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
    bool hidden = name[0] == '.' || (common & ATTR_CMN_FLAGS && a->info.flags & UF_HIDDEN);
    if (!index->hidden && hidden) return 0;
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
        if (hasSize && a->info.type == VREG) {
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
    Row *item = &index->rows[index->count];
    const char *folded = fold(name, lower, sizeof(lower), item);
    if (!folded) { index->skipped++; return 0; }
    size_t extra = folded == name ? 0 : strlen(folded) + 1;
    char aligned[sizeof(lower)];
    item->alignedCase = extra && extra != length + 1 && alignCase(name, aligned, extra);
    size_t required = index->nameCount + length + 1 + extra + (item->alignedCase ? extra : 0);
    if (required > UINT32_MAX) return -EOVERFLOW;
    if (required > index->nameCapacity) {
        size_t cap = required + required / 2 + 4096;
        char *names = realloc(index->names, cap);
        if (!names) return -ENOMEM;
        index->names = names;
        index->nameCapacity = cap;
    }
    index->count++;
    item->parent = index->parent;
    item->length = (uint16_t)pathLength;
    size_t foldedBytes = extra ? extra - 1 : length;
    item->foldedBytes = foldedBytes < 64 ? (uint16_t)foldedBytes : 0;
    item->name = item->folded = (uint32_t)index->nameCount;
    memcpy(index->names + item->name, name, length + 1);
    if (extra) {
        item->folded += length + 1;
        if (item->alignedCase) {
            memcpy(index->names + item->folded, aligned, extra);
            item->folded += extra;
        }
        memcpy(index->names + item->folded, folded, extra);
    }
    index->nameCount = required;
    item->directory = a->info.type == VDIR && !package(folded);
    item->package = a->info.type == VDIR && !item->directory;
    item->link = a->info.type == VLNK;
    item->hidden = hidden;
    off_t size = 0;
    if (hasSize) memcpy(&size, (const char *)a + sizeof(*a), sizeof(size));
    setMetadata(item, common, &a->info, size);
    return 0;
}

// Broad scans leave system, mount and per-user library trees out. An explicit
// search rooted in one of them still works, as do ordinary folder listings.
static bool omittedPath(const char *full) {
    if (!strncmp(full, "/Users/", 7)) {
        const char *tail = strchr(full + 7, '/');
        return tail && !strcmp(tail, "/Library");
    }
    return !strcmp(full, "/System") || !strcmp(full, "/Library") ||
           !strcmp(full, "/Volumes") || !strcmp(full, "/dev") ||
           !strcmp(full, "/private") || !strcmp(full, "/Network") ||
           !strcmp(full, "/cores");
}

static bool omitSubtree(const RoveIndex *index, const char *path) {
    char full[MAXPATHLEN];
    memcpy(full, index->root, index->prefix);
    strcpy(full + index->prefix, path);
    return omittedPath(full);
}

// Use the scanner's case, diacritic and width folding for package extensions.
// Most directory names contain neither a period nor its full-width equivalent.
static bool packageAncestor(const char *name) {
    if (!strchr(name, '.') && !strstr(name, "\xef\xbc\x8e")) return false;
    char lower[MAXPATHLEN * 3];
    const char *folded = fold(name, lower, sizeof(lower), NULL);
    return folded && package(folded);
}

bool rove_can_affect_recursive_search(const char *path, const char *root, bool hidden) {
    if (!path || !root || path[0] != '/' || root[0] != '/') return true;
    char full[MAXPATHLEN];
    size_t length = strlcpy(full, path, sizeof(full));
    size_t prefix = strnlen(root, sizeof(full));
    if (length >= sizeof(full) || prefix >= length || strncmp(full, root, prefix)) return true;
    if (root[prefix - 1] != '/') {
        if (full[prefix] != '/') return true;
        prefix++;
    }

    // Neither the root nor its ancestors are rows. A create/delete can change
    // the immediate parent's displayed modification time even if the child
    // itself is hidden or lives inside a package. Keep those events.
    bool relevant = true;
    char *name = full + 1;
    for (;;) {
        char *end = strchr(name, '/');
        if (end) *end = 0;
        // A malformed path (even after an excluded component) is uncertain.
        if (!*name || !strcmp(name, ".") || !strcmp(name, "..")) return true;
        if (relevant && name >= full + prefix) {
            if (!hidden && name[0] == '.') {
                relevant = !end && name != full + prefix;
            } else if (end && strchr(end + 1, '/')) {
                relevant = !omittedPath(full) && !packageAncestor(name);
            }
        }
        if (!end) return relevant;
        *end = '/';
        name = end + 1;
    }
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
        if (index->stamps) rememberFolder(index);
    }

    struct attrlist attrs = {
        .bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = metadataFields | ATTR_CMN_ERROR | ATTR_CMN_NAME,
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
    bool inverted;
    uint32_t initialsMask;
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
    bool unordered, heapified, picker;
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

static bool addTerm(RoveQuery *query, RoveTerm type, const char *text, bool inverted) {
    Term *terms = realloc(query->terms, (query->count + 1) * sizeof(*terms));
    if (!terms) return false;
    query->terms = terms;
    size_t capacity = strlen(text) * 3 + 1;
    char *scratch = malloc(capacity);
    if (!scratch) return false;
    const char *normalized = fold(text, scratch, capacity, NULL);
    char *value = normalized ? strdup(normalized) : NULL;
    free(scratch);
    if (!value) return false;
    if (!inverted && (query->picker || type == RoveFuzzy || type == RoveLiteral))
        query->requiredMask |= byteMask(value);
    // The initials bonus applies only to a query made entirely of ASCII letters.
    uint32_t starts = 0;
    for (const char *p = value; *p; p++) {
        if (*p < 'a' || *p > 'z') {
            starts = 0;
            break;
        }
        starts |= 1U << (*p - 'a');
    }
    query->terms[query->count++] = (Term){value, type, inverted, starts, strlen(value)};
    return true;
}

bool rove_query_add(RoveQuery *query, RoveTerm type, const char *text) {
    return addTerm(query, type, text, false);
}

// Terms are ANDed and their scores add in any order. When a term
// eliminates a candidate, try it earlier on the next one.
static void swapTerms(RoveQuery *query, size_t a, size_t b) {
    Term saved = query->terms[a];
    query->terms[a] = query->terms[b];
    query->terms[b] = saved;
}

bool rove_picker_add(RoveQuery *query, RoveTerm type, const char *text, bool inverted) {
    query->picker = true;
    if (!addTerm(query, type, text, inverted)) return false;
    // Keep a directory term in front so all siblings can share its score,
    // even when a user types the filename first.
    size_t last = query->count - 1;
    const Term *term = &query->terms[last];
    if (last && term->length && term->text[term->length - 1] == '/') swapTerms(query, 0, last);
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
        case ' ': case '-': case '_': case '.': case '(': case '[': case '+': case '/':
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
        while (*p && (*p != *q || !wordStart(name, original, p - name))) p++;
        if (!*p) return false;
        p++;
    }
    return true;
}

// Prefer exact names, prefixes and contiguous words. Subsequence matching
// advances a full UTF-8 scalar so bytes from separate characters can't combine.
static int scoreName(const char *name, size_t length, const char *original,
                     const Term *term, uint32_t initialsMask) {
    // The last possible start is the same for contiguous and fuzzy matches.
    const size_t n = term->length;
    if (n > length) return -1;
    const char *limit = name + length - n;
    const char *start = (!n || *name == *term->text) ? name : strchr(name, *term->text);
    if (!start || start > limit) return -1;
    const char *p = start;
    if (n > 1) {
        while (p && (p[1] != term->text[1] || memcmp(p, term->text, n))) {
            // Search only positions that leave space for the entire query.
            // Keep repeated long prefixes on the library substring path.
            p = memchr(p + 1, *term->text, (size_t)(limit - p));
            if (p && n > 8) {
                p = strstr(p, term->text);
                break;
            }
        }
    }
    if (p) {
        if (p == name) return n == length ? 12000 : 10000;
        int position = (int)(p - name);
        return (wordStart(name, original, position) ? 8000 : 6000) - position;
    }
    if (term->type == RoveLiteral) return -1;
    p = start;
    for (const char *q = term->text; *q;) {
        unsigned char c = *q;
        if (c < 128) {
            while (*p && *p != *q) p++;
            if (!*p) return -1;
            p++;
            q++;
        } else {
            size_t width = c < 224 ? 2 : c < 240 ? 3 : 4;
            const char *match = strchr(p, c);
            while (match && strncmp(match, q, width)) match = strchr(match + 1, c);
            if (!match) return -1;
            p = match + width;
            q += width;
        }
    }
    int gap = (int)((size_t)(p - name) - n);
    int bonus = *name == *term->text ? 300 : 0;
    if (term->initialsMask && !(term->initialsMask & ~initialsMask) &&
        initials(name, original, term->text)) bonus += 1000;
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
        const size_t length = foldedLength(row, name);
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
                int value = scoreName(name, length, caseName(index, row), term, row->initialsMask);
                if (value < 0) break;
                score += value;
            }
        }
        if (t < query->count) {
            if (t) swapTerms(query, 0, t);
            continue;
        }
        if (!predicate || predicate(i, context)) {
            if (score) score -= length;
            retainHit(query, (RoveHit){i, score > INT32_MAX ? INT32_MAX : (int32_t)score});
        }
    }
}

// The breadth-first index stores siblings together. Write their shared
// folded directory prefix once, backwards, without retaining full paths.
static const char *pickerPrefix(const RoveIndex *index, uint32_t parent, char *storage, char *leaf) {
    char *start = leaf;
    *leaf = 0;
    for (uint32_t i = parent; i != ROOT; i = index->rows[i].parent) {
        const Row *row = &index->rows[i];
        const char *name = index->names + row->folded;
        size_t length = foldedLength(row, name);
        if (length + 1 > (size_t)(start - storage)) return leaf;
        *--start = '/';
        start -= length;
        memcpy(start, name, length);
    }
    return start;
}

static int pickerScore(const Term *term, const char *name, size_t nameLength,
                       const char *original, uint32_t starts, const char *path, size_t length) {
    switch (term->type) {
        case RovePrefix: return length >= term->length && !memcmp(path, term->text, term->length) ? 10000 : -1;
        case RoveSuffix:
            return length >= term->length && !memcmp(path + length - term->length, term->text, term->length)
                ? 8000 : -1;
        case RoveExact: return length == term->length && !memcmp(path, term->text, length) ? 12000 : -1;
        default: break;
    }
    // A filename hit outranks a hit that only appears in a parent folder.
    int direct = scoreName(name, nameLength, original, term, starts);
    if (direct >= 0 || path == name) return direct;
    int relative = scoreName(path, length, path, term, UINT32_MAX);
    return relative < 0 ? -1 : relative / 4;
}

static void evaluatePicker(RoveQuery *query, const RoveIndex *index, uint32_t begin, uint32_t end) {
    // Each folded component fits in the same 3 * MAXPATHLEN buffer as
    // append(). Leave separate space for the prefix and current filename.
    char storage[6 * MAXPATHLEN];
    char *leaf = storage + 3 * MAXPATHLEN;
    const char *prefix = leaf;
    uint32_t parent = ROOT;
    uint64_t parentMask = 0;
    const Term *folder = query->terms;
    bool trailingSlash = query->count && folder->length && folder->text[folder->length - 1] == '/';
    int folderHit = -1;
    for (uint32_t i = begin; i < end; i++) {
        const Row *row = &index->rows[i];
        if (parent != row->parent) {
            parent = row->parent;
            prefix = pickerPrefix(index, parent, storage, leaf);
            parentMask = byteMask(prefix);
            // A term ending in a slash has the same score for every sibling.
            // Treat a matching prefix as the start of a path with a filename.
            if (trailingSlash) {
                leaf[0] = '.';
                leaf[1] = 0;
                folderHit = pickerScore(folder, leaf, 1, leaf, 0, prefix, (size_t)(leaf - prefix) + 1);
            }
        }
        if (query->requiredMask & ~(parentMask | row->nameMask)) continue;
        // A width-folded slash can occur in an actual filename. In that case
        // compare the entire path as usual. Mask collisions are safe.
        bool shared = trailingSlash && !(row->nameMask & byteBit('/'));
        if (shared && (folderHit >= 0) == folder->inverted) continue;
        const char *name = index->names + row->folded;
        const char *path = name;
        size_t nameLength = foldedLength(row, name);
        size_t length = nameLength;
        size_t t = shared ? 1 : 0;
        if (prefix != leaf) {
            if (t < query->count) memcpy(leaf, name, length + 1);
            path = prefix;
            length += (size_t)(leaf - prefix);
        }
        int64_t score = shared && !folder->inverted ? folderHit : 0;
        for (; t < query->count; t++) {
            const Term *term = &query->terms[t];
            int hit = pickerScore(term, name, nameLength, caseName(index, row),
                                  row->initialsMask, path, length);
            if ((hit >= 0) == term->inverted) {
                // Leave a shared directory term in slot zero.
                size_t first = trailingSlash ? 1 : 0;
                if (t > first) swapTerms(query, first, t);
                break;
            }
            if (!term->inverted) score += hit;
        }
        if (t == query->count) {
            if (score) score -= (int64_t)length;
            retainHit(query, (RoveHit){i, score > INT32_MAX ? INT32_MAX : (int32_t)score});
        }
    }
}

void rove_evaluate(RoveQuery *query, const RoveIndex *index, uint32_t begin, uint32_t end) {
    if (query->picker) evaluatePicker(query, index, begin, end);
    else rove_evaluate_filtered(query, index, begin, end, NULL, NULL);
}

const char *rove_plain_name(const RoveQuery *query) {
    if (query->count != 1 || query->terms[0].type != RoveFuzzy || query->terms[0].inverted ||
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

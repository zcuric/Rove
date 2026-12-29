#include "Sizes.h"

#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>

// Fixed fields have four-byte alignment. The next field depends on the item
// type: mount status for a directory, logical data length for a regular file.
#pragma pack(push, 4)
typedef struct {
    uint32_t length;
    attribute_set_t returned;
    uint32_t error;
    attrreference_t name;
    fsobj_type_t type;
} SizeRecord;
#pragma pack(pop)

typedef struct {
    RoveSizeStats *totals;
    RoveSizeTick tick;
    RoveSizeReuse reuse;
    void *context;
    dev_t device;
} Walk;

typedef enum { ordinary, disk, users, homeFromAbove } Scope;

static bool omit(Scope scope, const char *name) {
    if (scope == homeFromAbove) return !strcmp(name, "Library");
    if (scope != disk) return false;
    return !strcmp(name, "System") || !strcmp(name, "Library") || !strcmp(name, "Volumes") ||
           !strcmp(name, "private") || !strcmp(name, "dev") || !strcmp(name, "Network") ||
           !strcmp(name, "cores");
}

static const char *directoryName(const SizeRecord *record) {
    int64_t offset = (int64_t)offsetof(SizeRecord, name) + record->name.attr_dataoffset;
    size_t length = record->name.attr_length;
    if (!(record->returned.commonattr & ATTR_CMN_NAME) || offset < (int64_t)sizeof(*record) ||
        length < 2 || (size_t)offset + length > record->length) return NULL;
    const char *name = (const char *)record + offset;
    if (name[length - 1] || !strcmp(name, ".") || !strcmp(name, "..") || strchr(name, '/')) return NULL;
    return name;
}

// Depth-first traversal holds one descriptor and one fixed buffer per level.
// It does not construct paths or allocate an object for every child.
static int directory(Walk *walk, int fd, Scope scope, unsigned depth);

static int descend(Walk *walk, int parent, Scope scope, unsigned depth, const SizeRecord *record) {
    const char *name = directoryName(record);
    if (!name || omit(scope, name)) return EACCES;
    bool hasMountStatus = record->returned.dirattr & ATTR_DIR_MOUNTSTATUS;
    if (hasMountStatus) {
        uint32_t flags;
        if (record->length < sizeof(*record) + sizeof(flags)) return EIO;
        memcpy(&flags, record + 1, sizeof(flags));
        if (flags & (DIR_MNTSTATUS_MNTPOINT | DIR_MNTSTATUS_TRIGGER)) return EXDEV;
    }
    if (faccessat(parent, name, R_OK | X_OK, AT_SYMLINK_NOFOLLOW)) return errno;
    // Keep mount and access checks identical for cached and fresh children.
    // Only ordinary scopes have exactly the same exclusion policy as their children.
    if (depth == 0 && scope == ordinary && hasMountStatus && walk->reuse) {
        RoveSizeStats cached;
        if (walk->reuse(walk->context, name, &cached)) {
            if (cached.bytes > INT64_MAX - walk->totals->bytes ||
                cached.files > INT64_MAX - walk->totals->files ||
                cached.skipped > INT64_MAX - walk->totals->skipped) return EOVERFLOW;
            walk->totals->bytes += cached.bytes;
            walk->totals->files += cached.files;
            walk->totals->skipped += cached.skipped;
            return 0;
        }
    }
    int child = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (child == -1) return errno;
    // Some volumes do not supply a mount status. Never follow them to another
    // device accidentally; users can select the mounted directory itself.
    struct stat status;
    if (!hasMountStatus && (fstat(child, &status) || status.st_dev != walk->device)) {
        close(child);
        return EXDEV;
    }
    Scope next = ordinary;
    if (scope == disk && !strcmp(name, "Users")) next = users;
    if (scope == users) next = homeFromAbove;
    int result = directory(walk, child, next, depth + 1);
    close(child);
    return result;
}

static int directory(Walk *walk, int fd, Scope scope, unsigned depth) {
    if (depth >= MAXPATHLEN / 2) return ENAMETOOLONG;
    const size_t capacity = 32768;
    char *buffer = malloc(capacity);
    if (!buffer) return ENOMEM;
    struct attrlist attrs = {
        .bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_ERROR | ATTR_CMN_NAME | ATTR_CMN_OBJTYPE,
        .dirattr = ATTR_DIR_MOUNTSTATUS,
        .fileattr = ATTR_FILE_DATALENGTH
    };
    RoveSizeStats *totals = walk->totals;
    bool childrenOnly = false, hasChildren = false;
    int error = 0;
    for (;;) {
        if (!walk->tick(walk->context, *totals, false)) { error = ECANCELED; break; }
        int count = getattrlistbulk(fd, &attrs, buffer, capacity, FSOPT_PACK_INVAL_ATTRS);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { error = errno; break; }
        if (!count) {
            if (depth || childrenOnly) break;
            // Deliver the direct files before opening any children. Rereading
            // only the root saves retaining an unbounded queue of subfolders.
            if (!walk->tick(walk->context, *totals, true)) { error = ECANCELED; break; }
            if (!hasChildren) break;
            if (lseek(fd, 0, SEEK_SET) == -1) { error = errno; break; }
            childrenOnly = true;
            continue;
        }
        size_t used = 0;
        for (int i = 0; i < count; i++) {
            const SizeRecord *record = (const SizeRecord *)(buffer + used);
            if (capacity - used < sizeof(*record) || record->length < sizeof(*record) ||
                record->length > capacity - used) { error = EIO; break; }
            used += record->length;
            attrgroup_t common = record->returned.commonattr;
            if ((common & ATTR_CMN_ERROR && record->error) || !(common & ATTR_CMN_OBJTYPE)) {
                if (!childrenOnly) totals->skipped++;
                continue;
            }
            if (record->type == VDIR) {
                if (!depth && !childrenOnly) { hasChildren = true; continue; }
                if (!walk->tick(walk->context, *totals, false)) { error = ECANCELED; break; }
                int result = descend(walk, fd, scope, depth, record);
                if (result == ECANCELED || result == ENOMEM || result == EOVERFLOW) {
                    error = result;
                    break;
                }
                if (result) totals->skipped++;
            } else if (record->type == VREG && !childrenOnly) {
                off_t size;
                if (!(record->returned.fileattr & ATTR_FILE_DATALENGTH) ||
                    record->length < sizeof(*record) + sizeof(size)) {
                    totals->skipped++;
                    continue;
                }
                memcpy(&size, record + 1, sizeof(size));
                if (size < 0) { totals->skipped++; continue; }
                if (size > INT64_MAX - totals->bytes) { error = EOVERFLOW; break; }
                totals->bytes += size;
                totals->files++;
            }
        }
        if (error) break;
    }
    free(buffer);
    return error;
}

int rove_measure(const char *root, RoveSizeStats *totals, RoveSizeTick tick, RoveSizeReuse reuse, void *context) {
    *totals = (RoveSizeStats){0};
    int fd = open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd == -1) return errno;
    struct stat status;
    if (fstat(fd, &status)) { int error = errno; close(fd); return error; }
    Walk walk = {totals, tick, reuse, context, status.st_dev};
    char path[MAXPATHLEN];
    if (!fcntl(fd, F_GETPATH, path)) root = path;
    Scope scope = !strcmp(root, "/") ? disk : !strcmp(root, "/Users") ? users : ordinary;
    int result = directory(&walk, fd, scope, 0);
    close(fd);
    return result;
}

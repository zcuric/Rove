#ifndef CROVE_H
#define CROVE_H

#include <stdbool.h>
#include <stdint.h>
#include <sys/param.h>
#include "Sizes.h"

// An owner serializes access to one cursor. Row numbers never change.
typedef struct RoveIndex RoveIndex;
typedef struct RoveQuery RoveQuery;
typedef struct {
    double modified;
    int64_t size;
    double created, accessed, added;
    uint32_t owner;
    uint16_t permissions;
    bool directory;
    bool link;
    bool package, dataless, hidden;
    const char *name; // Valid until the next index step.
} RoveMetadata;

typedef struct {
    uint32_t index, name;
    uint8_t key[20]; // Scratch space filled by rove_name_order.
    bool directory;
} RoveNameRow;
void rove_name_order(RoveNameRow *rows, size_t count, const uint8_t *names, bool ascending, bool foldersFirst);

RoveIndex *rove_create(const char *root, bool hidden, bool recursive);
void rove_destroy(RoveIndex *index);
// Lexical only. Uncertain changes must still trigger a refresh.
bool rove_can_affect_recursive_search(const char *path, const char *root, bool hidden);
int rove_step(RoveIndex *index); // 1 more, 0 done, or negative errno
uint32_t rove_count(const RoveIndex *index);
// Call after checking the directory stamp (all folder stamps for a tree).
// Returns the affected scan row, or UINT32_MAX if the caller must relist.
uint32_t rove_refresh_file(RoveIndex *index, const char *path);
uint32_t rove_skipped(const RoveIndex *index);
// Borrow name bytes from a finished direct listing until the cursor is destroyed.
// Returns NULL if the stored bytes cannot reproduce the standalone name sort.
const uint8_t *rove_name_keys(const RoveIndex *index, RoveNameRow *rows, uint32_t count);
// Optional directory identities for a short-lived, name-only picker index.
void rove_track_picker(RoveIndex *index);
uint32_t rove_picker_folders(const RoveIndex *index);
bool rove_picker_unchanged(const RoveIndex *index, uint32_t first, uint32_t limit);
typedef bool (*RoveCopyProgress)(void *context, uint64_t files, int64_t bytes);
int rove_copy(const char *src, const char *dst, bool directory, RoveCopyProgress progress, void *context);
typedef struct { uint64_t count; int64_t bytes; } RovePreview;
void rove_limit_preview(RoveIndex *index, uint32_t rows);
bool rove_promote_preview(RoveIndex *index);
RovePreview rove_preview(const RoveIndex *index);
RoveMetadata rove_read(const RoveIndex *index, uint32_t row, char path[MAXPATHLEN]);

typedef enum {
    RoveFuzzy, RoveLiteral, RoveExtension, RoveExclude, RoveExcludeExtension, RoveGlob, RoveExcludeGlob,
    RovePrefix, RoveSuffix, RoveExact
} RoveTerm;
typedef enum { RoveCreated, RoveAccessed, RoveAdded } RoveDateField;
typedef bool (*RovePredicate)(uint32_t row, void *context);
typedef struct { uint32_t row; int32_t score; } RoveHit;

RoveQuery *rove_query_create(uint32_t limit, bool files, bool directories, int64_t minimum, int64_t maximum,
                             double modifiedAfter, double modifiedBefore);
void rove_query_destroy(RoveQuery *query);
bool rove_query_add(RoveQuery *query, RoveTerm type, const char *text);
bool rove_picker_add(RoveQuery *query, RoveTerm type, const char *text, bool inverted);
void rove_query_date(RoveQuery *query, RoveDateField field, double after, double before);
void rove_evaluate_filtered(RoveQuery *query, const RoveIndex *index, uint32_t begin, uint32_t end,
                            RovePredicate predicate, void *context);
void rove_evaluate(RoveQuery *query, const RoveIndex *index, uint32_t begin, uint32_t end);
// Borrowed folded bytes, valid until the query is destroyed. External predicates
// (tags and contents) must be excluded by the caller.
const char *rove_plain_name(const RoveQuery *query);
void rove_evaluate_hits(RoveQuery *query, const RoveIndex *index, const RoveHit *hits, uint32_t count);
uint32_t rove_match_count(const RoveQuery *query);
// The output buffer must have room for min(limit, match_count) hits.
void rove_ranked(const RoveQuery *query, RoveHit *out);

#endif

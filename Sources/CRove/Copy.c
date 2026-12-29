#include "CRove.h"
#include <copyfile.h>
#include <errno.h>
#include <time.h>

// copyfile() can enter the callback for every xattr and I/O block. Coalesce
// progress at the source. Never walk the source first to count all the files.
typedef struct {
    RoveCopyProgress progress;
    void *context;
    uint64_t next;
    uint64_t files;
    int error;
} CopyContext;

static int report(int what, int stage, copyfile_state_t state, const char *src, const char *dst, void *raw) {
    (void)src;
    (void)dst;
    CopyContext *job = raw;
    if (stage == COPYFILE_ERR || what == COPYFILE_RECURSE_ERROR) {
        if (!job->error) job->error = errno ? errno : EIO;
        return COPYFILE_QUIT;
    }
    if (job->error) return COPYFILE_QUIT;
    if (what == COPYFILE_RECURSE_FILE && stage == COPYFILE_FINISH) job->files++;
    if (what != COPYFILE_RECURSE_DIR && what != COPYFILE_RECURSE_FILE && what != COPYFILE_COPY_DATA)
        return COPYFILE_CONTINUE;
    const uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (now < job->next) return COPYFILE_CONTINUE;
    job->next = now + 50000000;
    off_t bytes = 0;
    if (what == COPYFILE_COPY_DATA) copyfile_state_get(state, COPYFILE_STATE_COPIED, &bytes);
    if (job->progress(job->context, job->files, bytes)) return COPYFILE_CONTINUE;
    job->error = ECANCELED;
    return COPYFILE_QUIT;
}

int rove_copy(const char *src, const char *dst, bool directory, RoveCopyProgress progress, void *context) {
    copyfile_state_t state = copyfile_state_alloc();
    if (!state) return ENOMEM;
    CopyContext job = { .progress = progress, .context = context };
    int error = 0;
    copyfile_flags_t flags = COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW | COPYFILE_CLONE;
    if (directory) flags |= COPYFILE_RECURSIVE;
    if (copyfile_state_set(state, COPYFILE_STATE_STATUS_CTX, &job) ||
        copyfile_state_set(state, COPYFILE_STATE_STATUS_CB, (const void *)report)) {
        error = errno ? errno : EIO;
    } else if (copyfile(src, dst, state, flags) < 0) {
        error = errno ? errno : EIO;
    }
    copyfile_state_free(state);
    return job.error ? job.error : error;
}

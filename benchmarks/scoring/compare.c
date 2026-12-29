// Production C matcher, including the same word and initials scoring rules.
#include "Index.c"
#include "out.h"
#include <stdio.h>
#include <time.h>

typedef uint64_t (*Batch)(const uint8_t *, size_t, const uint32_t *, size_t,
                          const uint8_t *, size_t, uint32_t, int32_t *, size_t);
extern uint64_t rust_scores(const uint8_t *, size_t, const uint32_t *, size_t,
                            const uint8_t *, size_t, uint32_t, int32_t *, size_t);

static uint64_t current(const uint8_t *rows, size_t bytes, const uint32_t *meta, size_t words,
                        const uint8_t *text, size_t length, uint32_t mask, int32_t *out, size_t count) {
    (void)bytes;
    (void)words;
    Term term = {(char *)text, RoveFuzzy, false, mask, length};
    for (size_t i = 0; i < count; ++i) {
        const char *s = (const char *)rows + meta[2*i];
        out[i] = scoreName(s, meta[2*i+2] - meta[2*i] - 1, s, &term, meta[2*i+1]);
    }
    return count;
}

enum { N = 50000, rounds = 75, warmup = 6, languages = 3 };
static const char *queries[] = {
    "l", "ledger", "north", "end", "ldgr", "lnt", "ldgr40137", "998", "zzz", "ledger-00000-north.txt"
};
enum { terms = sizeof queries / sizeof queries[0] };
static uint8_t names[N * 64];
// Two words per row hold the byte offset and initial-letter mask. A final
// offset lets the slice implementations exclude the NUL between names.
static uint32_t offsets[2*N + 1], masks[terms];
static int32_t results[languages][N];
static double samples[terms + 1][languages][rounds];
static Batch functions[] = {current, rust_scores, blood_scores};
static const char *labels[] = {"Rove", "Rust", "Blood"};

// Same stems, term distribution and shuffled order as fixtures.swift, folded up front.
static void generate(void) {
    const char *phrases[] = {"north", "inbox", "mint", "agenda", "pines", "morning", "delta", "coast"};
    const char *suffixes[] = {"txt", "md", "csv", "log", "json", "html"};
    for (int i = 0; i < N; ++i) {
        int n = (i * 7919) % N;
        char special[48];
        snprintf(special, sizeof special, "triangulum%dx%d", N, n);
        const char *word = n % 1000 == 998 ? special : phrases[(n / 3) % 8];
        char *s = (char *)names + offsets[2*i];
        int len = snprintf(s, 64, "ledger-%05d-%s.%s", n, word, suffixes[n % 6]);
        if (len <= 0 || len >= 64) abort();
        offsets[2*i+2] = offsets[2*i] + len + 1;
        for (int j = 0; j < len; ++j) {
            if (s[j] >= 'a' && s[j] <= 'z' && wordStart(s, s, j)) offsets[2*i+1] |= 1U << (s[j] - 'a');
        }
    }
    for (int t = 0; t < terms; ++t) {
        for (const char *q = queries[t]; *q; ++q) {
            if (*q < 'a' || *q > 'z') { masks[t] = 0; break; }
            masks[t] |= 1U << (*q - 'a');
        }
    }
}

static int order(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

int main(void) {
    generate();
    // Rotate both query order and first implementation. Verify all 50,000
    // scores after stopping the clock, including every warm-up batch.
    for (int r = -warmup; r < rounds; ++r) {
        for (int step = 0; step < terms; ++step) {
            int t = (step + r + warmup) % terms;
            size_t length = strlen(queries[t]);
            for (int j = 0; j < languages; ++j) {
                int l = (j + r + t + warmup) % languages;
                Batch run = functions[l];
                uint64_t start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
                uint64_t n = run(names, offsets[2*N], offsets, 2*N+1, (const uint8_t *)queries[t],
                                 length, masks[t], results[l], N);
                double usec = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1000.;
                if (run == blood_scores && blood_last_trap_code()) {
                    fprintf(stderr, "Blood trap %s\n", blood_last_trap_msg());
                    return 1;
                }
                if (n != N) return 2;
                if (r >= 0) {
                    samples[t][l][r] = usec;
                    samples[terms][l][r] += usec;
                }
            }
            for (int l = 1; l < languages; ++l) {
                if (!memcmp(results[l], results[0], sizeof results[0])) continue;
                for (int i = 0; i < N; ++i) if (results[l][i] != results[0][i]) {
                    fprintf(stderr, "%s mismatch on %s and %s (%d vs %d)\n",
                            labels[l], names + offsets[2*i], queries[t], results[l][i], results[0][i]);
                    return 3;
                }
            }
        }
    }
    printf("term,language,median_us,p95_us\n");
    for (int t = 0; t <= terms; ++t) {
        for (int l = 0; l < languages; ++l) {
            double *a = samples[t][l];
            qsort(a, rounds, sizeof(*a), order);
            printf("%s,%s,%.3f,%.3f\n", t == terms ? "total" : queries[t], labels[l],
                   a[rounds/2], a[(rounds*95+99)/100 - 1]);
        }
    }
    return 0;
}

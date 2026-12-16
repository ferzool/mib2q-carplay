/*
 * altscreen_render — session-loop decisions, see policy.h. No OMX/GL/socket use.
 *
 * Copyright (c) 2026
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "policy.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

struct hw_starts {
    unsigned starts, rounds;
    unsigned long long until_ms;
};

static void starts_load(const char *record, struct hw_starts *st) {
    FILE *f;
    memset(st, 0, sizeof(*st));
    f = fopen(record, "r");
    if (!f) return;
    if (fscanf(f, "%u %u %llu", &st->starts, &st->rounds, &st->until_ms) != 3) memset(st, 0, sizeof(*st));
    fclose(f);
}

static int starts_save(const char *record, const struct hw_starts *st) {
    FILE *f = fopen(record, "w");
    int written;
    if (!f) return 0;
    written = fprintf(f, "%u %u %llu\n", st->starts, st->rounds, st->until_ms);
    return fclose(f) == 0 && written >= 0;
}

int altr_hw_starts_begin(const char *record, const char *off_boot, uint64_t now_ms, uint64_t *defer_until) {
    struct hw_starts st;
    starts_load(record, &st);
    /* The record survives renderer restarts even if the sibling off marker
     * could not be created. An explicit fresh try clears both files. */
    if (st.rounds >= ALTR_HW_ROUNDS_MAX) return ALTR_HW_OFF;
    if (st.until_ms && now_ms < st.until_ms) {
        *defer_until = st.until_ms;
        return ALTR_HW_DEFER;
    }
    if (st.starts >= ALTR_HW_START_MAX) {
        st.starts = 0;
        if (++st.rounds >= ALTR_HW_ROUNDS_MAX) {
            int fd = open(off_boot, O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (fd >= 0) {
                close(fd);
            } else {
                fprintf(stderr, "altscreen_render: cannot create %s: %s\n", off_boot, strerror(errno));
            }
            if (!starts_save(record, &st) && fd < 0) return ALTR_HW_OFF_LOCAL;
            return ALTR_HW_OFF;
        }
        st.until_ms = now_ms + ALTR_HW_COOLDOWN_MS;
        starts_save(record, &st);
        *defer_until = st.until_ms;
        return ALTR_HW_DEFER;
    }
    st.until_ms = 0;
    st.starts++;
    starts_save(record, &st);
    return ALTR_HW_GO;
}

void altr_hw_starts_clear(const char *record) {
    unlink(record);
}

uint64_t altr_yield_parse(const char *text, uint64_t hold_ms) {
    unsigned long long t = 0;
    if (!text || sscanf(text, "%llu", &t) != 1 || !t) return 0;
    return (uint64_t)t + hold_ms;
}

uint64_t altr_yield_until(const char *path, uint64_t hold_ms, uint64_t now_ms) {
    char b[32];
    ssize_t n;
    uint64_t until;
    int fd = open(path, O_RDONLY);
    if (fd < 0) return 0;
    n = read(fd, b, sizeof(b) - 1);
    close(fd);
    if (n <= 0) return 0;
    b[n] = 0;
    until = altr_yield_parse(b, hold_ms);
    return until > now_ms ? until : 0;
}

int altr_hw_fail_persists(int source_keeps_hangs, int video_core_hung) {
    return source_keeps_hangs && video_core_hung;
}

int altr_keyframe_due(uint64_t now_ms, uint64_t *last_ms, uint64_t min_gap_ms) {
    /* Zero means no request yet. Reserve the unreachable maximum uptime
     * for a request made at zero, without shifting the next deadline. */
    uint64_t last = *last_ms == UINT64_MAX ? 0 : *last_ms;
    if (*last_ms && (now_ms < last || now_ms - last < min_gap_ms)) return 0;
    *last_ms = now_ms ? now_ms : UINT64_MAX;
    return 1;
}

int altr_freeze_on_connect(int frozen, int same_source) {
    return frozen && !same_source ? ALTR_FREEZE_CLOSE : ALTR_FREEZE_KEEP;
}

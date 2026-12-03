/* SPDX-License-Identifier: GPL-2.0-or-later */
/* Stream-copy and progress interface for the dbak imaging tools. */
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <inttypes.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifndef JETCAT_BUFFER
#define JETCAT_BUFFER 8192
#endif

static unsigned char buffer[JETCAT_BUFFER];

static void progress(uint64_t bytes, uint64_t kib, time_t elapsed, int done)
{
    double copied = (double)bytes / 1048576;
    double total = (double)kib / 1024;
    double percentage = done ? 100.0 : kib ? copied / total * 100.0 : 0.0;
    if (!done && percentage >= 100.0)
        percentage = 99.99;
    fprintf(stderr, "%.2f%%\t%12.2fMB of %.2fMB \ttime: %jd:%02jd:%02jd  %.2fMB/sec\n",
            percentage, copied, total, (intmax_t)(elapsed / 3600),
            (intmax_t)(elapsed / 60 % 60), (intmax_t)(elapsed % 60),
            elapsed > 0 ? copied / (double)elapsed : 0.0);
}

static int fail(const char *message)
{
    perror(message);
    fputs("ERROR\n", stderr);
    return EXIT_FAILURE;
}

static void save_count(const char *path, const char *temporary, uint64_t bytes)
{
    FILE *file = fopen(temporary, "w");
    if (file) {
        int written = fprintf(file, "%" PRIu64 "\n", bytes);
        if (fclose(file) == 0 && written > 0 && rename(temporary, path) == 0)
            return;
    }
    /* A telemetry failure must not interrupt the copy or leave a stale count. */
    unlink(temporary);
    unlink(path);
}

int main(int argc, char **argv)
{
    uint64_t kib = 0;
    const char *count_file = NULL;
    char count_temporary[PATH_MAX];
    int show_progress = 1;
    if (argc >= 3 && strcmp(argv[1], "--count-file") == 0) {
        count_file = argv[2];
        int length = snprintf(count_temporary, sizeof(count_temporary), "%s.tmp", count_file);
        if (!*count_file || length < 0 || (size_t)length >= sizeof(count_temporary))
            goto usage;
        argc -= 2;
        argv += 2;
        show_progress = argc == 2;
    }
    if (argc == 2 && argv[1][0] >= '0' && argv[1][0] <= '9') {
        char *end;
        errno = 0;
        kib = strtoumax(argv[1], &end, 10);
        if (errno || *end)
            goto usage;
    } else if (argc != 1) {
        goto usage;
    }
    if (signal(SIGPIPE, SIG_IGN) == SIG_ERR)
        return fail("jetcat-mod: signal");
    struct timespec start, now;
    if (clock_gettime(CLOCK_MONOTONIC, &start) != 0)
        return fail("jetcat-mod: clock");
    time_t last = 0, last_count = -1;
    uint64_t bytes = 0;
    for (;;) {
        ssize_t length = read(STDIN_FILENO, buffer, sizeof(buffer));
        if (length < 0 && errno == EINTR)
            continue;
        if (length < 0)
            return fail("jetcat-mod: read");
        if (length == 0)
            break;
        for (ssize_t offset = 0; offset < length;) {
            ssize_t written = write(STDOUT_FILENO, buffer + offset, (size_t)(length - offset));
            if (written < 0 && errno == EINTR)
                continue;
            if (written == 0)
                errno = EIO;
            if (written <= 0)
                return fail("jetcat-mod: write");
            offset += written;
        }
        bytes += (uint64_t)length;
        if (clock_gettime(CLOCK_MONOTONIC, &now) == 0) {
            time_t elapsed = now.tv_sec - start.tv_sec;
            if (count_file && elapsed > last_count) {
                last_count = elapsed;
                save_count(count_file, count_temporary, bytes);
            }
            if (show_progress && elapsed >= last + 5) {
                last = elapsed;
                progress(bytes, kib, last, 0);
            }
        }
    }
    if (count_file)
        save_count(count_file, count_temporary, bytes);
    if (show_progress) {
        if (clock_gettime(CLOCK_MONOTONIC, &now) == 0)
            last = now.tv_sec - start.tv_sec;
        progress(bytes, kib, last, 1);
        fputs("100\n", stderr);
    }
    return EXIT_SUCCESS;

usage:
    fputs("Usage: jetcat-mod [--count-file PATH] [SIZE_KiB]\nERROR\n", stderr);
    return EXIT_FAILURE;
}

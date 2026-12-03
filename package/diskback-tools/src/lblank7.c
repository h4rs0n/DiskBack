/* Write temporary zero-filled files to a filesystem. */
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static const char zeros[65536];

int main(void)
{
    char directory[] = ".diskback-lblank.XXXXXX";
    if (!mkdtemp(directory)) {
        perror("lblank7: cannot create temporary directory");
        return EXIT_FAILURE;
    }

    char name[sizeof(directory) + 32];
    unsigned files = 0;
    int status = EXIT_SUCCESS;
    bool full = false;
    while (!full) {
        snprintf(name, sizeof(name), "%s/TEST%u.TMP", directory, files);
        int fd = open(name, O_WRONLY | O_CREAT | O_EXCL, 0600);
        if (fd < 0) {
            if (errno != ENOSPC) {
                perror(name);
                status = EXIT_FAILURE;
            }
            break;
        }
        ++files;
        fprintf(stderr, "\n%s  2GB FILE 64 BLOCKS OF 32MB EACH\n", name);
        for (unsigned block = 0; block < 64 && !full; ++block) {
            size_t remaining = 32 * 1024 * 1024;
            while (remaining) {
                size_t count = remaining < sizeof(zeros) ? remaining : sizeof(zeros);
                ssize_t result = write(fd, zeros, count);
                if (result < 0 && errno == EINTR)
                    continue;
                if (result <= 0) {
                    if (result == 0)
                        errno = EIO;
                    if (errno != ENOSPC) {
                        perror(name);
                        status = EXIT_FAILURE;
                    }
                    full = true;
                    break;
                }
                remaining -= (size_t)result;
            }
            if (!full)
                fputc('>', stderr);
        }
        if (close(fd) < 0 && errno != ENOSPC) {
            perror(name);
            status = EXIT_FAILURE;
            break;
        }
    }

    while (files > 0) {
        snprintf(name, sizeof(name), "%s/TEST%u.TMP", directory, --files);
        if (unlink(name) < 0) {
            perror(name);
            status = EXIT_FAILURE;
        }
    }
    if (rmdir(directory) < 0) {
        perror(directory);
        status = EXIT_FAILURE;
    }
    fputs("\nClearing completed\n", stderr);
    return status;
}

/* SPDX-License-Identifier: GPL-2.0-or-later */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    unsigned char block[64 * 1024];
    const size_t blocks_per_mib = (1024 * 1024) / sizeof(block);
    const size_t sample_blocks = 256 * blocks_per_mib;
    const size_t text_start = sample_blocks / 2;
    const size_t zero_start = sample_blocks * 3 / 4;
    const char text[] = "diskBack compression benchmark. ";
    uint32_t state = 1;

    for (size_t index = 0; index < sample_blocks; ++index) {
        if (index < text_start) {
            /* Write the high eight bits of a fixed Park-Miller sequence. */
            for (size_t offset = 0; offset < sizeof(block); ++offset) {
                state = (uint64_t)state * 48271 % UINT32_C(2147483647);
                block[offset] = (unsigned char)(state >> 23);
            }
        } else if (index == text_start) {
            for (size_t offset = 0; offset < sizeof(block); ++offset)
                block[offset] = (unsigned char)text[offset % (sizeof(text) - 1)];
        } else if (index == zero_start) {
            memset(block, 0, sizeof(block));
        }

        if (fwrite(block, 1, sizeof(block), stdout) != sizeof(block))
            goto write_error;
    }

    if (fflush(stdout) == EOF)
        goto write_error;
    return EXIT_SUCCESS;

write_error:
    perror("dbak-benchmark-sample");
    return EXIT_FAILURE;
}

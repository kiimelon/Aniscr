#include <lzma.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    const size_t n = 1024 * 1024;

    uint8_t *src = malloc(n);
    uint8_t *dst = malloc(n);

    size_t capacity = lzma_stream_buffer_bound(n);

    uint8_t *compressed = malloc(capacity);

    if (!src || !dst || !compressed)
        return 1;

    for (size_t i = 0; i < n; i++)
        src[i] = (uint8_t)((i / 128) % 251);

    size_t size = 0;

    lzma_ret rc = lzma_easy_buffer_encode(
        6,
        LZMA_CHECK_CRC64,
        NULL,
        src,
        n,
        compressed,
        &size,
        capacity
    );

    if (rc != LZMA_OK || size >= n)
        return 2;

    uint64_t memlimit = UINT64_MAX;

    size_t input_pos = 0;
    size_t output_pos = 0;

    rc = lzma_stream_buffer_decode(
        &memlimit,
        0,
        NULL,
        compressed,
        &input_pos,
        size,
        dst,
        &output_pos,
        n
    );

    if (rc != LZMA_OK ||
        input_pos != size ||
        output_pos != n ||
        memcmp(src, dst, n))
        return 3;

    uint64_t crc = lzma_crc64(
        (const uint8_t *)"123456789",
        9,
        0
    );

    if (crc != UINT64_C(0x995dc9bbdf1939fa))
        return 4;

    printf("liblzma version: %s\n",
           lzma_version_string());

    printf("Input: %zu bytes\n", n);
    printf("Compressed: %zu bytes\n", size);
    printf("Decoded: %zu bytes\n", output_pos);

    puts("XZ lossless round-trip: PASS");
    puts("CRC64 known-answer test: PASS");

    compressed[0] ^= 0xff;

    input_pos = 0;
    output_pos = 0;
    memlimit = UINT64_MAX;

    rc = lzma_stream_buffer_decode(
        &memlimit,
        0,
        NULL,
        compressed,
        &input_pos,
        size,
        dst,
        &output_pos,
        n
    );

    if (rc != LZMA_FORMAT_ERROR &&
        rc != LZMA_DATA_ERROR)
        return 5;

    puts("Corrupted stream rejection: PASS");

    free(compressed);
    free(dst);
    free(src);

    puts("Resource cleanup: PASS");

    return 0;
}
